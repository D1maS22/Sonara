#include "ambi_engine.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <errno.h>
#include <fcntl.h>
#include <functional>
#include <memory>
#include <poll.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

#include "wlr-screencopy-unstable-v1-client-protocol.h"
#include <wayland-client.h>

namespace sonara {

namespace {

constexpr const char *DEV_STATIC = "/dev/acer-gkbbl-static-0";
constexpr const char *DEV_MAIN = "/dev/acer-gkbbl-0";
constexpr const char *KB_AMBI_FLAG = "/tmp/kb_ambi_on";
constexpr const char *KB_MULT_PATH = "/dev/shm/kb_multiplier";
constexpr const char *DRAWER_W_PATH = "/tmp/qs_drawer_w";

constexpr int NX = 16;
constexpr int NY = 9;
constexpr int FPS_AC_ACTIVE = 18;
constexpr int FPS_AC_IDLE = 4;
constexpr int FPS_BAT_ACTIVE = 6;
constexpr int FPS_BAT_IDLE = 3;
constexpr float EDGE_SMOOTHING = 0.55f;
constexpr float KB_SMOOTHING = 0.88f;
constexpr uint8_t KB_BASE_BRIGHTNESS = 80;
constexpr int MIN_DELTA = 2;

struct RGB { uint8_t r, g, b; };
struct RawSample { uint8_t r, g, b; float sat, val, chroma; };

struct EdgeFrame {
    std::array<RGB, NX> top{};
    std::array<RGB, NX> bottom{};
    std::array<RGB, NY> left{};
    std::array<RGB, NY> right{};
};

struct FrameView {
    const uint8_t *pixels = nullptr;
    size_t size = 0;
    int width = 0, height = 0, stride = 0;
    uint32_t format = 0;
    bool y_invert = false;
};

int shm_format_rank(uint32_t fmt) {
    switch (fmt) {
    case WL_SHM_FORMAT_XRGB8888: case WL_SHM_FORMAT_ARGB8888:
    case WL_SHM_FORMAT_XBGR8888: case WL_SHM_FORMAT_ABGR8888: return 3;
    case WL_SHM_FORMAT_BGRX8888: case WL_SHM_FORMAT_BGRA8888:
    case WL_SHM_FORMAT_RGBX8888: case WL_SHM_FORMAT_RGBA8888: return 2;
    case WL_SHM_FORMAT_XRGB2101010: case WL_SHM_FORMAT_ARGB2101010:
    case WL_SHM_FORMAT_XBGR2101010: case WL_SHM_FORMAT_ABGR2101010: return 1;
    default: return 0;
    }
}

inline void decode_pixel_rgb(const uint8_t *p, uint32_t fmt, uint8_t &r, uint8_t &g, uint8_t &b) {
    switch (fmt) {
    case WL_SHM_FORMAT_XRGB8888: case WL_SHM_FORMAT_ARGB8888: b = p[0]; g = p[1]; r = p[2]; break;
    case WL_SHM_FORMAT_XBGR8888: case WL_SHM_FORMAT_ABGR8888: r = p[0]; g = p[1]; b = p[2]; break;
    case WL_SHM_FORMAT_BGRX8888: case WL_SHM_FORMAT_BGRA8888: r = p[1]; g = p[2]; b = p[3]; break;
    case WL_SHM_FORMAT_RGBX8888: case WL_SHM_FORMAT_RGBA8888: b = p[1]; g = p[2]; r = p[3]; break;
    case WL_SHM_FORMAT_XRGB2101010: case WL_SHM_FORMAT_ARGB2101010: {
        uint32_t v; std::memcpy(&v, p, 4);
        r = static_cast<uint8_t>(((v >> 20) & 0x3FF) >> 2);
        g = static_cast<uint8_t>(((v >> 10) & 0x3FF) >> 2);
        b = static_cast<uint8_t>((v & 0x3FF) >> 2);
        break;
    }
    case WL_SHM_FORMAT_XBGR2101010: case WL_SHM_FORMAT_ABGR2101010: {
        uint32_t v; std::memcpy(&v, p, 4);
        b = static_cast<uint8_t>(((v >> 20) & 0x3FF) >> 2);
        g = static_cast<uint8_t>(((v >> 10) & 0x3FF) >> 2);
        r = static_cast<uint8_t>((v & 0x3FF) >> 2);
        break;
    }
    default: r = g = b = 0; break;
    }
}

struct ShmBuffer {
    int fd = -1;
    void *data = nullptr;
    size_t size = 0;
    wl_shm_pool *pool = nullptr;
    wl_buffer *wl_buf = nullptr;
    uint32_t width = 0, height = 0, stride = 0, format = 0;

