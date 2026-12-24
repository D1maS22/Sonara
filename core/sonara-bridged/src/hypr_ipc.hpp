#pragma once

#include <functional>
#include <mutex>
#include <string>
#include <thread>

#include "common.hpp"

namespace sonara {

struct HyprState {
    int focused_id = 1;
    std::string active_win;
    std::string lang;
    json win_rects = json::array();
    json all_win_rects = json::object();
    json corner_glue = {{"tl", false}, {"tr", false}, {"bl", false}, {"br", false}, {"fs", false}};
    bool has_clients = false;
};

class HyprIpc {
public:
    using StateCb = std::function<void(const HyprState &)>;
    using SubmapCb = std::function<void(const std::string &)>;
    using HudFlushCb = std::function<void()>;

    HyprIpc(const ProfileStyle &style, StateCb on_state, SubmapCb on_submap, HudFlushCb on_hud);
    ~HyprIpc();

    void start();
    void stop();
    HyprState fetch_state(bool with_clients);
    json to_json(const HyprState &st, const char *type_name = nullptr) const;
    HyprState last_state() const;

private:
    std::string find_socket(const char *filename) const;
    std::string query_socket(const std::string &cmd);
    void event_loop();

    ProfileStyle style_;
    StateCb on_state_;
    SubmapCb on_submap_;
    HudFlushCb on_hud_;

    std::string sock1_;
    std::string sock2_;
    std::thread worker_;

    mutable std::mutex state_mtx_;
    HyprState last_{};
};

} // namespace sonara
