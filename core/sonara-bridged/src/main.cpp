#include <algorithm>
#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <fstream>
#include <mutex>
#include <poll.h>
#include <set>
#include <sstream>
#include <string>
#include <sys/inotify.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <unordered_map>
#include <vector>

#include "ambi_engine.hpp"
#include "audio_pulse.hpp"
#include "common.hpp"
#include "content_store.hpp"
#include "hypr_ipc.hpp"
#include "sys_dbus.hpp"

using namespace sonara;

namespace {

constexpr const char *CMD_FILE = "/tmp/qs_bridge_cmd";
constexpr const char *WP_CUR_FILE = "/tmp/qs_wp_current";
constexpr const char *NITRA_SOCK = "/tmp/nitra.sock";
constexpr const char *NITRA_STATE_FILE = "/tmp/qs_nitra_state";
constexpr const char *HUD_PATHS[2] = {"/tmp/qs_hud", "/tmp/ags_hud"};
constexpr const char *NITRA_TRIGGERS[2] = {"/tmp/qs_nitra_msg", "/tmp/ags_nitra_msg"};
constexpr uint32_t IN_READY = IN_CLOSE_WRITE | IN_MOVED_TO | IN_DELETE;

void on_signal(int) { g_running.store(false); }

std::string now_clock_str() {
    std::time_t t = std::time(nullptr);
    std::tm lt{};
    localtime_r(&t, &lt);
    char buf[64];
    std::strftime(buf, sizeof(buf), "%H:%M:%S  |  %d.%m.%Y", &lt);
    return buf;
}

std::string detect_profile(int argc, char **argv) {
    auto is_valid = [](const std::string &p) {
        return !p.empty() && p != "." && p != ".." && p != "active" &&
               p.find('/') == std::string::npos;
    };
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--profile") == 0) {
            std::string p = argv[i + 1];
            if (is_valid(p)) return p;
        }
    }
    std::error_code ec;
    fs::path h(home_dir());
    fs::path new_active = h / ".config/quickshell/profiles/active";
    if (fs::exists(new_active, ec)) {
        std::string name = fs::weakly_canonical(new_active, ec).filename().string();
        if (is_valid(name)) return name;
    }
    fs::path old_link = h / ".config/quickshell";
    if (fs::is_symlink(old_link, ec)) {
        std::string name = fs::weakly_canonical(old_link, ec).filename().string();
        if (is_valid(name)) return name;
    }
    return "quad-frame";
}

void send_unix_msg(const char *sock_path, const std::string &payload) {
    int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::strncpy(addr.sun_path, sock_path, sizeof(addr.sun_path) - 1);
    if (::connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) == 0) {
        size_t off = 0;
        while (off < payload.size()) {
            ssize_t n = ::write(fd, payload.data() + off, payload.size() - off);
            if (n <= 0) break;
            off += static_cast<size_t>(n);
        }
        ::shutdown(fd, SHUT_WR);
    }
    ::close(fd);
}

void sleep_interruptible_ms(int ms) {
    for (int elapsed = 0; elapsed < ms && g_running.load(); elapsed += 50) {
        std::this_thread::sleep_for(std::chrono::milliseconds(std::min(50, ms - elapsed)));
    }
}

