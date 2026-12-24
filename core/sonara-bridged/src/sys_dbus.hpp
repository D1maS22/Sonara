#pragma once

#include <mutex>
#include <string>
#include <utility>
#include <vector>

#include "common.hpp"

struct sd_bus;

namespace sonara {

struct BatteryInfo {
    std::string text;
    bool has_battery = false;
    int pct = 100;
    bool charging = false;
};

struct NotifBundle {
    json items = json::array();
    int count = 0;
};

class SysDbus {
public:
    explicit SysDbus(const ProfileStyle &style);
    ~SysDbus();

    std::string read_net_status();
    std::string read_bt_status();
    NotifBundle read_notifs(const std::string &def_title,
                            const std::string &def_app,
                            const std::string &lbl_active,
                            const std::string &lbl_history);

    std::string read_backlight_pct() const;
    BatteryInfo read_battery_info() const;
    std::string read_power_profile();
    std::pair<int, int> read_desktop_load();
    std::string read_kb_mode(bool scan_proc);

private:
    bool ensure_system_bus();
    bool ensure_user_bus();
    void close_system_bus();
    void close_user_bus();

    bool is_usb_net_device(const std::string &dev) const;
    std::string net_fallback_sysfs() const;
    int bt_rfkill_blocked() const; // 1=blocked, 0=unblocked, -1=none

    void read_mako_method(const char *method,
                          const std::string &state_label,
                          const std::string &def_title,
                          const std::string &def_app,
                          json &out_arr,
                          std::vector<std::string> &seen);

    ProfileStyle style_;
    std::mutex bus_mtx_;
    sd_bus *sys_bus_ = nullptr;
    sd_bus *user_bus_ = nullptr;

    std::string cur_power_profile_ = "balanced";
    std::string last_kb_mode_;
    uint64_t last_cpu_total_ = 0;
    uint64_t last_cpu_idle_ = 0;
    bool has_cpu_prev_ = false;
};

} // namespace sonara
