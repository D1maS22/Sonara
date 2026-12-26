#include "sys_dbus.hpp"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <sstream>
#include <systemd/sd-bus.h>

namespace sonara {

static void free_strv(char **v) {
    if (!v) return;
    for (size_t i = 0; v[i]; ++i) std::free(v[i]);
    std::free(v);
}

SysDbus::SysDbus(const ProfileStyle &style)
    : style_(style), last_kb_mode_(style.kb + " manual") {}

SysDbus::~SysDbus() {
    std::lock_guard<std::mutex> lk(bus_mtx_);
    close_system_bus();
    close_user_bus();
}

bool SysDbus::ensure_system_bus() {
    if (sys_bus_ && sd_bus_is_open(sys_bus_) > 0) return true;
    close_system_bus();
    return sd_bus_open_system(&sys_bus_) >= 0 && sys_bus_ != nullptr;
}

bool SysDbus::ensure_user_bus() {
    if (user_bus_ && sd_bus_is_open(user_bus_) > 0) return true;
    close_user_bus();
    return sd_bus_open_user(&user_bus_) >= 0 && user_bus_ != nullptr;
}

void SysDbus::close_system_bus() {
    if (sys_bus_) {
        sd_bus_unref(sys_bus_);
        sys_bus_ = nullptr;
    }
}

void SysDbus::close_user_bus() {
    if (user_bus_) {
        sd_bus_unref(user_bus_);
        user_bus_ = nullptr;
    }
}

bool SysDbus::is_usb_net_device(const std::string &dev) const {
    if (dev.rfind("usb", 0) == 0 || dev.rfind("rndis", 0) == 0) return true;
    for (size_t i = 0; i + 1 < dev.size(); ++i) {
        if (dev[i] == 'u' && std::isdigit(static_cast<unsigned char>(dev[i + 1]))) return true;
    }
    std::error_code ec;
    auto real = fs::canonical(fs::path("/sys/class/net") / dev / "device", ec);
    return !ec && real.string().find("/usb") != std::string::npos;
}

std::string SysDbus::net_fallback_sysfs() const {
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator("/sys/class/net", ec)) {
        std::string dev = entry.path().filename().string();
        if (dev == "lo" || dev.rfind("docker", 0) == 0 || dev.rfind("br-", 0) == 0 ||
            dev.rfind("veth", 0) == 0 || dev.rfind("virbr", 0) == 0 ||
            dev.rfind("tun", 0) == 0 || dev.rfind("tap", 0) == 0 || dev.rfind("wg", 0) == 0) {
            continue;
        }
        if (trim(read_text(entry.path() / "operstate")) == "up") {
            if (dev.rfind("wl", 0) == 0) return style_.wifi_on + " Wi-Fi";
            if (is_usb_net_device(dev)) return style_.usb + " USB";
            if (dev.rfind("en", 0) == 0 || dev.rfind("eth", 0) == 0) return style_.lan + " LAN";
        }
    }
    return style_.wifi_off + " Off";
}