    void reset() {
        if (wl_buf) { wl_buffer_destroy(wl_buf); wl_buf = nullptr; }
        if (pool) { wl_shm_pool_destroy(pool); pool = nullptr; }
        if (data && data != MAP_FAILED) { munmap(data, size); data = nullptr; }
        if (fd >= 0) { close(fd); fd = -1; }
        size = width = height = stride = format = 0;
    }

    bool ensure(wl_shm *shm, uint32_t fmt, uint32_t w, uint32_t h, uint32_t st) {
        if (wl_buf && data && format == fmt && width == w && height == h && stride == st) return true;
        reset();
        size_t sz = static_cast<size_t>(st) * static_cast<size_t>(h);
        if (sz == 0) return false;
        int nfd = memfd_create("sonara_ambi_shm", MFD_CLOEXEC);
        if (nfd < 0) return false;
        if (ftruncate(nfd, static_cast<off_t>(sz)) != 0) { close(nfd); return false; }
        void *ptr = mmap(nullptr, sz, PROT_READ | PROT_WRITE, MAP_SHARED, nfd, 0);
        if (ptr == MAP_FAILED) { close(nfd); return false; }
        wl_shm_pool *npool = wl_shm_create_pool(shm, nfd, static_cast<int32_t>(sz));
        if (!npool) { munmap(ptr, sz); close(nfd); return false; }
        wl_buffer *nbuf = wl_shm_pool_create_buffer(
            npool, 0, static_cast<int32_t>(w), static_cast<int32_t>(h), static_cast<int32_t>(st), fmt);
        if (!nbuf) { wl_shm_pool_destroy(npool); munmap(ptr, sz); close(nfd); return false; }
        fd = nfd; data = ptr; size = sz; pool = npool; wl_buf = nbuf;
        width = w; height = h; stride = st; format = fmt;
        return true;
    }

    ~ShmBuffer() { reset(); }
};

class WaylandCapture {
public:
    struct OutputInfo {
        uint32_t global_id = 0;
        wl_output *proxy = nullptr;
        int32_t x = 0, y = 0;
    };
    struct FrameState {
        uint32_t mgr_ver = 1;
        int best_rank = 0;
        uint32_t format = 0, width = 0, height = 0, stride = 0, flags = 0;
        bool info_done = false, ready = false, failed = false;
    };

    ~WaylandCapture() { disconnect(); }
    bool is_connected() const { return display_ && shm_ && sc_mgr_ && active_output_ && !needs_reconnect_; }

    bool connect() {
        disconnect();
        display_ = wl_display_connect(nullptr);
        if (!display_) return false;
        registry_ = wl_display_get_registry(display_);
        if (!registry_) { disconnect(); return false; }

        static const wl_registry_listener kReg = { on_global, on_global_remove };
        wl_registry_add_listener(registry_, &kReg, this);
        if (wl_display_roundtrip(display_) < 0 || wl_display_roundtrip(display_) < 0 ||
            !shm_ || !sc_mgr_ || outputs_.empty()) {
            disconnect();
            return false;
        }
        active_output_ = outputs_[0]->proxy;
        active_output_id_ = outputs_[0]->global_id;
        for (const auto &o : outputs_) {
            if (o->x == 0 && o->y == 0) {
                active_output_ = o->proxy;
                active_output_id_ = o->global_id;
                break;
            }
        }
        needs_reconnect_ = false;
        return true;
    }

    void disconnect() {
        shm_buf_.reset();
        for (auto &o : outputs_) { if (o->proxy) wl_output_destroy(o->proxy); }
        outputs_.clear();
        active_output_ = nullptr;
        active_output_id_ = 0;
        if (sc_mgr_) { zwlr_screencopy_manager_v1_destroy(sc_mgr_); sc_mgr_ = nullptr; }
        if (shm_) { wl_shm_destroy(shm_); shm_ = nullptr; }
        if (registry_) { wl_registry_destroy(registry_); registry_ = nullptr; }
        if (display_) { wl_display_disconnect(display_); display_ = nullptr; }
        sc_mgr_ver_ = 0;
        needs_reconnect_ = false;
    }

