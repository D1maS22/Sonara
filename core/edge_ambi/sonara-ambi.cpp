#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cerrno>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <string>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;

constexpr const char *DRAWER_W_PATH = "/tmp/qs_drawer_w";

constexpr int NX = 16; // зон по горизонтали (верх/низ)
constexpr int NY = 9;  // зон по вертикали (лево/право)
constexpr int FPS_AC = 15;
constexpr int FPS_BAT = 10;
constexpr float GRIM_SCALE = 0.1f;
constexpr float EDGE_SMOOTHING = 0.28f;
constexpr int MIN_DELTA = 2;

volatile std::sig_atomic_t keep_running = 1;
void sigint_handler(int) { keep_running = 0; }

struct RGB {
  uint8_t r, g, b;
};

struct RawSample {
  uint8_t r, g, b;
  float sat;
  float val;
  float chroma;
};

struct EdgeFrame {
  std::array<RGB, NX> top{};
  std::array<RGB, NX> bottom{};
  std::array<RGB, NY> left{};
  std::array<RGB, NY> right{};
};

static bool is_ac_online() {
  try {
    for (const auto &entry :
         fs::directory_iterator("/sys/class/power_supply")) {
      std::string name = entry.path().filename().string();
      if (name.rfind("A", 0) == 0) {
        std::ifstream f(entry.path() / "online");
        char c = '0';
        if (f >> c && c == '1')
          return true;
      }
    }
  } catch (...) {
  }
  return true;
}

static int read_drawer_px() {
  FILE *f = std::fopen(DRAWER_W_PATH, "r");
  if (!f)
    return 0;
  int px = 0;
  if (std::fscanf(f, "%d", &px) != 1)
    px = 0;
  std::fclose(f);
  return std::clamp(px, 0, 1200);
}

static RGB boost_neon(uint8_t r, uint8_t g, uint8_t b) {
  float rf = r / 255.0f;
  float gf = g / 255.0f;
  float bf = b / 255.0f;

  float max_c = std::max({rf, gf, bf});
  float min_c = std::min({rf, gf, bf});
  float delta = max_c - min_c;

  float s = (max_c == 0.0f) ? 0.0f : (delta / max_c);
  float v = max_c;

  if (v < 0.06f)
    return {38, 40, 52};

  float h = 0.0f;
  if (delta > 0.0f) {
    if (max_c == rf) {
      h = (gf - bf) / delta;
      if (h < 0.0f)
        h += 6.0f;
    } else if (max_c == gf) {
      h = ((bf - rf) / delta) + 2.0f;
    } else {
      h = ((rf - gf) / delta) + 4.0f;
    }
    h /= 6.0f;
  }

  if (s > 0.06f) {
    s = std::min(1.0f, s * 1.65f);
    v = std::clamp(v * 1.25f, 0.52f, 1.0f);
  } else {
    v = std::clamp(v, 0.35f, 0.90f);
  }

  float nr = v, ng = v, nb = v;
  if (s > 0.0f) {
    float hh = h * 6.0f;
    int i = static_cast<int>(hh);
    float ff = hh - i;
    float p = v * (1.0f - s);
    float q = v * (1.0f - s * ff);
    float t = v * (1.0f - s * (1.0f - ff));
    switch (i % 6) {
    case 0: nr = v; ng = t; nb = p; break;
    case 1: nr = q; ng = v; nb = p; break;
    case 2: nr = p; ng = v; nb = t; break;
    case 3: nr = p; ng = q; nb = v; break;
    case 4: nr = t; ng = p; nb = v; break;
    case 5: nr = v; ng = p; nb = q; break;
    }
  }

  return {static_cast<uint8_t>(std::clamp(nr * 255.0f, 0.0f, 255.0f)),
          static_cast<uint8_t>(std::clamp(ng * 255.0f, 0.0f, 255.0f)),
          static_cast<uint8_t>(std::clamp(nb * 255.0f, 0.0f, 255.0f))};
}