std::string SysDbus::read_net_status() {
    std::lock_guard<std::mutex> lk(bus_mtx_);
    std::string wired_label;
    std::string wifi_label;

    if (ensure_system_bus()) {
        char **conns = nullptr;
        sd_bus_error err = SD_BUS_ERROR_NULL;
        int r = sd_bus_get_property_strv(
            sys_bus_, "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
            "org.freedesktop.NetworkManager", "ActiveConnections", &err, &conns);
        sd_bus_error_free(&err);

        if (r >= 0 && conns) {
            for (size_t i = 0; conns[i]; ++i) {
                const char *cpath = conns[i];
                uint32_t state = 0;
                sd_bus_error e1 = SD_BUS_ERROR_NULL;
                int rs = sd_bus_get_property_trivial(
                    sys_bus_, "org.freedesktop.NetworkManager", cpath,
                    "org.freedesktop.NetworkManager.Connection.Active", "State", &e1, 'u', &state);
                sd_bus_error_free(&e1);
                if (rs < 0 || state != 2) continue; // 2 = ACTIVATED

                char *ctype = nullptr;
                char *cid = nullptr;
                sd_bus_error e2 = SD_BUS_ERROR_NULL;
                sd_bus_get_property_string(
                    sys_bus_, "org.freedesktop.NetworkManager", cpath,
                    "org.freedesktop.NetworkManager.Connection.Active", "Type", &e2, &ctype);
                sd_bus_error_free(&e2);
                sd_bus_error e3 = SD_BUS_ERROR_NULL;
                sd_bus_get_property_string(
                    sys_bus_, "org.freedesktop.NetworkManager", cpath,
                    "org.freedesktop.NetworkManager.Connection.Active", "Id", &e3, &cid);
                sd_bus_error_free(&e3);

                std::string stype = ctype ? ctype : "";
                std::string sid = cid ? cid : "";
                std::free(ctype);
                std::free(cid);

                std::string iface;
                char **devs = nullptr;
                sd_bus_error e4 = SD_BUS_ERROR_NULL;
                if (sd_bus_get_property_strv(
                        sys_bus_, "org.freedesktop.NetworkManager", cpath,
                        "org.freedesktop.NetworkManager.Connection.Active", "Devices", &e4, &devs) >= 0 &&
                    devs && devs[0]) {
                    char *ifname = nullptr;
                    sd_bus_error e5 = SD_BUS_ERROR_NULL;
                    if (sd_bus_get_property_string(
                            sys_bus_, "org.freedesktop.NetworkManager", devs[0],
                            "org.freedesktop.NetworkManager.Device", "Interface", &e5, &ifname) >= 0 &&
                        ifname) {
                        iface = ifname;
                        std::free(ifname);
                    }
                    sd_bus_error_free(&e5);
                }
                sd_bus_error_free(&e4);
                free_strv(devs);

                if (stype == "802-11-wireless" && !sid.empty()) {
                    std::string cut = sid;
                    // UTF-8 безопасное обрезание по числу символов
                    int chars = 0;
                    size_t pos = 0;
                    while (pos < cut.size() && chars < style_.wifi_max) {
                        unsigned char c = static_cast<unsigned char>(cut[pos]);
                        pos += (c < 0x80) ? 1 : ((c & 0xE0) == 0xC0 ? 2 : ((c & 0xF0) == 0xE0 ? 3 : 4));
                        ++chars;
                    }
                    if (pos < cut.size()) cut.resize(pos);
                    wifi_label = style_.wifi_on + " " + cut;
                } else if (stype == "802-3-ethernet" || stype == "gsm" || stype == "bluetooth" ||
                           iface.rfind("usb", 0) == 0 || iface.rfind("rndis", 0) == 0 ||
                           iface.rfind("en", 0) == 0 || iface.rfind("eth", 0) == 0) {
                    wired_label = is_usb_net_device(iface) ? (style_.usb + " USB") : (style_.lan + " LAN");
                }
            }
            free_strv(conns);
        }
    }

    if (!wired_label.empty()) return wired_label;
    if (!wifi_label.empty()) return wifi_label;
    return net_fallback_sysfs();
}

int SysDbus::bt_rfkill_blocked() const {
    bool found = false;
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator("/sys/class/rfkill", ec)) {
        if (trim(read_text(entry.path() / "type")) != "bluetooth") continue;
        found = true;
        if (trim(read_text(entry.path() / "soft")) == "0" &&
            trim(read_text(entry.path() / "hard")) == "0") {
            return 0;
        }
    }
    return found ? 1 : -1;
}