    bool capture(FrameView &out) {
        if (!is_connected() && !connect()) return false;
        zwlr_screencopy_frame_v1 *frame =
            zwlr_screencopy_manager_v1_capture_output(sc_mgr_, 0, active_output_);
        if (!frame) { needs_reconnect_ = true; return false; }

        FrameState st{};
        st.mgr_ver = sc_mgr_ver_;
        static const zwlr_screencopy_frame_v1_listener kFL = {
            on_frame_buffer, on_frame_flags, on_frame_ready, on_frame_failed,
            on_frame_damage, on_frame_linux_dmabuf, on_frame_buffer_done
        };
        zwlr_screencopy_frame_v1_add_listener(frame, &kFL, &st);

        bool ok = false;
        if (wait_until([&]() { return st.info_done || st.failed || needs_reconnect_; }, 250)) {
            if (st.info_done && !st.failed && st.best_rank > 0 &&
                shm_buf_.ensure(shm_, st.format, st.width, st.height, st.stride)) {
                zwlr_screencopy_frame_v1_copy(frame, shm_buf_.wl_buf);
                if (wait_until([&]() { return st.ready || st.failed || needs_reconnect_; }, 250) &&
                    st.ready && !st.failed) {
                    out.pixels = static_cast<const uint8_t *>(shm_buf_.data);
                    out.size = shm_buf_.size;
                    out.width = static_cast<int>(shm_buf_.width);
                    out.height = static_cast<int>(shm_buf_.height);
                    out.stride = static_cast<int>(shm_buf_.stride);
                    out.format = shm_buf_.format;
                    out.y_invert = (st.flags & ZWLR_SCREENCOPY_FRAME_V1_FLAGS_Y_INVERT) != 0;
                    ok = true;
                }
            }
        }
        zwlr_screencopy_frame_v1_destroy(frame);
        if (display_) wl_display_flush(display_);
        if (!ok && display_ && wl_display_get_error(display_) != 0) needs_reconnect_ = true;
        return ok;
    }

private:
    bool wait_until(const std::function<bool()> &pred, int timeout_ms) {
        auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
        while (g_running.load() && !pred()) {
            while (wl_display_prepare_read(display_) != 0) {
                if (wl_display_dispatch_pending(display_) < 0) { needs_reconnect_ = true; return false; }
                if (pred()) return true;
            }
            if (wl_display_flush(display_) < 0 && errno != EAGAIN) {
                wl_display_cancel_read(display_);
                needs_reconnect_ = true;
                return false;
            }
            auto now = std::chrono::steady_clock::now();
            if (now >= deadline) { wl_display_cancel_read(display_); return false; }
            int rem = static_cast<int>(
                std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now).count());
            pollfd pfd{wl_display_get_fd(display_), POLLIN, 0};
            int ret = ::poll(&pfd, 1, std::max(1, rem));
            if (ret > 0) {
                if (pfd.revents & (POLLERR | POLLHUP)) {
                    wl_display_cancel_read(display_);
                    needs_reconnect_ = true;
                    return false;
                }
                if (wl_display_read_events(display_) < 0 || wl_display_dispatch_pending(display_) < 0) {
                    needs_reconnect_ = true;
                    return false;
                }
            } else {
                wl_display_cancel_read(display_);
                if (ret == 0 || errno != EINTR) return false;
            }
        }
        return pred();
    }

    static void on_out_geometry(void *d, wl_output *, int32_t x, int32_t y,
                                int32_t, int32_t, int32_t, const char *, const char *, int32_t) {
        auto *o = static_cast<OutputInfo *>(d); o->x = x; o->y = y;
    }
    static void on_out_mode(void *, wl_output *, uint32_t, int32_t, int32_t, int32_t) {}
    static void on_out_done(void *, wl_output *) {}
    static void on_out_scale(void *, wl_output *, int32_t) {}
    static void on_out_name(void *, wl_output *, const char *) {}
    static void on_out_desc(void *, wl_output *, const char *) {}

