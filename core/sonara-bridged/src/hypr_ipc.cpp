#include "hypr_ipc.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <poll.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

namespace sonara {

static constexpr double CORNER_NODE = 60.0;
static constexpr double CORNER_TOL = 14.0;

HyprIpc::HyprIpc(const ProfileStyle &style, StateCb on_state, SubmapCb on_submap, HudFlushCb on_hud)
    : style_(style), on_state_(std::move(on_state)),
      on_submap_(std::move(on_submap)), on_hud_(std::move(on_hud)) {
    last_.lang = style_.lang + " EN";
}

HyprIpc::~HyprIpc() { stop(); }

std::string HyprIpc::find_socket(const char *filename) const {
    const char *xdg_env = std::getenv("XDG_RUNTIME_DIR");
    fs::path xdg = (xdg_env && *xdg_env)
        ? fs::path(xdg_env)
        : fs::path("/run/user/" + std::to_string(::getuid()));

    std::error_code ec;
    if (const char *sig = std::getenv("HYPRLAND_INSTANCE_SIGNATURE"); sig && *sig) {
        fs::path cand = xdg / "hypr" / sig / filename;
        if (fs::exists(cand, ec)) return cand.string();
    }

    fs::path base = xdg / "hypr";
    fs::path best;
    fs::file_time_type best_t{};
    for (const auto &entry : fs::directory_iterator(base, ec)) {
        fs::path cand = entry.path() / filename;
        if (fs::exists(cand, ec)) {
            auto mt = fs::last_write_time(cand, ec);
            if (best.empty() || mt > best_t) {
                best = cand;
                best_t = mt;
            }
        }
    }
    return best.string();
}

std::string HyprIpc::query_socket(const std::string &cmd) {
    std::error_code ec;
    if (sock1_.empty() || !fs::exists(sock1_, ec)) {
        sock1_ = find_socket(".socket.sock");
    }
    if (sock1_.empty()) return "";

    int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return "";

    timeval tv{};
    tv.tv_sec = 0;
    tv.tv_usec = 300000;
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    if (sock1_.size() >= sizeof(addr.sun_path)) {
        ::close(fd);
        return "";
    }
    std::strncpy(addr.sun_path, sock1_.c_str(), sizeof(addr.sun_path) - 1);

    if (::connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) < 0) {
        ::close(fd);
        return "";
    }

    size_t sent = 0;
    while (sent < cmd.size()) {
        ssize_t n = ::write(fd, cmd.data() + sent, cmd.size() - sent);
        if (n <= 0) break;
        sent += static_cast<size_t>(n);
    }
    ::shutdown(fd, SHUT_WR);

    std::string out;
    char buf[8192];
    for (;;) {
        ssize_t n = ::read(fd, buf, sizeof(buf));
        if (n <= 0) break;
        out.append(buf, static_cast<size_t>(n));
    }
    ::close(fd);
    return out;
}

static int parse_ws_event(const std::string &line) {
    try {
        if (line.rfind("workspacev2>>", 0) == 0) {
            auto rest = line.substr(13);
            auto comma = rest.find(',');
            return std::stoi(comma == std::string::npos ? rest : rest.substr(0, comma));
        }
        if (line.rfind("workspace>>", 0) == 0) {
            return std::stoi(trim(line.substr(11)));
        }
        if (line.rfind("focusedmonv2>>", 0) == 0) {
            auto rest = line.substr(14);
            auto comma = rest.find(',');
            if (comma != std::string::npos) return std::stoi(rest.substr(comma + 1));
        }
        if (line.rfind("focusedmon>>", 0) == 0) {
            auto rest = line.substr(12);
            auto comma = rest.find(',');
            if (comma != std::string::npos) return std::stoi(trim(rest.substr(comma + 1)));
        }
    } catch (...) {
    }
    return -999999;
}