std::string SysDbus::read_bt_status() {
    if (bt_rfkill_blocked() == 1) return style_.bt_off + " Off";

    std::lock_guard<std::mutex> lk(bus_mtx_);
    if (!ensure_system_bus()) return style_.bt_off + " Off";

    int powered = 0;
    sd_bus_error err = SD_BUS_ERROR_NULL;
    int r = sd_bus_get_property_trivial(
        sys_bus_, "org.bluez", "/org/bluez/hci0",
        "org.bluez.Adapter1", "Powered", &err, 'b', &powered);
    sd_bus_error_free(&err);
    if (r >= 0) {
        return powered ? (style_.bt_on + " On") : (style_.bt_off + " Off");
    }

    // Фолбэк: поиск любого адаптера (hci1 и т.д.) через /sys/class/bluetooth
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator("/sys/class/bluetooth", ec)) {
        std::string name = entry.path().filename().string();
        if (name.rfind("hci", 0) != 0 || name == "hci0") continue;
        std::string path = "/org/bluez/" + name;
        sd_bus_error e2 = SD_BUS_ERROR_NULL;
        int r2 = sd_bus_get_property_trivial(
            sys_bus_, "org.bluez", path.c_str(),
            "org.bluez.Adapter1", "Powered", &e2, 'b', &powered);
        sd_bus_error_free(&e2);
        if (r2 >= 0 && powered) return style_.bt_on + " On";
    }
    return style_.bt_off + " Off";
}

void SysDbus::read_mako_method(const char *method,
                               const std::string &state_label,
                               const std::string &def_title,
                               const std::string &def_app,
                               json &out_arr,
                               std::vector<std::string> &seen) {
    sd_bus_error err = SD_BUS_ERROR_NULL;
    sd_bus_message *reply = nullptr;
    int r = sd_bus_call_method(
        user_bus_, "org.freedesktop.Notifications", "/fr/emersion/Mako",
        "fr.emersion.Mako", method, &err, &reply, "");
    sd_bus_error_free(&err);
    if (r < 0 || !reply) {
        if (reply) sd_bus_message_unref(reply);
        return;
    }

    if (sd_bus_message_enter_container(reply, 'a', "a{sv}") > 0) {
        while (sd_bus_message_enter_container(reply, 'a', "{sv}") > 0) {
            std::string nid;
            std::string summary = def_title;
            std::string app = def_app;
            std::string urgency = "normal";

            while (sd_bus_message_enter_container(reply, 'e', "sv") > 0) {
                const char *key = nullptr;
                if (sd_bus_message_read_basic(reply, 's', &key) > 0 && key) {
                    char vtype = 0;
                    const char *contents = nullptr;
                    if (sd_bus_message_peek_type(reply, &vtype, &contents) > 0 && vtype == 'v' && contents) {
                        if (std::strcmp(key, "id") == 0 && contents[0] == 'u') {
                            uint32_t v = 0;
                            if (sd_bus_message_enter_container(reply, 'v', "u") > 0) {
                                if (sd_bus_message_read_basic(reply, 'u', &v) > 0) nid = std::to_string(v);
                                sd_bus_message_exit_container(reply);
                            }
                        } else if (std::strcmp(key, "summary") == 0 && contents[0] == 's') {
                            const char *s = nullptr;
                            if (sd_bus_message_enter_container(reply, 'v', "s") > 0) {
                                if (sd_bus_message_read_basic(reply, 's', &s) > 0 && s && *s) summary = s;
                                sd_bus_message_exit_container(reply);
                            }
                        } else if (std::strcmp(key, "app-name") == 0 && contents[0] == 's') {
                            const char *s = nullptr;
                            if (sd_bus_message_enter_container(reply, 'v', "s") > 0) {
                                if (sd_bus_message_read_basic(reply, 's', &s) > 0 && s && *s) app = s;
                                sd_bus_message_exit_container(reply);
                            }
                        } else if (std::strcmp(key, "urgency") == 0 && contents[0] == 'y') {
                            uint8_t u = 1;
                            if (sd_bus_message_enter_container(reply, 'v', "y") > 0) {
                                if (sd_bus_message_read_basic(reply, 'y', &u) > 0) {
                                    urgency = (u == 0) ? "low" : (u == 2 ? "critical" : "normal");
                                }
                                sd_bus_message_exit_container(reply);
                            }
                        } else {
                            sd_bus_message_skip(reply, "v");
                        }
                    } else {
                        sd_bus_message_skip(reply, nullptr);
                    }
                }
                sd_bus_message_exit_container(reply);
            }
            sd_bus_message_exit_container(reply);

            if (!nid.empty() && std::find(seen.begin(), seen.end(), nid) == seen.end()) {
                seen.push_back(nid);
                out_arr.push_back({
                    {"id", nid},
                    {"summary", summary},
                    {"app", app},
                    {"urgency", urgency},
                    {"state", state_label},
                });
            }
        }
        sd_bus_message_exit_container(reply);
    }

    sd_bus_message_unref(reply);
}