    static void on_global(void *d, wl_registry *reg, uint32_t id, const char *iface, uint32_t ver) {
        auto *s = static_cast<WaylandCapture *>(d);
        if (std::strcmp(iface, wl_shm_interface.name) == 0) {
            s->shm_ = static_cast<wl_shm *>(wl_registry_bind(reg, id, &wl_shm_interface, 1));
        } else if (std::strcmp(iface, zwlr_screencopy_manager_v1_interface.name) == 0) {
            s->sc_mgr_ver_ = std::min(ver, 3u);
            s->sc_mgr_ = static_cast<zwlr_screencopy_manager_v1 *>(
                wl_registry_bind(reg, id, &zwlr_screencopy_manager_v1_interface, s->sc_mgr_ver_));
        } else if (std::strcmp(iface, wl_output_interface.name) == 0) {
            auto info = std::make_unique<OutputInfo>();
            info->global_id = id;
            info->proxy = static_cast<wl_output *>(
                wl_registry_bind(reg, id, &wl_output_interface, std::min(ver, 4u)));
            static const wl_output_listener kOL = {
                on_out_geometry, on_out_mode, on_out_done, on_out_scale, on_out_name, on_out_desc
            };
            wl_output_add_listener(info->proxy, &kOL, info.get());
            s->outputs_.push_back(std::move(info));
        }
    }
    static void on_global_remove(void *d, wl_registry *, uint32_t id) {
        auto *s = static_cast<WaylandCapture *>(d);
        if (id == s->active_output_id_) s->needs_reconnect_ = true;
    }
    static void on_frame_buffer(void *d, zwlr_screencopy_frame_v1 *, uint32_t fmt, uint32_t w, uint32_t h, uint32_t st) {
        auto *f = static_cast<FrameState *>(d);
        int r = shm_format_rank(fmt);
        if (r > f->best_rank) { f->best_rank = r; f->format = fmt; f->width = w; f->height = h; f->stride = st; }
        if (f->mgr_ver < 3 && f->best_rank > 0) f->info_done = true;
    }
    static void on_frame_flags(void *d, zwlr_screencopy_frame_v1 *, uint32_t flags) { static_cast<FrameState *>(d)->flags = flags; }
    static void on_frame_ready(void *d, zwlr_screencopy_frame_v1 *, uint32_t, uint32_t, uint32_t) { static_cast<FrameState *>(d)->ready = true; }
    static void on_frame_failed(void *d, zwlr_screencopy_frame_v1 *) { static_cast<FrameState *>(d)->failed = true; }
    static void on_frame_damage(void *, zwlr_screencopy_frame_v1 *, uint32_t, uint32_t, uint32_t, uint32_t) {}
    static void on_frame_linux_dmabuf(void *, zwlr_screencopy_frame_v1 *, uint32_t, uint32_t, uint32_t) {}
    static void on_frame_buffer_done(void *d, zwlr_screencopy_frame_v1 *) { static_cast<FrameState *>(d)->info_done = true; }