class BridgeApp {
public:
    explicit BridgeApp(const ProfileStyle &style)
        : style_(style),
          home_(home_dir()),
          store_(style_),
          dbus_(style_),
          audio_(style_, [this](const AudioState &st) {
              json p = audio_.to_polls_json(st);
              p["type"] = "polls";
              emit_json(p);
          }),
          hypr_(style_,
                [this](const HyprState &st) {
                    if (st.has_clients) {
                        std::lock_guard<std::mutex> lk(glue_mtx_);
                        last_glue_ = st.corner_glue;
                        last_rects_ = st.win_rects;
                        last_all_rects_ = st.all_win_rects;
                    }
                    emit_json(hypr_.to_json(st, "hypr"));
                },
                [](const std::string &name) {
                    emit_json({{"type", "hypr_submap"}, {"name", name}});
                },
                [this]() { flush_hud(); }) {
        // Создаём общие каталоги Sonara до запуска inotify
        {
            std::error_code ec;
            fs::create_directories(fs::path(home_) / ".cache/sonara", ec);
            fs::create_directories(fs::path(home_) / ".config/sonara", ec);
        }
        // Инициализируем frameAmbi из единого state.json (с фолбэком на qs_quad_state.json)
        auto prefs = json::parse(read_text(fs::path(home_) / ".config/sonara/state.json"), nullptr, false);
        if (!prefs.is_object() || !prefs.contains("frameAmbi")) {
            prefs = json::parse(read_text(fs::path(home_) / ".cache/qs_quad_state.json"), nullptr, false);
        }
        if (prefs.is_object() && prefs.contains("frameAmbi") && prefs["frameAmbi"].is_boolean()) {
            g_ambi_ui_enabled.store(prefs["frameAmbi"].get<bool>());
        }
        sync_runtime_from_state(read_sonara_state());
        for (const char *hp : HUD_PATHS) {
            std::string raw = trim(read_text(hp));
            if (!raw.empty()) last_hud_[hp] = raw;
        }
    }

    int run() {
        // 1. Мгновенный init (~3 мс) из кэша + живых sysfs-данных
        auto [lang, i18n_map] = store_.reload_i18n();
        json snap = store_.load_snapshot();
        BatteryInfo bat = dbus_.read_battery_info();
        std::string pp = dbus_.read_power_profile();
        auto [themes, cur_theme] = store_.load_themes();
        CanvasBundle cv = store_.load_canvases();
        {
            std::lock_guard<std::mutex> lk(cv_mtx_);
            last_active_cv_ = cv.active;
        }
        json cached_apps = store_.load_cached_apps_fast();

        emit_json({
            {"type", "init"},
            {"langCode", lang},
            {"i18n", i18n_map},
            {"colors", store_.parse_colors()},
            {"wallpapers", store_.load_wallpapers()},
            {"themes", themes},
            {"currentTheme", cur_theme},
            {"canvases", cv.items},
            {"activeCanvas", cv.active},
            {"canvasCfg", cv.cfg},
            {"apps", cached_apps},
            {"notifs", json::array()},
            {"chat", json::array()},
            {"focusedId", snap.value("focusedId", 1)},
            {"activeWin", snap.value("activeWin", "")},
            {"winRects", json::array()},
            {"allWinRects", json::object()},
            {"sonaraState", read_sonara_state()},
            {"nitraState", read_nitra_state_obj()},
            {"lang", snap.value("lang", style_.lang + " EN")},
            {"kb", dbus_.read_kb_mode(false)},
            {"wall", store_.read_wall_name()},
            {"bri", dbus_.read_backlight_pct()},
            {"vol", snap.value("vol", style_.vol_on + " 0%")},
            {"volPct", snap.value("volPct", 0)},
            {"volMuted", snap.value("volMuted", false)},
            {"mic", snap.value("mic", style_.mic_on + " 0%")},
            {"micPct", snap.value("micPct", 0)},
            {"micMuted", snap.value("micMuted", false)},
            {"wifi", snap.value("wifi", style_.wifi_off + " Off")},
            {"bt", snap.value("bt", style_.bt_off + " Off")},
            {"notif", snap.value("notif", style_.notif + " 0")},
            {"bat", bat.text},
            {"hasBattery", bat.has_battery},
            {"batPct", bat.pct},
            {"batCharging", bat.charging},
            {"cpuPct", snap.value("cpuPct", 0)},
            {"ramPct", snap.value("ramPct", 0)},
            {"powerProfile", pp},
            {"time", now_clock_str()},
        });

        // 2. Запускаем рабочие потоки
        audio_.start();
        hypr_.start();
        ambi_.start();

        std::thread t_warm(&BridgeApp::warmup_worker, this);
        std::thread t_inot(&BridgeApp::inotify_loop, this);
        std::thread t_stdin(&BridgeApp::stdin_loop, this);
        std::thread t_clock(&BridgeApp::clock_loop, this);
        std::thread t_poll(&BridgeApp::slow_poll_loop, this);
        std::thread t_cava(&BridgeApp::cava_loop, this);

        while (g_running.load()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }

        if (t_warm.joinable()) t_warm.join();
        if (t_inot.joinable()) t_inot.join();
        if (t_stdin.joinable()) t_stdin.join();
        if (t_clock.joinable()) t_clock.join();
        if (t_poll.joinable()) t_poll.join();
        if (t_cava.joinable()) t_cava.join();
        ambi_.stop();
        hypr_.stop();
        audio_.stop();
        return 0;
    }

private:
    NotifBundle fetch_notifs() {
        return dbus_.read_notifs(
            store_.tr("notif_default", "Notification"),
            store_.tr("common_system", "System"),
            store_.tr("notif_active", "Active"),
            store_.tr("notif_history", "History"));
    }