NotifBundle SysDbus::read_notifs(const std::string &def_title,
                                 const std::string &def_app,
                                 const std::string &lbl_active,
                                 const std::string &lbl_history) {
    NotifBundle out;
    std::lock_guard<std::mutex> lk(bus_mtx_);
    if (!ensure_user_bus()) return out;

    std::vector<std::string> seen;
    read_mako_method("ListNotifications", lbl_active, def_title, def_app, out.items, seen);
    read_mako_method("ListHistory", lbl_history, def_title, def_app, out.items, seen);
    out.count = static_cast<int>(out.items.size());
    return out;
}

std::string SysDbus::read_backlight_pct() const {
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator("/sys/class/backlight", ec)) {
        try {
            double b = std::stod(trim(read_text(entry.path() / "brightness")));
            double m = std::stod(trim(read_text(entry.path() / "max_brightness")));
            if (m > 0.0) {
                return style_.bri + " " + std::to_string(static_cast<int>(std::lround(b / m * 100.0))) + "%";
            }
        } catch (...) {
        }
    }
    return style_.bri + " 100%";
}

BatteryInfo SysDbus::read_battery_info() const {
    BatteryInfo bi;
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator("/sys/class/power_supply", ec)) {
        std::string name = entry.path().filename().string();
        if (name.rfind("BAT", 0) != 0) continue;
        try {
            int cap = std::clamp(std::stoi(trim(read_text(entry.path() / "capacity"))), 0, 100);
            std::string st = trim(read_text(entry.path() / "status"));
            bi.has_battery = true;
            bi.pct = cap;
            bi.charging = (st == "Charging");
            bi.text = (bi.charging ? "⚡ " : "🔋 ") + std::to_string(cap) + "%";
            g_on_battery.store(st.rfind("Discharging", 0) == 0);
            return bi;
        } catch (...) {
        }
    }
    bi.text = "󰚥 AC";
    g_on_battery.store(false);
    return bi;
}

