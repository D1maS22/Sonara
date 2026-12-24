#include "audio_pulse.hpp"

#include <algorithm>
#include <cmath>
#include <pulse/pulseaudio.h>

namespace sonara {

AudioMonitor::AudioMonitor(const ProfileStyle &style, Callback on_change)
    : style_(style), on_change_(std::move(on_change)) {}

AudioMonitor::~AudioMonitor() { stop(); }

bool AudioMonitor::start() {
    if (ml_) return true;
    ml_ = pa_threaded_mainloop_new();
    if (!ml_) return false;

    pa_mainloop_api *api = pa_threaded_mainloop_get_api(ml_);
    ctx_ = pa_context_new(api, "sonara-bridged");
    if (!ctx_) {
        pa_threaded_mainloop_free(ml_);
        ml_ = nullptr;
        return false;
    }

    pa_context_set_state_callback(ctx_, &AudioMonitor::on_ctx_state, this);
    pa_threaded_mainloop_lock(ml_);
    if (pa_threaded_mainloop_start(ml_) < 0 ||
        pa_context_connect(ctx_, nullptr, PA_CONTEXT_NOFAIL, nullptr) < 0) {
        pa_threaded_mainloop_unlock(ml_);
        stop();
        return false;
    }
    pa_threaded_mainloop_unlock(ml_);
    return true;
}

void AudioMonitor::stop() {
    if (!ml_) return;
    pa_threaded_mainloop_lock(ml_);
    if (ctx_) {
        pa_context_set_state_callback(ctx_, nullptr, nullptr);
        pa_context_set_subscribe_callback(ctx_, nullptr, nullptr);
        pa_context_disconnect(ctx_);
        pa_context_unref(ctx_);
        ctx_ = nullptr;
    }
    ready_ = false;
    pa_threaded_mainloop_unlock(ml_);
    pa_threaded_mainloop_stop(ml_);
    pa_threaded_mainloop_free(ml_);
    ml_ = nullptr;
}

void AudioMonitor::refresh() {
    if (!ml_) return;
    pa_threaded_mainloop_lock(ml_);
    if (ctx_ && ready_) {
        pa_operation *op = pa_context_get_server_info(ctx_, &AudioMonitor::on_server_info, this);
        if (op) pa_operation_unref(op);
    }
    pa_threaded_mainloop_unlock(ml_);
}

AudioState AudioMonitor::snapshot() const {
    std::lock_guard<std::mutex> lk(mtx_);
    return state_;
}

json AudioMonitor::to_polls_json(const AudioState &st) const {
    std::string vtxt = st.vol_muted
        ? (style_.vol_mute + " Mute")
        : (style_.vol_on + " " + std::to_string(st.vol_pct) + "%");
    std::string mtxt = st.mic_muted
        ? (style_.mic_mute + " Mute")
        : (style_.mic_on + " " + std::to_string(st.mic_pct) + "%");
    return {
        {"vol", vtxt}, {"volPct", st.vol_pct}, {"volMuted", st.vol_muted},
        {"mic", mtxt}, {"micPct", st.mic_pct}, {"micMuted", st.mic_muted},
    };
}

void AudioMonitor::notify_if_changed(const AudioState &next) {
    bool changed = false;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (next.vol_pct != state_.vol_pct || next.vol_muted != state_.vol_muted ||
            next.mic_pct != state_.mic_pct || next.mic_muted != state_.mic_muted) {
            state_ = next;
            changed = true;
        }
    }
    if (changed && on_change_) on_change_(next);
}