    json build_polls(bool heavy) {
        std::string pp = dbus_.read_power_profile();
        BatteryInfo bat = dbus_.read_battery_info();
        auto [cpu, ram] = dbus_.read_desktop_load();

        json p = audio_.to_polls_json(audio_.snapshot());
        p["kb"] = dbus_.read_kb_mode(heavy);
        p["wall"] = store_.read_wall_name();
        p["bri"] = dbus_.read_backlight_pct();
        p["bat"] = bat.text;
        p["hasBattery"] = bat.has_battery;
        p["batPct"] = bat.pct;
        p["batCharging"] = bat.charging;
        p["cpuPct"] = cpu;
        p["ramPct"] = ram;
        p["powerProfile"] = pp;

        if (heavy) {
            p["wifi"] = dbus_.read_net_status();
            p["bt"] = dbus_.read_bt_status();
            auto nb = fetch_notifs();
            p["notif"] = style_.notif + " " + std::to_string(nb.count);
        }
        return p;
    }

    void flush_hud() {
        std::lock_guard<std::mutex> lk(hud_mtx_);
        for (const char *hp : HUD_PATHS) {
            std::string raw = trim(read_text(hp));
            if (raw.empty() || raw == last_hud_[hp]) continue;
            last_hud_[hp] = raw;

            std::vector<std::string> parts;
            std::stringstream ss(raw);
            std::string tok;
            while (std::getline(ss, tok, '|')) parts.push_back(tok);
            if (parts.size() >= 2) {
                emit_json({
                    {"type", "hud"},
                    {"seq", parts[0]},
                    {"kind", parts[1]},
                    {"arg1", parts.size() > 2 ? parts[2] : ""},
                    {"arg2", parts.size() > 3 ? parts[3] : ""},
                });
            }
        }
    }

    fs::path sonara_state_path() const {
        return fs::path(home_) / ".config/sonara/state.json";
    }

    json read_sonara_state() const {
        json st = {
            {"activeProfile", style_.name},
            {"wsMode", "grid"},
            {"frameAmbi", true},
            {"barPos", "bottom"},
            {"drawerSide", "right"},
        };
        auto raw = json::parse(read_text(sonara_state_path()), nullptr, false);
        if (raw.is_object()) {
            for (auto &[k, v] : raw.items()) st[k] = v;
        }
        return st;
    }

    void sync_runtime_from_state(const json &st) {
        if (!st.is_object()) return;
        if (st.contains("frameAmbi") && st["frameAmbi"].is_boolean()) {
            g_ambi_ui_enabled.store(st["frameAmbi"].get<bool>());
        }
        if (st.contains("wsMode") && st["wsMode"].is_string()) {
            std::string mode = st["wsMode"].get<std::string>();
            if (mode == "grid" || mode == "strip") {
                fs::path ws_file = fs::path(home_) / ".cache/qs_ws_mode";
                if (trim(read_text(ws_file)) != mode) {
                    atomic_write(ws_file, mode + "\n");
                }
            }
        }
    }

    json apply_state_patch(const json &patch) {
        std::lock_guard<std::mutex> lk(state_mtx_);
        json cur = read_sonara_state();
        if (patch.is_object()) {
            for (auto &[k, v] : patch.items()) cur[k] = v;
        }
        atomic_write(sonara_state_path(), cur.dump(2) + "\n");
        sync_runtime_from_state(cur);
        return cur;
    }