static RawSample sample_rect_raw(const uint8_t *pixels, size_t pixels_len,
                                 int stride, int W, int H, int x0, int y0,
                                 int x1, int y1) {
  x0 = std::clamp(x0, 0, W);
  x1 = std::clamp(x1, 0, W);
  y0 = std::clamp(y0, 0, H);
  y1 = std::clamp(y1, 0, H);

  uint64_t sr = 0, sg = 0, sb = 0, sw = 0;
  for (int y = y0; y < y1; ++y) {
    size_t row = static_cast<size_t>(y) * stride;
    for (int x = x0; x < x1; ++x) {
      size_t idx = row + static_cast<size_t>(x) * 3;
      if (idx + 2 >= pixels_len)
        continue;
      uint8_t r = pixels[idx];
      uint8_t g = pixels[idx + 1];
      uint8_t b = pixels[idx + 2];
      uint8_t mx = std::max({r, g, b});
      uint8_t mn = std::min({r, g, b});
      uint64_t w = 1 + ((mx - mn) >> 3);
      sr += r * w;
      sg += g * w;
      sb += b * w;
      sw += w;
    }
  }
  if (sw == 0)
    return {0, 0, 0, 0.0f, 0.0f, 0.0f};

  uint8_t r = static_cast<uint8_t>(sr / sw);
  uint8_t g = static_cast<uint8_t>(sg / sw);
  uint8_t b = static_cast<uint8_t>(sb / sw);
  float rf = r / 255.0f;
  float gf = g / 255.0f;
  float bf = b / 255.0f;
  float max_c = std::max({rf, gf, bf});
  float min_c = std::min({rf, gf, bf});
  float chroma = max_c - min_c;
  float sat = (max_c > 0.0f) ? (chroma / max_c) : 0.0f;
  return {r, g, b, sat, max_c, chroma};
}

static RGB pick_smart_color(const RawSample &inner, const RawSample &outer) {
  float c_score = std::clamp((inner.chroma - 0.03f) / 0.08f, 0.0f, 1.0f);
  float s_score = std::clamp((inner.sat - 0.12f) / 0.16f, 0.0f, 1.0f);
  float v_score = std::clamp((inner.val - 0.08f) / 0.10f, 0.0f, 1.0f);
  float inner_vivid = c_score * s_score * v_score;

  if (inner_vivid < 1.0f && outer.chroma > inner.chroma + 0.015f &&
      outer.val >= 0.06f) {
    float w_in = inner_vivid;
    float w_out = 1.0f - w_in;
    uint8_t r =
        static_cast<uint8_t>(std::round(inner.r * w_in + outer.r * w_out));
    uint8_t g =
        static_cast<uint8_t>(std::round(inner.g * w_in + outer.g * w_out));
    uint8_t b =
        static_cast<uint8_t>(std::round(inner.b * w_in + outer.b * w_out));
    return boost_neon(r, g, b);
  }
  return boost_neon(inner.r, inner.g, inner.b);
}

static RGB avg_rgb(RGB a, RGB b) {
  return {static_cast<uint8_t>((int(a.r) + int(b.r)) / 2),
          static_cast<uint8_t>((int(a.g) + int(b.g)) / 2),
          static_cast<uint8_t>((int(a.b) + int(b.b)) / 2)};
}

// Прямой вызов grim без /bin/sh и без привязки к разрешению экрана
static bool capture_ppm_frame(std::vector<uint8_t> &buffer, int &W, int &H,
                              size_t &pixel_offset) {
  int pipefd[2];
  if (pipe(pipefd) != 0)
    return false;

  pid_t pid = fork();
  if (pid < 0) {
    close(pipefd[0]);
    close(pipefd[1]);
    return false;
  }

  if (pid == 0) {
    dup2(pipefd[1], STDOUT_FILENO);
    int devnull = open("/dev/null", O_WRONLY);
    if (devnull >= 0) {
      dup2(devnull, STDERR_FILENO);
      close(devnull);
    }
    close(pipefd[0]);
    close(pipefd[1]);
    char *const argv[] = {const_cast<char *>("grim"),
                          const_cast<char *>("-s"),
                          const_cast<char *>("0.1"),
                          const_cast<char *>("-t"),
                          const_cast<char *>("ppm"),
                          const_cast<char *>("-"),
                          nullptr};
    execvp("grim", argv);
    _exit(127);
  }

  close(pipefd[1]);
  buffer.clear();
  uint8_t temp[16384];
  for (;;) {
    ssize_t n = read(pipefd[0], temp, sizeof(temp));
    if (n < 0) {
      if (errno == EINTR)
        continue;
      break;
    }
    if (n == 0)
      break;
    buffer.insert(buffer.end(), temp, temp + n);
  }
  close(pipefd[0]);

  int status = 0;
  while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
  }
  if (!WIFEXITED(status) || WEXITSTATUS(status) != 0 || buffer.empty())
    return false;

  size_t pos = 0;
  int newlines = 0;
  size_t line2_start = 0, line2_end = 0;
  while (pos < buffer.size() && newlines < 3) {
    if (buffer[pos] == '\n') {
      newlines++;
      if (newlines == 1)
        line2_start = pos + 1;
      else if (newlines == 2)
        line2_end = pos;
    }
    pos++;
  }
  if (newlines < 3 || line2_end <= line2_start)
    return false;

  std::string dims(reinterpret_cast<const char *>(&buffer[line2_start]),
                   line2_end - line2_start);
  if (std::sscanf(dims.c_str(), "%d %d", &W, &H) != 2 || W < 32 || H < 32)
    return false;

  pixel_offset = pos;
  return true;
}