std::string SysDbus::read_power_profile() {
    std::string epp = trim(read_text("/sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference"));
    if (epp == "power") {
        cur_power_profile_ = "power-saver";
    } else if (epp == "performance") {
        cur_power_profile_ = "performance";
    } else if (epp == "balance_performance" || epp == "balance_power" || epp == "default") {
        cur_power_profile_ = "balanced";
    } else {
        std::string dbus_prof;
        {
            std::lock_guard<std::mutex> lk(bus_mtx_);
            if (ensure_system_bus()) {
                char *val = nullptr;
                sd_bus_error err = SD_BUS_ERROR_NULL;
                int r = sd_bus_get_property_string(
                    sys_bus_, "org.freedesktop.UPower.PowerProfiles",
                    "/org/freedesktop/UPower/PowerProfiles",
                    "org.freedesktop.UPower.PowerProfiles", "ActiveProfile", &err, &val);
                sd_bus_error_free(&err);
                if (r < 0 || !val) {
                    if (val) { std::free(val); val = nullptr; }
                    sd_bus_error err2 = SD_BUS_ERROR_NULL;
                    r = sd_bus_get_property_string(
                        sys_bus_, "net.hadess.PowerProfiles",
                        "/net/hadess/PowerProfiles",
                        "net.hadess.PowerProfiles", "ActiveProfile", &err2, &val);
                    sd_bus_error_free(&err2);
                }
                if (r >= 0 && val) {
                    dbus_prof = val;
                    std::free(val);
                }
            }
        }
        if (dbus_prof == "power-saver" || dbus_prof == "balanced" || dbus_prof == "performance") {
            cur_power_profile_ = dbus_prof;
        }
        auto st = json::parse(read_text("/tmp/qs_power_status.json"), nullptr, false);
        if (st.is_object()) {
            std::string m = st.value("mode", "");
            std::string hw_err = st.value("hwError", "");
            if ((m == "power-saver" || m == "balanced" || m == "performance") &&
                (dbus_prof.empty() || !hw_err.empty())) {
                cur_power_profile_ = m;
            }
        }
    }
    g_eco_mode.store(cur_power_profile_ == "power-saver");
    return cur_power_profile_;
}

std::pair<int, int> SysDbus::read_desktop_load() {
    int cpu_pct = 0;
    int ram_pct = 0;
    {
        std::ifstream f("/proc/stat");
        std::string tag;
        uint64_t vals[8] = {0};
        if (f >> tag) {
            for (int i = 0; i < 8 && (f >> vals[i]); ++i) {}
            uint64_t idle = vals[3] + vals[4];
            uint64_t total = 0;
            for (uint64_t v : vals) total += v;
            if (has_cpu_prev_ && total > last_cpu_total_) {
                uint64_t dt = total - last_cpu_total_;
                uint64_t di = (idle >= last_cpu_idle_) ? (idle - last_cpu_idle_) : 0;
                cpu_pct = std::clamp(static_cast<int>(std::lround((1.0 - double(di) / double(dt)) * 100.0)), 0, 100);
            }
            last_cpu_total_ = total;
            last_cpu_idle_ = idle;
            has_cpu_prev_ = true;
        }
    }
    {
        std::ifstream f("/proc/meminfo");
        std::string line;
        uint64_t total_kb = 0, avail_kb = 0;
        while (std::getline(f, line)) {
            if (line.rfind("MemTotal:", 0) == 0) {
                std::istringstream(line.substr(9)) >> total_kb;
            } else if (line.rfind("MemAvailable:", 0) == 0) {
                std::istringstream(line.substr(13)) >> avail_kb;
            }
            if (total_kb && avail_kb) break;
        }
        if (total_kb > 0) {
            ram_pct = std::clamp(static_cast<int>(std::lround((1.0 - double(avail_kb) / double(total_kb)) * 100.0)), 0, 100);
        }
    }
    return {cpu_pct, ram_pct};
}

std::string SysDbus::read_kb_mode(bool scan_proc) {
    std::error_code ec;
    if (fs::exists("/tmp/kb_ambi_on", ec)) {
        last_kb_mode_ = style_.kb + " ambi";
        return last_kb_mode_;
    }
    if (!scan_proc) {
        return (last_kb_mode_ != style_.kb + " ambi") ? last_kb_mode_ : (style_.kb + " manual");
    }
    for (const auto &entry : fs::directory_iterator("/proc", ec)) {
        std::string name = entry.path().filename().string();
        if (name.empty() || !std::all_of(name.begin(), name.end(), ::isdigit)) continue;
        std::string cmd = read_text(entry.path() / "cmdline");
        if (cmd.find("auto_theme") != std::string::npos) {
            last_kb_mode_ = style_.kb + " auto";
            return last_kb_mode_;
        }
    }
    last_kb_mode_ = style_.kb + " manual";
    return last_kb_mode_;
}

} // namespace sonara