    wl_display *display_ = nullptr;
    wl_registry *registry_ = nullptr;
    wl_shm *shm_ = nullptr;
    zwlr_screencopy_manager_v1 *sc_mgr_ = nullptr;
    uint32_t sc_mgr_ver_ = 0;
    std::vector<std::unique_ptr<OutputInfo>> outputs_;
    wl_output *active_output_ = nullptr;
    uint32_t active_output_id_ = 0;
    bool needs_reconnect_ = false;
    ShmBuffer shm_buf_;
};

bool file_exists(const char *p) { struct stat st{}; return ::stat(p, &st) == 0; }

float read_kb_mult() {
    FILE *f = std::fopen(KB_MULT_PATH, "r");
    if (!f) return 1.0f;
    float v = 1.0f;
    if (std::fscanf(f, "%f", &v) != 1) v = 1.0f;
    std::fclose(f);
    return std::clamp(v, 0.0f, 1.0f);
}

int read_drawer_px() {
    FILE *f = std::fopen(DRAWER_W_PATH, "r");
    if (!f) return 0;
    int px = 0;
    if (std::fscanf(f, "%d", &px) != 1) px = 0;
    std::fclose(f);
    return std::clamp(px, 0, 1200);
}

RGB boost_hsv(uint8_t r, uint8_t g, uint8_t b, float min_v, RGB fallback,
              float sat_mul, float val_mul, float v_min, float v_max, bool low_sat) {
    float rf = r / 255.0f, gf = g / 255.0f, bf = b / 255.0f;
    float max_c = std::max({rf, gf, bf}), min_c = std::min({rf, gf, bf});
    float d = max_c - min_c;
    float s = (max_c == 0.0f) ? 0.0f : (d / max_c);
    float v = max_c;
    if (v < min_v) return fallback;
    float h = 0.0f;
    if (d > 0.0f) {
        if (max_c == rf) { h = (gf - bf) / d; if (h < 0.0f) h += 6.0f; }
        else if (max_c == gf) h = ((bf - rf) / d) + 2.0f;
        else h = ((rf - gf) / d) + 4.0f;
        h /= 6.0f;
    }
    if (s > min_v) { s = std::min(1.0f, s * sat_mul); v = std::clamp(v * val_mul, v_min, v_max); }
    else if (low_sat) { v = std::clamp(v, 0.30f, 0.88f); }

    float nr = v, ng = v, nb = v;
    if (s > 0.0f) {
        float hh = h * 6.0f; int i = static_cast<int>(hh); float ff = hh - i;
        float p = v * (1.0f - s), q = v * (1.0f - s * ff), t = v * (1.0f - s * (1.0f - ff));
        switch (i % 6) {
        case 0: nr = v; ng = t; nb = p; break; case 1: nr = q; ng = v; nb = p; break;
        case 2: nr = p; ng = v; nb = t; break; case 3: nr = p; ng = q; nb = v; break;
        case 4: nr = t; ng = p; nb = v; break; case 5: nr = v; ng = p; nb = q; break;
        }
    }
    return {
        static_cast<uint8_t>(std::clamp(nr * 255.0f, 0.0f, 255.0f)),
        static_cast<uint8_t>(std::clamp(ng * 255.0f, 0.0f, 255.0f)),
        static_cast<uint8_t>(std::clamp(nb * 255.0f, 0.0f, 255.0f))
    };
}

RGB boost_neon(uint8_t r, uint8_t g, uint8_t b) {
    return boost_hsv(r, g, b, 0.06f, {22, 24, 34}, 1.65f, 1.25f, 0.50f, 1.0f, true);
}

RGB boost_kb(uint8_t r, uint8_t g, uint8_t b) {
    return boost_hsv(r, g, b, 0.08f, {uint8_t(r / 2), uint8_t(g / 2), uint8_t(b / 2)},
                     1.8f, 1.3f, 0.4f, 1.0f, false);
}

RawSample sample_rect_raw(const FrameView &f, int x0, int y0, int x1, int y1, int sx, int sy) {
    x0 = std::clamp(x0, 0, f.width); x1 = std::clamp(x1, 0, f.width);
    y0 = std::clamp(y0, 0, f.height); y1 = std::clamp(y1, 0, f.height);
    uint64_t sr = 0, sg = 0, sb = 0, sw = 0;
    for (int y = y0; y < y1; y += sy) {
        int py = f.y_invert ? (f.height - 1 - y) : y;
        size_t row = static_cast<size_t>(py) * static_cast<size_t>(f.stride);
        for (int x = x0; x < x1; x += sx) {
            size_t idx = row + static_cast<size_t>(x) * 4;
            if (idx + 3 >= f.size) continue;
            uint8_t r, g, b; decode_pixel_rgb(f.pixels + idx, f.format, r, g, b);
            uint64_t w = 1 + ((std::max({r, g, b}) - std::min({r, g, b})) >> 3);
            sr += r * w; sg += g * w; sb += b * w; sw += w;
        }
    }
    if (sw == 0) return {0, 0, 0, 0.0f, 0.0f, 0.0f};
    uint8_t r = uint8_t(sr / sw), g = uint8_t(sg / sw), b = uint8_t(sb / sw);
    float rf = r / 255.0f, gf = g / 255.0f, bf = b / 255.0f;
    float mx = std::max({rf, gf, bf}), mn = std::min({rf, gf, bf});
    float ch = mx - mn;
    return {r, g, b, (mx > 0.0f ? ch / mx : 0.0f), mx, ch};
}

RGB pick_smart_color(const RawSample &edge, const RawSample &deep) {
    float c_sc = std::clamp((edge.chroma - 0.03f) / 0.08f, 0.0f, 1.0f);
    float s_sc = std::clamp((edge.sat - 0.12f) / 0.16f, 0.0f, 1.0f);
    float v_sc = std::clamp((edge.val - 0.08f) / 0.10f, 0.0f, 1.0f);
    float vivid = c_sc * s_sc * v_sc;
    bool deep_better = (deep.chroma > edge.chroma + 0.02f && deep.val >= 0.08f) ||
                       (edge.val < 0.06f && deep.val >= 0.10f);
    if (vivid < 1.0f && deep_better) {
        float wd = 1.0f - vivid;
        return boost_neon(
            uint8_t(std::round(edge.r * vivid + deep.r * wd)),
            uint8_t(std::round(edge.g * vivid + deep.g * wd)),
            uint8_t(std::round(edge.b * vivid + deep.b * wd)));
    }
    return boost_neon(edge.r, edge.g, edge.b);
}

RGB avg_rgb(RGB a, RGB b) {
    return {uint8_t((int(a.r) + int(b.r)) / 2), uint8_t((int(a.g) + int(b.g)) / 2), uint8_t((int(a.b) + int(b.b)) / 2)};
}

bool compute_edges(const FrameView &f, EdgeFrame &out) {
    const int W = f.width, H = f.height;
    if (W < 64 || H < 64) return false;
    int effW = std::max(64, W - std::min(read_drawer_px(), W / 2));
    int sx = std::max(1, W / 200), sy = std::max(1, H / 112);

    int eL = std::max(8, std::min(W * 48 / 1000, effW / 10)), eR = eL;
    int eT = std::max(8, H * 80 / 1000), eB = eT;
    int eW = effW - eL - eR, eH = H - eT - eB;

    int dL = std::max(eL + 8, effW * 17 / 100), dR = dL;
    int dT = std::max(eT + 6, H * 19 / 100), dB = dT;
    int dW = effW - dL - dR, dH = H - dT - dB;
    if (eW < NX || eH < NY || dW < NX || dH < NY) return false;

    int eBH = std::max(sy * 2, eH / 7), eBW = std::max(sx * 2, eW / 9);
    int dBH = std::max(sy * 3, dH / 4), dBW = std::max(sx * 3, dW / 5);

    for (int i = 0; i < NX; ++i) {
        int ex0 = eL + (i * eW) / NX, ex1 = eL + ((i + 1) * eW) / NX;
        int dx0 = dL + (i * dW) / NX, dx1 = dL + ((i + 1) * dW) / NX;
        out.top[i] = pick_smart_color(sample_rect_raw(f, ex0, eT, ex1, eT + eBH, sx, sy),
                                      sample_rect_raw(f, dx0, dT, dx1, dT + dBH, sx, sy));
        out.bottom[i] = pick_smart_color(sample_rect_raw(f, ex0, H - eB - eBH, ex1, H - eB, sx, sy),
                                         sample_rect_raw(f, dx0, H - dB - dBH, dx1, H - dB, sx, sy));
    }
    for (int j = 0; j < NY; ++j) {
        int ey0 = eT + (j * eH) / NY, ey1 = eT + ((j + 1) * eH) / NY;
        int dy0 = dT + (j * dH) / NY, dy1 = dT + ((j + 1) * dH) / NY;
        out.left[j] = pick_smart_color(sample_rect_raw(f, eL, ey0, eL + eBW, ey1, sx, sy),
                                       sample_rect_raw(f, dL, dy0, dL + dBW, dy1, sx, sy));
        out.right[j] = pick_smart_color(sample_rect_raw(f, effW - eR - eBW, ey0, effW - eR, ey1, sx, sy),
                                        sample_rect_raw(f, effW - dR - dBW, dy0, effW - dR, dy1, sx, sy));
    }
    out.top[0] = out.left[0] = avg_rgb(out.top[0], out.left[0]);
    out.top[NX - 1] = out.right[0] = avg_rgb(out.top[NX - 1], out.right[0]);
    out.bottom[0] = out.left[NY - 1] = avg_rgb(out.bottom[0], out.left[NY - 1]);
    out.bottom[NX - 1] = out.right[NY - 1] = avg_rgb(out.bottom[NX - 1], out.right[NY - 1]);
    return true;
}

void compute_kb_zones(const FrameView &f, std::array<RGB, 4> &out) {
    int zw = f.width / 4;
    if (zw <= 0) return;
    int sx = std::max(2, f.width / 96), sy = std::max(2, f.height / 54);
    uint64_t tot[4][4] = {{0}};
    for (int y = 0; y < f.height; y += sy) {
        int py = f.y_invert ? (f.height - 1 - y) : y;
        size_t row = static_cast<size_t>(py) * static_cast<size_t>(f.stride);
        for (int z = 0; z < 4; ++z) {
            for (int x = z * zw; x < (z + 1) * zw; x += sx) {
                size_t idx = row + static_cast<size_t>(x) * 4;
                if (idx + 3 < f.size) {
                    uint8_t r, g, b; decode_pixel_rgb(f.pixels + idx, f.format, r, g, b);
                    uint64_t w = 1 + ((std::max({r, g, b}) - std::min({r, g, b})) >> 4);
                    tot[z][0] += r * w; tot[z][1] += g * w; tot[z][2] += b * w; tot[z][3] += w;
                }
            }
        }
    }
    for (int z = 0; z < 4; ++z) {
        out[z] = (tot[z][3] == 0) ? RGB{0, 0, 0}
            : boost_kb(uint8_t(tot[z][0] / tot[z][3]), uint8_t(tot[z][1] / tot[z][3]), uint8_t(tot[z][2] / tot[z][3]));
    }
}

template <size_t N>
bool smooth_and_diff(std::array<std::array<float, 3>, N> &cur, const std::array<RGB, N> &tgt,
                     std::array<RGB, N> &last_sent, bool first) {
    bool ch = first;
    for (size_t i = 0; i < N; ++i) {
        if (first) {
            cur[i][0] = tgt[i].r; cur[i][1] = tgt[i].g; cur[i][2] = tgt[i].b;
        } else {
            cur[i][0] += (tgt[i].r - cur[i][0]) * EDGE_SMOOTHING;
            cur[i][1] += (tgt[i].g - cur[i][1]) * EDGE_SMOOTHING;
            cur[i][2] += (tgt[i].b - cur[i][2]) * EDGE_SMOOTHING;
        }
        uint8_t r = uint8_t(std::clamp(std::round(cur[i][0]), 0.0f, 255.0f));
        uint8_t g = uint8_t(std::clamp(std::round(cur[i][1]), 0.0f, 255.0f));
        uint8_t b = uint8_t(std::clamp(std::round(cur[i][2]), 0.0f, 255.0f));
        if (std::abs(int(r) - int(last_sent[i].r)) >= MIN_DELTA ||
            std::abs(int(g) - int(last_sent[i].g)) >= MIN_DELTA ||
            std::abs(int(b) - int(last_sent[i].b)) >= MIN_DELTA) {
            ch = true;
        }
    }
    return ch;
}

template <size_t N>
json commit_hex_arr(const std::array<std::array<float, 3>, N> &cur, std::array<RGB, N> &last_sent) {
    json arr = json::array();
    char hex[10];
    for (size_t i = 0; i < N; ++i) {
        uint8_t r = uint8_t(std::clamp(std::round(cur[i][0]), 0.0f, 255.0f));
        uint8_t g = uint8_t(std::clamp(std::round(cur[i][1]), 0.0f, 255.0f));
        uint8_t b = uint8_t(std::clamp(std::round(cur[i][2]), 0.0f, 255.0f));
        last_sent[i] = {r, g, b};
        std::snprintf(hex, sizeof(hex), "#%02x%02x%02x", r, g, b);
        arr.push_back(hex);
    }
    return arr;
}

} // namespace