static bool compute_edges(const uint8_t *pixels, size_t pixels_len, int W,
                          int H, EdgeFrame &out) {
  int stride = W * 3;
  int drawer_px = read_drawer_px();
  int drawer_scaled = static_cast<int>(std::lround(drawer_px * GRIM_SCALE));
  int effW = std::max(64, W - drawer_scaled);

  int inPadL = std::max(3, W * 8 / 100);
  int inPadT = std::max(3, H * 10 / 100);
  int inPadR = std::max(6, W * 10 / 100);
  int inPadB = std::max(6, H * 12 / 100);
  int inW = effW - inPadL - inPadR;
  int inH = H - inPadT - inPadB;

  int outPadL = std::max(3, W * 3 / 100);
  int outPadT = std::max(3, H * 4 / 100);
  int outPadR = std::max(6, W * 4 / 100);
  int outPadB = std::max(6, H * 6 / 100);
  int outW = effW - outPadL - outPadR;
  int outH = H - outPadT - outPadB;

  if (inW < NX || inH < NY || outW < NX || outH < NY)
    return false;

  int inBandH = std::max(6, inH / 6);
  int inBandW = std::max(6, inW / 8);
  int outBandH = std::max(6, outH / 8);
  int outBandW = std::max(6, outW / 10);

  for (int i = 0; i < NX; ++i) {
    int ix0 = inPadL + (i * inW) / NX;
    int ix1 = inPadL + ((i + 1) * inW) / NX;
    int ox0 = outPadL + (i * outW) / NX;
    int ox1 = outPadL + ((i + 1) * outW) / NX;

    RawSample inTop = sample_rect_raw(pixels, pixels_len, stride, W, H, ix0,
                                      inPadT, ix1, inPadT + inBandH);
    RawSample outTop = sample_rect_raw(pixels, pixels_len, stride, W, H, ox0,
                                       outPadT, ox1, outPadT + outBandH);
    out.top[i] = pick_smart_color(inTop, outTop);

    RawSample inBot = sample_rect_raw(pixels, pixels_len, stride, W, H, ix0,
                                      H - inPadB - inBandH, ix1, H - inPadB);
    RawSample outBot =
        sample_rect_raw(pixels, pixels_len, stride, W, H, ox0,
                        H - outPadB - outBandH, ox1, H - outPadB);
    out.bottom[i] = pick_smart_color(inBot, outBot);
  }

  for (int j = 0; j < NY; ++j) {
    int iy0 = inPadT + (j * inH) / NY;
    int iy1 = inPadT + ((j + 1) * inH) / NY;
    int oy0 = outPadT + (j * outH) / NY;
    int oy1 = outPadT + ((j + 1) * outH) / NY;

    RawSample inLeft = sample_rect_raw(pixels, pixels_len, stride, W, H, inPadL,
                                       iy0, inPadL + inBandW, iy1);
    RawSample outLeft = sample_rect_raw(pixels, pixels_len, stride, W, H,
                                        outPadL, oy0, outPadL + outBandW, oy1);
    out.left[j] = pick_smart_color(inLeft, outLeft);

    RawSample inRight =
        sample_rect_raw(pixels, pixels_len, stride, W, H,
                        effW - inPadR - inBandW, iy0, effW - inPadR, iy1);
    RawSample outRight =
        sample_rect_raw(pixels, pixels_len, stride, W, H,
                        effW - outPadR - outBandW, oy0, effW - outPadR, oy1);
    out.right[j] = pick_smart_color(inRight, outRight);
  }

  RGB tl = avg_rgb(out.top[0], out.left[0]);
  RGB tr = avg_rgb(out.top[NX - 1], out.right[0]);
  RGB bl = avg_rgb(out.bottom[0], out.left[NY - 1]);
  RGB br = avg_rgb(out.bottom[NX - 1], out.right[NY - 1]);
  out.top[0] = out.left[0] = tl;
  out.top[NX - 1] = out.right[0] = tr;
  out.bottom[0] = out.left[NY - 1] = bl;
  out.bottom[NX - 1] = out.right[NY - 1] = br;
  return true;
}