void AudioMonitor::on_ctx_state(pa_context *c, void *ud) {
    auto *self = static_cast<AudioMonitor *>(ud);
    pa_context_state_t st = pa_context_get_state(c);
    if (st == PA_CONTEXT_READY) {
        self->ready_ = true;
        pa_context_set_subscribe_callback(
            c,
            reinterpret_cast<pa_context_subscribe_cb_t>(&AudioMonitor::on_subscribe),
            self);
        auto mask = static_cast<pa_subscription_mask_t>(
            PA_SUBSCRIPTION_MASK_SINK | PA_SUBSCRIPTION_MASK_SOURCE | PA_SUBSCRIPTION_MASK_SERVER);
        if (auto *op = pa_context_subscribe(c, mask, nullptr, nullptr)) pa_operation_unref(op);
        if (auto *op = pa_context_get_server_info(c, &AudioMonitor::on_server_info, self))
            pa_operation_unref(op);
    } else if (st == PA_CONTEXT_FAILED || st == PA_CONTEXT_TERMINATED) {
        self->ready_ = false;
    }
}

void AudioMonitor::on_subscribe(pa_context *c, int type, uint32_t, void *ud) {
    auto *self = static_cast<AudioMonitor *>(ud);
    int fac = type & PA_SUBSCRIPTION_EVENT_FACILITY_MASK;
    if (fac == PA_SUBSCRIPTION_EVENT_SERVER) {
        if (auto *op = pa_context_get_server_info(c, &AudioMonitor::on_server_info, self))
            pa_operation_unref(op);
    } else if (fac == PA_SUBSCRIPTION_EVENT_SINK) {
        std::string s;
        {
            std::lock_guard<std::mutex> lk(self->mtx_);
            s = self->def_sink_;
        }
        if (!s.empty()) {
            if (auto *op = pa_context_get_sink_info_by_name(c, s.c_str(), &AudioMonitor::on_sink_info, self))
                pa_operation_unref(op);
        }
    } else if (fac == PA_SUBSCRIPTION_EVENT_SOURCE) {
        std::string s;
        {
            std::lock_guard<std::mutex> lk(self->mtx_);
            s = self->def_source_;
        }
        if (!s.empty()) {
            if (auto *op = pa_context_get_source_info_by_name(c, s.c_str(), &AudioMonitor::on_source_info, self))
                pa_operation_unref(op);
        }
    }
}

void AudioMonitor::on_server_info(pa_context *c, const pa_server_info *i, void *ud) {
    if (!i) return;
    auto *self = static_cast<AudioMonitor *>(ud);
    std::string sink = i->default_sink_name ? i->default_sink_name : "";
    std::string src = i->default_source_name ? i->default_source_name : "";
    {
        std::lock_guard<std::mutex> lk(self->mtx_);
        self->def_sink_ = sink;
        self->def_source_ = src;
    }
    if (!sink.empty()) {
        if (auto *op = pa_context_get_sink_info_by_name(c, sink.c_str(), &AudioMonitor::on_sink_info, self))
            pa_operation_unref(op);
    }
    if (!src.empty()) {
        if (auto *op = pa_context_get_source_info_by_name(c, src.c_str(), &AudioMonitor::on_source_info, self))
            pa_operation_unref(op);
    }
}

void AudioMonitor::on_sink_info(pa_context *, const pa_sink_info *i, int eol, void *ud) {
    if (eol > 0 || !i) return;
    auto *self = static_cast<AudioMonitor *>(ud);
    AudioState next = self->snapshot();
    double raw = static_cast<double>(pa_cvolume_avg(&i->volume)) * 100.0 / PA_VOLUME_NORM;
    next.vol_pct = std::clamp(static_cast<int>(std::lround(raw)), 0, 150);
    next.vol_muted = (i->mute != 0);
    self->notify_if_changed(next);
}

void AudioMonitor::on_source_info(pa_context *, const pa_source_info *i, int eol, void *ud) {
    if (eol > 0 || !i) return;
    auto *self = static_cast<AudioMonitor *>(ud);
    AudioState next = self->snapshot();
    double raw = static_cast<double>(pa_cvolume_avg(&i->volume)) * 100.0 / PA_VOLUME_NORM;
    next.mic_pct = std::clamp(static_cast<int>(std::lround(raw)), 0, 150);
    next.mic_muted = (i->mute != 0);
    self->notify_if_changed(next);
}

} // namespace sonara