    json read_nitra_state_obj() const {
        auto j = json::parse(read_text(NITRA_STATE_FILE), nullptr, false);
        if (j.is_object()) return j;
        return {
            {"seq", 0},
            {"state", "offline"},
            {"detail", ""},
            {"model", ""},
            {"proactive", false},
            {"live", false},
            {"paused", false},
            {"delegating", 0},
            {"bridges", json::array()},
            {"event", ""},
            {"event_seq", 0},
            {"event_detail", ""},
        };
    }

    void emit_nitra_state() {
        json j = read_nitra_state_obj();
        j["type"] = "nitra_state";
        emit_json(j);
    }

    void broadcast_locale() {
        auto [lang, i18n_map] = store_.reload_i18n();
        auto cv = store_.load_canvases();
        {
            std::lock_guard<std::mutex> lk(cv_mtx_);
            last_active_cv_ = cv.active;
        }
        auto nb = fetch_notifs();
        emit_json({{"type", "locale"}, {"langCode", lang}, {"i18n", i18n_map}, {"wall", store_.read_wall_name()}});
        emit_json({{"type", "canvases"}, {"items", cv.items}, {"activeCanvas", cv.active}, {"canvasCfg", cv.cfg}});
        emit_json({{"type", "notifs"}, {"items", nb.items}});
    }

    void handle_cmd(const std::string &raw_cmd) {
        std::string cmd = trim(raw_cmd);
        if (cmd.empty()) return;

        if (cmd == "refresh_drawer") {
            auto nb = fetch_notifs();
            emit_json({{"type", "notifs"}, {"items", nb.items}});
            emit_json({{"type", "chat"}, {"messages", store_.load_chat()}});
        } else if (cmd == "refresh_apps" || cmd == "refresh_apps_force") {
            bool force = (cmd == "refresh_apps_force");
            auto [changed, apps] = store_.load_apps(force);
            if (changed || force) emit_json({{"type", "apps"}, {"items", apps}});
        } else if (cmd == "refresh_notifs") {
            emit_json({{"type", "notifs"}, {"items", fetch_notifs().items}});
        } else if (cmd == "refresh_themes") {
            auto [themes, cur] = store_.load_themes();
            emit_json({{"type", "themes"}, {"items", themes}, {"currentTheme", cur}});
        } else if (cmd == "refresh_wallpapers") {
            emit_json({{"type", "wallpapers"}, {"items", store_.load_wallpapers()}});
            emit_json({{"type", "polls"}, {"wall", store_.read_wall_name()}});
        } else if (cmd == "refresh_state") {
            json st = read_sonara_state();
            sync_runtime_from_state(st);
            emit_json({{"type", "sonara_state"}, {"state", st}});
        } else if (cmd.rfind("set_state ", 0) == 0) {
            auto patch = json::parse(trim(cmd.substr(10)), nullptr, false);
            if (patch.is_object()) {
                json st = apply_state_patch(patch);
                emit_json({{"type", "sonara_state"}, {"state", st}});
            }
        } else if (cmd == "refresh_canvases") {
            auto cv = store_.load_canvases();
            {
                std::lock_guard<std::mutex> lk(cv_mtx_);
                last_active_cv_ = cv.active;
            }
            emit_json({{"type", "canvases"}, {"items", cv.items}, {"activeCanvas", cv.active}, {"canvasCfg", cv.cfg}});
            emit_json({{"type", "polls"}, {"wall", store_.read_wall_name()}});
        } else if (cmd == "refresh_canvas_cfg") {
            emit_json({{"type", "canvas_cfg"}, {"canvasCfg", store_.fast_reload_canvas_cfg()}});
        } else if (cmd == "refresh_lang") {
            broadcast_locale();
        } else if (cmd == "refresh_fast") {
            audio_.refresh();
            json p = build_polls(true);
            auto hst = hypr_.fetch_state(true);
            json hj = hypr_.to_json(hst);
            for (auto &[k, v] : hj.items()) p[k] = v;
            p["type"] = "polls";
            if (hst.has_clients) {
                std::lock_guard<std::mutex> lk(glue_mtx_);
                last_glue_ = hst.corner_glue;
                last_rects_ = hst.win_rects;
                last_all_rects_ = hst.all_win_rects;
            }
            emit_json(p);
        } else if (cmd.rfind("ambi ", 0) == 0) {
            std::string arg = trim(cmd.substr(5));
            g_ambi_ui_enabled.store(arg == "1" || arg == "true" || arg == "on");
        } else if (cmd.rfind("nitra_send ", 0) == 0) {
            send_unix_msg(NITRA_SOCK, cmd.substr(11));
        } else if (cmd.rfind("set_cfg ", 0) == 0) {
            std::istringstream iss(cmd.substr(8));
            std::string cid, key, val_raw;
            if (iss >> cid >> key) {
                std::getline(iss, val_raw);
                val_raw = trim(val_raw);
                json parsed = json::parse(val_raw, nullptr, false);
                if (parsed.is_discarded()) parsed = val_raw;
                if (store_.set_canvas_cfg(cid, key, parsed)) {
                    emit_json({{"type", "canvas_cfg"}, {"canvasCfg", store_.fast_reload_canvas_cfg()}});
                }
            }
        }
    }

