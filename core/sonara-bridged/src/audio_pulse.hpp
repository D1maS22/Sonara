#pragma once

#include <functional>
#include <mutex>
#include <string>

#include "common.hpp"

struct pa_threaded_mainloop;
struct pa_context;
struct pa_server_info;
struct pa_sink_info;
struct pa_source_info;

namespace sonara {

struct AudioState {
    int vol_pct = 0;
    bool vol_muted = false;
    int mic_pct = 0;
    bool mic_muted = false;
};

class AudioMonitor {
public:
    using Callback = std::function<void(const AudioState &)>;

    AudioMonitor(const ProfileStyle &style, Callback on_change);
    ~AudioMonitor();

    bool start();
    void stop();
    void refresh();
    AudioState snapshot() const;
    json to_polls_json(const AudioState &st) const;

private:
    static void on_ctx_state(pa_context *c, void *ud);
    static void on_subscribe(pa_context *c, int type, uint32_t idx, void *ud);
    static void on_server_info(pa_context *c, const pa_server_info *i, void *ud);
    static void on_sink_info(pa_context *c, const pa_sink_info *i, int eol, void *ud);
    static void on_source_info(pa_context *c, const pa_source_info *i, int eol, void *ud);

    void notify_if_changed(const AudioState &next);

    ProfileStyle style_;
    Callback on_change_;
    pa_threaded_mainloop *ml_ = nullptr;
    pa_context *ctx_ = nullptr;
    bool ready_ = false;

    mutable std::mutex mtx_;
    AudioState state_{};
    std::string def_sink_;
    std::string def_source_;
};

} // namespace sonara