AmbiEngine::~AmbiEngine() { stop(); }

void AmbiEngine::start() {
    if (worker_.joinable()) return;
    worker_ = std::thread(&AmbiEngine::loop, this);
}

void AmbiEngine::stop() {
    if (worker_.joinable()) worker_.join();
}

void AmbiEngine::loop() {
    WaylandCapture cap;
    std::array<std::array<float, 3>, NX> curT{}, curB{};
    std::array<std::array<float, 3>, NY> curL{}, curR{};
    std::array<RGB, NX> lastT{}, lastB{};
    std::array<RGB, NY> lastL{}, lastR{};

    float kb_cur[4][3] = {{0.0f}};
    int fd_static = -1, fd_main = -1;
    uint8_t payload_main[16] = {0};
    payload_main[9] = 1;

    bool first_frame = true;
    float kb_mult = read_kb_mult();
    auto last_kb_check = std::chrono::steady_clock::now();
    auto last_change = last_kb_check;

    auto close_kb = [&]() {
        if (fd_static >= 0) { ::close(fd_static); fd_static = -1; }
        if (fd_main >= 0) { ::close(fd_main); fd_main = -1; }
    };

    while (g_running.load()) {
        auto t0 = std::chrono::steady_clock::now();
        bool eco = g_eco_mode.load();
        bool ui_on = g_ambi_ui_enabled.load();
        bool kb_on = file_exists(KB_AMBI_FLAG);

        if (eco || (!ui_on && !kb_on)) {
            if (cap.is_connected()) cap.disconnect();
            close_kb();
            first_frame = true;
            std::this_thread::sleep_for(std::chrono::milliseconds(300));
            continue;
        }

        if (kb_on && (t0 - last_kb_check >= std::chrono::milliseconds(300))) {
            kb_mult = read_kb_mult();
            last_kb_check = t0;
        }

        FrameView frame;
        bool any_change = false;
        if (cap.capture(frame)) {
            if (ui_on) {
                EdgeFrame target;
                if (compute_edges(frame, target)) {
                    bool d1 = smooth_and_diff(curT, target.top, lastT, first_frame);
                    bool d2 = smooth_and_diff(curB, target.bottom, lastB, first_frame);
                    bool d3 = smooth_and_diff(curL, target.left, lastL, first_frame);
                    bool d4 = smooth_and_diff(curR, target.right, lastR, first_frame);
                    if (d1 || d2 || d3 || d4) {
                        emit_json({
                            {"type", "ambi"},
                            {"t", commit_hex_arr(curT, lastT)},
                            {"b", commit_hex_arr(curB, lastB)},
                            {"l", commit_hex_arr(curL, lastL)},
                            {"r", commit_hex_arr(curR, lastR)},
                        });
                        first_frame = false;
                        any_change = true;
                    }
                }
            }

            if (kb_on) {
                if (fd_static < 0) fd_static = ::open(DEV_STATIC, O_WRONLY | O_CLOEXEC);
                if (fd_main < 0) fd_main = ::open(DEV_MAIN, O_WRONLY | O_CLOEXEC);
                if (fd_static >= 0 && fd_main >= 0) {
                    std::array<RGB, 4> kb_tgt{};
                    compute_kb_zones(frame, kb_tgt);
                    for (int z = 0; z < 4; ++z) {
                        float prev_r = kb_cur[z][0], prev_g = kb_cur[z][1], prev_b = kb_cur[z][2];
                        kb_cur[z][0] += (kb_tgt[z].r - kb_cur[z][0]) * KB_SMOOTHING;
                        kb_cur[z][1] += (kb_tgt[z].g - kb_cur[z][1]) * KB_SMOOTHING;
                        kb_cur[z][2] += (kb_tgt[z].b - kb_cur[z][2]) * KB_SMOOTHING;
                        if (std::abs(kb_cur[z][0] - prev_r) >= 2.0f ||
                            std::abs(kb_cur[z][1] - prev_g) >= 2.0f ||
                            std::abs(kb_cur[z][2] - prev_b) >= 2.0f) {
                            any_change = true;
                        }
                        uint8_t ps[4] = {
                            static_cast<uint8_t>(1 << z),
                            static_cast<uint8_t>(std::clamp(kb_cur[z][0], 0.0f, 255.0f)),
                            static_cast<uint8_t>(std::clamp(kb_cur[z][1], 0.0f, 255.0f)),
                            static_cast<uint8_t>(std::clamp(kb_cur[z][2], 0.0f, 255.0f)),
                        };
                        [[maybe_unused]] ssize_t ws = ::write(fd_static, ps, sizeof(ps));
                    }
                    payload_main[2] = static_cast<uint8_t>(
                        std::clamp(std::round(KB_BASE_BRIGHTNESS * kb_mult), 0.0f, 100.0f));
                    [[maybe_unused]] ssize_t wm = ::write(fd_main, payload_main, sizeof(payload_main));
                }
            } else {
                close_kb();
            }
        } else {
            std::this_thread::sleep_for(std::chrono::milliseconds(150));
            continue;
        }

        auto now = std::chrono::steady_clock::now();
        if (any_change) last_change = now;
        bool idle = (now - last_change) > std::chrono::milliseconds(1500);
        int fps = g_on_battery.load()
            ? (idle ? FPS_BAT_IDLE : FPS_BAT_ACTIVE)
            : (idle ? FPS_AC_IDLE : FPS_AC_ACTIVE);

        auto dur = std::chrono::duration<double>(1.0 / fps);
        auto elapsed = now - t0;
        if (elapsed < dur) {
            std::this_thread::sleep_for(dur - elapsed);
        }
    }

    close_kb();
}

} // namespace sonara