    void warmup_worker() {
        auto hst = hypr_.fetch_state(true);
        json p = build_polls(true);
        json hj = hypr_.to_json(hst);
        for (auto &[k, v] : hj.items()) p[k] = v;
        p["type"] = "polls";
        if (hst.has_clients) {
            std::lock_guard<std::mutex> lk(glue_mtx_);
            last_glue_ = hst.corner_glue;
            last_rects_ = hst.win_rects;
            last_all_rects_ = hst.all_win_rects;
        }
        store_.save_snapshot(p);
        emit_json(p);
        emit_json({{"type", "notifs"}, {"items", fetch_notifs().items}});
        emit_json({{"type", "chat"}, {"messages", store_.load_chat()}});
        emit_nitra_state();

        auto [changed, apps] = store_.load_apps(false);
        if (changed || !apps.empty()) {
            emit_json({{"type", "apps"}, {"items", apps}});
        }

        if (style_.use_glue) {
            for (int delay : {300, 600}) {
                sleep_interruptible_ms(delay);
                if (!g_running.load()) return;
                auto hs = hypr_.fetch_state(true);
                bool diff = false;
                {
                    std::lock_guard<std::mutex> lk(glue_mtx_);
                    if (hs.corner_glue != last_glue_) {
                        last_glue_ = hs.corner_glue;
                        diff = true;
                    }
                }
                if (diff) emit_json(hypr_.to_json(hs, "hypr"));
            }
        }
    }