HyprState HyprIpc::fetch_state(bool with_clients) {
    std::string mons_raw = query_socket("j/monitors");
    std::string ac_raw = query_socket("j/activewindow");
    std::string devs_raw = query_socket("j/devices");
    std::string clients_raw = with_clients ? query_socket("j/clients") : "";

    HyprState st = last_state();
    st.has_clients = with_clients;

    const json j_mons = mons_raw.empty() ? json() : json::parse(mons_raw, nullptr, false);
    const json *mon = nullptr;
    if (j_mons.is_array() && !j_mons.empty()) {
        mon = &j_mons[0];
        for (const auto &m : j_mons) {
            if (m.value("focused", false)) {
                mon = &m;
                break;
            }
        }
        if (mon->contains("activeWorkspace") && (*mon)["activeWorkspace"].is_object()) {
            st.focused_id = (*mon)["activeWorkspace"].value("id", st.focused_id);
        }
    }

    std::string active_addr;
    if (!ac_raw.empty()) {
        auto j_ac = json::parse(ac_raw, nullptr, false);
        if (j_ac.is_object()) {
            active_addr = j_ac.value("address", "");
            std::string cls = j_ac.value("class", "");
            if (cls.empty()) cls = j_ac.value("initialClass", "");
            if (cls.empty()) cls = j_ac.value("title", "");
            st.active_win = cls;
        }
    }

    st.lang = style_.lang + " EN";
    if (!devs_raw.empty()) {
        auto j_devs = json::parse(devs_raw, nullptr, false);
        if (j_devs.is_object() && j_devs.contains("keyboards") && j_devs["keyboards"].is_array()) {
            const auto &kbs = j_devs["keyboards"];
            bool has_main = false;
            for (const auto &kb : kbs) {
                if (kb.value("main", false)) { has_main = true; break; }
            }
            for (const auto &kb : kbs) {
                if (has_main && !kb.value("main", false)) continue;
                std::string km = kb.value("active_keymap", "");
                if (km.find("Ukrainian") != std::string::npos) { st.lang = style_.lang + " UA"; break; }
                if (km.find("Russian") != std::string::npos) { st.lang = style_.lang + " RU"; break; }
            }
        }
    }

    if (with_clients) {
        json rects = json::array();
        json all_rects = json::object();
        json glue = {{"tl", false}, {"tr", false}, {"bl", false}, {"br", false}, {"fs", false}};

        auto j_cl = clients_raw.empty() ? json() : json::parse(clients_raw, nullptr, false);
        if (mon && j_cl.is_array()) {
            double scale = mon->value("scale", 1.0);
            if (scale <= 0.0) scale = 1.0;
            double mx = mon->value("x", 0.0);
            double my = mon->value("y", 0.0);
            double mw = mon->value("width", 1920.0) / scale;
            double mh = mon->value("height", 1080.0) / scale;
            bool fs_hit = false;

            for (const auto &c : j_cl) {
                if (!c.value("mapped", true) || c.value("hidden", false)) continue;
                int cws = (c.contains("workspace") && c["workspace"].is_object())
                    ? c["workspace"].value("id", -1) : -1;
                if (cws <= 0) continue;

                double ax = 0, ay = 0, sw = 0, sh = 0;
                if (c.contains("at") && c["at"].is_array() && c["at"].size() >= 2) {
                    ax = c["at"][0].get<double>();
                    ay = c["at"][1].get<double>();
                }
                if (c.contains("size") && c["size"].is_array() && c["size"].size() >= 2) {
                    sw = c["size"][0].get<double>();
                    sh = c["size"][1].get<double>();
                }

                if (sw >= 10.0 && sh >= 10.0) {
                    bool is_focused = (!active_addr.empty() && c.value("address", "") == active_addr);
                    json item = {
                        {"x", std::round((ax - mx) * 10.0) / 10.0},
                        {"y", std::round((ay - my) * 10.0) / 10.0},
                        {"w", std::round(sw * 10.0) / 10.0},
                        {"h", std::round(sh * 10.0) / 10.0},
                        {"focused", is_focused},
                    };
                    std::string ws_key = std::to_string(cws);
                    if (!all_rects.contains(ws_key)) all_rects[ws_key] = json::array();
                    all_rects[ws_key].push_back(item);
                    if (cws == st.focused_id) {
                        rects.push_back(std::move(item));
                    }
                }

                if (cws != st.focused_id) continue;

                if (!fs_hit) {
                    int fs_val = 0;
                    if (c.contains("fullscreen")) {
                        if (c["fullscreen"].is_number()) fs_val = c["fullscreen"].get<int>();
                        else if (c["fullscreen"].is_boolean()) fs_val = c["fullscreen"].get<bool>() ? 1 : 0;
                    }
                    if (fs_val != 0) {
                        glue = {{"tl", false}, {"tr", false}, {"bl", false}, {"br", false}, {"fs", true}};
                        fs_hit = true;
                        continue;
                    }
                }

                if (style_.use_glue && !fs_hit && !c.value("floating", false) && !c.value("pseudo", false)) {
                    double x1 = ax - mx, y1 = ay - my;
                    double x2 = x1 + sw, y2 = y1 + sh;
                    bool nl = std::abs(x1 - CORNER_NODE) <= CORNER_TOL;
                    bool nt = std::abs(y1 - CORNER_NODE) <= CORNER_TOL;
                    bool nr = std::abs((mw - x2) - CORNER_NODE) <= CORNER_TOL;
                    bool nb = std::abs((mh - y2) - CORNER_NODE) <= CORNER_TOL;
                    if (nl && nt) glue["tl"] = true;
                    if (nr && nt) glue["tr"] = true;
                    if (nl && nb) glue["bl"] = true;
                    if (nr && nb) glue["br"] = true;
                }
            }
        }
        st.win_rects = std::move(rects);
        st.all_win_rects = std::move(all_rects);
        st.corner_glue = std::move(glue);
    }

    {
        std::lock_guard<std::mutex> lk(state_mtx_);
        last_.focused_id = st.focused_id;
        last_.active_win = st.active_win;
        last_.lang = st.lang;
        if (with_clients) {
            last_.win_rects = st.win_rects;
            last_.all_win_rects = st.all_win_rects;
            last_.corner_glue = st.corner_glue;
            last_.has_clients = true;
        }
    }
    return st;
}