template <size_t N>
static bool smooth_and_diff(std::array<std::array<float, 3>, N> &cur,
                            const std::array<RGB, N> &tgt,
                            std::array<RGB, N> &last_sent, bool first_frame) {
  bool changed = first_frame;
  for (size_t i = 0; i < N; ++i) {
    if (first_frame) {
      cur[i][0] = tgt[i].r;
      cur[i][1] = tgt[i].g;
      cur[i][2] = tgt[i].b;
    } else {
      cur[i][0] += (tgt[i].r - cur[i][0]) * EDGE_SMOOTHING;
      cur[i][1] += (tgt[i].g - cur[i][1]) * EDGE_SMOOTHING;
      cur[i][2] += (tgt[i].b - cur[i][2]) * EDGE_SMOOTHING;
    }
    uint8_t r =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][0]), 0.0f, 255.0f));
    uint8_t g =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][1]), 0.0f, 255.0f));
    uint8_t b =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][2]), 0.0f, 255.0f));
    if (std::abs(int(r) - int(last_sent[i].r)) >= MIN_DELTA ||
        std::abs(int(g) - int(last_sent[i].g)) >= MIN_DELTA ||
        std::abs(int(b) - int(last_sent[i].b)) >= MIN_DELTA) {
      changed = true;
    }
  }
  return changed;
}

template <size_t N>
static void commit_and_print(const char *key,
                             const std::array<std::array<float, 3>, N> &cur,
                             std::array<RGB, N> &last_sent,
                             bool trailing_comma) {
  std::printf("\"%s\":[", key);
  for (size_t i = 0; i < N; ++i) {
    uint8_t r =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][0]), 0.0f, 255.0f));
    uint8_t g =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][1]), 0.0f, 255.0f));
    uint8_t b =
        static_cast<uint8_t>(std::clamp(std::round(cur[i][2]), 0.0f, 255.0f));
    last_sent[i] = {r, g, b};
    std::printf("\"#%02x%02x%02x\"%s", r, g, b, (i + 1 < N) ? "," : "");
  }
  std::printf("]%s", trailing_comma ? "," : "");
}

int main() {
  std::signal(SIGINT, sigint_handler);
  std::signal(SIGTERM, sigint_handler);

  std::array<std::array<float, 3>, NX> curT{}, curB{};
  std::array<std::array<float, 3>, NY> curL{}, curR{};
  std::array<RGB, NX> lastT{}, lastB{};
  std::array<RGB, NY> lastL{}, lastR{};

  std::vector<uint8_t> frame_buffer;
  frame_buffer.reserve(65536);

  bool first_frame = true;
  bool on_ac = is_ac_online();
  int frame_idx = 0;

  while (keep_running) {
    auto t0 = std::chrono::steady_clock::now();

    if (frame_idx % 30 == 0)
      on_ac = is_ac_online();
    ++frame_idx;

    int W = 0, H = 0;
    size_t pixel_offset = 0;
    if (capture_ppm_frame(frame_buffer, W, H, pixel_offset)) {
      const uint8_t *pixels = frame_buffer.data() + pixel_offset;
      size_t pixels_len = frame_buffer.size() - pixel_offset;

      EdgeFrame target;
      if (compute_edges(pixels, pixels_len, W, H, target)) {
        bool d1 = smooth_and_diff(curT, target.top, lastT, first_frame);
        bool d2 = smooth_and_diff(curB, target.bottom, lastB, first_frame);
        bool d3 = smooth_and_diff(curL, target.left, lastL, first_frame);
        bool d4 = smooth_and_diff(curR, target.right, lastR, first_frame);

        if (d1 || d2 || d3 || d4) {
          std::printf("{");
          commit_and_print("t", curT, lastT, true);
          commit_and_print("b", curB, lastB, true);
          commit_and_print("l", curL, lastL, true);
          commit_and_print("r", curR, lastR, false);
          std::printf("}\n");
          std::fflush(stdout);
          first_frame = false;
        }
      }
    }

    auto frame_duration =
        std::chrono::duration<double>(1.0 / (on_ac ? FPS_AC : FPS_BAT));
    auto elapsed = std::chrono::steady_clock::now() - t0;
    if (elapsed < frame_duration) {
      std::this_thread::sleep_for(frame_duration - elapsed);
    }
  }

  return 0;
}