    void inotify_loop() {
        fs::path h(home_);
        std::error_code ec;
        fs::create_directories(h / ".config/sonara", ec);
        fs::create_directories(h / ".cache/sonara", ec);
        fs::create_directories(h / ".config/quickshell-canvas", ec);

        for (const char *p : {HUD_PATHS[0], HUD_PATHS[1], NITRA_TRIGGERS[0], NITRA_TRIGGERS[1], CMD_FILE}) {
            if (!fs::exists(p, ec)) {
                std::ofstream(p, std::ios::app);
            }
        }

        int fd = ::inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
        if (fd < 0) return;

        fs::path colors_p = h / ".cache/sonara/colors.scss";
        fs::path colors_real = fs::weakly_canonical(colors_p, ec);
        fs::path fb_colors_p = h / ".config/quickshell/colors.scss";
        fs::path db_p = h / ".local/share/nitra/memory.db";
        fs::path lang_p = h / ".config/sonara/lang";
        fs::path state_p = sonara_state_path();
        fs::path cv_state_p = h / ".cache/qs_canvas_wp";
        fs::path user_cfg_p = h / ".config/quickshell-canvas/.user_cfg.json";
        fs::path wall_dir_p = h / "Pictures/Wallpapers";

        std::set<fs::path> dirs = {
            "/tmp",
            colors_p.parent_path(),
            colors_real.parent_path(),
            fb_colors_p.parent_path(),
            db_p.parent_path(),
            lang_p.parent_path(),
            cv_state_p.parent_path(),
            user_cfg_p.parent_path(),
            wall_dir_p,
        };

        uint32_t mask = IN_MODIFY | IN_CLOSE_WRITE | IN_MOVED_TO | IN_MOVED_FROM | IN_CREATE | IN_DELETE;
        std::unordered_map<int, fs::path> wd_map;
        for (const auto &d : dirs) {
            if (fs::is_directory(d, ec)) {
                int wd = ::inotify_add_watch(fd, d.c_str(), mask);
                if (wd >= 0) wd_map[wd] = d;
            }
        }

        const std::set<std::string> hud_set = {HUD_PATHS[0], HUD_PATHS[1]};
        const std::set<std::string> chat_set = {NITRA_TRIGGERS[0], NITRA_TRIGGERS[1], db_p.string(), db_p.string() + "-wal"};
        const std::set<std::string> color_set = {colors_p.string(), colors_real.string(), fb_colors_p.string()};
        const std::set<std::string> ready_only = {
            CMD_FILE, WP_CUR_FILE, lang_p.string(), state_p.string(),
            user_cfg_p.string(), cv_state_p.string(), NITRA_STATE_FILE
        };

        alignas(inotify_event) char buf[16384];
        while (g_running.load()) {
            pollfd pfd{fd, POLLIN, 0};
            int pr = ::poll(&pfd, 1, 150);
            if (pr <= 0) continue;

            bool hud_hit = false;
            bool walls_hit = false;
            std::set<std::string> changed;
            for (;;) {
                ssize_t len = ::read(fd, buf, sizeof(buf));
                if (len <= 0) break;
                ssize_t off = 0;
                while (off + static_cast<ssize_t>(sizeof(inotify_event)) <= len) {
                    const auto *ev = reinterpret_cast<const inotify_event *>(buf + off);
                    off += static_cast<ssize_t>(sizeof(inotify_event) + ev->len);
                    auto it = wd_map.find(ev->wd);
                    if (it == wd_map.end() || ev->len == 0) continue;
                    std::string ename(ev->name);
                    if (it->second == wall_dir_p) {
                        if (!ename.empty() && ename[0] != '.' &&
                            (ev->mask & (IN_CLOSE_WRITE | IN_MOVED_TO | IN_MOVED_FROM | IN_DELETE))) {
                            walls_hit = true;
                        }
                        continue;
                    }
                    std::string full = (it->second / ename).string();
                    if (hud_set.count(full)) {
                        hud_hit = true;
                    } else if (ready_only.count(full)) {
                        if (ev->mask & IN_READY) changed.insert(full);
                    } else if (chat_set.count(full) || color_set.count(full)) {
                        changed.insert(full);
                    }
                }
            }

            if (hud_hit) flush_hud();
            if (walls_hit) {
                sleep_interruptible_ms(30);
                emit_json({{"type", "wallpapers"}, {"items", store_.load_wallpapers()}});
            }
            if (changed.count(state_p.string())) {
                json st = read_sonara_state();
                sync_runtime_from_state(st);
                emit_json({{"type", "sonara_state"}, {"state", st}});
            }
            if (changed.count(cv_state_p.string())) {
                auto cv = store_.fast_sync_active_canvas();
                {
                    std::lock_guard<std::mutex> lk(cv_mtx_);
                    last_active_cv_ = cv.active;
                }
                emit_json({{"type", "canvases"}, {"items", cv.items}, {"activeCanvas", cv.active}, {"canvasCfg", cv.cfg}});
                emit_json({{"type", "polls"}, {"wall", store_.read_wall_name()}});
            }
            bool lang_broadcasted = false;
            if (changed.count(CMD_FILE)) {
                std::string c = trim(read_text(CMD_FILE));
                if (c == "refresh_lang") lang_broadcasted = true;
                handle_cmd(c);
            }
            if (changed.count(lang_p.string()) && !lang_broadcasted) {
                broadcast_locale();
            }
            if (changed.count(user_cfg_p.string())) {
                emit_json({{"type", "canvas_cfg"}, {"canvasCfg", store_.fast_reload_canvas_cfg()}});
            }
            if (changed.count(WP_CUR_FILE)) {
                std::ifstream f(WP_CUR_FILE);
                std::string l1;
                if (std::getline(f, l1)) {
                    l1 = trim(l1);
                    if ((l1 == "img" || l1 == "vid") && fs::exists(cv_state_p, ec)) {
                        fs::remove(cv_state_p, ec);
                        auto cv = store_.fast_sync_active_canvas();
                        {
                            std::lock_guard<std::mutex> lk(cv_mtx_);
                            last_active_cv_.clear();
                        }
                        emit_json({{"type", "canvases"}, {"items", cv.items}, {"activeCanvas", ""}, {"canvasCfg", cv.cfg}});
                    }
                }
            }
            if (changed.count(NITRA_STATE_FILE)) {
                emit_nitra_state();
            }
            for (const auto &p : changed) {
                if (chat_set.count(p)) {
                    emit_json({{"type", "chat"}, {"messages", store_.load_chat()}});
                    break;
                }
            }
            for (const auto &p : changed) {
                if (color_set.count(p)) {
                    sleep_interruptible_ms(20);
                    emit_json({{"type", "colors"}, {"colors", store_.parse_colors()}});
                    break;
                }
            }
        }
        ::close(fd);
    }

