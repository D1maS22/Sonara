#pragma once

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <pwd.h>
#include <unistd.h>

#include <nlohmann/json.hpp>

namespace sonara {

namespace fs = std::filesystem;
using json = nlohmann::json;

struct ProfileStyle {
    std::string name;
    std::string kb;
    std::string lang;
    std::string wall;
    std::string canvas;
    std::string wifi_on;
    std::string wifi_off;
    std::string usb;
    std::string lan;
    int wifi_max = 10;
    std::string bt_on;
    std::string bt_off;
    std::string bri;
    std::string vol_on;
    std::string vol_mute;
    std::string mic_on;
    std::string mic_mute;
    std::string notif;
    bool use_glue = true;
};

inline ProfileStyle make_style(const std::string &profile) {
    std::string name = profile.empty() ? "quad-frame" : profile;
    if (name == "cyber-hud") {
        return {
            "cyber-hud",
            "\uf11c", "\uf0ac", "\uf03e", "\uf1fc",
            "\uf1eb", "\uf1eb", "\uf287", "\uf0e8", 7,
            "\uf294", "\uf294", "\uf185",
            "\uf028", "\uf026", "\uf130", "\uf131", "\uf0f3",
            false
        };
    }
    return {
        name,
        "󰌌", "󰗊", "󰸉", "󰘦",
        "󰤨", "󰤮", "󰕓", "󰈀", 10,
        "󰂯", "󰂲", "󰃠",
        "󰕾", "󰝟", "󰍬", "󰍭", "󰂚",
        true
    };
}

inline std::atomic<bool> g_running{true};
inline std::atomic<bool> g_eco_mode{false};
inline std::atomic<bool> g_on_battery{false};
inline std::atomic<bool> g_ambi_ui_enabled{true};

inline std::mutex &stdout_mutex() {
    static std::mutex m;
    return m;
}

inline void emit_json(const json &j) {
    std::string line = j.dump(-1, ' ', false, json::error_handler_t::replace);
    line.push_back('\n');
    std::lock_guard<std::mutex> lk(stdout_mutex());
    std::fwrite(line.data(), 1, line.size(), stdout);
    std::fflush(stdout);
}

inline std::string home_dir() {
    if (const char *h = std::getenv("HOME"); h && *h) return std::string(h);
    if (struct passwd *pw = ::getpwuid(::getuid()); pw && pw->pw_dir && *pw->pw_dir) {
        return std::string(pw->pw_dir);
    }
    return "/tmp";
}

inline std::string trim(const std::string &s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

inline std::string read_text(const fs::path &p) {
    std::ifstream f(p);
    if (!f.is_open()) return "";
    std::ostringstream ss;
    ss << f.rdbuf();
    return ss.str();
}

inline bool atomic_write(const fs::path &p, const std::string &data) {
    std::error_code ec;
    fs::create_directories(p.parent_path(), ec);
    fs::path tmp = p;
    tmp += ".tmp_" + std::to_string(::getpid());
    {
        std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
        if (!f.is_open()) return false;
        f.write(data.data(), static_cast<std::streamsize>(data.size()));
    }
    fs::rename(tmp, p, ec);
    return !ec;
}

} // namespace sonara