json HyprIpc::to_json(const HyprState &st, const char *type_name) const {
    json j = {
        {"focusedId", st.focused_id},
        {"activeWin", st.active_win},
        {"lang", st.lang},
    };
    if (type_name) j["type"] = type_name;
    if (st.has_clients) {
        j["winRects"] = st.win_rects;
        j["allWinRects"] = st.all_win_rects;
        j["inFullscreen"] = st.corner_glue.value("fs", false);
        if (style_.use_glue) j["cornerGlue"] = st.corner_glue;
    }
    return j;
}

HyprState HyprIpc::last_state() const {
    std::lock_guard<std::mutex> lk(state_mtx_);
    return last_;
}

void HyprIpc::start() {
    if (worker_.joinable()) return;
    worker_ = std::thread(&HyprIpc::event_loop, this);
}

void HyprIpc::stop() {
    if (worker_.joinable()) worker_.join();
}

static bool is_client_event(const std::string &line) {
    static const char *prefixes[] = {
        "workspace>>", "workspacev2>>", "focusedmon>>", "focusedmonv2>>",
        "openwindow>>", "closewindow>>", "movewindow>>", "movewindowv2>>",
        "changefloatingmode>>", "fullscreen>>", "activewindow>>", "activewindowv2>>",
    };
    for (const char *p : prefixes) {
        if (line.rfind(p, 0) == 0) return true;
    }
    return false;
}

void HyprIpc::event_loop() {
    while (g_running.load()) {
        std::error_code ec;
        if (sock2_.empty() || !fs::exists(sock2_, ec)) {
            sock2_ = find_socket(".socket2.sock");
        }
        if (sock2_.empty()) {
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            continue;
        }

        int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) {
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            continue;
        }

        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        if (sock2_.size() >= sizeof(addr.sun_path)) {
            ::close(fd);
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            continue;
        }
        std::strncpy(addr.sun_path, sock2_.c_str(), sizeof(addr.sun_path) - 1);

        if (::connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) < 0) {
            ::close(fd);
            std::this_thread::sleep_for(std::chrono::milliseconds(500));
            continue;
        }

        std::string buf;
        char chunk[4096];
        bool dirty = false;
        bool dirty_clients = false;
        auto dirty_since = std::chrono::steady_clock::now();

        while (g_running.load()) {
            int timeout_ms = dirty ? 15 : 200;
            pollfd pfd{fd, POLLIN, 0};
            int pr = ::poll(&pfd, 1, timeout_ms);
            if (pr < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (pr > 0) {
                if (pfd.revents & (POLLHUP | POLLERR)) break;
                ssize_t n = ::read(fd, chunk, sizeof(chunk));
                if (n <= 0) break;
                buf.append(chunk, static_cast<size_t>(n));

                size_t nl;
                while ((nl = buf.find('\n')) != std::string::npos) {
                    std::string line = buf.substr(0, nl);
                    buf.erase(0, nl + 1);
                    if (!line.empty() && line.back() == '\r') line.pop_back();

                    if (is_client_event(line)) {
                        if (on_hud_) on_hud_();
                        int ws_now = parse_ws_event(line);
                        if (ws_now != -999999) {
                            HyprState cur = last_state();
                            if (ws_now != cur.focused_id) {
                                cur.focused_id = ws_now;
                                cur.has_clients = false;
                                {
                                    std::lock_guard<std::mutex> lk(state_mtx_);
                                    last_.focused_id = ws_now;
                                }
                                if (on_state_) on_state_(cur);
                            }
                        }
                        if (!dirty) dirty_since = std::chrono::steady_clock::now();
                        dirty = true;
                        dirty_clients = true;
                    } else if (line.rfind("activelayout>>", 0) == 0) {
                        if (on_hud_) on_hud_();
                        if (!dirty) dirty_since = std::chrono::steady_clock::now();
                        dirty = true;
                    } else if (line.rfind("submap>>", 0) == 0) {
                        if (on_hud_) on_hud_();
                        if (on_submap_) on_submap_(trim(line.substr(8)));
                    }
                }
            }

            if (dirty && (std::chrono::steady_clock::now() - dirty_since >= std::chrono::milliseconds(15))) {
                bool need_cl = dirty_clients;
                dirty = false;
                dirty_clients = false;
                auto st = fetch_state(need_cl);
                if (on_state_) on_state_(st);
            }
        }
        ::close(fd);
    }
}

} // namespace sonara