    void stdin_loop() {
        std::string buf;
        char chunk[1024];
        while (g_running.load()) {
            pollfd pfd{STDIN_FILENO, POLLIN, 0};
            int pr = ::poll(&pfd, 1, 200);
            if (pr <= 0) continue;
            if (pfd.revents & (POLLHUP | POLLERR | POLLNVAL)) break;
            ssize_t n = ::read(STDIN_FILENO, chunk, sizeof(chunk));
            if (n <= 0) break;
            buf.append(chunk, static_cast<size_t>(n));
            size_t nl;
            while ((nl = buf.find('\n')) != std::string::npos) {
                std::string line = buf.substr(0, nl);
                buf.erase(0, nl + 1);
                handle_cmd(line);
            }
        }
    }

    void clock_loop() {
        while (g_running.load()) {
            emit_json({{"type", "clock"}, {"time", now_clock_str()}});
            auto now = std::chrono::system_clock::now();
            auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(now.time_since_epoch()).count();
            int wait_ms = static_cast<int>(1000 - (ms % 1000));
            sleep_interruptible_ms(std::max(50, wait_ms));
        }
    }

    void slow_poll_loop() {
        int tick = 0;
        while (g_running.load()) {
            sleep_interruptible_ms(2000);
            if (!g_running.load()) break;

            bool heavy = (tick % 3 == 0);

            // Страховка синхронизации активного канваса
            std::string cur_cv = store_.read_active_canvas();
            bool cv_diff = false;
            {
                std::lock_guard<std::mutex> lk(cv_mtx_);
                cv_diff = (cur_cv != last_active_cv_);
            }
            if (cv_diff) {
                auto cv = store_.fast_sync_active_canvas();
                {
                    std::lock_guard<std::mutex> lk(cv_mtx_);
                    last_active_cv_ = cv.active;
                }
                emit_json({{"type", "canvases"}, {"items", cv.items}, {"activeCanvas", cv.active}, {"canvasCfg", cv.cfg}});
            }

            json payload = build_polls(heavy);
            payload["type"] = "polls";

            {
                auto hst = hypr_.fetch_state(true);
                std::lock_guard<std::mutex> lk(glue_mtx_);
                if (hst.corner_glue != last_glue_) {
                    last_glue_ = hst.corner_glue;
                    payload["inFullscreen"] = last_glue_.value("fs", false);
                    if (style_.use_glue) payload["cornerGlue"] = last_glue_;
                }
                if (hst.win_rects != last_rects_) {
                    last_rects_ = hst.win_rects;
                    payload["winRects"] = last_rects_;
                }
                if (hst.all_win_rects != last_all_rects_) {
                    last_all_rects_ = hst.all_win_rects;
                    payload["allWinRects"] = last_all_rects_;
                }
            }
            emit_json(payload);
            if (tick % 5 == 0) store_.save_snapshot(payload);
            ++tick;
        }
    }

    void cava_loop() {
        fs::path conf = fs::path(home_) / (".cache/sonara/cava_" + style_.name + ".conf");
        atomic_write(conf,
            "[general]\nframerate = 24\nbars = 64\nautosens = 1\n"
            "[output]\nmethod = raw\nraw_target = /dev/stdout\ndata_format = ascii\n"
            "ascii_max_range = 100\nbar_delimiter = 59\n"
            "[smoothing]\nintegral = 70\nmonstercat = 1\nwaves = 0\ngravity = 120\n");

        while (g_running.load()) {
            if (g_eco_mode.load()) {
                sleep_interruptible_ms(1000);
                continue;
            }
            int pfd[2];
            if (::pipe(pfd) != 0) { sleep_interruptible_ms(2000); continue; }
            pid_t pid = ::fork();
            if (pid == 0) {
                ::dup2(pfd[1], STDOUT_FILENO);
                int dn = ::open("/dev/null", O_WRONLY);
                if (dn >= 0) { ::dup2(dn, STDERR_FILENO); ::close(dn); }
                ::close(pfd[0]);
                ::close(pfd[1]);
                ::execlp("cava", "cava", "-p", conf.c_str(), nullptr);
                ::_exit(127);
            }
            ::close(pfd[1]);
            if (pid < 0) { ::close(pfd[0]); sleep_interruptible_ms(2000); continue; }

            std::string buf;
            char chunk[1024];
            bool was_silent = false;
            std::vector<int> prev;

            while (g_running.load()) {
                if (g_eco_mode.load()) {
                    emit_json({{"type", "cava"}, {"bars", std::vector<int>(64, 0)}});
                    break;
                }
                pollfd f{pfd[0], POLLIN, 0};
                int pr = ::poll(&f, 1, 150);
                if (pr == 0) continue;
                if (pr < 0) { if (errno == EINTR) continue; break; }
                ssize_t n = ::read(pfd[0], chunk, sizeof(chunk));
                if (n <= 0) break;
                buf.append(chunk, static_cast<size_t>(n));

                size_t nl;
                while ((nl = buf.find('\n')) != std::string::npos) {
                    std::string line = buf.substr(0, nl);
                    buf.erase(0, nl + 1);
                    std::vector<int> bars;
                    bars.reserve(64);
                    int val = 0;
                    bool in_num = false;
                    int mx = 0;
                    for (char c : line) {
                        if (c >= '0' && c <= '9') {
                            val = val * 10 + (c - '0');
                            in_num = true;
                        } else if (in_num) {
                            bars.push_back(val);
                            if (val > mx) mx = val;
                            val = 0;
                            in_num = false;
                        }
                    }
                    if (in_num) { bars.push_back(val); if (val > mx) mx = val; }
                    if (bars.empty()) continue;

                    if (mx == 0) {
                        if (!was_silent) {
                            was_silent = true;
                            prev.assign(bars.size(), 0);
                            emit_json({{"type", "cava"}, {"bars", prev}});
                        }
                        continue;
                    }
                    was_silent = false;
                    if (bars.size() == prev.size()) {
                        int max_d = 0;
                        for (size_t i = 0; i < bars.size(); ++i) {
                            int d = std::abs(bars[i] - prev[i]);
                            if (d > max_d) max_d = d;
                        }
                        if (max_d <= 1) continue;
                    }
                    prev = bars;
                    emit_json({{"type", "cava"}, {"bars", bars}});
                }
            }

            ::close(pfd[0]);
            ::kill(pid, SIGTERM);
            int st = 0;
            ::waitpid(pid, &st, 0);
            if (g_running.load() && !g_eco_mode.load()) sleep_interruptible_ms(1500);
        }
    }

    ProfileStyle style_;
    std::string home_;
    ContentStore store_;
    SysDbus dbus_;
    AudioMonitor audio_;
    HyprIpc hypr_;
    AmbiEngine ambi_;

    std::mutex hud_mtx_;
    std::unordered_map<std::string, std::string> last_hud_;
    std::mutex glue_mtx_;
    json last_glue_;
    json last_rects_;
    json last_all_rects_;
    std::mutex state_mtx_;
    std::mutex cv_mtx_;
    std::string last_active_cv_;
};

} // namespace

int main(int argc, char **argv) {
    std::signal(SIGINT, on_signal);
    std::signal(SIGTERM, on_signal);
    std::signal(SIGPIPE, SIG_IGN);

    std::string profile = detect_profile(argc, argv);
    BridgeApp app(make_style(profile));
    return app.run();
}
