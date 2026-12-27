#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <csignal>
#include <sys/prctl.h>
#include <ctime>
#include <deque>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <memory>
#include <mutex>
#include <regex>
#include <sstream>
#include <string>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <unordered_map>
#include <vector>

#include <boost/asio.hpp>
#include <boost/asio/ssl.hpp>
#include <boost/beast/core.hpp>
#include <boost/beast/ssl.hpp>
#include <boost/beast/websocket.hpp>
#include <boost/beast/websocket/ssl.hpp>
#include <curl/curl.h>
#include <nlohmann/json.hpp>
#include <openssl/ssl.h>
#include <sqlite3.h>

#include "config.hpp"

namespace asio = boost::asio;
namespace ssl = asio::ssl;
namespace beast = boost::beast;
namespace websocket = beast::websocket;
namespace fs = std::filesystem;
using json = nlohmann::json;
using tcp = asio::ip::tcp;
using asio::local::stream_protocol;

struct MediaItem {
  std::string mime;
  std::string b64;
};

struct ApiKeys {
  std::unordered_map<std::string, std::string> env_map;
  std::vector<std::string> google_keys;
  std::vector<std::string> nvidia_keys;
  std::vector<std::string> openrouter_keys;
  std::string google;
  std::string openrouter;
  std::string nvidia;
  std::string antigravity_model;

  bool has_cloud_keys() const {
    return !google_keys.empty() || !openrouter_keys.empty() ||
           !nvidia_keys.empty();
  }
};

struct ParsedBridgeCall {
  std::string game_id;
  std::string action;
  json params;
  size_t start_pos = 0;
  size_t end_pos = 0;
};

// Предкомпилированные регулярные выражения
namespace re_cache {
const std::regex THINK(R"(<think>[\s\S]*?</think>)");
const std::regex CMD_TAG(R"(\[CMD:[\s\S]*?\])");
const std::regex CMD_CAPTURE(R"(\[CMD:\s*([\s\S]+?)\s*\])");
const std::regex DELEGATE_TAG(R"(\[DELEGATE:\s*[^|\]]+\|\s*[\s\S]+?\s*\])");
const std::regex
    DELEGATE_CAPTURE(R"(\[DELEGATE:\s*([^|\]]+)\|\s*([\s\S]+?)\s*\])");
const std::regex REM_GAME_TAG(R"(\[REMEMBER_GAME:[\s\S]*?\])");
const std::regex
    REM_GAME_CAPTURE(R"(\[REMEMBER_GAME:\s*([^|\]]+)\|\s*([\s\S]+?)\s*\])");
const std::regex REM_TAG(R"(\[REMEMBER:[\s\S]*?\])");
const std::regex REM_CAPTURE(R"(\[REMEMBER:\s*([\s\S]+?)\s*\])");
const std::regex FORGET_GAME_TAG(R"(\[FORGET_GAME:[\s\S]*?\])");
const std::regex
    FORGET_GAME_CAPTURE(R"(\[FORGET_GAME:\s*([^|\]]+)\|\s*(\d+)\s*\])");
const std::regex FORGET_TAG(R"(\[FORGET:[\s\S]*?\])");
const std::regex FORGET_CAPTURE(R"(\[FORGET:\s*(\d+)\s*\])");
const std::regex HEARD_TAG(R"(\[HEARD:[\s\S]*?\])");
const std::regex HEARD_CAPTURE(R"(\[HEARD:\s*([\s\S]+?)\s*\])",
                               std::regex::icase);
const std::regex LOOK_TAG(R"(\[LOOK\])", std::regex::icase);
const std::regex DEEP_TAG(R"(\[DEEP\])", std::regex::icase);
const std::regex SPEAK_TAG(R"(\[SPEAK\])", std::regex::icase);
const std::regex SILENT_TAG(R"(\[SILENT\])", std::regex::icase);
const std::regex END_DIALOG_TAG(R"(\[END_DIALOG\])", std::regex::icase);
const std::regex PARA_SEP(R"(\n\s*\n)");
const std::regex TTY_PREFIX(R"(^\[TTY:(/dev/pts/\d+)\]([\s\S]*)$)");
const std::regex SLASH_FORGET(R"(^/forget(?:\s+(?:--)?(local|shared))?\s+(\d+|all)$)");
const std::regex SLASH_FORGET_GAME(R"(^/forget_game(?:\s+(?:--)?(local|shared))?\s+(\S+)\s+(\d+|all)$)");
const std::regex SLASH_COMPACT_DB(R"(^/compact_db(?:\s+(?:--)?(local|shared))?$)");
const std::regex SLASH_CLEAR_MEM(R"(^/clear_memory\s+(?:--)?(local|shared)(?:\s+(facts|messages|events|game|all))?$)");
} // namespace re_cache

struct SpawnedPipe {
  pid_t pid = -1;
  int fd = -1;

  bool valid() const { return pid > 0 && fd >= 0; }

  void terminate_and_close() {
    if (fd >= 0) {
      ::close(fd);
      fd = -1;
    }
    if (pid > 0) {
      ::kill(pid, SIGTERM);
      int status = 0;
      for (int i = 0; i < 15; ++i) {
        pid_t r = ::waitpid(pid, &status, WNOHANG);
        if (r == pid || r < 0) {
          pid = -1;
          return;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
      }
      ::kill(pid, SIGKILL);
      while (::waitpid(pid, &status, 0) < 0 && errno == EINTR) {
      }
      pid = -1;
    }
  }
};

SpawnedPipe spawn_pipe_read(const std::vector<std::string> &args) {
  int pfd[2];
  if (pipe(pfd) != 0)
    return {};
  pid_t pid = fork();
  if (pid < 0) {
    close(pfd[0]);
    close(pfd[1]);
    return {};
  }
  if (pid == 0) {
    dup2(pfd[1], STDOUT_FILENO);
    int devnull = open("/dev/null", O_WRONLY);
    if (devnull >= 0) {
      dup2(devnull, STDERR_FILENO);
      close(devnull);
    }
    close(pfd[0]);
    close(pfd[1]);
    std::vector<char *> argv;
    argv.reserve(args.size() + 1);
    for (const auto &a : args)
      argv.push_back(const_cast<char *>(a.c_str()));
    argv.push_back(nullptr);
    execvp(argv[0], argv.data());
    _exit(127);
  }
  close(pfd[1]);
  return {pid, pfd[0]};
}

SpawnedPipe spawn_pipe_write(const std::vector<std::string> &args) {
  int pfd[2];
  if (pipe(pfd) != 0)
    return {};
  pid_t pid = fork();
  if (pid < 0) {
    close(pfd[0]);
    close(pfd[1]);
    return {};
  }
  if (pid == 0) {
    dup2(pfd[0], STDIN_FILENO);
    int devnull = open("/dev/null", O_WRONLY);
    if (devnull >= 0) {
      dup2(devnull, STDOUT_FILENO);
      dup2(devnull, STDERR_FILENO);
      close(devnull);
    }
    close(pfd[0]);
    close(pfd[1]);
    std::vector<char *> argv;
    argv.reserve(args.size() + 1);
    for (const auto &a : args)
      argv.push_back(const_cast<char *>(a.c_str()));
    argv.push_back(nullptr);
    execvp(argv[0], argv.data());
    _exit(127);
  }
  close(pfd[0]);
  return {pid, pfd[1]};
}

std::string base64_encode(const std::vector<uint8_t> &data) {
  static const char *tbl =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  out.reserve(((data.size() + 2) / 3) * 4);
  int val = 0, valb = -6;
  for (uint8_t c : data) {
    val = (val << 8) + c;
    valb += 8;
    while (valb >= 0) {
      out.push_back(tbl[(val >> valb) & 0x3F]);
      valb -= 6;
    }
  }
  if (valb > -6)
    out.push_back(tbl[((val << 8) >> (valb + 8)) & 0x3F]);
  while (out.size() % 4)
    out.push_back('=');
  return out;
}

std::vector<uint8_t> base64_decode(const std::string &in) {
  static const std::vector<int> T = []() {
    std::vector<int> t(256, -1);
    const std::string chars =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    for (int i = 0; i < 64; ++i)
      t[static_cast<unsigned char>(chars[i])] = i;
    return t;
  }();

  std::vector<uint8_t> out;
  out.reserve((in.size() * 3) / 4);
  int val = 0, valb = -8;
  for (unsigned char c : in) {
    if (T[c] == -1) {
      if (c == '=')
        break;
      continue;
    }
    val = (val << 6) + T[c];
    valb += 6;
    if (valb >= 0) {
      out.push_back(static_cast<uint8_t>((val >> valb) & 0xFF));
      valb -= 8;
    }
  }
  return out;
}

std::string trim_str(const std::string &s) { return nitra::trim_copy(s); }

std::string utf8_truncate(const std::string &s, size_t max_bytes) {
  if (s.size() <= max_bytes)
    return s;
  size_t len = max_bytes;
  while (len > 0 && (static_cast<unsigned char>(s[len]) & 0xC0) == 0x80) {
    --len;
  }
  return s.substr(0, len);
}

std::string strip_think_blocks(const std::string &s) {
  return trim_str(std::regex_replace(s, re_cache::THINK, ""));
}

std::string escape_sh_single(const std::string &s) {
  std::string out = "'";
  for (char c : s) {
    if (c == '\'')
      out += "'\\''";
    else
      out += c;
  }
  out += "'";
  return out;
}

std::vector<ParsedBridgeCall> parse_bridge_tags(const std::string &text) {
  std::vector<ParsedBridgeCall> calls;
  size_t pos = 0;
  const std::string prefix = "[BRIDGE:";

  while ((pos = text.find(prefix, pos)) != std::string::npos) {
    size_t p = pos + prefix.size();
    size_t bar1 = text.find('|', p);
    if (bar1 == std::string::npos)
      break;

    std::string gid = trim_str(text.substr(p, bar1 - p));
    size_t after_bar1 = bar1 + 1;
    size_t bar2 = text.find('|', after_bar1);
    size_t close_sq = text.find(']', after_bar1);

    if (close_sq != std::string::npos &&
        (bar2 == std::string::npos || close_sq < bar2)) {
      std::string act =
          trim_str(text.substr(after_bar1, close_sq - after_bar1));
      if (!gid.empty() && !act.empty()) {
        calls.push_back({gid, act, json::object(), pos, close_sq + 1});
      }
      pos = close_sq + 1;
      continue;
    }

    if (bar2 == std::string::npos)
      break;

    std::string act = trim_str(text.substr(after_bar1, bar2 - after_bar1));
    size_t jstart = bar2 + 1;
    while (jstart < text.size() &&
           (text[jstart] == ' ' || text[jstart] == '\t' ||
            text[jstart] == '\r' || text[jstart] == '\n')) {
      ++jstart;
    }

    if (jstart < text.size() && text[jstart] == '{') {
      int depth = 0;
      bool in_str = false;
      bool esc = false;
      size_t jend = jstart;
      for (; jend < text.size(); ++jend) {
        char c = text[jend];
        if (in_str) {
          if (esc) {
            esc = false;
          } else if (c == '\\') {
            esc = true;
          } else if (c == '"') {
            in_str = false;
          }
        } else {
          if (c == '"') {
            in_str = true;
          } else if (c == '{') {
            ++depth;
          } else if (c == '}') {
            --depth;
            if (depth == 0) {
              ++jend;
              break;
            }
          }
        }
      }

      if (depth == 0) {
        size_t end_bracket = jend;
        while (end_bracket < text.size() &&
               (text[end_bracket] == ' ' || text[end_bracket] == '\t' ||
                text[end_bracket] == '\r' || text[end_bracket] == '\n')) {
          ++end_bracket;
        }
        if (end_bracket < text.size() && text[end_bracket] == ']') {
          std::string json_raw = text.substr(jstart, jend - jstart);
          json parsed = json::parse(json_raw, nullptr, false);
          if (parsed.is_discarded() || !parsed.is_object())
            parsed = json::object();
          if (!gid.empty() && !act.empty()) {
            calls.push_back(
                {gid, act, std::move(parsed), pos, end_bracket + 1});
          }
          pos = end_bracket + 1;
          continue;
        }
      }
    }

    pos += prefix.size();
  }
  return calls;
}

std::string strip_bridge_tags(const std::string &text) {
  auto calls = parse_bridge_tags(text);
  if (calls.empty())
    return text;
  std::string out;
  size_t last = 0;
  for (const auto &c : calls) {
    if (c.start_pos >= last) {
      out.append(text, last, c.start_pos - last);
      last = c.end_pos;
    }
  }
  if (last < text.size())
    out.append(text, last, text.size() - last);
  return out;
}

std::string run_cmd(const std::string &cmd, int *exit_code = nullptr) {
  std::string full_cmd = cmd + " 2>&1";
  FILE *pipe = popen(full_cmd.c_str(), "r");
  if (!pipe) {
    if (exit_code)
      *exit_code = -1;
    return "";
  }
  char buffer[4096];
  std::string result;
  while (fgets(buffer, sizeof(buffer), pipe) != nullptr) {
    result += buffer;
  }
  int status = pclose(pipe);
  if (exit_code) {
    if (WIFEXITED(status))
      *exit_code = WEXITSTATUS(status);
    else
      *exit_code = -1;
  }
  return trim_str(result);
}

bool has_binary(const std::string &name) {
  static std::mutex cache_mtx;
  static std::unordered_map<std::string, bool> cache;
  {
    std::lock_guard<std::mutex> lock(cache_mtx);
    auto it = cache.find(name);
    if (it != cache.end())
      return it->second;
  }
  std::string check =
      "command -v " + escape_sh_single(name) + " >/dev/null 2>&1";
  bool found = (std::system(check.c_str()) == 0);
  std::lock_guard<std::mutex> lock(cache_mtx);
  cache[name] = found;
  return found;
}

void hud_notify(const std::string &hud_path, const std::string &kind,
                const std::string &key_label, const std::string &desc) {
  try {
    auto seq = std::chrono::duration_cast<std::chrono::nanoseconds>(
                   std::chrono::system_clock::now().time_since_epoch())
                   .count();
    std::ofstream f(hud_path, std::ios::trunc);
    if (f.is_open()) {
      f << seq << "|" << kind << "|" << key_label << "|" << desc << "\n";
    }
  } catch (...) {
  }
}

std::string capture_screen_base64() {
  std::string cmd = has_binary("magick")
                        ? "grim -t jpeg -q 75 - | magick - -resize 1280x720\\> "
                          "-quality 70 jpeg:- 2>/dev/null"
                        : "grim -t jpeg -q 55 - 2>/dev/null";

  FILE *pipe = popen(cmd.c_str(), "r");
  if (!pipe)
    return "";
  std::vector<uint8_t> buf;
  uint8_t chunk[8192];
  size_t n;
  while ((n = fread(chunk, 1, sizeof(chunk), pipe)) > 0) {
    buf.insert(buf.end(), chunk, chunk + n);
  }
  int status = pclose(pipe);
  if (status == 0 && !buf.empty()) {
    return base64_encode(buf);
  }
  return "";
}

std::string read_audio_base64(const std::string &filepath) {
  try {
    if (!fs::exists(filepath) || fs::file_size(filepath) <= 1000)
      return "";
    std::ifstream f(filepath, std::ios::binary);
    std::vector<uint8_t> buf((std::istreambuf_iterator<char>(f)),
                             std::istreambuf_iterator<char>());
    return base64_encode(buf);
  } catch (...) {
    return "";
  }
}

void speak_text_sync(const std::string &text,
                     const nitra::PersonaConfig &persona) {
  if (!has_binary("edge-tts") || !has_binary("mpv")) {
    int ms = std::min(3500, std::max(1000, static_cast<int>(text.size() * 18)));
    std::this_thread::sleep_for(std::chrono::milliseconds(ms));
    return;
  }

  std::string clean;
  for (char c : text) {
    if (c != '`' && c != '*' && c != '#' && c != '[' && c != ']')
      clean += c;
  }
  clean = trim_str(clean);
  if (clean.empty())
    return;

  std::string voice = nitra::pick_tts_voice(clean, persona);
  std::string rate = persona.tts_rate.empty() ? "+8%" : persona.tts_rate;
  std::string cmd = "edge-tts --voice " + escape_sh_single(voice) +
                    " --rate=" + escape_sh_single(rate) + " --text " +
                    escape_sh_single(clean) +
                    " --write-media - 2>/dev/null | mpv --no-video "
                    "--no-terminal - >/dev/null 2>&1";
  std::system(cmd.c_str());
}

size_t curl_write_cb(char *ptr, size_t size, size_t nmemb, void *userdata) {
  auto *str = static_cast<std::string *>(userdata);
  str->append(ptr, size * nmemb);
  return size * nmemb;
}

std::pair<std::string, long>
http_request(const std::string &url, const std::string &method,
             const std::vector<std::string> &headers,
             const std::string &body = "", long timeout_sec = 50L) {
  CURL *curl = curl_easy_init();
  if (!curl)
    return {"", 0};

  std::string response;
  long http_code = 0;
  struct curl_slist *hdr_list = nullptr;
  for (const auto &h : headers) {
    hdr_list = curl_slist_append(hdr_list, h.c_str());
  }

  curl_easy_setopt(curl, CURLOPT_URL, url.c_str());
  curl_easy_setopt(curl, CURLOPT_HTTPHEADER, hdr_list);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, curl_write_cb);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response);
  curl_easy_setopt(curl, CURLOPT_IPRESOLVE, CURL_IPRESOLVE_V4);
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 6L);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, timeout_sec);

  if (method == "POST") {
    curl_easy_setopt(curl, CURLOPT_POST, 1L);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDS, body.c_str());
    curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE,
                     static_cast<long>(body.size()));
  }

  CURLcode res = curl_easy_perform(curl);
  if (res == CURLE_OK) {
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &http_code);
  }

  curl_slist_free_all(hdr_list);
  curl_easy_cleanup(curl);
  return {response, http_code};
}

// ============================================================================
// Универсальная прослойка для игровых и внешних мостов (WebSocket 127.0.0.1)
// ============================================================================
struct BridgeActionSpec {
  std::string name;
  std::string description;
  std::string params_hint;
};

struct BridgeState {
  std::string game_id;
  std::string version;
  std::vector<BridgeActionSpec> actions;
  json last_state = json::object();
  std::string last_action_feedback;
  std::deque<std::string> recent_events;
  double last_state_time = 0.0;
};

class BridgeHub;

class BridgeSession : public std::enable_shared_from_this<BridgeSession> {
  websocket::stream<tcp::socket> ws_;
  BridgeHub &hub_;
  beast::flat_buffer read_buf_;
  std::deque<std::string> write_queue_;
  bool writing_ = false;
  std::string game_id_;

public:
  BridgeSession(tcp::socket sock, BridgeHub &hub)
      : ws_(std::move(sock)), hub_(hub) {}

  void start();
  void send_json(const json &j);
  const std::string &game_id() const { return game_id_; }

private:
  void do_read();
  void do_write();
  void handle_packet(const std::string &raw);
};

class BridgeHub {
  asio::io_context &ioc_;
  tcp::acceptor acceptor_;
  std::mutex mtx_;

  std::unordered_map<std::string, std::shared_ptr<BridgeSession>> sessions_;
  std::unordered_map<std::string, BridgeState> states_;
  std::function<void(const std::string &game_id, const std::string &summary)>
      on_urgent_event_;
  std::function<void()> on_bridges_changed_;

  double last_urgent_time_ = 0.0;
  std::atomic<uint64_t> req_seq_{1};

  double now_sec() const {
    using namespace std::chrono;
    return duration<double>(system_clock::now().time_since_epoch()).count();
  }

public:
  BridgeHub(asio::io_context &ioc, uint16_t port)
      : ioc_(ioc),
        acceptor_(ioc,
                  tcp::endpoint(asio::ip::make_address("127.0.0.1"), port)) {
    do_accept();
    std::cout << " BridgeHub WebSocket listening on ws://127.0.0.1:" << port
              << "\n";
  }

  asio::io_context &ioc() { return ioc_; }

  void set_urgent_callback(
      std::function<void(const std::string &, const std::string &)> cb) {
    std::lock_guard<std::mutex> lock(mtx_);
    on_urgent_event_ = std::move(cb);
  }

  void set_bridges_changed_callback(std::function<void()> cb) {
    std::lock_guard<std::mutex> lock(mtx_);
    on_bridges_changed_ = std::move(cb);
  }

  void register_bridge(const std::string &game_id, const std::string &version,
                       std::vector<BridgeActionSpec> actions,
                       std::shared_ptr<BridgeSession> sess) {
    std::function<void()> cb;
    {
      std::lock_guard<std::mutex> lock(mtx_);
      sessions_[game_id] = std::move(sess);
      BridgeState st;
      st.game_id = game_id;
      st.version = version;
      st.actions = std::move(actions);
      st.last_state_time = now_sec();
      states_[game_id] = std::move(st);
      std::cout << " Game bridge connected: " << game_id << " (" << version
                << "), actions: " << states_[game_id].actions.size() << "\n";
      cb = on_bridges_changed_;
    }
    if (cb)
      cb();
  }

  void unregister_bridge(const std::string &game_id,
                         const BridgeSession *raw_ptr) {
    if (game_id.empty())
      return;
    std::function<void()> cb;
    {
      std::lock_guard<std::mutex> lock(mtx_);
      auto it = sessions_.find(game_id);
      if (it != sessions_.end() && it->second.get() == raw_ptr) {
        sessions_.erase(it);
        states_.erase(game_id);
        cb = on_bridges_changed_;
        std::cout << " Game bridge disconnected: " << game_id << "\n";
      }
    }
    if (cb)
      cb();
  }

  void update_state(const std::string &game_id, const json &data) {
    std::lock_guard<std::mutex> lock(mtx_);
    auto it = states_.find(game_id);
    if (it != states_.end()) {
      it->second.last_state = data;
      it->second.last_state_time = now_sec();
    }
  }

  void update_action_result(const std::string &game_id,
                            const std::string &req_id, bool ok,
                            const std::string &detail) {
    std::lock_guard<std::mutex> lock(mtx_);
    auto it = states_.find(game_id);
    if (it != states_.end()) {
      it->second.last_action_feedback =
          (ok ? "[OK] " : "[ERR] ") + req_id + ": " + detail;
    }
  }

  void push_event(const std::string &game_id, bool urgent,
                  const std::string &text) {
    double now = now_sec();
    std::function<void(const std::string &, const std::string &)> cb;
    {
      std::lock_guard<std::mutex> lock(mtx_);
      auto it = states_.find(game_id);
      if (it != states_.end() && !text.empty()) {
        std::time_t t = static_cast<std::time_t>(now);
        std::tm tm_buf{};
        localtime_r(&t, &tm_buf);
        char tbuf[16];
        std::strftime(tbuf, sizeof(tbuf), "%H:%M:%S", &tm_buf);
        it->second.recent_events.push_back(std::string("[") + tbuf + "] " +
                                           text);
        if (it->second.recent_events.size() > 10)
          it->second.recent_events.pop_front();
      }
      if (urgent && on_urgent_event_ && (now - last_urgent_time_) >= 2.0) {
        last_urgent_time_ = now;
        cb = on_urgent_event_;
      }
    }
    if (cb) {
      cb(game_id, text);
    }
  }

  bool has_active_bridges() {
    std::lock_guard<std::mutex> lock(mtx_);
    return !sessions_.empty();
  }

  std::vector<std::string> active_game_ids() {
    std::lock_guard<std::mutex> lock(mtx_);
    std::vector<std::string> ids;
    ids.reserve(sessions_.size());
    for (const auto &[gid, _] : sessions_)
      ids.push_back(gid);
    return ids;
  }

  std::string send_action(const std::string &game_id, const std::string &action,
                          const json &params) {
    std::shared_ptr<BridgeSession> sess;
    {
      std::lock_guard<std::mutex> lock(mtx_);
      auto it = sessions_.find(game_id);
      if (it == sessions_.end())
        return "Error: bridge '" + game_id + "' is not connected.";
      sess = it->second;
    }
    std::string req_id = "req_" + std::to_string(req_seq_.fetch_add(1));
    json pkt = {{"type", "action"},
                {"req_id", req_id},
                {"action", action},
                {"params", params.is_object() ? params : json::object()}};
    sess->send_json(pkt);
    return "Action '" + action + "' sent to " + game_id + " (" + req_id +
           ").";
  }

  void broadcast_speech(const std::string &text) {
    std::vector<std::shared_ptr<BridgeSession>> targets;
    {
      std::lock_guard<std::mutex> lock(mtx_);
      for (const auto &[_, s] : sessions_)
        targets.push_back(s);
    }
    if (targets.empty())
      return;
    json pkt = {{"type", "say"}, {"text", text}};
    for (auto &s : targets)
      s->send_json(pkt);
  }

  std::string build_context_block() {
    std::lock_guard<std::mutex> lock(mtx_);
    if (states_.empty())
      return "";

    std::ostringstream ss;
    ss << "\nACTIVE GAME BRIDGES (avatar control):\n";
    for (const auto &[gid, st] : states_) {
      ss << "=== Game: " << gid << " (" << st.version << ") ===\n";
      if (!st.actions.empty()) {
        ss << "Available actions:\n";
        for (const auto &a : st.actions) {
          ss << "  - " << a.name << " (" << a.params_hint
             << "): " << a.description << "\n";
        }
      }
      if (!st.last_state.empty()) {
        ss << "Current state: " << utf8_truncate(st.last_state.dump(), 2000)
           << "\n";
      }
      if (!st.last_action_feedback.empty()) {
        ss << "Last action result: " << st.last_action_feedback
           << "\n";
      }
      if (!st.recent_events.empty()) {
        ss << "Recent game events & chat:\n";
        for (const auto &ev : st.recent_events) {
          ss << "  " << ev << "\n";
        }
      }
    }
    return ss.str();
  }

private:
  void do_accept() {
    acceptor_.async_accept([this](beast::error_code ec, tcp::socket socket) {
      if (!ec) {
        std::make_shared<BridgeSession>(std::move(socket), *this)->start();
      }
      do_accept();
    });
  }
};

inline void BridgeSession::start() {
  ws_.text(true);
  ws_.async_accept([self = shared_from_this()](beast::error_code ec) {
    if (!ec)
      self->do_read();
  });
}

inline void BridgeSession::send_json(const json &j) {
  std::string payload = j.dump(-1, ' ', false, json::error_handler_t::replace);
  asio::post(hub_.ioc(),
             [self = shared_from_this(), msg = std::move(payload)]() mutable {
               if (self->write_queue_.size() > 64)
                 self->write_queue_.pop_front();
               self->write_queue_.push_back(std::move(msg));
               if (!self->writing_)
                 self->do_write();
             });
}

inline void BridgeSession::do_write() {
  if (write_queue_.empty()) {
    writing_ = false;
    return;
  }
  writing_ = true;
  ws_.async_write(
      asio::buffer(write_queue_.front()),
      [self = shared_from_this()](beast::error_code ec, std::size_t) {
        if (ec) {
          self->hub_.unregister_bridge(self->game_id_, self.get());
          return;
        }
        self->write_queue_.pop_front();
        self->do_write();
      });
}

inline void BridgeSession::do_read() {
  ws_.async_read(read_buf_, [self = shared_from_this()](beast::error_code ec,
                                                        std::size_t) {
    if (ec) {
      self->hub_.unregister_bridge(self->game_id_, self.get());
      return;
    }
    std::string raw = beast::buffers_to_string(self->read_buf_.data());
    self->read_buf_.consume(self->read_buf_.size());
    self->handle_packet(raw);
    self->do_read();
  });
}

inline void BridgeSession::handle_packet(const std::string &raw) {
  auto j = json::parse(raw, nullptr, false);
  if (!j.is_object())
    return;

  std::string type = j.value("type", "");
  if (type == "hello") {
    game_id_ = trim_str(j.value("game_id", "unknown"));
    std::string ver = j.value("version", "0.0");
    std::vector<BridgeActionSpec> specs;
    if (j.contains("actions") && j["actions"].is_array()) {
      for (const auto &a : j["actions"]) {
        specs.push_back({a.value("name", ""), a.value("description", ""),
                         a.value("params", "{}")});
      }
    }
    hub_.register_bridge(game_id_, ver, std::move(specs), shared_from_this());
    send_json({{"type", "hello_ack"}, {"status", "ready"}});
  } else if (type == "state" && !game_id_.empty()) {
    if (j.contains("data"))
      hub_.update_state(game_id_, j["data"]);
  } else if (type == "event" && !game_id_.empty()) {
    hub_.push_event(game_id_, j.value("urgent", false), j.value("text", ""));
  } else if (type == "action_result" && !game_id_.empty()) {
    hub_.update_action_result(game_id_, j.value("req_id", ""),
                              j.value("ok", true), j.value("detail", ""));
  }
}

// ============================================================================
// Основной демон NitraAgent
// ============================================================================
class NitraAgent {
private:
  asio::io_context &ioc_;
  BridgeHub &bridge_hub_;
  asio::steady_timer watch_timer_;
  asio::steady_timer response_timer_;

  fs::path home_dir_;
  fs::path data_dir_;
  fs::path db_path_;
  fs::path env_path_;
  fs::path tools_path_;
  fs::path fish_history_path_;

  sqlite3 *db_ = nullptr;
  std::mutex db_mtx_;
  std::mutex model_mtx_;
  std::mutex keys_mtx_;
  std::mutex cfg_mtx_;
  std::mutex ai_state_mtx_;

  std::atomic<int> active_delegates_{0};
  uint64_t ai_seq_ = 0;
  uint64_t ai_event_seq_ = 0;
  std::string ai_state_ = "idle";
  std::string ai_detail_;
  std::string ai_model_;
  std::string ai_event_;
  std::string ai_event_detail_;
  bool ai_proactive_ = false;

  nitra::ConfigBundle cfg_;
  fs::file_time_type providers_mtime_{};
  bool providers_mtime_set_ = false;
  fs::file_time_type env_mtime_{};
  bool env_mtime_set_ = false;
  bool env_existed_ = false;
  fs::file_time_type ai_mode_mtime_{};
  bool ai_mode_mtime_set_ = false;
  bool is_power_saver_ = false;

  bool is_ac_ = true;
  bool is_online_ = false;
  bool is_gaming_ = false;
  bool is_building_ = false;
  bool user_is_typing_ = false;
  bool net_check_in_flight_ = false;

  std::atomic<bool> in_live_dialog_{false};
  std::atomic<bool> is_generating_{false};
  std::atomic<bool> cloud_paused_{false};
  std::atomic<double> last_proactive_time_{0.0};

  double last_ac_off_time_ = 0.0;
  double last_game_start_time_ = 0.0;
  int last_voice_msg_id_ = 0;
  int msg_insert_counter_ = 0;
  std::string last_tty_;
  std::string pending_bridge_trigger_;

  std::vector<std::string> msg_queue_;
  std::vector<std::string> cloud_models_;
  std::vector<std::string> live_models_;
  ApiKeys api_keys_;

  double now_sec() const {
    using namespace std::chrono;
    return duration<double>(system_clock::now().time_since_epoch()).count();
  }

  std::string format_time(double ts, const char *fmt) const {
    std::time_t t = static_cast<std::time_t>(ts);
    std::tm tm_buf{};
    localtime_r(&t, &tm_buf);
    char buf[64];
    std::strftime(buf, sizeof(buf), fmt, &tm_buf);
    return std::string(buf);
  }

  nitra::ConfigBundle reload_configs(bool force_clear_models = false) {
    nitra::ConfigBundle fresh;
    fresh.persona = nitra::load_persona(data_dir_);
    fresh.providers = nitra::load_providers(data_dir_);
    fresh.daemon = nitra::load_daemon_config(data_dir_);
    fresh.ai_mode = nitra::load_ai_mode(home_dir_, fresh.providers);

    bool providers_changed = force_clear_models;
    std::error_code ec;
    fs::path prov_path = data_dir_ / "providers.json";
    auto cur_mtime = fs::last_write_time(prov_path, ec);
    fs::path mode_path = home_dir_ / ".config/sonara/ai_mode.json";
    std::error_code mec;
    auto cur_mode_mtime = fs::last_write_time(mode_path, mec);
    std::string prev_mode;
    {
      std::lock_guard<std::mutex> lock(cfg_mtx_);
      prev_mode = cfg_.ai_mode.mode;
      if (!ec) {
        if (providers_mtime_set_ && cur_mtime != providers_mtime_) {
          providers_changed = true;
        }
        providers_mtime_ = cur_mtime;
        providers_mtime_set_ = true;
      }
      if (!mec) {
        if (ai_mode_mtime_set_ && cur_mode_mtime != ai_mode_mtime_) {
          std::cout << " [Config] ai_mode.json reloaded -> mode: "
                    << fresh.ai_mode.mode << "\n";
        }
        ai_mode_mtime_ = cur_mode_mtime;
        ai_mode_mtime_set_ = true;
      }
      cfg_ = fresh;
    }

    if (providers_changed) {
      std::lock_guard<std::mutex> lock(model_mtx_);
      cloud_models_.clear();
      live_models_.clear();
      std::cout
          << " [Config] providers.json reloaded -> model cache cleared.\n";
    }
    return fresh;
  }

  nitra::ConfigBundle get_configs() {
    std::lock_guard<std::mutex> lock(cfg_mtx_);
    return cfg_;
  }

  void write_ai_state_file_locked(const std::string &state_path,
                                  const std::vector<std::string> &bridges,
                                  const nitra::PersonaConfig &persona) {
    if (state_path.empty())
      return;
    json payload = {
        {"seq", ++ai_seq_},
        {"ts", now_sec()},
        {"state", ai_state_},
        {"detail", ai_detail_},
        {"model", ai_model_},
        {"proactive", ai_proactive_},
        {"live", in_live_dialog_.load()},
        {"paused", cloud_paused_.load()},
        {"delegating", active_delegates_.load()},
        {"bridges", bridges},
        {"name", persona.name},
        {"badge", persona.badge},
        {"daemon", persona.daemon_name},
        {"event", ai_event_},
        {"event_seq", ai_event_seq_},
        {"event_detail", ai_event_detail_},
    };
    try {
      std::string tmp_path = state_path + ".tmp";
      {
        std::ofstream f(tmp_path, std::ios::trunc);
        if (!f.is_open())
          return;
        f << payload.dump(-1, ' ', false, json::error_handler_t::replace)
          << "\n";
      }
      std::error_code ec;
      fs::rename(tmp_path, state_path, ec);
    } catch (...) {
    }
  }

  void set_ai_state(const std::string &state, const std::string &detail = "",
                    const std::string &model = "",
                    const std::string &event = "",
                    const std::string &event_detail = "",
                    int proactive_override = -1) {
    auto cfg = get_configs();
    auto bridges = bridge_hub_.active_game_ids();
    std::lock_guard<std::mutex> lock(ai_state_mtx_);
    ai_state_ = state;
    ai_detail_ = utf8_truncate(detail, 80);
    if (!model.empty())
      ai_model_ = model;
    if (proactive_override >= 0)
      ai_proactive_ = (proactive_override != 0);
    if (!event.empty()) {
      ai_event_ = event;
      ai_event_detail_ = utf8_truncate(event_detail, 80);
      ++ai_event_seq_;
    }
    write_ai_state_file_locked(cfg.daemon.state_path, bridges, cfg.persona);
  }

  void emit_ai_event(const std::string &event,
                     const std::string &event_detail = "") {
    auto cfg = get_configs();
    auto bridges = bridge_hub_.active_game_ids();
    std::lock_guard<std::mutex> lock(ai_state_mtx_);
    ai_event_ = event;
    ai_event_detail_ = utf8_truncate(event_detail, 80);
    ++ai_event_seq_;
    write_ai_state_file_locked(cfg.daemon.state_path, bridges, cfg.persona);
  }

  void set_ai_model(const std::string &model) {
    auto cfg = get_configs();
    auto bridges = bridge_hub_.active_game_ids();
    std::lock_guard<std::mutex> lock(ai_state_mtx_);
    if (ai_model_ == model)
      return;
    ai_model_ = model;
    write_ai_state_file_locked(cfg.daemon.state_path, bridges, cfg.persona);
  }

  void publish_ai_state() {
    auto cfg = get_configs();
    auto bridges = bridge_hub_.active_game_ids();
    std::lock_guard<std::mutex> lock(ai_state_mtx_);
    write_ai_state_file_locked(cfg.daemon.state_path, bridges, cfg.persona);
  }

  std::string baseline_ai_state() const {
    if (cloud_paused_.load())
      return "paused";
    if (in_live_dialog_.load())
      return "listening";
    return "idle";
  }

  ApiKeys reload_api_keys(const nitra::ProvidersConfig &prov) {
    ApiKeys keys;
    keys.antigravity_model = prov.deep_model;

    auto clean_quotes = [](std::string s) {
      s = trim_str(s);
      while (!s.empty() && (s.front() == '"' || s.front() == '\''))
        s.erase(s.begin());
      while (!s.empty() && (s.back() == '"' || s.back() == '\''))
        s.pop_back();
      return trim_str(s);
    };

    std::error_code ec;
    bool exists_now = fs::is_regular_file(env_path_, ec);
    fs::file_time_type cur_mtime{};
    if (exists_now) {
      cur_mtime = fs::last_write_time(env_path_, ec);
      std::ifstream f(env_path_);
      std::string line;
      while (std::getline(f, line)) {
        line = trim_str(line);
        if (line.empty() || line.front() == '#') continue;
        if (line.rfind("export ", 0) == 0) line = trim_str(line.substr(7));
        auto eq = line.find('=');
        if (eq == std::string::npos || eq == 0) continue;
        std::string k = trim_str(line.substr(0, eq));
        std::string v = clean_quotes(line.substr(eq + 1));
        if (!k.empty()) keys.env_map[k] = v;
      }
    }

    auto collect_keys = [&](const std::vector<std::string> &base_names) {
      std::vector<std::string> out;
      auto push_unique = [&](const std::string &v) {
        if (!v.empty() && std::find(out.begin(), out.end(), v) == out.end()) {
          out.push_back(v);
        }
      };
      for (const auto &bn : base_names) {
        auto it = keys.env_map.find(bn);
        if (it != keys.env_map.end()) push_unique(it->second);
        std::string pref = bn + "_";
        std::vector<std::string> extra_names;
        for (const auto &[ek, ev] : keys.env_map) {
          if (ek.rfind(pref, 0) == 0 && !ev.empty()) extra_names.push_back(ek);
        }
        std::sort(extra_names.begin(), extra_names.end());
        for (const auto &en : extra_names) push_unique(keys.env_map[en]);
      }
      return out;
    };

    keys.google_keys = collect_keys(prov.google_key_names);
    keys.nvidia_keys = collect_keys(prov.nvidia_key_names);
    keys.openrouter_keys = collect_keys(prov.openrouter_key_names);

    if (!keys.google_keys.empty()) keys.google = keys.google_keys.front();
    if (!keys.nvidia_keys.empty()) keys.nvidia = keys.nvidia_keys.front();
    if (!keys.openrouter_keys.empty()) keys.openrouter = keys.openrouter_keys.front();

    if (auto it = keys.env_map.find("ANTIGRAVITY_MODEL"); it != keys.env_map.end()) {
      keys.antigravity_model = it->second;
    } else if (auto it2 = keys.env_map.find("DEEP_MODEL"); it2 != keys.env_map.end() && !it2->second.empty()) {
      keys.antigravity_model = it2->second;
    }

    bool env_changed = false;
    {
      std::lock_guard<std::mutex> lock(keys_mtx_);
      if (env_mtime_set_) {
        if (exists_now != env_existed_ || (exists_now && cur_mtime != env_mtime_)) {
          env_changed = true;
        }
      }
      env_existed_ = exists_now;
      if (exists_now) env_mtime_ = cur_mtime;
      env_mtime_set_ = true;
      api_keys_ = keys;
    }

    if (env_changed) {
      std::lock_guard<std::mutex> lock(model_mtx_);
      cloud_models_.clear();
      live_models_.clear();
      std::cout << " [Config] .env reloaded -> model cache cleared (keys: "
                << "nvidia=" << keys.nvidia_keys.size()
                << ", google=" << keys.google_keys.size()
                << ", openrouter=" << keys.openrouter_keys.size() << ").\n";
    }
    return keys;
  }

  void prune_old_messages_locked(int max_msgs) {
    if (!db_)
      return;
    sqlite3_stmt *stmt = nullptr;
    int total = 0;
    if (sqlite3_prepare_v2(db_, "SELECT COUNT(*) FROM messages;", -1, &stmt,
                           nullptr) == SQLITE_OK) {
      if (sqlite3_step(stmt) == SQLITE_ROW)
        total = sqlite3_column_int(stmt, 0);
      sqlite3_finalize(stmt);
    }
    if (total <= max_msgs)
      return;

    int excess = total - max_msgs;
    if (sqlite3_prepare_v2(
            db_,
            "DELETE FROM messages WHERE id IN "
            "  (SELECT id FROM messages ORDER BY id ASC LIMIT ?);",
            -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_int(stmt, 1, excess);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
  }

  void ensure_scope_column_locked(const char *table) {
    if (!db_) return;
    bool has_scope = false;
    sqlite3_stmt *stmt = nullptr;
    std::string pragma = std::string("PRAGMA table_info(") + table + ");";
    if (sqlite3_prepare_v2(db_, pragma.c_str(), -1, &stmt, nullptr) == SQLITE_OK) {
      while (sqlite3_step(stmt) == SQLITE_ROW) {
        const char *cname = reinterpret_cast<const char *>(sqlite3_column_text(stmt, 1));
        if (cname && std::string(cname) == "scope") {
          has_scope = true;
          break;
        }
      }
      sqlite3_finalize(stmt);
    }
    if (!has_scope) {
      std::string sql = std::string("ALTER TABLE ") + table +
                        " ADD COLUMN scope TEXT DEFAULT 'shared';";
      sqlite3_exec(db_, sql.c_str(), nullptr, nullptr, nullptr);
    }
  }

  std::string current_write_scope(const nitra::AiModeConfig &am) const {
    if (am.mode == "private" || am.mode == "offline" || cloud_paused_.load()) {
      return "local";
    }
    return "shared";
  }

  bool is_generation_blocked(const nitra::AiModeConfig &am) const {
    return cloud_paused_.load() && am.mode == "cloud_only";
  }

  void compact_facts_locked() {
    if (!db_) return;
    sqlite3_stmt *stmt = nullptr;
    int cnt = 0, max_id = 0;
    if (sqlite3_prepare_v2(db_,
                           "SELECT COUNT(*), COALESCE(MAX(id), 0) FROM facts;",
                           -1, &stmt, nullptr) == SQLITE_OK) {
      if (sqlite3_step(stmt) == SQLITE_ROW) {
        cnt = sqlite3_column_int(stmt, 0);
        max_id = sqlite3_column_int(stmt, 1);
      }
      sqlite3_finalize(stmt);
    }
    if (cnt == max_id) return;

    sqlite3_exec(
        db_,
        "BEGIN IMMEDIATE;"
        "CREATE TEMP TABLE _tmp_facts AS "
        "  SELECT content, time, COALESCE(scope, 'shared') AS scope FROM facts ORDER BY id ASC;"
        "DELETE FROM facts;"
        "DELETE FROM sqlite_sequence WHERE name = 'facts';"
        "INSERT INTO facts (content, time, scope) SELECT content, time, scope FROM _tmp_facts;"
        "DROP TABLE _tmp_facts;"
        "COMMIT;",
        nullptr, nullptr, nullptr);
  }

  void compact_game_memory_locked() {
    if (!db_)
      return;
    std::vector<std::string> games;
    sqlite3_stmt *stmt = nullptr;
    if (sqlite3_prepare_v2(db_, "SELECT DISTINCT game_id FROM game_memory;", -1,
                           &stmt, nullptr) == SQLITE_OK) {
      while (sqlite3_step(stmt) == SQLITE_ROW) {
        const char *g =
            reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
        if (g)
          games.emplace_back(g);
      }
      sqlite3_finalize(stmt);
    }

    for (const auto &gid : games) {
      int cnt = 0, max_idx = 0, min_idx = 0;
      if (sqlite3_prepare_v2(
              db_,
              "SELECT COUNT(*), COALESCE(MAX(idx), 0), COALESCE(MIN(idx), 0) "
              "FROM game_memory WHERE game_id = ?;",
              -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
        if (sqlite3_step(stmt) == SQLITE_ROW) {
          cnt = sqlite3_column_int(stmt, 0);
          max_idx = sqlite3_column_int(stmt, 1);
          min_idx = sqlite3_column_int(stmt, 2);
        }
        sqlite3_finalize(stmt);
      }
      if (cnt == 0 || (min_idx == 1 && cnt == max_idx))
        continue;

      std::vector<int> row_ids;
      if (sqlite3_prepare_v2(db_,
                             "SELECT id FROM game_memory WHERE game_id = ? "
                             "ORDER BY idx ASC, id ASC;",
                             -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
        while (sqlite3_step(stmt) == SQLITE_ROW)
          row_ids.push_back(sqlite3_column_int(stmt, 0));
        sqlite3_finalize(stmt);
      }

      sqlite3_exec(db_, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr);
      int seq = 1;
      for (int rid : row_ids) {
        if (sqlite3_prepare_v2(db_,
                               "UPDATE game_memory SET idx = ? WHERE id = ?;",
                               -1, &stmt, nullptr) == SQLITE_OK) {
          sqlite3_bind_int(stmt, 1, seq++);
          sqlite3_bind_int(stmt, 2, rid);
          sqlite3_step(stmt);
          sqlite3_finalize(stmt);
        }
      }
      sqlite3_exec(db_, "COMMIT;", nullptr, nullptr, nullptr);
    }
  }

  void init_db(const nitra::ConfigBundle &cfg) {
    fs::create_directories(db_path_.parent_path());
    if (sqlite3_open(db_path_.c_str(), &db_) != SQLITE_OK) {
      std::cerr << "Failed to open DB: " << sqlite3_errmsg(db_) << "\n";
      return;
    }

    std::lock_guard<std::mutex> lock(db_mtx_);
    sqlite3_exec(
        db_,
        "PRAGMA journal_mode=WAL;"
        "PRAGMA synchronous=NORMAL;"
        "CREATE TABLE IF NOT EXISTS events ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT, time REAL, "
        "  details TEXT, scope TEXT DEFAULT 'shared');"
        "CREATE TABLE IF NOT EXISTS messages ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT, role TEXT, content TEXT, "
        "  time REAL, scope TEXT DEFAULT 'shared');"
        "CREATE TABLE IF NOT EXISTS facts ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT, content TEXT UNIQUE, "
        "  time REAL, scope TEXT DEFAULT 'shared');"
        "CREATE TABLE IF NOT EXISTS game_memory ("
        "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
        "  game_id TEXT NOT NULL,"
        "  idx INTEGER NOT NULL,"
        "  category TEXT DEFAULT 'general',"
        "  content TEXT NOT NULL,"
        "  time REAL,"
        "  scope TEXT DEFAULT 'shared',"
        "  UNIQUE(game_id, content));"
        "CREATE INDEX IF NOT EXISTS idx_game_memory_lookup "
        "  ON game_memory(game_id, idx);",
        nullptr, nullptr, nullptr);

    ensure_scope_column_locked("events");
    ensure_scope_column_locked("messages");
    ensure_scope_column_locked("facts");
    ensure_scope_column_locked("game_memory");

    compact_facts_locked();
    compact_game_memory_locked();
    prune_old_messages_locked(cfg.daemon.max_dynamic_messages);
  }

  double get_last_interaction_time() {
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_)
      return now_sec();
    sqlite3_stmt *stmt = nullptr;
    double res = 0.0;
    if (sqlite3_prepare_v2(db_, "SELECT MAX(time) FROM messages;", -1, &stmt,
                           nullptr) == SQLITE_OK) {
      if (sqlite3_step(stmt) == SQLITE_ROW &&
          sqlite3_column_type(stmt, 0) != SQLITE_NULL) {
        res = sqlite3_column_double(stmt, 0);
      }
      sqlite3_finalize(stmt);
    }
    return res > 0.0 ? res : now_sec();
  }

  bool read_ac_online() {
    bool has_battery = false;
    try {
      for (const auto &entry :
           fs::directory_iterator("/sys/class/power_supply")) {
        std::string name = entry.path().filename().string();
        if (name.rfind("BAT", 0) == 0)
          has_battery = true;
        if (name.rfind("A", 0) == 0) {
          std::ifstream f(entry.path() / "online");
          char c = '0';
          if (f >> c && c == '1')
            return true;
        }
      }
    } catch (...) {
    }
    return !has_battery;
  }

  std::pair<int, std::string> get_battery_info() {
    int cap = 100;
    std::string status = "AC";
    try {
      for (const auto &entry :
           fs::directory_iterator("/sys/class/power_supply")) {
        std::string name = entry.path().filename().string();
        if (name.rfind("BAT", 0) == 0) {
          std::ifstream fc(entry.path() / "capacity");
          std::ifstream fs_st(entry.path() / "status");
          fc >> cap;
          std::getline(fs_st, status);
          status = trim_str(status);
          break;
        }
      }
    } catch (...) {
    }
    return {cap, status};
  }

  void async_check_internet(std::function<void(bool)> cb) {
    if (net_check_in_flight_)
      return;
    net_check_in_flight_ = true;

    auto sock = std::make_shared<tcp::socket>(ioc_);
    auto timer = std::make_shared<asio::steady_timer>(ioc_);
    auto done = std::make_shared<std::atomic<bool>>(false);

    auto finish = [this, sock, timer, done,
                   cb = std::move(cb)](bool online) mutable {
      if (done->exchange(true))
        return;
      timer->cancel();
      boost::system::error_code ignored;
      sock->close(ignored);
      net_check_in_flight_ = false;
      cb(online);
    };

    timer->expires_after(std::chrono::milliseconds(1500));
    timer->async_wait([finish](const boost::system::error_code &ec) mutable {
      if (!ec)
        finish(false);
    });

    tcp::endpoint ep(asio::ip::make_address("1.1.1.1"), 443);
    sock->async_connect(
        ep,
        [finish](const boost::system::error_code &ec) mutable { finish(!ec); });
  }

  std::pair<bool, bool>
  check_active_processes(const nitra::DaemonConfig &dcfg) {
    bool gaming = false, building = false;
    try {
      for (const auto &entry : fs::directory_iterator("/proc")) {
        if (!entry.is_directory())
          continue;
        std::string pid_str = entry.path().filename().string();
        if (pid_str.empty() ||
            !std::all_of(pid_str.begin(), pid_str.end(), ::isdigit))
          continue;

        std::ifstream comm_f(entry.path() / "comm");
        std::string pname;
        if (std::getline(comm_f, pname)) {
          std::transform(pname.begin(), pname.end(), pname.begin(), ::tolower);
          for (const auto &g : dcfg.game_processes) {
            if (pname.find(g) != std::string::npos)
              gaming = true;
          }
          for (const auto &b : dcfg.build_processes) {
            if (pname.find(b) != std::string::npos)
              building = true;
          }
          if (gaming && building)
            break;
        }
      }
    } catch (...) {
    }
    return {gaming, building};
  }

  std::string get_bar_telemetry() {
    std::vector<std::string> info;
    try {
      std::string ws_raw = run_cmd("hyprctl workspaces -j");
      std::string aw_raw = run_cmd("hyprctl activeworkspace -j");
      std::string win_raw = run_cmd("hyprctl activewindow -j");
      std::string clients_raw = run_cmd("hyprctl clients -j");

      int active_ws = -1;
      if (!aw_raw.empty()) {
        auto j_aw = json::parse(aw_raw, nullptr, false);
        if (!j_aw.is_discarded())
          active_ws = j_aw.value("id", -1);
      }

      std::vector<std::pair<int, int>> ws_items;
      if (!ws_raw.empty()) {
        auto j_ws = json::parse(ws_raw, nullptr, false);
        if (j_ws.is_array()) {
          for (const auto &w : j_ws) {
            ws_items.push_back({w.value("id", 0), w.value("windows", 0)});
          }
          std::sort(ws_items.begin(), ws_items.end());
        }
      }

      std::ostringstream ws_ss;
      for (const auto &[wid, wins] : ws_items) {
        if (wid == active_ws)
          ws_ss << "[" << wid << ":" << wins << "] ";
        else
          ws_ss << wid << ":" << wins << " ";
      }

      std::string win_app = "Desktop (empty)";
      std::string win_title;
      if (!win_raw.empty()) {
        auto j_win = json::parse(win_raw, nullptr, false);
        if (j_win.is_object()) {
          win_app = j_win.value("class", "");
          if (win_app.empty())
            win_app = j_win.value("initialClass", "Desktop (empty)");
          win_title = utf8_truncate(j_win.value("title", ""), 70);
        }
      }
      info.push_back("Workspaces (id:windows): " + trim_str(ws_ss.str()) +
                     " | Focused: " + win_app + " ('" + win_title +
                     "')");

      if (!clients_raw.empty()) {
        auto j_cl = json::parse(clients_raw, nullptr, false);
        if (j_cl.is_array()) {
          std::vector<std::string> open_apps;
          for (const auto &c : j_cl) {
            int ws_id =
                c.contains("workspace") ? c["workspace"].value("id", 0) : 0;
            std::string c_class = c.value("class", "");
            if (c_class.empty())
              c_class = c.value("initialClass", "?");
            std::string c_title = utf8_truncate(c.value("title", ""), 40);
            if (c_class != "?" && !c_class.empty()) {
              open_apps.push_back("[WS " + std::to_string(ws_id) + "] " +
                                  c_class + ": '" + c_title + "'");
            }
            if (open_apps.size() >= 10)
              break;
          }
          if (!open_apps.empty()) {
            std::ostringstream cl_ss;
            for (size_t i = 0; i < open_apps.size(); ++i) {
              if (i > 0)
                cl_ss << " ; ";
              cl_ss << open_apps[i];
            }
            info.push_back("Open windows: " + cl_ss.str());
          }
        }
      }
    } catch (...) {
    }

    std::string bright_pct = "?";
    try {
      for (const auto &entry : fs::directory_iterator("/sys/class/backlight")) {
        std::ifstream fb(entry.path() / "brightness");
        std::ifstream fm(entry.path() / "max_brightness");
        double b = 0, m = 1;
        if ((fb >> b) && (fm >> m) && m > 0) {
          bright_pct =
              std::to_string(static_cast<int>(std::round(b / m * 100.0))) + "%";
          break;
        }
      }
    } catch (...) {
    }

    std::string vol_out = run_cmd("wpctl get-volume @DEFAULT_AUDIO_SINK@");
    std::string mic_out = run_cmd("wpctl get-volume @DEFAULT_AUDIO_SOURCE@");
    auto [bat_cap, bat_stat] = get_battery_info();

    std::string wifi_ssid =
        run_cmd("nmcli -t -f active,ssid dev wifi 2>/dev/null | grep '^yes:' | "
                "cut -d: -f2-");
    if (wifi_ssid.empty())
      wifi_ssid = "no Wi-Fi / wired";

    info.push_back("Brightness: " + bright_pct + " | Wi-Fi: " + wifi_ssid +
                   " | Volume: " + vol_out + " | Mic: " + mic_out +
                   " | Battery: " + std::to_string(bat_cap) + "% (" + bat_stat +
                   ")");

    std::ostringstream out;
    for (size_t i = 0; i < info.size(); ++i) {
      if (i > 0)
        out << "\n";
      out << info[i];
    }
    return out.str();
  }

  void append_to_fish_history(const std::string &cmd) {
    std::string clean = trim_str(cmd);
    if (clean.empty())
      return;
    if (!fs::exists(fish_history_path_.parent_path()))
      return;
    std::string escaped;
    for (char c : clean) {
      if (c == '\\')
        escaped += "\\\\";
      else if (c == '\n')
        escaped += "\\n";
      else
        escaped += c;
    }
    try {
      std::ofstream f(fish_history_path_, std::ios::app);
      f << "- cmd: " << escaped << "\n  when: " << static_cast<long>(now_sec())
        << "\n";
    } catch (...) {
    }
  }

  std::string execute_shell_command(const std::string &cmd,
                                    const nitra::DaemonConfig &dcfg) {
    if (dcfg.forbidden_cmd_re &&
        std::regex_search(cmd, *dcfg.forbidden_cmd_re)) {
      return "Error: command blocked by security policy.";
    }
    append_to_fish_history(cmd);
    int code = 0;
    std::string full_cmd = "export "
                           "PATH=\"$HOME/.local/bin:$HOME/.config/hypr/scripts/"
                           "nitra_tools:$PATH\"; "
                           "cd " +
                           escape_sh_single(home_dir_.string()) +
                           " && timeout 10s bash -c " + escape_sh_single(cmd);
    std::string out = run_cmd(full_cmd, &code);
    if (out.empty()) {
      out = "(Command succeeded, exit code " + std::to_string(code) +
            ", empty output)";
    }
    out = utf8_truncate(out, 10000);
    return out;
  }

  void append_shared_memory_context(std::ostringstream &ctx,
                                    const nitra::ConfigBundle &cfg,
                                    bool for_cloud = true) {
    double now = now_sec();
    bool allow_telemetry =
        !for_cloud ||
        (cfg.ai_mode.mode != "private" && cfg.ai_mode.mode != "offline");

    ctx << "System time: " << format_time(now, "%H:%M:%S, %d.%m.%Y") << ".\n";
    if (allow_telemetry) {
      ctx << "Power: " << (is_ac_ ? "AC" : "battery")
          << ", gaming: " << (is_gaming_ ? "yes" : "no")
          << ", building: " << (is_building_ ? "yes" : "no") << ".\n\n"
          << "LIVE SYSTEM TELEMETRY:\n"
          << get_bar_telemetry() << "\n";
    } else {
      ctx << "Privacy mode: system telemetry and local memory are hidden from cloud.\n";
    }

    std::string bridge_ctx = allow_telemetry ? bridge_hub_.build_context_block() : "";
    auto active_games = allow_telemetry ? bridge_hub_.active_game_ids() : std::vector<std::string>{};

    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_) return;

    const char *facts_sql = for_cloud
        ? "SELECT id, content FROM facts WHERE COALESCE(scope, 'shared') = 'shared' ORDER BY id ASC;"
        : "SELECT id, content FROM facts ORDER BY id ASC;";
    sqlite3_stmt *stmt = nullptr;
    if (sqlite3_prepare_v2(db_, facts_sql, -1, &stmt, nullptr) == SQLITE_OK) {
      ctx << "\nLONG-TERM MEMORY (" << cfg.persona.user_name
          << ", persistent facts):\n";
      while (sqlite3_step(stmt) == SQLITE_ROW) {
        int fid = sqlite3_column_int(stmt, 0);
        const char *txt =
            reinterpret_cast<const char *>(sqlite3_column_text(stmt, 1));
        if (txt) ctx << "• [#" << fid << "] " << txt << "\n";
      }
      sqlite3_finalize(stmt);
    }

    if (allow_telemetry) {
      const char *ev_sql = for_cloud
          ? "SELECT type, time, details FROM (SELECT * FROM events WHERE COALESCE(scope, 'shared') = 'shared' ORDER BY id DESC LIMIT ?) ORDER BY id ASC;"
          : "SELECT type, time, details FROM (SELECT * FROM events ORDER BY id DESC LIMIT ?) ORDER BY id ASC;";
      if (sqlite3_prepare_v2(db_, ev_sql, -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_int(stmt, 1, cfg.daemon.events_limit);
        ctx << "\nRecent system events:\n";
        while (sqlite3_step(stmt) == SQLITE_ROW) {
          const char *ev = reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
          double t = sqlite3_column_double(stmt, 1);
          const char *d = reinterpret_cast<const char *>(sqlite3_column_text(stmt, 2));
          int delta_min = static_cast<int>((now - t) / 60.0);
          ctx << "- [" << format_time(t, "%H:%M, %d.%m") << "] (" << delta_min
              << "m ago): " << (ev ? ev : "") << " — " << (d ? d : "") << "\n";
        }
        sqlite3_finalize(stmt);
      }
    }

    const char *msg_sql = for_cloud
        ? "SELECT role, content, time FROM (SELECT * FROM messages WHERE COALESCE(scope, 'shared') = 'shared' ORDER BY id DESC LIMIT ?) ORDER BY id ASC;"
        : "SELECT role, content, time FROM (SELECT * FROM messages ORDER BY id DESC LIMIT ?) ORDER BY id ASC;";
    if (sqlite3_prepare_v2(db_, msg_sql, -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_int(stmt, 1, cfg.daemon.history_limit);
      ctx << "\nRecent conversation history:\n";
      while (sqlite3_step(stmt) == SQLITE_ROW) {
        const char *r_ptr = reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
        const char *c_ptr = reinterpret_cast<const char *>(sqlite3_column_text(stmt, 1));
        double t = sqlite3_column_double(stmt, 2);
        std::string r = r_ptr ? r_ptr : "";
        std::string c = c_ptr ? c_ptr : "";
        std::string speaker = (r == "user") ? cfg.persona.user_name : cfg.persona.name;
        ctx << "[" << format_time(t, "%H:%M") << "] " << speaker << ": " << c << "\n";
      }
      sqlite3_finalize(stmt);
    }

    if (!bridge_ctx.empty()) {
      ctx << bridge_ctx;
      const char *gm_sql = for_cloud
          ? "SELECT idx, category, content FROM game_memory WHERE game_id = ? AND COALESCE(scope, 'shared') = 'shared' ORDER BY idx ASC;"
          : "SELECT idx, category, content FROM game_memory WHERE game_id = ? ORDER BY idx ASC;";
      for (const auto &gid : active_games) {
        sqlite3_stmt *gstmt = nullptr;
        if (sqlite3_prepare_v2(db_, gm_sql, -1, &gstmt, nullptr) == SQLITE_OK) {
          sqlite3_bind_text(gstmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
          bool header_printed = false;
          while (sqlite3_step(gstmt) == SQLITE_ROW) {
            if (!header_printed) {
              ctx << "\nGAME MEMORY (" << gid << "):\n";
              header_printed = true;
            }
            int idx = sqlite3_column_int(gstmt, 0);
            const char *cat = reinterpret_cast<const char *>(sqlite3_column_text(gstmt, 1));
            const char *t_str = reinterpret_cast<const char *>(sqlite3_column_text(gstmt, 2));
            if (t_str)
              ctx << "  #" << idx << " [" << (cat ? cat : "general") << "] " << t_str << "\n";
          }
          sqlite3_finalize(gstmt);
        }
      }
    }
  }

  std::string load_rendered_prompt(const std::string &filename,
                                   const nitra::PersonaConfig &persona,
                                   const std::string &fallback) {
    std::string raw = trim_str(nitra::read_text_file(data_dir_ / filename));
    if (raw.empty())
      raw = fallback;
    return nitra::render_template(raw, nitra::make_persona_vars(persona));
  }

  std::string build_live_system_instruction(const nitra::ConfigBundle &cfg) {
    std::ostringstream ctx;
    append_shared_memory_context(ctx, cfg);

    std::string tools_str = trim_str(nitra::read_text_file(tools_path_));
    if (!tools_str.empty()) {
      ctx << "\nCUSTOM TOOLS (invoke via run_shell_command):\n"
          << tools_str << "\n";
    }

    std::string persona_block = load_rendered_prompt(
        "instructions.md", cfg.persona,
        "You are {{assistant_name}}, the system AI companion on {{machine_name}} (Arch Linux + Hyprland). User: {{user_name}}.");
    std::string live_block = load_rendered_prompt(
        "live_protocol.txt", cfg.persona,
        "Active Live Audio call. Speak concisely (1-3 sentences). Use run_shell_command, look_at_screen, remember_fact, forget_fact, get_bridge_state, bridge_action, remember_game_fact, forget_game_fact, end_dialog.");

    ctx << "\n" << persona_block << "\n\n" << live_block;
    return ctx.str();
  }

  std::string build_system_context(const nitra::ConfigBundle &cfg,
                                   bool for_cloud = true) {
    std::ostringstream ctx;
    append_shared_memory_context(ctx, cfg, for_cloud);
    ctx << "\nLive Audio mode: "
        << (in_live_dialog_.load() ? "ACTIVE" : "off") << ".\n";

    std::string persona_block = load_rendered_prompt(
        "instructions.md", cfg.persona,
        "You are {{assistant_name}}, the system AI companion on {{machine_name}} (Arch Linux + Hyprland). User: {{user_name}}.");
    std::string proto_block = load_rendered_prompt(
        "system_protocol.txt", cfg.persona,
        "Use tags [CMD: ...], [LOOK], [DEEP], [SPEAK] (speaks only the paragraph containing it), [HEARD: ...], [BRIDGE: ...], [DELEGATE: ...], [REMEMBER: ...], [FORGET: ...], [END_DIALOG].");

    ctx << "\n" << persona_block << "\n\n" << proto_block << "\n";

    std::string tools_str = trim_str(nitra::read_text_file(tools_path_));
    if (!tools_str.empty()) {
      ctx << "\nCUSTOM TOOLS (prefer over generic commands):\n"
          << tools_str << "\n";
    }
    return ctx.str();
  }

  std::vector<std::string>
  resolve_live_models(const ApiKeys &keys, const nitra::ProvidersConfig &prov) {
    std::lock_guard<std::mutex> lock(model_mtx_);
    if (!live_models_.empty())
      return live_models_;

    std::vector<std::string> found;
    if (keys.google.empty())
      return found;

    auto [resp_body, code] =
        http_request(prov.google_models_url + "?key=" + keys.google, "GET", {},
                     "", prov.curl_timeout_sec);
    if (code == 200) {
      auto j = json::parse(resp_body, nullptr, false);
      if (j.is_object() && j.contains("models") && j["models"].is_array()) {
        std::vector<std::string> bidi_avail;
        for (const auto &m : j["models"]) {
          std::string name = m.value("name", "");
          if (name.rfind("models/", 0) == 0)
            name = name.substr(7);

          std::string low = name;
          std::transform(low.begin(), low.end(), low.begin(), ::tolower);
          if (low.find("transcribe") != std::string::npos ||
              low.find("translate") != std::string::npos) {
            continue;
          }

          bool supports_bidi = false;
          if (m.contains("supportedGenerationMethods") &&
              m["supportedGenerationMethods"].is_array()) {
            for (const auto &meth : m["supportedGenerationMethods"]) {
              if (meth.is_string() &&
                  meth.get<std::string>() == "bidiGenerateContent") {
                supports_bidi = true;
                break;
              }
            }
          }
          if (supports_bidi || low.find("live") != std::string::npos ||
              low.find("native-audio") != std::string::npos) {
            bidi_avail.push_back(name);
          }
        }

        auto add_matching = [&](auto pred) {
          for (const auto &m : bidi_avail) {
            std::string low = m;
            std::transform(low.begin(), low.end(), low.begin(), ::tolower);
            if (pred(low) &&
                std::find(found.begin(), found.end(), m) == found.end()) {
              found.push_back(m);
            }
          }
        };

        add_matching([](const std::string &s) {
          return s.find("3.8") != std::string::npos &&
                 s.find("live") != std::string::npos &&
                 s.find("think") == std::string::npos;
        });
        add_matching([](const std::string &s) {
          return s.find("3.8") != std::string::npos &&
                 s.find("live") != std::string::npos;
        });
        add_matching([](const std::string &s) {
          return s.find("2.5") != std::string::npos &&
                 s.find("native-audio") != std::string::npos;
        });
        add_matching([](const std::string &s) {
          return s.find("3-flash") != std::string::npos &&
                 s.find("live") != std::string::npos;
        });
        add_matching([](const std::string &) { return true; });
      }
    }

    if (found.empty()) {
      found = prov.google_live_fallback;
    }

    live_models_ = found;
    std::cout << " Active Live Audio stack (WebSocket): ";
    for (size_t i = 0; i < live_models_.size(); ++i) {
      std::cout << live_models_[i]
                << (i + 1 < live_models_.size() ? ", " : "\n");
    }
    return live_models_;
  }

  std::vector<std::string>
  resolve_cloud_models(const ApiKeys &keys,
                       const nitra::ProvidersConfig &prov) {
    std::lock_guard<std::mutex> lock(model_mtx_);
    if (!cloud_models_.empty())
      return cloud_models_;

    std::vector<std::string> found;

    if (!keys.nvidia.empty()) {
      for (const auto &pm : prov.nvidia_pinned) {
        std::string tagged = (pm.rfind("nv:", 0) == 0) ? pm : ("nv:" + pm);
        if (std::find(found.begin(), found.end(), tagged) == found.end())
          found.push_back(tagged);
      }

      auto [nv_body, nv_code] = http_request(
          prov.nvidia_base_url + "/models", "GET",
          {"Authorization: Bearer " + keys.nvidia}, "", prov.curl_timeout_sec);
      if (nv_code == 200) {
        auto j = json::parse(nv_body, nullptr, false);
        if (j.is_object() && j.contains("data") && j["data"].is_array()) {
          for (const auto &item : j["data"]) {
            std::string id = item.value("id", "");
            if (id.find("embed") != std::string::npos)
              continue;
            bool match = false;
            for (const auto &pref : prov.nvidia_prefixes) {
              if (id.find(pref) != std::string::npos) {
                match = true;
                break;
              }
            }
            if (match) {
              std::string tagged = "nv:" + id;
              if (std::find(found.begin(), found.end(), tagged) ==
                  found.end()) {
                found.push_back(tagged);
              }
            }
          }
        }
      }
    }

    if (!keys.google.empty()) {
      auto [resp_body, code] =
          http_request(prov.google_models_url + "?key=" + keys.google, "GET",
                       {}, "", prov.curl_timeout_sec);
      if (code == 200) {
        auto j = json::parse(resp_body, nullptr, false);
        if (j.is_object() && j.contains("models") && j["models"].is_array()) {
          std::vector<std::string> avail;
          for (const auto &m : j["models"]) {
            std::string name = m.value("name", "");
            if (name.rfind("models/", 0) == 0)
              name = name.substr(7);
            std::string low = name;
            std::transform(low.begin(), low.end(), low.begin(), ::tolower);
            if (low.find("tts") == std::string::npos &&
                low.find("image") == std::string::npos &&
                low.find("banana") == std::string::npos &&
                low.find("embedding") == std::string::npos &&
                low.find("live") == std::string::npos &&
                low.find("native-audio") == std::string::npos) {
              avail.push_back(name);
            }
          }
          for (const auto &t : prov.google_chat_targets) {
            for (const auto &m : avail) {
              if (m.find(t) != std::string::npos &&
                  std::find(found.begin(), found.end(), m) == found.end()) {
                found.push_back(m);
              }
            }
          }
        }
      }
      bool has_google = false;
      for (const auto &m : found) {
        if (m.find("gemini") != std::string::npos ||
            m.find("gemma") != std::string::npos)
          has_google = true;
      }
      if (!has_google) {
        found.insert(found.end(), prov.google_chat_fallback.begin(),
                     prov.google_chat_fallback.end());
      }
    }

    if (!keys.openrouter.empty()) {
      auto [or_body, or_code] =
          http_request(prov.openrouter_base_url + "/models", "GET", {}, "",
                       prov.curl_timeout_sec);
      if (or_code == 200) {
        auto j = json::parse(or_body, nullptr, false);
        if (j.is_object() && j.contains("data") && j["data"].is_array()) {
          for (const auto &pref : prov.openrouter_prefs) {
            for (const auto &item : j["data"]) {
              std::string id = item.value("id", "");
              if (id.find(":free") != std::string::npos &&
                  id.find(pref) != std::string::npos &&
                  std::find(found.begin(), found.end(), id) == found.end()) {
                found.push_back(id);
                break;
              }
            }
          }
        }
      }
      if (prov.openrouter_append_free)
        found.push_back("openrouter/free");
    }

    cloud_models_ = found;
    std::cout << " Active Multi-AI stack (C++): ";
    for (size_t i = 0; i < cloud_models_.size(); ++i) {
      std::cout << cloud_models_[i]
                << (i + 1 < cloud_models_.size() ? ", " : "\n");
    }
    return cloud_models_;
  }

  std::pair<std::string, long>
  call_antigravity(const std::string &raw_model_id,
                   const std::string &prompt_text,
                   const nitra::ConfigBundle &cfg) {
    std::string model_id = raw_model_id.rfind("agy:", 0) == 0
                               ? raw_model_id.substr(4)
                               : raw_model_id;

    int in_pipe[2], out_pipe[2];
    if (pipe(in_pipe) != 0)
      return {"", 500};
    if (pipe(out_pipe) != 0) {
      close(in_pipe[0]);
      close(in_pipe[1]);
      return {"", 500};
    }

    std::error_code fs_ec;
    fs::create_directories(cfg.daemon.agy_cwd, fs_ec);

    pid_t pid = fork();
    if (pid < 0) {
      close(in_pipe[0]);
      close(in_pipe[1]);
      close(out_pipe[0]);
      close(out_pipe[1]);
      return {"", 500};
    }

    if (pid == 0) {
      dup2(in_pipe[0], STDIN_FILENO);
      dup2(out_pipe[1], STDOUT_FILENO);
      close(in_pipe[0]);
      close(in_pipe[1]);
      close(out_pipe[0]);
      close(out_pipe[1]);

      if (chdir(cfg.daemon.agy_cwd.c_str()) != 0) {
      }

      std::vector<std::string> args = {
          cfg.providers.deep_cli, "--input-format",
          "stream-json",          "--output-format",
          "stream-json",          "--disable-slash-commands",
          "--print-timeout",      cfg.providers.deep_timeout};
      if (!model_id.empty()) {
        args.push_back("--model");
        args.push_back(model_id);
      }

      std::vector<char *> argv;
      argv.reserve(args.size() + 1);
      for (auto &a : args)
        argv.push_back(const_cast<char *>(a.c_str()));
      argv.push_back(nullptr);

      execvp(cfg.providers.deep_cli.c_str(), argv.data());
      _exit(127);
    }

    close(in_pipe[0]);
    close(out_pipe[1]);

    std::string agy_prompt =
        prompt_text +
        "\n\n[ANTIGRAVITY HEADLESS CONSTRAINT]: You run inside the " +
        cfg.persona.name +
        " daemon in headless mode. Do NOT invoke built-in CLI tools (file read, bash, etc.) directly — reply with text and use ONLY daemon tags ([CMD: ...], [BRIDGE: ...], [REMEMBER: ...], [FORGET: ...], [DELEGATE: ...], [SPEAK], [END_DIALOG]).";

    json input_ev = {{"event", "user"}, {"message", {{"content", agy_prompt}}}};
    std::string wire =
        input_ev.dump(-1, ' ', false, json::error_handler_t::replace) + "\n";

    size_t written = 0;
    while (written < wire.size()) {
      ssize_t n =
          write(in_pipe[1], wire.data() + written, wire.size() - written);
      if (n < 0) {
        if (errno == EINTR)
          continue;
        break;
      }
      if (n == 0)
        break;
      written += static_cast<size_t>(n);
    }
    close(in_pipe[1]);

    std::string stdout_raw;
    char buf[4096];
    for (;;) {
      ssize_t n = read(out_pipe[0], buf, sizeof(buf));
      if (n < 0) {
        if (errno == EINTR)
          continue;
        break;
      }
      if (n == 0)
        break;
      stdout_raw.append(buf, static_cast<size_t>(n));
    }
    close(out_pipe[0]);

    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }

    std::string final_text;
    std::string delta_acc;
    long err_code = 502;
    std::istringstream iss(stdout_raw);
    std::string line;
    while (std::getline(iss, line)) {
      line = trim_str(line);
      if (line.empty())
        continue;
      auto ev = json::parse(line, nullptr, false);
      if (ev.is_discarded() || !ev.is_object())
        continue;

      std::string ev_type = ev.value("event", "");
      if (ev_type == "step_update" && ev.contains("step_update") &&
          ev["step_update"].is_object()) {
        const auto &su = ev["step_update"];
        if (su.contains("text_delta") && su["text_delta"].is_string()) {
          delta_acc += su["text_delta"].get<std::string>();
        }
      } else if (ev_type == "text_delta") {
        if (ev.contains("text") && ev["text"].is_string())
          delta_acc += ev["text"].get<std::string>();
        else if (ev.contains("delta") && ev["delta"].is_string())
          delta_acc += ev["delta"].get<std::string>();
      } else if (ev_type == "result") {
        const auto &res_obj =
            (ev.contains("result") && ev["result"].is_object()) ? ev["result"]
                                                                : ev;
        std::string st = res_obj.value("status", "");
        if (!st.empty() && st != "SUCCESS") {
          std::string ev_dump = res_obj.dump();
          std::string low = ev_dump;
          std::transform(low.begin(), low.end(), low.begin(), ::tolower);
          if (low.find("quota") != std::string::npos ||
              low.find("rate") != std::string::npos ||
              low.find("429") != std::string::npos) {
            err_code = 429;
          }
          std::cerr << "Antigravity error ("
                    << (model_id.empty() ? "default" : model_id) << ", " << st
                    << "): " << ev_dump << "\n";
          return {"", err_code};
        }
        if (res_obj.contains("response") && res_obj["response"].is_string()) {
          final_text = res_obj["response"].get<std::string>();
        }
      }
    }

    if (final_text.empty())
      final_text = delta_acc;
    final_text = strip_think_blocks(final_text);

    if (!final_text.empty())
      return {final_text, 200};

    int exit_st = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    std::cerr << "Antigravity error ("
              << (model_id.empty() ? "default" : model_id)
              << ", exit=" << exit_st << "): empty response\n";
    return {"", err_code};
  }

  std::pair<std::string, long> call_gemini(const std::string &model_id,
                                           const std::string &prompt_text,
                                           const std::vector<MediaItem> &media,
                                           const ApiKeys &keys,
                                           const nitra::ProvidersConfig &prov) {
    if (keys.google_keys.empty()) return {"", 401};
    json parts = json::array();
    parts.push_back({{"text", prompt_text}});
    for (const auto &m : media) {
      parts.push_back(
          {{"inlineData", {{"mimeType", m.mime}, {"data", m.b64}}}});
    }
    json payload = {{"contents", json::array({{{"parts", parts}}})},
                    {"generationConfig", {{"temperature", prov.temperature}}}};
    std::string body_str =
        payload.dump(-1, ' ', false, json::error_handler_t::replace);

    long last_status = 502;
    for (size_t ki = 0; ki < keys.google_keys.size(); ++ki) {
      std::string url = prov.google_models_url + "/" + model_id +
                        ":generateContent?key=" + keys.google_keys[ki];
      auto [body, status] = http_request(
          url, "POST", {"Content-Type: application/json"}, body_str,
          prov.curl_timeout_sec);
      std::string clean_body = trim_str(body);
      if (status == 200) {
        auto j = json::parse(clean_body, nullptr, false);
        if (!j.is_discarded() && j.contains("candidates") &&
            j["candidates"].is_array() && !j["candidates"].empty() &&
            j["candidates"][0].contains("content") &&
            j["candidates"][0]["content"].contains("parts") &&
            j["candidates"][0]["content"]["parts"].is_array()) {
          const auto &raw_parts = j["candidates"][0]["content"]["parts"];
          std::string out;
          for (const auto &p : raw_parts) {
            if (!p.value("thought", false) && p.contains("text") &&
                p["text"].is_string()) {
              if (!out.empty()) out += "\n\n";
              out += p["text"].get<std::string>();
            }
          }
          out = strip_think_blocks(out);
          if (!out.empty()) return {out, 200};
        }
      }
      last_status = (status == 200) ? 502 : status;
      std::cerr << "Gemini API error (" << model_id << ", key #" << (ki + 1)
                << ", " << status << "): " << clean_body << "\n";
      if (!(status == 401 || status == 402 || status == 403 || status == 429)) {
        break;
      }
    }
    return {"", last_status};
  }

  std::pair<std::string, long> call_nvidia(const std::string &raw_model_id,
                                           const std::string &prompt_text,
                                           const std::vector<MediaItem> &media,
                                           const ApiKeys &keys,
                                           const nitra::ProvidersConfig &prov) {
    if (keys.nvidia_keys.empty()) return {"", 401};
    std::string model_id =
        raw_model_id.rfind("nv:", 0) == 0 ? raw_model_id.substr(3) : raw_model_id;
    json content = json::array();
    content.push_back({{"type", "text"}, {"text", prompt_text}});
    for (const auto &m : media) {
      if (m.mime.rfind("image/", 0) == 0) {
        content.push_back(
            {{"type", "image_url"},
             {"image_url", {{"url", "data:" + m.mime + ";base64," + m.b64}}}});
      }
    }
    json payload = {
        {"model", model_id},
        {"temperature", prov.temperature},
        {"max_tokens", prov.max_tokens},
        {"messages", json::array({{{"role", "user"}, {"content", content}}})}};
    std::string body_str =
        payload.dump(-1, ' ', false, json::error_handler_t::replace);

    long last_status = 502;
    for (size_t ki = 0; ki < keys.nvidia_keys.size(); ++ki) {
      std::vector<std::string> headers = {
          "Authorization: Bearer " + keys.nvidia_keys[ki],
          "Content-Type: application/json"};
      auto [body, status] = http_request(
          prov.nvidia_base_url + "/chat/completions", "POST", headers, body_str,
          prov.curl_timeout_sec);
      std::string clean_body = trim_str(body);
      if (status == 200) {
        auto j = json::parse(clean_body, nullptr, false);
        if (!j.is_discarded() && j.contains("choices") &&
            j["choices"].is_array() && !j["choices"].empty() &&
            j["choices"][0].contains("message") &&
            j["choices"][0]["message"].is_object()) {
          const auto &msg = j["choices"][0]["message"];
          if (msg.contains("content") && msg["content"].is_string()) {
            std::string txt = strip_think_blocks(msg["content"].get<std::string>());
            if (!txt.empty()) return {txt, 200};
          }
        }
      }
      last_status = (status == 200) ? 502 : status;
      std::cerr << "NVIDIA API error (" << model_id << ", key #" << (ki + 1)
                << ", " << status << "): " << clean_body << "\n";
      if (!(status == 401 || status == 402 || status == 403 || status == 429)) {
        break;
      }
    }
    return {"", last_status};
  }

  std::pair<std::string, long>
  call_openrouter(const std::string &model_id, const std::string &prompt_text,
                  const std::vector<MediaItem> &media, const ApiKeys &keys,
                  const nitra::ConfigBundle &cfg) {
    if (keys.openrouter_keys.empty()) return {"", 401};
    json content = json::array();
    content.push_back({{"type", "text"}, {"text", prompt_text}});
    for (const auto &m : media) {
      if (m.mime.rfind("image/", 0) == 0) {
        content.push_back(
            {{"type", "image_url"},
             {"image_url", {{"url", "data:" + m.mime + ";base64," + m.b64}}}});
      }
    }
    json payload = {
        {"model", model_id},
        {"temperature", cfg.providers.temperature},
        {"messages", json::array({{{"role", "user"}, {"content", content}}})}};
    std::string body_str =
        payload.dump(-1, ' ', false, json::error_handler_t::replace);

    long last_status = 502;
    for (size_t ki = 0; ki < keys.openrouter_keys.size(); ++ki) {
      std::vector<std::string> headers = {
          "Authorization: Bearer " + keys.openrouter_keys[ki],
          "HTTP-Referer: https://nitra.local",
          "X-Title: " + cfg.persona.name + " C++ Daemon",
          "Content-Type: application/json"};
      auto [body, status] = http_request(
          cfg.providers.openrouter_base_url + "/chat/completions", "POST",
          headers, body_str, cfg.providers.curl_timeout_sec);
      std::string clean_body = trim_str(body);
      if (status == 200) {
        auto j = json::parse(clean_body, nullptr, false);
        if (!j.is_discarded()) {
          if (j.contains("error")) {
            long err_code = j["error"].value("code", 502L);
            std::cerr << "OpenRouter response error (" << model_id
                      << ", key #" << (ki + 1) << ", " << err_code
                      << "): " << j["error"].dump() << "\n";
            last_status = err_code;
            if (err_code == 401 || err_code == 402 || err_code == 403 || err_code == 429) {
              continue;
            }
            return {"", err_code};
          }
          if (j.contains("choices") && j["choices"].is_array() &&
              !j["choices"].empty() && j["choices"][0].contains("message") &&
              j["choices"][0]["message"].is_object() &&
              j["choices"][0]["message"].contains("content") &&
              j["choices"][0]["message"]["content"].is_string()) {
            std::string txt = strip_think_blocks(
                j["choices"][0]["message"]["content"].get<std::string>());
            if (!txt.empty()) return {txt, 200};
          }
        }
      }
      last_status = (status == 200) ? 502 : status;
      std::cerr << "OpenRouter API error (" << model_id << ", key #"
                << (ki + 1) << ", " << status << "): " << clean_body << "\n";
      if (!(status == 401 || status == 402 || status == 403 || status == 429)) {
        break;
      }
    }
    return {"", last_status};
  }

  bool read_power_saver_active() const {
    std::string pp = trim_str(nitra::read_text_file("/sys/firmware/acpi/platform_profile"));
    if (!pp.empty()) return pp == "low-power";
    if (has_binary("powerprofilesctl")) {
      return run_cmd("powerprofilesctl get") == "power-saver";
    }
    return false;
  }

  std::string effective_ollama_url(const nitra::ConfigBundle &cfg) const {
    std::string u = cfg.ai_mode.ollama_url.empty()
                        ? cfg.providers.ollama_base_url
                        : cfg.ai_mode.ollama_url;
    while (!u.empty() && u.back() == '/') u.pop_back();
    return u.empty() ? "http://127.0.0.1:11434" : u;
  }

  bool is_ollama_vision_model(const std::string &model_name,
                              const nitra::ConfigBundle &cfg) const {
    if (!cfg.ai_mode.ollama_vision_model.empty() &&
        model_name == cfg.ai_mode.ollama_vision_model) {
      return true;
    }
    std::string low = model_name;
    std::transform(low.begin(), low.end(), low.begin(), ::tolower);
    for (const auto &h : cfg.providers.ollama_vision_hints) {
      if (!h.empty() && low.find(h) != std::string::npos) return true;
    }
    return false;
  }

  std::vector<std::string> resolve_ollama_models(const nitra::ConfigBundle &cfg,
                                                 bool require_vision) {
    std::vector<std::string> out;
    if (cfg.ai_mode.mode == "cloud_only") return out;
    std::string url = effective_ollama_url(cfg);
    auto [body, code] = http_request(url + "/api/tags", "GET", {}, "", 2L);
    if (code != 200) return out;

    auto j = json::parse(body, nullptr, false);
    if (!j.is_object() || !j.contains("models") || !j["models"].is_array()) {
      return out;
    }

    std::vector<std::string> installed;
    for (const auto &m : j["models"]) {
      std::string name = m.value("name", "");
      if (!name.empty()) installed.push_back(name);
    }

    auto has_inst = [&](const std::string &name) {
      return !name.empty() &&
             std::find(installed.begin(), installed.end(), name) != installed.end();
    };
    auto add_model = [&](const std::string &name) {
      std::string tagged = "ollama:" + name;
      if (std::find(out.begin(), out.end(), tagged) == out.end()) {
        out.push_back(tagged);
      }
    };

    if (require_vision) {
      if (has_inst(cfg.ai_mode.ollama_vision_model)) {
        add_model(cfg.ai_mode.ollama_vision_model);
      }
      for (const auto &m : installed) {
        if (is_ollama_vision_model(m, cfg)) add_model(m);
      }
    } else {
      if (has_inst(cfg.ai_mode.ollama_text_model)) {
        add_model(cfg.ai_mode.ollama_text_model);
      }
      for (const auto &m : installed) {
        add_model(m);
      }
    }
    return out;
  }

  void unload_ollama_models(const nitra::ConfigBundle &cfg) {
    if (cfg.ai_mode.mode == "cloud_only") return;
    std::string url = effective_ollama_url(cfg);
    auto [body, code] = http_request(url + "/api/ps", "GET", {}, "", 2L);
    if (code != 200) return;
    auto j = json::parse(body, nullptr, false);
    if (!j.is_object() || !j.contains("models") || !j["models"].is_array()) return;
    for (const auto &m : j["models"]) {
      std::string name = m.value("name", "");
      if (name.empty()) continue;
      json req = {{"model", name}, {"keep_alive", 0}};
      http_request(url + "/api/generate", "POST",
                   {"Content-Type: application/json"}, req.dump(), 5L);
      std::cout << " [Ollama] Unloaded model from VRAM (battery/eco): " << name << "\n";
    }
  }

  std::pair<std::string, long> call_ollama(const std::string &raw_model_id,
                                           const std::string &prompt_text,
                                           const std::vector<MediaItem> &media,
                                           const nitra::ConfigBundle &cfg) {
    std::string model_id = raw_model_id.rfind("ollama:", 0) == 0
                               ? raw_model_id.substr(7)
                               : raw_model_id;
    json msg = {{"role", "user"}, {"content", prompt_text}};
    json imgs = json::array();
    for (const auto &m : media) {
      if (m.mime.rfind("image/", 0) == 0) imgs.push_back(m.b64);
    }
    if (!imgs.empty()) msg["images"] = imgs;

    bool unload_now = cfg.ai_mode.unload_on_battery && (!is_ac_ || is_power_saver_);
    json payload = {
        {"model", model_id},
        {"stream", false},
        {"messages", json::array({msg})},
        {"options",
         {{"temperature", cfg.providers.temperature},
          {"num_predict", cfg.providers.max_tokens}}}};
    if (unload_now) {
      payload["keep_alive"] = 0;
    } else {
      payload["keep_alive"] = cfg.providers.ollama_keep_alive;
    }

    std::string url = effective_ollama_url(cfg) + "/api/chat";
    auto [body, status] = http_request(
        url, "POST", {"Content-Type: application/json"},
        payload.dump(-1, ' ', false, json::error_handler_t::replace),
        cfg.providers.ollama_timeout_sec);
    std::string clean_body = trim_str(body);
    if (status == 200) {
      auto j = json::parse(clean_body, nullptr, false);
      if (j.is_object() && j.contains("message") && j["message"].is_object() &&
          j["message"].contains("content") && j["message"]["content"].is_string()) {
        std::string out = strip_think_blocks(j["message"]["content"].get<std::string>());
        if (!out.empty()) return {out, 200};
      }
    }
    std::cerr << "Ollama API error (" << model_id << ", " << status
              << "): " << clean_body << "\n";
    return {"", status == 200 ? 502 : status};
  }

  std::string call_local_model(const std::string &prompt_text,
                               const std::vector<MediaItem> &media,
                               const nitra::ConfigBundle &cfg) {
    bool has_image = false;
    bool has_audio = false;
    for (const auto &m : media) {
      if (m.mime.rfind("image/", 0) == 0) has_image = true;
      if (m.mime.rfind("audio/", 0) == 0) has_audio = true;
    }
    if (has_audio) {
      std::cerr << " [Ollama] Audio attachments are not supported by local REST backend.\n";
      return "";
    }
    auto models = resolve_ollama_models(cfg, has_image);
    for (const auto &m : models) {
      set_ai_model(m);
      auto [res, status] = call_ollama(m, prompt_text, media, cfg);
      if (status == 200 && !res.empty()) return res;
    }
    return "";
  }

  std::string call_model(const std::string &prompt_text,
                         const std::vector<MediaItem> &media,
                         const ApiKeys &keys, const nitra::ConfigBundle &cfg,
                         bool prefer_local = false, bool allow_cloud = true,
                         bool allow_local = false) {
    if (prefer_local && allow_local) {
      std::string local_res = call_local_model(prompt_text, media, cfg);
      if (!local_res.empty() || !allow_cloud) return local_res;
    }

    if (allow_cloud && !cloud_paused_.load() && cfg.ai_mode.mode != "offline") {
      auto models = resolve_cloud_models(keys, cfg.providers);
      bool has_audio = false;
      bool has_image = false;
      for (const auto &m : media) {
        if (m.mime.rfind("audio/", 0) == 0) has_audio = true;
        if (m.mime.rfind("image/", 0) == 0) has_image = true;
      }

      if (has_audio) {
        std::vector<std::string> audio_models;
        for (const auto &m : models) {
          if (m.find("gemini") != std::string::npos) audio_models.push_back(m);
        }
        models = audio_models;
      } else if (has_image) {
        std::vector<std::string> vision_models;
        for (const auto &m : models) {
          if (m.find("vision") != std::string::npos ||
              m.find("-vl-") != std::string::npos ||
              m.find("gemini") != std::string::npos ||
              m.find("gemma-4") != std::string::npos) {
            vision_models.push_back(m);
          }
        }
        models = vision_models;
      }

      for (const auto &model_id : models) {
        if (cloud_paused_.load()) break;

        set_ai_model(model_id);
        std::pair<std::string, long> res_pair;
        if (model_id.rfind("nv:", 0) == 0) {
          res_pair = call_nvidia(model_id, prompt_text, media, keys, cfg.providers);
        } else if (model_id.find('/') != std::string::npos ||
                   model_id.find(":free") != std::string::npos) {
          res_pair = call_openrouter(model_id, prompt_text, media, keys, cfg);
        } else {
          res_pair = call_gemini(model_id, prompt_text, media, keys, cfg.providers);
        }

        auto [res, status] = res_pair;
        if (status == 200 && !res.empty()) return res;

        if (status == 404 || status == 410 || status == 402 || status == 400) {
          std::lock_guard<std::mutex> lock(model_mtx_);
          auto it = std::find(cloud_models_.begin(), cloud_models_.end(), model_id);
          if (it != cloud_models_.end()) {
            cloud_models_.erase(it);
            std::cout << " Model " << model_id << " unavailable (" << status
                      << ") and removed from queue.\n";
          }
        } else if (status == 429 || status == 0 || status >= 500) {
          std::lock_guard<std::mutex> lock(model_mtx_);
          auto it = std::find(cloud_models_.begin(), cloud_models_.end(), model_id);
          if (it != cloud_models_.end()) {
            cloud_models_.erase(it);
            cloud_models_.push_back(model_id);
            std::cout << " Failure/rate-limit on " << model_id << " (" << status
                      << ") -> switching to " << cloud_models_.front() << "\n";
          }
        }
      }
    }

    if (!prefer_local && allow_local) {
      std::cout << " [Fallback] Switching to local Ollama...\n";
      return call_local_model(prompt_text, media, cfg);
    }
    return "";
  }

  std::vector<nitra::CleanMessage>
  split_clean_messages(std::string text, const nitra::ConfigBundle &cfg,
                       bool voice_fallback) {
    text = strip_think_blocks(text);
    bool any_explicit_speak = std::regex_search(text, re_cache::SPEAK_TAG);

    std::regex speaker_re(
        "^(?:" + nitra::escape_regex_literal(cfg.persona.name) +
            R"(|Nitra|Sonara|Assistant)\s*:\s*)",
        std::regex::icase);

    std::vector<nitra::CleanMessage> cleaned;
    bool pending_speak = false;

    std::sregex_token_iterator iter(text.begin(), text.end(),
                                    re_cache::PARA_SEP, -1);
    std::sregex_token_iterator end;
    for (; iter != end && cleaned.size() < 4; ++iter) {
      std::string chunk = iter->str();
      bool chunk_has_speak = std::regex_search(chunk, re_cache::SPEAK_TAG);

      chunk = strip_bridge_tags(chunk);
      chunk = std::regex_replace(chunk, re_cache::CMD_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::DELEGATE_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::REM_GAME_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::REM_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::FORGET_GAME_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::FORGET_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::HEARD_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::LOOK_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::DEEP_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::SPEAK_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::SILENT_TAG, "");
      chunk = std::regex_replace(chunk, re_cache::END_DIALOG_TAG, "");
      chunk = trim_str(chunk);
      chunk = std::regex_replace(chunk, speaker_re, "");
      chunk = trim_str(chunk);

      if (chunk.empty()) {
        if (chunk_has_speak)
          pending_speak = true; // [SPEAK] стоял отдельной строкой перед абзацем
        continue;
      }

      bool speak_this = false;
      if (!cfg.daemon.speak_per_paragraph) {
        speak_this = any_explicit_speak || voice_fallback;
      } else if (any_explicit_speak) {
        speak_this = chunk_has_speak || pending_speak;
      } else if (voice_fallback) {
        speak_this = cfg.daemon.voice_turn_speak_all || cleaned.empty();
      }
      pending_speak = false;
      cleaned.push_back({std::move(chunk), speak_this});
    }
    return cleaned;
  }

  void generate_response_worker(std::vector<std::string> user_msgs,
                                std::string system_trigger,
                                std::string target_tty, int voice_msg_id,
                                bool allow_silent = false) {
    struct Guard {
      NitraAgent &self;
      ~Guard() {
        self.is_generating_.store(false);
        self.set_ai_state(self.baseline_ai_state(), "", "", "", "", 0);
        NitraAgent *agent = &self;
        asio::post(agent->ioc_, [agent]() {
          auto c = agent->get_configs();
          if (!agent->pending_bridge_trigger_.empty() &&
              !agent->is_generation_blocked(c.ai_mode) &&
              !agent->in_live_dialog_.load()) {
            std::string trig = std::move(agent->pending_bridge_trigger_);
            agent->pending_bridge_trigger_.clear();
            agent->trigger_async_generation(
                {}, "While you were replying, game bridge events arrived:\n" +
                        trig +
                        "\nReact if needed and use [BRIDGE: ...]. If replying to in-game chat, mirror a brief reply to server chat via [BRIDGE: minecraft | chat | {\"text\": \"...\"}].");
          }
        });
      }
    } guard{*this};

    try {
      nitra::ConfigBundle cfg = reload_configs();
      if (is_generation_blocked(cfg.ai_mode)) return;

      ApiKeys keys = reload_api_keys(cfg.providers);
      const std::string &amode = cfg.ai_mode.mode;
      bool allow_local = (amode != "cloud_only");
      bool local_only_chat =
          (amode == "private" || amode == "offline" || cloud_paused_.load());
      bool allow_cloud_chat = !local_only_chat && is_online_;
      bool prefer_local = local_only_chat || !allow_cloud_chat;
      bool allow_cloud_agents =
          (amode != "offline" && !cloud_paused_.load());

      bool has_agy = allow_cloud_agents && has_binary(cfg.providers.deep_cli);
      bool has_rest_keys = keys.has_cloud_keys();
      bool has_local_llm =
          allow_local && !resolve_ollama_models(cfg, false).empty();

      if (local_only_chat && !has_local_llm) {
        std::string msg =
            (amode == "private" || amode == "offline")
                ? "Local Ollama model is unavailable. Start ollama or select a model in AI settings."
                : "Cloud is paused and local Ollama is unavailable. Send /resume to re-enable cloud.";
        std::cerr << " [Nitra] " << msg << "\n";
        if (system_trigger.empty()) log_message("nitra", msg, "local");
        emit_ai_event("error", "Ollama unavailable");
        return;
      }

      if (!has_rest_keys && !has_agy && !has_local_llm) {
        std::cerr << " Error: no API keys found in " << env_path_
                  << ", unavailable: " << cfg.providers.deep_cli
                  << " and Ollama is not running\n";
        return;
      }

      last_proactive_time_.store(now_sec());
      bool for_cloud_ctx = !local_only_chat;
      std::string prompt = build_system_context(cfg, for_cloud_ctx);
      std::vector<MediaItem> attached_media;
      std::vector<std::string> clean_msgs;
      bool is_voice_turn = false;

      for (const auto &m : user_msgs) {
        if (m.rfind("[VOICE_FILE:", 0) == 0) {
          is_voice_turn = true;
          std::string wav_path = m.substr(12);
          if (!wav_path.empty() && wav_path.back() == ']') wav_path.pop_back();
          std::string b64 = read_audio_base64(wav_path);
          if (!b64.empty()) {
            attached_media.push_back({"audio/wav", b64});
            clean_msgs.push_back(
                "(" + cfg.persona.user_name +
                " sent a voice message — audio is attached. Start your reply with [HEARD: exact transcript of what " +
                cfg.persona.user_name + " said], then respond)");
          }
        } else {
          clean_msgs.push_back(m);
        }
      }

      std::string action_block;
      if (!system_trigger.empty()) {
        if (allow_silent) {
          action_block =
              "Background system event: " + system_trigger +
              "\nEvaluate context (active window, time of day, recent events, chat history). If it is better not to interrupt " +
              cfg.persona.user_name +
              " or the event is routine, output ONLY [SILENT] (optionally with [REMEMBER: ...]). Otherwise reply concisely (optional [SPEAK] on a paragraph or [LOOK] for screen).";
        } else {
          action_block =
              "System event: " + system_trigger + "\nReply to " +
              cfg.persona.user_name +
              " concisely (optional [SPEAK] on a paragraph, [LOOK] for screen, or [BRIDGE: ...] for game actions).";
        }
      } else {
        std::ostringstream joined;
        for (const auto &cm : clean_msgs) joined << "- " << cm << "\n";
        action_block =
            cfg.persona.user_name + " wrote (or spoke):\n" +
            joined.str() +
            "\nYour reply (put [SPEAK] only on paragraphs to voice; add [END_DIALOG] to end Live mode; or output ONLY [LOOK] / [CMD: command] / [DEEP], or use [BRIDGE: game | action | {}] / [DELEGATE: path | task]):";
      }

      std::string full_prompt = prompt + "\n\n" + action_block;
      std::string agy_model = keys.antigravity_model;
      bool has_looked = false;
      bool use_heavy = (!local_only_chat && !has_rest_keys && !has_local_llm &&
                        has_agy && attached_media.empty());
      int cmd_count = 0;
      bool is_proactive_turn = user_msgs.empty() && !system_trigger.empty();
      set_ai_state(use_heavy ? "deep" : "thinking",
                   use_heavy ? "Antigravity" : (prefer_local ? "Ollama" : "Request"),
                   use_heavy ? agy_model : "", "", "",
                   is_proactive_turn ? 1 : 0);

      for (int step = 0; step < (use_heavy ? 7 : 5); ++step) {
        if (is_generation_blocked(cfg.ai_mode)) return;

        std::string raw_text;
        if (use_heavy && attached_media.empty() && has_agy) {
          auto [agy_res, agy_code] =
              call_antigravity(agy_model, full_prompt, cfg);
          if (agy_code == 200 && !agy_res.empty()) {
            raw_text = agy_res;
          } else {
            std::cout << " Antigravity unavailable (" << agy_code
                      << ") -> fallback to primary stack\n";
            use_heavy = false;
            raw_text = call_model(full_prompt, attached_media, keys, cfg,
                                  prefer_local, allow_cloud_chat, allow_local);
          }
        } else {
          raw_text = call_model(full_prompt, attached_media, keys, cfg,
                                prefer_local, allow_cloud_chat, allow_local);
        }

        if (raw_text.empty()) {
          emit_ai_event("error", "Model did not respond");
          return;
        }

        if (!use_heavy && attached_media.empty() && has_agy && step == 0 &&
            std::regex_search(raw_text, re_cache::DEEP_TAG)) {
          use_heavy = true;
          std::cout << " Complex request [DEEP] -> escalated to Antigravity ("
                    << (agy_model.empty() ? "default" : agy_model) << ")\n";
          log_event("agy_escalate", "Escalated via [DEEP]");
          set_ai_state("deep", "Antigravity", agy_model, "deep", agy_model);
          if (!target_tty.empty() && fs::exists(target_tty)) {
            std::ofstream tty_out(target_tty);
            tty_out << "\r\033[K\033[90m Escalating to Antigravity...\033[0m\n";
          }
          if (amode == "private") {
            // В приватном режиме собираем чистый облачный контекст без телеметрии и local-памяти
            full_prompt = build_system_context(cfg, true) + "\n\n" + action_block;
          }
          full_prompt +=
              "\n\nTask escalated as complex ([DEEP]). Verify everything needed via [CMD: ...] and provide a thorough, accurate answer:";
          continue;
        }

        std::smatch heard_match;
        if (std::regex_search(raw_text, heard_match, re_cache::HEARD_CAPTURE) &&
            voice_msg_id > 0) {
          std::string heard_text = trim_str(heard_match[1].str());
          std::cout << " Voice recognized: " << heard_text << "\n";
          update_message_content(voice_msg_id, " " + heard_text);
          voice_msg_id = 0;
        }

        for (auto it = std::sregex_iterator(raw_text.begin(), raw_text.end(),
                                            re_cache::REM_CAPTURE);
             it != std::sregex_iterator(); ++it) {
          save_long_term_fact((*it)[1].str(), true);
          emit_ai_event("memory_add", (*it)[1].str());
        }

        for (auto it = std::sregex_iterator(raw_text.begin(), raw_text.end(),
                                            re_cache::FORGET_CAPTURE);
             it != std::sregex_iterator(); ++it) {
          try {
            int fid = std::stoi((*it)[1].str());
            if (delete_long_term_fact(fid)) {
              emit_ai_event("memory_del", "#" + std::to_string(fid));
              std::cout << " [LTM] Deleted fact #" << fid
                        << " (reindexed)\n";
            }
          } catch (...) {
          }
        }

        for (auto it = std::sregex_iterator(raw_text.begin(), raw_text.end(),
                                            re_cache::REM_GAME_CAPTURE);
             it != std::sregex_iterator(); ++it) {
          save_game_fact((*it)[1].str(), (*it)[2].str());
          emit_ai_event("memory_add",
                        trim_str((*it)[1].str()) + ": " +
                            trim_str((*it)[2].str()));
        }

        for (auto it = std::sregex_iterator(raw_text.begin(), raw_text.end(),
                                            re_cache::FORGET_GAME_CAPTURE);
             it != std::sregex_iterator(); ++it) {
          try {
            std::string gid = trim_str((*it)[1].str());
            int gidx = std::stoi((*it)[2].str());
            if (delete_game_fact(gid, gidx)) {
              emit_ai_event("memory_del", gid + " #" + std::to_string(gidx));
              std::cout << " [" << gid << "] Deleted game fact #" << gidx
                        << " (reindexed)\n";
            }
          } catch (...) {
          }
        }

        auto bridge_calls = parse_bridge_tags(raw_text);
        for (const auto &bc : bridge_calls) {
          std::string br_res =
              bridge_hub_.send_action(bc.game_id, bc.action, bc.params);
          std::cout << " " << br_res << "\n";
          log_event("bridge_action", bc.game_id + ":" + bc.action);
          emit_ai_event("bridge_action", bc.game_id + ":" + bc.action);
        }

        if (allow_silent && user_msgs.empty() &&
            std::regex_search(raw_text, re_cache::SILENT_TAG)) {
          last_proactive_time_.store(now_sec());
          log_event("proactive_silent",
                    "Event logged silently: " +
                        utf8_truncate(system_trigger, 120));
          emit_ai_event("silent", utf8_truncate(system_trigger, 80));
          std::cout << " [SILENT] " << cfg.persona.name
                    << " chose to stay silent.\n";
          return;
        }

        if (std::regex_search(raw_text, re_cache::LOOK_TAG) && step < 2 &&
            !has_looked) {
          has_looked = true;
          if (local_only_chat && resolve_ollama_models(cfg, true).empty()) {
            std::string warn =
                "No local vision model in Ollama: in '" +
                amode + "' mode screen capture is not sent to cloud.";
            log_message("nitra", warn, "local");
            if (!target_tty.empty() && fs::exists(target_tty)) {
              std::ofstream tty_out(target_tty);
              tty_out << "\r\033[K\033[1;33m " << cfg.persona.name << ":\033[0m "
                      << warn << "\n";
            }
            return;
          }
          std::cout << " " << cfg.persona.name << " is looking at the screen...\n";
          log_event("screen_look", "Screen capture");
          log_message("cmd", "Looking at screen (screenshot)");
          if (!target_tty.empty() && fs::exists(target_tty)) {
            std::ofstream tty_out(target_tty);
            tty_out << "\r\033[K\033[90m Executed: [LOOK] Screen capture\033[0m\n";
          }
          set_ai_state("looking", "Screen capture", "", "look", "screen");
          std::string img_b64 = capture_screen_base64();
          if (!img_b64.empty()) {
            attached_media.push_back({"image/jpeg", img_b64});
            full_prompt +=
                "\n\nYou requested [LOOK]. The current screenshot is attached. Inspect it carefully and reply naturally:";
            set_ai_state(use_heavy ? "deep" : "thinking", "Analyzing screen");
            continue;
          } else {
            set_ai_state(use_heavy ? "deep" : "thinking", "Screenshot failed");
          }
        }

        std::smatch del_match;
        if (std::regex_search(raw_text, del_match,
                              re_cache::DELEGATE_CAPTURE)) {
          if (!allow_cloud_agents) {
            log_message("cmd", "[DELEGATE] is disabled in offline mode", "local");
            raw_text = std::regex_replace(raw_text, re_cache::DELEGATE_TAG, "");
          } else {
            std::string work_dir = trim_str(del_match[1].str());
            std::string agent_task = trim_str(del_match[2].str());
            std::cout << " " << cfg.persona.name
                      << " delegating coding task in " << work_dir
                      << ": " << agent_task << "\n";
            log_event("delegate_agent", work_dir + " -> " + agent_task);
            log_message("cmd", "Started coding agent in " + work_dir);

            std::string del_primary = cfg.providers.delegate_primary;
            std::string del_fallback = cfg.providers.delegate_fallback;
            active_delegates_.fetch_add(1);
            emit_ai_event("delegate_start", work_dir);
            std::thread([this, work_dir, agent_task, agy_model, del_primary,
                         del_fallback]() {
              int exit_code = 0;
              struct DelegateGuard {
                NitraAgent &self;
                std::string dir;
                int &code;
                ~DelegateGuard() {
                  self.active_delegates_.fetch_sub(1);
                  self.emit_ai_event("delegate_done",
                                     dir + " (exit " + std::to_string(code) +
                                         ")");
                }
              } del_guard{*this, work_dir, exit_code};
              std::string report;
              std::string used_agent = del_fallback;

              if (!del_primary.empty() && has_binary(del_primary)) {
                used_agent = del_primary;
                std::string agy_cmd = "cd " + escape_sh_single(work_dir) +
                                      " && " + escape_sh_single(del_primary) +
                                      " --add-dir " + escape_sh_single(work_dir);
                if (!agy_model.empty()) {
                  agy_cmd += " --model " + escape_sh_single(agy_model);
                }
                agy_cmd += " --mode auto --output-format text -p " +
                           escape_sh_single(agent_task);
                report = run_cmd(agy_cmd, &exit_code);
              } else {
                exit_code = 127;
              }

              if (exit_code != 0 && !del_fallback.empty()) {
                std::cerr << " [DELEGATE] " << del_primary
                          << " exited with code " << exit_code
                          << " -> fallback to " << del_fallback << "\n";
                used_agent = del_fallback + " (fallback)";
                std::string fallback_cmd =
                    "set -a; source " + escape_sh_single(env_path_.string()) +
                    " 2>/dev/null; set +a; cd " + escape_sh_single(work_dir) +
                    " && " + escape_sh_single(del_fallback) + " run " +
                    escape_sh_single(agent_task);
                report = run_cmd(fallback_cmd, &exit_code);
              }

              if (report.size() > 6000) {
                report = report.substr(report.size() - 6000);
              }

              std::string trigger_msg =
                  "Background coding agent [" + used_agent +
                  "] finished in " + work_dir +
                  " (exit code " + std::to_string(exit_code) +
                  ").\nAgent output:\n" + report +
                  "\nBriefly report what was done.";

              asio::post(ioc_, [this, trigger_msg]() {
                auto cur_cfg = get_configs();
                if (!is_generation_blocked(cur_cfg.ai_mode)) {
                  trigger_async_generation({}, trigger_msg);
                }
              });
            }).detach();

            raw_text = std::regex_replace(raw_text, re_cache::DELEGATE_TAG, "");
          }
        }

        std::smatch cmd_match;
        int max_cmd_step = use_heavy ? 6 : 4;
        if (std::regex_search(raw_text, cmd_match, re_cache::CMD_CAPTURE) &&
            step < max_cmd_step) {
          std::string cmd_to_run = trim_str(cmd_match[1].str());
          ++cmd_count;
          std::cout << " " << cfg.persona.name
                    << " running command: " << cmd_to_run << "\n";
          log_event("shell_cmd", cmd_to_run);
          log_message("cmd", cmd_to_run);
          set_ai_state("cmd", cmd_to_run, "", "cmd", cmd_to_run);
          std::string cmd_output =
              execute_shell_command(cmd_to_run, cfg.daemon);
          if (!target_tty.empty() && fs::exists(target_tty)) {
            int lines_cnt = static_cast<int>(std::count(
                                cmd_output.begin(), cmd_output.end(), '\n')) +
                            1;
            std::ofstream tty_out(target_tty);
            tty_out << "\r\033[K\033[90m Executed: " << cmd_to_run
                    << " (lines: " << lines_cnt << ")\033[0m\n";
          }

          if (!use_heavy && !local_only_chat && attached_media.empty() &&
              has_agy &&
              (cmd_count >= 2 ||
               cmd_output.size() >= cfg.providers.cmd_escalate_bytes)) {
            use_heavy = true;
            std::cout << " Command chain escalated to Antigravity ("
                      << (agy_model.empty() ? "default" : agy_model) << ")\n";
            log_event("agy_escalate",
                      "Auto-escalated CMD chain (" +
                          std::to_string(cmd_count) + " steps, " +
                          std::to_string(cmd_output.size()) + " bytes)");
            if (!target_tty.empty() && fs::exists(target_tty)) {
              std::ofstream tty_out(target_tty);
              tty_out << "\r\033[K\033[90m Escalating analysis to Antigravity...\033[0m\n";
            }
          }

          full_prompt +=
              "\n\nTerminal command: [CMD: " + cmd_to_run +
              "]\nOutput:\n" + cmd_output +
              "\n\nReply based on this output (or issue another [CMD: ...] if more data is needed):";
          std::this_thread::sleep_for(std::chrono::seconds(use_heavy ? 1 : 2));
          set_ai_state(use_heavy ? "deep" : "thinking",
                       use_heavy ? "Antigravity" : "Analyzing output",
                       use_heavy ? agy_model : "");
          continue;
        }

        bool voice_fallback = in_live_dialog_.load() || is_voice_turn;
        bool wants_end_dialog =
            std::regex_search(raw_text, re_cache::END_DIALOG_TAG);

        auto parts = split_clean_messages(raw_text, cfg, voice_fallback);
        if (!parts.empty()) {
          emit_ai_event("reply", parts.front().text);
        }
        for (const auto &p : parts) {
          log_message("nitra", p.text);
          bridge_hub_.broadcast_speech(p.text);
          if (!target_tty.empty() && fs::exists(target_tty)) {
            std::ofstream tty_out(target_tty);
            tty_out << "\r\033[K\033[1;35m " << cfg.persona.name << ":\033[0m "
                    << p.text << "\n";
          }
          std::string notif_cmd =
              "notify-send -a " + escape_sh_single(cfg.persona.name) + " " +
              escape_sh_single(" " + cfg.persona.name) + " " +
              escape_sh_single(p.text) + " >/dev/null 2>&1";
          std::system(notif_cmd.c_str());

          if (p.speak) {
            set_ai_state("speaking", p.text);
            if (in_live_dialog_.load())
              hud_notify(cfg.daemon.hud_path, "key_hold", cfg.persona.badge,
                         cfg.persona.name + " speaking...");
            speak_text_sync(p.text, cfg.persona);
          } else {
            set_ai_state(baseline_ai_state());
            int ms = std::min(
                3500, std::max(1000, static_cast<int>(p.text.size() * 18)));
            std::this_thread::sleep_for(std::chrono::milliseconds(ms));
          }
        }

        if (wants_end_dialog && in_live_dialog_.load()) {
          std::cout << " " << cfg.persona.name
                    << " ended live dialog via [END_DIALOG].\n";
          stop_live_dialog(false);
        }
        return;
      }
    } catch (const std::exception &e) {
      std::cerr << " Worker error: " << e.what() << "\n";
    }
  }

  std::string detect_mic_source() {
    std::string mic_src = run_cmd("pactl get-default-source");
    if (mic_src.empty() || mic_src.find(".monitor") != std::string::npos) {
      std::istringstream ss(run_cmd("pactl list short sources"));
      std::string line;
      mic_src.clear();
      while (std::getline(ss, line)) {
        std::istringstream ls(line);
        std::string idx, name;
        if ((ls >> idx >> name) && name.find(".monitor") == std::string::npos) {
          mic_src = name;
          break;
        }
      }
    }
    return mic_src;
  }

  bool run_live_ws_session(const std::string &model_id, const ApiKeys &keys,
                           const nitra::ConfigBundle &cfg) {
    SpawnedPipe out_pipe;
    SpawnedPipe in_pipe;
    try {
      asio::io_context live_ioc;
      ssl::context ssl_ctx(ssl::context::tlsv12_client);
      ssl_ctx.set_default_verify_paths();

      websocket::stream<beast::ssl_stream<tcp::socket>> ws(live_ioc, ssl_ctx);
      tcp::resolver resolver(live_ioc);
      auto results = resolver.resolve(
          tcp::v4(), "generativelanguage.googleapis.com", "443");
      asio::connect(beast::get_lowest_layer(ws), results);

      if (!SSL_set_tlsext_host_name(ws.next_layer().native_handle(),
                                    "generativelanguage.googleapis.com")) {
        throw std::runtime_error("Failed to set TLS SNI");
      }

      ws.next_layer().handshake(ssl::stream_base::client);
      std::string target =
          "/ws/google.ai.generativelanguage.v1beta.GenerativeService."
          "BidiGenerateContent?key=" +
          keys.google;
      ws.handshake("generativelanguage.googleapis.com", target);
      ws.text(true);

      json setup_msg = {
          {"setup",
           {{"model", "models/" + model_id},
            {"generationConfig",
             {{"responseModalities", json::array({"AUDIO"})},
              {"speechConfig",
               {{"voiceConfig",
                 {{"prebuiltVoiceConfig",
                   {{"voiceName", cfg.persona.live_voice}}}}}}}}},
            {"inputAudioTranscription", json::object()},
            {"outputAudioTranscription", json::object()},
            {"systemInstruction",
             {{"parts",
               json::array({{{"text", build_live_system_instruction(cfg)}}})}}},
            {"tools",
             json::array(
                 {{{"functionDeclarations",
                    json::array(
                        {{{"name", "run_shell_command"},
                          {"description",
                           "Execute a bash command on the host"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"command",
                               {{"type", "STRING"},
                                {"description", "Bash command to run"}}}}},
                            {"required", json::array({"command"})}}}},
                         {{"name", "look_at_screen"},
                          {"description", "Capture a screenshot of the current screen"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties", json::object()}}}},
                         {{"name", "get_bridge_state"},
                          {"description",
                           "Get live state of connected game bridges"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties", json::object()}}}},
                         {{"name", "remember_fact"},
                          {"description",
                           "Save a persistent fact about the user"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"fact",
                               {{"type", "STRING"},
                                {"description",
                                 "Concise fact text"}}}}},
                            {"required", json::array({"fact"})}}}},
                         {{"name", "forget_fact"},
                          {"description",
                           "Delete a persistent fact by ID"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"fact_id",
                               {{"type", "INTEGER"},
                                {"description", "Fact ID (#id)"}}}}},
                            {"required", json::array({"fact_id"})}}}},
                         {{"name", "bridge_action"},
                          {"description",
                           "Send an avatar control action to a game bridge"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"game_id",
                               {{"type", "STRING"},
                                {"description", "Game ID (e.g. minecraft)"}}},
                              {"action",
                               {{"type", "STRING"},
                                {"description", "Action name"}}},
                              {"params_json",
                               {{"type", "STRING"},
                                {"description",
                                 "JSON object string with action parameters"}}}}},
                            {"required", json::array({"game_id", "action"})}}}},
                         {{"name", "remember_game_fact"},
                          {"description",
                           "Save a fact to per-game memory"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"game_id",
                               {{"type", "STRING"},
                                {"description", "Game ID"}}},
                              {"fact",
                               {{"type", "STRING"},
                                {"description", "Concise game fact"}}},
                              {"category",
                               {{"type", "STRING"},
                                {"description",
                                 "Category (coords, goal, item, general)"}}}}},
                            {"required", json::array({"game_id", "fact"})}}}},
                         {{"name", "forget_game_fact"},
                          {"description",
                           "Delete a per-game fact by index"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties",
                             {{"game_id",
                               {{"type", "STRING"},
                                {"description", "Game ID"}}},
                              {"fact_idx",
                               {{"type", "INTEGER"},
                                {"description",
                                 "Game fact index (#idx)"}}}}},
                            {"required",
                             json::array({"game_id", "fact_idx"})}}}},
                         {{"name", "end_dialog"},
                          {"description", "End the live voice dialog"},
                          {"parameters",
                           {{"type", "OBJECT"},
                            {"properties", json::object()}}}}})}}})}}}};

      ws.write(asio::buffer(
          setup_msg.dump(-1, ' ', false, json::error_handler_t::replace)));

      beast::flat_buffer init_buf;
      ws.read(init_buf);
      std::string init_raw = beast::buffers_to_string(init_buf.data());
      auto init_json = json::parse(init_raw, nullptr, false);
      if (init_json.is_discarded() || init_json.contains("error")) {
        std::cerr << " Live setup rejected (" << model_id << "): " << init_raw
                  << "\n";
        return false;
      }

      std::cout << " Live WebSocket active: " << model_id << "\n";
      hud_notify(cfg.daemon.hud_path, "key_hold", cfg.persona.badge,
                 "Live: " + model_id);
      bool live_speaking = false;
      set_ai_state("listening", "Live Audio", model_id, "live_start", model_id,
                   0);

      if (has_binary("pacat")) {
        out_pipe = spawn_pipe_write({"pacat", "--playback", "--raw",
                                     "--format=s16le", "--rate=24000",
                                     "--channels=1", "--latency-msec=40"});
      } else if (has_binary("pw-cat")) {
        out_pipe = spawn_pipe_write({"pw-cat", "-p", "--raw", "--format=s16",
                                     "--rate=24000", "--channels=1", "-"});
      } else {
        out_pipe = spawn_pipe_write({"aplay", "-f", "S16_LE", "-c", "1", "-r",
                                     "24000", "-t", "raw", "-"});
      }

      std::string mic_src = detect_mic_source();
      if (has_binary("parec")) {
        std::vector<std::string> rec_args = {
            "parec",        "--raw",        "--format=s16le",
            "--rate=16000", "--channels=1", "--latency-msec=40"};
        if (!mic_src.empty())
          rec_args.push_back("--device=" + mic_src);
        in_pipe = spawn_pipe_read(rec_args);
      } else {
        in_pipe = spawn_pipe_read({"arecord", "-f", "S16_LE", "-c", "1", "-r",
                                   "16000", "-t", "raw", "-"});
      }

      if (!out_pipe.valid() || !in_pipe.valid()) {
        in_pipe.terminate_and_close();
        out_pipe.terminate_and_close();
        return false;
      }

      std::atomic<bool> session_alive{true};
      std::deque<std::string> write_queue;
      bool writing = false;
      std::string cur_user_transcript;
      std::string cur_nitra_transcript;
      std::vector<std::thread> tool_threads;

      std::function<void()> do_write_next;
      do_write_next = [&]() {
        if (!session_alive.load() || write_queue.empty()) {
          writing = false;
          return;
        }
        writing = true;
        ws.async_write(asio::buffer(write_queue.front()),
                       [&](beast::error_code ec, std::size_t) {
                         if (ec) {
                           if (in_live_dialog_.load() && session_alive.load())
                             std::cerr << " Live WS write error: " << ec.message() << "\n";
                           session_alive.store(false);
                           live_ioc.stop();
                           return;
                         }
                         write_queue.pop_front();
                         do_write_next();
                       });
      };

      auto enqueue_write = [&](std::string msg) {
        asio::post(live_ioc, [&, m = std::move(msg)]() mutable {
          if (!session_alive.load())
            return;
          while (write_queue.size() > 25) {
            if (writing && write_queue.size() > 1)
              write_queue.erase(write_queue.begin() + 1);
            else if (!writing)
              write_queue.pop_front();
            else
              break;
          }
          write_queue.push_back(std::move(m));
          if (!writing)
            do_write_next();
        });
      };

      auto flush_user_transcript = [&]() {
        std::string u = trim_str(cur_user_transcript);
        if (!u.empty()) {
          log_message("user", " " + u);
          cur_user_transcript.clear();
        }
      };

      auto flush_nitra_transcript = [&]() {
        std::string n = trim_str(cur_nitra_transcript);
        if (!n.empty()) {
          log_message("nitra", n);
          bridge_hub_.broadcast_speech(n);
          cur_nitra_transcript.clear();
        }
      };

      beast::flat_buffer read_buf;
      std::function<void()> do_read;
      do_read = [&]() {
        ws.async_read(read_buf, [&](beast::error_code ec, std::size_t) {
          if (ec) {
            if (in_live_dialog_.load() && session_alive.load()) {
              std::cerr << " Live WS read error: " << ec.message();
              if (ws.reason().code != 0 || !ws.reason().reason.empty())
                std::cerr << " (close " << ws.reason().code << ": " << ws.reason().reason << ")";
              std::cerr << "\n";
            }
            session_alive.store(false);
            live_ioc.stop();
            return;
          }

          std::string raw = beast::buffers_to_string(read_buf.data());
          read_buf.consume(read_buf.size());

          auto j = json::parse(raw, nullptr, false);
          if (!j.is_discarded()) {
            if (j.contains("serverContent")) {
              const auto &sc = j["serverContent"];

              if (sc.contains("inputTranscription") &&
                  sc["inputTranscription"].contains("text") &&
                  sc["inputTranscription"]["text"].is_string()) {
                cur_user_transcript +=
                    sc["inputTranscription"]["text"].get<std::string>();
              }

              if (sc.contains("outputTranscription") &&
                  sc["outputTranscription"].contains("text") &&
                  sc["outputTranscription"]["text"].is_string()) {
                flush_user_transcript();
                cur_nitra_transcript +=
                    sc["outputTranscription"]["text"].get<std::string>();
              }

              if (sc.contains("modelTurn") &&
                  sc["modelTurn"].contains("parts") &&
                  sc["modelTurn"]["parts"].is_array()) {
                flush_user_transcript();
                for (const auto &part : sc["modelTurn"]["parts"]) {
                  if (part.contains("inlineData") &&
                      part["inlineData"].contains("data")) {
                    std::string mime = part["inlineData"].value("mimeType", "");
                    if (mime.rfind("audio/pcm", 0) == 0) {
                      auto pcm = base64_decode(
                          part["inlineData"]["data"].get<std::string>());
                      if (!pcm.empty() && out_pipe.fd >= 0) {
                        if (!live_speaking) {
                          live_speaking = true;
                          set_ai_state("speaking", "Live Audio", model_id);
                        }
                        [[maybe_unused]] ssize_t w =
                            ::write(out_pipe.fd, pcm.data(), pcm.size());
                      }
                    }
                  }
                }
              }

              if (sc.value("turnComplete", false) ||
                  sc.value("interrupted", false)) {
                flush_user_transcript();
                flush_nitra_transcript();
                last_proactive_time_.store(now_sec());
                if (live_speaking) {
                  live_speaking = false;
                  set_ai_state("listening", "Live Audio", model_id);
                }
              }
            }

            if (j.contains("toolCall") &&
                j["toolCall"].contains("functionCalls") &&
                j["toolCall"]["functionCalls"].is_array()) {
              for (const auto &fc : j["toolCall"]["functionCalls"]) {
                std::string call_id = fc.value("id", "");
                std::string fname = fc.value("name", "");
                json args = fc.contains("args") ? fc["args"] : json::object();

                tool_threads.emplace_back([this, &session_alive, &enqueue_write,
                                           cfg, model_id, call_id, fname,
                                           args]() {
                  std::string result_str = "OK";
                  if (fname == "run_shell_command") {
                    std::string cmd = args.value("command", "");
                    std::cout << " [Live] " << cfg.persona.name
                              << " executing: " << cmd << "\n";
                    log_event("shell_cmd", cmd);
                    log_message("cmd", cmd);
                    set_ai_state("cmd", cmd, model_id, "cmd", cmd);
                    result_str = execute_shell_command(cmd, cfg.daemon);
                  } else if (fname == "look_at_screen") {
                    std::cout << " [Live] " << cfg.persona.name
                              << " is looking at the screen...\n";
                    log_event("screen_look", "Screen capture (Live)");
                    log_message("cmd", "Looking at screen (screenshot)");
                    set_ai_state("looking", "Screenshot (Live)", model_id, "look",
                                 "screen");
                    std::string img_b64 = capture_screen_base64();
                    if (!img_b64.empty() && session_alive.load()) {
                      json img_msg = {
                          {"realtimeInput",
                           {{"video",
                             {{"mimeType", "image/jpeg"},
                              {"data", img_b64}}}}}};
                      enqueue_write(img_msg.dump());
                      result_str = "Screenshot sent.";
                    } else {
                      result_str = "Failed to capture screenshot.";
                    }
                  } else if (fname == "get_bridge_state") {
                    std::string st = bridge_hub_.build_context_block();
                    result_str =
                        st.empty() ? "No active game bridges." : st;
                  } else if (fname == "remember_fact") {
                    std::string ftxt = args.value("fact", "");
                    save_long_term_fact(ftxt, true);
                    emit_ai_event("memory_add", ftxt);
                    result_str = "Fact saved.";
                  } else if (fname == "forget_fact") {
                    int fid = args.value("fact_id", 0);
                    bool ok = delete_long_term_fact(fid);
                    if (ok)
                      emit_ai_event("memory_del", "#" + std::to_string(fid));
                    result_str = ok ? "Fact deleted, IDs reindexed."
                                    : "Fact ID not found.";
                  } else if (fname == "bridge_action") {
                    std::string gid = args.value("game_id", "");
                    std::string act = args.value("action", "");
                    json params = json::object();
                    if (args.contains("params_json")) {
                      if (args["params_json"].is_string()) {
                        auto parsed =
                            json::parse(args["params_json"].get<std::string>(),
                                        nullptr, false);
                        if (!parsed.is_discarded() && parsed.is_object())
                          params = std::move(parsed);
                      } else if (args["params_json"].is_object()) {
                        params = args["params_json"];
                      }
                    }
                    result_str = bridge_hub_.send_action(gid, act, params);
                    std::cout << " [Live] " << result_str << "\n";
                    log_event("bridge_action", gid + ":" + act);
                    emit_ai_event("bridge_action", gid + ":" + act);
                  } else if (fname == "remember_game_fact") {
                    std::string gid = args.value("game_id", "");
                    std::string gfact = args.value("fact", "");
                    save_game_fact(gid, gfact,
                                   args.value("category", "general"));
                    emit_ai_event("memory_add", gid + ": " + gfact);
                    result_str = "Game fact saved.";
                  } else if (fname == "forget_game_fact") {
                    std::string gid = args.value("game_id", "");
                    int gidx = args.value("fact_idx", 0);
                    bool ok = delete_game_fact(gid, gidx);
                    if (ok)
                      emit_ai_event("memory_del",
                                    gid + " #" + std::to_string(gidx));
                    result_str = ok ? "Game fact deleted, indices reindexed."
                                    : "Game fact not found.";
                  } else if (fname == "end_dialog") {
                    std::cout << " [Live] " << cfg.persona.name
                              << " ended live dialog.\n";
                    stop_live_dialog(false);
                    result_str = "Dialog ended.";
                  }

                  if (session_alive.load()) {
                    if (in_live_dialog_.load() && fname != "end_dialog") {
                      set_ai_state("listening", "Live Audio", model_id);
                    }
                    json resp = {
                        {"toolResponse",
                         {{"functionResponses",
                           json::array(
                               {{{"id", call_id},
                                 {"name", fname},
                                 {"response", {{"result", result_str}}}}})}}}};
                    enqueue_write(resp.dump(-1, ' ', false,
                                            json::error_handler_t::replace));
                  }
                });
              }
            }
          }

          if (session_alive.load() && in_live_dialog_.load() &&
              !cloud_paused_.load()) {
            do_read();
          } else {
            session_alive.store(false);
            live_ioc.stop();
          }
        });
      };

      asio::steady_timer stop_timer(live_ioc);
      std::function<void()> check_stop;
      check_stop = [&]() {
        if (!in_live_dialog_.load() || cloud_paused_.load() ||
            !session_alive.load()) {
          session_alive.store(false);
          beast::error_code ignored;
          beast::get_lowest_layer(ws).cancel(ignored);
          beast::get_lowest_layer(ws).close(ignored);
          live_ioc.stop();
          return;
        }
        stop_timer.expires_after(std::chrono::milliseconds(200));
        stop_timer.async_wait([&](const boost::system::error_code &ec) {
          if (!ec)
            check_stop();
        });
      };

      int rec_fd = in_pipe.fd;
      std::thread mic_thread([&]() {
        std::vector<uint8_t> pcm_buf(3200);
        while (session_alive.load() && in_live_dialog_.load() &&
               !cloud_paused_.load()) {
          ssize_t n = ::read(rec_fd, pcm_buf.data(), pcm_buf.size());
          if (n <= 0) {
            if (n < 0 && errno == EINTR)
              continue;
            break;
          }
          std::vector<uint8_t> chunk(pcm_buf.begin(), pcm_buf.begin() + n);
          json msg = {{"realtimeInput",
                       {{"audio",
                         {{"mimeType", "audio/pcm;rate=16000"},
                          {"data", base64_encode(chunk)}}}}}};
          enqueue_write(msg.dump());
        }
      });

      do_read();
      check_stop();
      live_ioc.run();

      session_alive.store(false);
      in_pipe.terminate_and_close();
      if (mic_thread.joinable())
        mic_thread.join();
      for (auto &t : tool_threads) {
        if (t.joinable())
          t.join();
      }
      flush_user_transcript();
      flush_nitra_transcript();

      out_pipe.terminate_and_close();
      return true;
    } catch (const std::exception &e) {
      in_pipe.terminate_and_close();
      out_pipe.terminate_and_close();
      std::cerr << " Live WebSocket error (" << model_id << "): " << e.what()
                << "\n";
      return false;
    }
  }

  std::string record_voice_vad() {
    const std::string out_wav = "/tmp/nitra_live.wav";
    std::string mic_src = detect_mic_source();

    SpawnedPipe rec;
    if (has_binary("parec")) {
      std::vector<std::string> args = {"parec",          "--raw",
                                       "--format=s16le", "--rate=16000",
                                       "--channels=1",   "--latency-msec=40"};
      if (!mic_src.empty())
        args.push_back("--device=" + mic_src);
      rec = spawn_pipe_read(args);
    } else {
      rec = spawn_pipe_read({"arecord", "-f", "S16_LE", "-c", "1", "-r",
                             "16000", "-t", "raw", "-"});
    }
    if (!rec.valid())
      return "";

    std::vector<uint8_t> audio_frames;
    bool has_spoken = false;
    double silence_start = 0.0;
    double start_time = now_sec();
    std::vector<int16_t> samples(1600);

    while (in_live_dialog_.load() && !cloud_paused_.load()) {
      ssize_t bytes =
          ::read(rec.fd, samples.data(), samples.size() * sizeof(int16_t));
      if (bytes <= 0) {
        if (bytes < 0 && errno == EINTR)
          continue;
        break;
      }
      size_t n = static_cast<size_t>(bytes) / sizeof(int16_t);
      if (n == 0)
        continue;

      const uint8_t *raw_ptr =
          reinterpret_cast<const uint8_t *>(samples.data());
      audio_frames.insert(audio_frames.end(), raw_ptr,
                          raw_ptr + n * sizeof(int16_t));

      double sum_sq = 0.0;
      for (size_t i = 0; i < n; ++i) {
        double s = samples[i];
        sum_sq += s * s;
      }
      double rms = std::sqrt(sum_sq / static_cast<double>(n));

      if (rms > 300.0) {
        has_spoken = true;
        silence_start = 0.0;
      } else if (has_spoken) {
        if (silence_start == 0.0)
          silence_start = now_sec();
        else if ((now_sec() - silence_start) >= 1.3)
          break;
      }

      double elapsed = now_sec() - start_time;
      if (!has_spoken && elapsed >= 8.0)
        break;
      if (elapsed >= 22.0)
        break;
    }
    rec.terminate_and_close();

    if (!has_spoken || audio_frames.size() < 8000)
      return "";

    std::ofstream f(out_wav, std::ios::binary);
    if (!f.is_open())
      return "";
    uint32_t data_len = static_cast<uint32_t>(audio_frames.size());
    uint32_t riff_len = data_len + 36;
    uint32_t fmt_len = 16, sample_rate = 16000, byte_rate = 32000;
    uint16_t audio_fmt = 1, channels = 1, block_align = 2, bits_per_sample = 16;

    f.write("RIFF", 4);
    f.write(reinterpret_cast<const char *>(&riff_len), 4);
    f.write("WAVEfmt ", 8);
    f.write(reinterpret_cast<const char *>(&fmt_len), 4);
    f.write(reinterpret_cast<const char *>(&audio_fmt), 2);
    f.write(reinterpret_cast<const char *>(&channels), 2);
    f.write(reinterpret_cast<const char *>(&sample_rate), 4);
    f.write(reinterpret_cast<const char *>(&byte_rate), 4);
    f.write(reinterpret_cast<const char *>(&block_align), 2);
    f.write(reinterpret_cast<const char *>(&bits_per_sample), 2);
    f.write("data", 4);
    f.write(reinterpret_cast<const char *>(&data_len), 4);
    f.write(reinterpret_cast<const char *>(audio_frames.data()), data_len);
    return out_wav;
  }

  void live_dialog_loop() {
    nitra::ConfigBundle cfg = reload_configs();
    struct LiveGuard {
      NitraAgent &self;
      std::string flag_file;
      std::string hud_path;
      std::string badge;
      ~LiveGuard() {
        if (self.in_live_dialog_.exchange(false)) {
          if (fs::exists(flag_file))
            fs::remove(flag_file);
          hud_notify(hud_path, "key_hold_clear", badge, "Dialog ended");
          self.set_ai_state(self.cloud_paused_.load() ? "paused" : "idle", "",
                            "", "live_stop", "", 0);
        }
      }
    } live_guard{*this, cfg.daemon.live_flag_file, cfg.daemon.hud_path,
                 cfg.persona.badge};

    ApiKeys keys = reload_api_keys(cfg.providers);
    auto models = resolve_live_models(keys, cfg.providers);

    if (!keys.google.empty() && !models.empty()) {
      for (const auto &model_id : models) {
        if (!in_live_dialog_.load() || cloud_paused_.load())
          return;
        if (run_live_ws_session(model_id, keys, cfg)) {
          if (!in_live_dialog_.load() || cloud_paused_.load())
            return;
          std::this_thread::sleep_for(std::chrono::milliseconds(500));
        }
      }
    }

    if (!in_live_dialog_.load() || cloud_paused_.load())
      return;
    std::cout << " Falling back to voice mode (VAD + REST)...\n";
    set_ai_state("speaking", "Online, listening.");
    speak_text_sync("Online, listening.", cfg.persona);
    while (in_live_dialog_.load() && !cloud_paused_.load()) {
      set_ai_state("listening", "VAD");
      hud_notify(cfg.daemon.hud_path, "key_hold", cfg.persona.badge,
                 cfg.persona.name + " listening (fallback)...");
      std::string wav_file = record_voice_vad();
      if (!in_live_dialog_.load() || cloud_paused_.load())
        break;

      if (!wav_file.empty()) {
        hud_notify(cfg.daemon.hud_path, "key_hold", cfg.persona.badge,
                   cfg.persona.name + " thinking...");
        int vid = log_message("user", " [Voice message...]");
        set_ai_state("thinking", "Voice");
        is_generating_.store(true);
        generate_response_worker({"[VOICE_FILE:" + wav_file + "]"}, "", "",
                                 vid);
      } else {
        std::this_thread::sleep_for(std::chrono::milliseconds(300));
      }
    }
  }

  void trigger_async_generation(std::vector<std::string> batch,
                                std::string system_trigger = "",
                                bool allow_silent = false) {
    auto cfg = get_configs();
    if (is_generation_blocked(cfg.ai_mode)) return;
    if (is_generating_.exchange(true)) return;
    std::string tty = last_tty_;
    int vid = last_voice_msg_id_;
    last_tty_.clear();
    last_voice_msg_id_ = 0;

    std::thread(&NitraAgent::generate_response_worker, this, std::move(batch),
                std::move(system_trigger), std::move(tty), vid, allow_silent)
        .detach();
  }

  void schedule_response(int delay_ms) {
    response_timer_.expires_after(std::chrono::milliseconds(delay_ms));
    response_timer_.async_wait([this](const boost::system::error_code &ec) {
      auto cfg = get_configs();
      bool block_by_game = is_gaming_ && !bridge_hub_.has_active_bridges();
      if (ec || user_is_typing_ || block_by_game ||
          is_generation_blocked(cfg.ai_mode) || msg_queue_.empty()) {
        return;
      }
      if (is_generating_.load()) {
        schedule_response(1000);
        return;
      }
      auto batch = std::move(msg_queue_);
      msg_queue_.clear();
      trigger_async_generation(std::move(batch));
    });
  }

  void handle_environment_tick(bool curr_online) {
    auto cfg = reload_configs();
    bool curr_ac = read_ac_online();
    bool curr_ps = read_power_saver_active();
    auto [curr_gaming, curr_building] = check_active_processes(cfg.daemon);
    double now = now_sec();
    double last_proact = last_proactive_time_.load();

    bool entered_power_save = (curr_ps && !is_power_saver_);
    is_power_saver_ = curr_ps;
    if (entered_power_save && cfg.ai_mode.unload_on_battery &&
        cfg.ai_mode.mode != "cloud_only") {
      std::thread([this, cfg]() { unload_ollama_models(cfg); }).detach();
    }

    bool can_talk = !is_generation_blocked(cfg.ai_mode) &&
                    (curr_online || cfg.ai_mode.mode == "private" ||
                     cfg.ai_mode.mode == "offline");

    if (curr_building != is_building_) {
      is_building_ = curr_building;
      log_event(curr_building ? "build_start" : "build_finish",
                "Code build/compilation");
    }

    if (curr_ac != is_ac_) {
      is_ac_ = curr_ac;
      if (!curr_ac) {
        last_ac_off_time_ = now;
        log_event("power_battery", "AC unplugged, switched to battery");
        if (cfg.ai_mode.unload_on_battery && cfg.ai_mode.mode != "cloud_only") {
          std::thread([this, cfg]() { unload_ollama_models(cfg); }).detach();
        }
      } else {
        int off_dur = static_cast<int>(
            (now - (last_ac_off_time_ > 0 ? last_ac_off_time_ : now)) / 60.0);
        log_event("power_ac", "AC power restored (was on battery for " +
                                  std::to_string(off_dur) + " min)");
        if (off_dur >= 10 && can_talk && !curr_gaming &&
            !in_live_dialog_.load()) {
          trigger_async_generation({},
                                   "System reconnected to AC power after " +
                                       std::to_string(off_dur) +
                                       " minutes on battery.",
                                   true);
        }
      }
    }

    if (curr_gaming != is_gaming_) {
      is_gaming_ = curr_gaming;
      if (curr_gaming) {
        last_game_start_time_ = now;
        log_event("game_start", "Game started");
      } else {
        int game_dur = static_cast<int>(
            (now - (last_game_start_time_ > 0 ? last_game_start_time_ : now)) /
            60.0);
        log_event("game_stop", "Game closed (session lasted " +
                                   std::to_string(game_dur) + " min)");
        if (can_talk && game_dur >= 5 && !in_live_dialog_.load()) {
          trigger_async_generation(
              {},
              cfg.persona.user_name +
                  " just closed a game after playing for " +
                  std::to_string(game_dur) + " minutes.",
              true);
        }
      }
    }

    if (curr_online && !is_online_) {
      is_online_ = true;
      log_event("net_online", "Internet connection active");
      int idle_min = static_cast<int>((now - last_proact) / 60.0);
      if (!curr_gaming && idle_min >= 30 && !in_live_dialog_.load() &&
          can_talk && cfg.ai_mode.mode != "offline") {
        trigger_async_generation(
            {},
            "System is back online after a break (" +
                std::to_string(idle_min) + " min since last interaction).",
            true);
      }
    } else if (!curr_online && is_online_) {
      is_online_ = false;
      log_event("net_offline", "Internet connection lost");
    }

    if (can_talk && !curr_gaming && !bridge_hub_.has_active_bridges() &&
        !in_live_dialog_.load() && cfg.daemon.proactive_idle_sec > 0.0 &&
        (now - last_proact) > cfg.daemon.proactive_idle_sec) {
      int idle_mins = static_cast<int>(cfg.daemon.proactive_idle_sec / 60.0);
      trigger_async_generation({},
                               "More than " + std::to_string(idle_mins) +
                                   " minutes have passed since the last interaction.",
                               true);
    }
  }

  void check_environment() {
    async_check_internet(
        [this](bool online) { handle_environment_tick(online); });
  }

public:
  NitraAgent(asio::io_context &ioc, BridgeHub &bridge_hub,
             const fs::path &data_dir)
      : ioc_(ioc), bridge_hub_(bridge_hub), watch_timer_(ioc),
        response_timer_(ioc), data_dir_(data_dir) {

    home_dir_ = nitra::resolve_home_dir();
    db_path_ = data_dir_ / "memory.db";
    env_path_ = data_dir_ / ".env";
    tools_path_ = data_dir_ / "tools.txt";
    fish_history_path_ = home_dir_ / ".local/share/fish/fish_history";

    auto cfg = reload_configs();

    if (fs::exists(cfg.daemon.live_flag_file))
      fs::remove(cfg.daemon.live_flag_file);
    if (fs::exists(cfg.daemon.pause_flag_file))
      fs::remove(cfg.daemon.pause_flag_file);

    init_db(cfg);
    reload_api_keys(cfg.providers);
    is_ac_ = read_ac_online();
    last_proactive_time_.store(get_last_interaction_time());

    bridge_hub_.set_urgent_callback([this](const std::string &gid,
                                           const std::string &summary) {
      asio::post(ioc_, [this, gid, summary]() {
        if (cloud_paused_.load() || in_live_dialog_.load())
          return;
        std::string entry = "[" + gid + "] " + summary;
        if (is_generating_.load()) {
          if (pending_bridge_trigger_.size() < 2000) {
            if (!pending_bridge_trigger_.empty())
              pending_bridge_trigger_ += "\n";
            pending_bridge_trigger_ += entry;
          }
          return;
        }
        trigger_async_generation(
            {}, "Urgent game bridge event:\n" + entry +
                    "\nReact briefly. Use [BRIDGE: ...] for game actions. If replying to game chat, mirror a brief reply to server chat via [BRIDGE: " +
                    gid + " | chat | {\"text\": \"...\"}].");
      });
    });

    bridge_hub_.set_bridges_changed_callback([this]() { publish_ai_state(); });
    set_ai_state("idle", "", "", "daemon_start", "", 0);

    log_event("daemon_start", std::string("Daemon active (C++), power: ") +
                                  (is_ac_ ? "AC" : "battery"));
    start_watch_loop();
  }

  ~NitraAgent() {
    bridge_hub_.set_urgent_callback(nullptr);
    bridge_hub_.set_bridges_changed_callback(nullptr);
    set_ai_state("offline", "", "", "daemon_stop", "", 0);
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (db_)
      sqlite3_close(db_);
  }

  void set_cloud_paused(bool paused) {
    bool prev = cloud_paused_.exchange(paused);
    if (prev == paused)
      return;

    auto cfg = get_configs();
    if (paused) {
      response_timer_.cancel();
      msg_queue_.clear();
      pending_bridge_trigger_.clear();
      if (in_live_dialog_.load()) {
        stop_live_dialog(false);
      }
      std::ofstream f(cfg.daemon.pause_flag_file, std::ios::trunc);
      f << "1";
      std::cout << " [" << cfg.persona.name
                << "] Cloud requests PAUSED.\n";
      log_event("cloud_pause", "Cloud requests paused");
      log_message("cmd", " Cloud paused (local mode)");
      hud_notify(cfg.daemon.hud_path, "key", cfg.persona.badge,
                 "Cloud: PAUSED");
      set_ai_state("paused", "Cloud paused", "", "pause", "", 0);
    } else {
      if (fs::exists(cfg.daemon.pause_flag_file))
        fs::remove(cfg.daemon.pause_flag_file);
      last_proactive_time_.store(now_sec());
      std::cout << " [" << cfg.persona.name
                << "] Cloud requests RESUMED.\n";
      log_event("cloud_resume", "Cloud requests resumed");
      log_message("cmd", " Cloud connection resumed");
      hud_notify(cfg.daemon.hud_path, "key", cfg.persona.badge,
                 "Cloud: ACTIVE");
      set_ai_state("idle", "", "", "resume", "", 0);
    }
  }

  void log_event(const std::string &type, const std::string &details,
                 const std::string &scope_override = "") {
    auto cfg = get_configs();
    std::string sc = scope_override.empty() ? current_write_scope(cfg.ai_mode) : scope_override;
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_) return;
    sqlite3_stmt *stmt = nullptr;
    if (sqlite3_prepare_v2(
            db_, "INSERT INTO events (type, time, details, scope) VALUES (?, ?, ?, ?);",
            -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_text(stmt, 1, type.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_bind_double(stmt, 2, now_sec());
      sqlite3_bind_text(stmt, 3, details.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_bind_text(stmt, 4, sc.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
  }

  int log_message(const std::string &role, const std::string &content,
                  const std::string &scope_override = "") {
    auto cfg = get_configs();
    std::string sc = scope_override.empty() ? current_write_scope(cfg.ai_mode) : scope_override;
    int msg_id = 0;
    double t = now_sec();
    {
      std::lock_guard<std::mutex> lock(db_mtx_);
      if (db_) {
        sqlite3_stmt *stmt = nullptr;
        if (sqlite3_prepare_v2(
                db_,
                "INSERT INTO messages (role, content, time, scope) VALUES (?, ?, ?, ?);",
                -1, &stmt, nullptr) == SQLITE_OK) {
          sqlite3_bind_text(stmt, 1, role.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_bind_text(stmt, 2, content.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_bind_double(stmt, 3, t);
          sqlite3_bind_text(stmt, 4, sc.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_step(stmt);
          sqlite3_finalize(stmt);
          msg_id = static_cast<int>(sqlite3_last_insert_rowid(db_));
        }
        if (++msg_insert_counter_ >= 100) {
          msg_insert_counter_ = 0;
          prune_old_messages_locked(cfg.daemon.max_dynamic_messages);
        }
      }
    }
    std::ofstream f(cfg.daemon.ui_trigger_path, std::ios::trunc);
    if (f.is_open())
      f << std::fixed << t << "|" << role << "|" << content << "\n";
    return msg_id;
  }

  void update_message_content(int msg_id, const std::string &new_content) {
    if (msg_id <= 0)
      return;
    auto cfg = get_configs();
    double t = now_sec();
    {
      std::lock_guard<std::mutex> lock(db_mtx_);
      if (db_) {
        sqlite3_stmt *stmt = nullptr;
        if (sqlite3_prepare_v2(db_,
                               "UPDATE messages SET content = ? WHERE id = ?;",
                               -1, &stmt, nullptr) == SQLITE_OK) {
          sqlite3_bind_text(stmt, 1, new_content.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_bind_int(stmt, 2, msg_id);
          sqlite3_step(stmt);
          sqlite3_finalize(stmt);
        }
      }
    }
    std::ofstream f(cfg.daemon.ui_trigger_path, std::ios::trunc);
    if (f.is_open())
      f << std::fixed << t << "|update|" << new_content << "\n";
  }

  void save_long_term_fact(const std::string &fact_text, bool announce,
                           const std::string &scope_override = "") {
    std::string clean = trim_str(fact_text);
    while (!clean.empty() && (clean.back() == '.' || clean.back() == ';'))
      clean.pop_back();
    if (clean.empty()) return;
    auto cfg = get_configs();
    std::string sc = scope_override.empty() ? current_write_scope(cfg.ai_mode) : scope_override;
    {
      std::lock_guard<std::mutex> lock(db_mtx_);
      if (db_) {
        sqlite3_stmt *stmt = nullptr;
        if (sqlite3_prepare_v2(
                db_, "INSERT OR IGNORE INTO facts (content, time, scope) VALUES (?, ?, ?);",
                -1, &stmt, nullptr) == SQLITE_OK) {
          sqlite3_bind_text(stmt, 1, clean.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_bind_double(stmt, 2, now_sec());
          sqlite3_bind_text(stmt, 3, sc.c_str(), -1, SQLITE_TRANSIENT);
          sqlite3_step(stmt);
          sqlite3_finalize(stmt);
        }
      }
    }
    if (announce) {
      std::cout << " [LTM/" << sc << "] Saved new fact: " << clean << "\n";
      log_event("memory_fact", clean, sc);
    }
  }

  bool delete_long_term_fact(int target_id, const std::string &scope_filter = "") {
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_ || target_id <= 0)
      return false;

    sqlite3_exec(db_, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr);

    sqlite3_stmt *stmt = nullptr;
    const char *sql = scope_filter.empty()
        ? "DELETE FROM facts WHERE id = ?;"
        : "DELETE FROM facts WHERE id = ? AND COALESCE(scope, 'shared') = ?;";
    if (sqlite3_prepare_v2(db_, sql, -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_int(stmt, 1, target_id);
      if (!scope_filter.empty())
        sqlite3_bind_text(stmt, 2, scope_filter.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
    if (sqlite3_changes(db_) == 0) {
      sqlite3_exec(db_, "ROLLBACK;", nullptr, nullptr, nullptr);
      return false;
    }

    if (sqlite3_prepare_v2(db_, "UPDATE facts SET id = -id WHERE id > ?;", -1,
                           &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_int(stmt, 1, target_id);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
    sqlite3_exec(
        db_,
        "UPDATE facts SET id = (-id) - 1 WHERE id < 0;"
        "UPDATE sqlite_sequence SET seq = "
        "  (SELECT COALESCE(MAX(id), 0) FROM facts) WHERE name = 'facts';"
        "COMMIT;",
        nullptr, nullptr, nullptr);
    return true;
  }

  int clear_memory_by_scope(const std::string &scope_filter, const std::string &target = "all") {
    if (scope_filter != "local" && scope_filter != "shared")
      return 0;
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_)
      return 0;

    int removed = 0;
    auto del_table = [&](const char *tbl) {
      sqlite3_stmt *stmt = nullptr;
      std::string sql = std::string("DELETE FROM ") + tbl + " WHERE COALESCE(scope, 'shared') = ?;";
      if (sqlite3_prepare_v2(db_, sql.c_str(), -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, scope_filter.c_str(), -1, SQLITE_TRANSIENT);
        sqlite3_step(stmt);
        removed += sqlite3_changes(db_);
        sqlite3_finalize(stmt);
      }
    };

    if (target == "facts" || target == "all")
      del_table("facts");
    if (target == "messages" || target == "all")
      del_table("messages");
    if (target == "events" || target == "all")
      del_table("events");
    if (target == "game" || target == "all")
      del_table("game_memory");

    if (target == "facts" || target == "all")
      compact_facts_locked();
    if (target == "game" || target == "all")
      compact_game_memory_locked();
    return removed;
  }

  void save_game_fact(const std::string &game_id, const std::string &fact_text,
                      const std::string &category = "general",
                      const std::string &scope_override = "") {
    std::string gid = trim_str(game_id);
    std::string clean = trim_str(fact_text);
    while (!clean.empty() && (clean.back() == '.' || clean.back() == ';'))
      clean.pop_back();
    if (gid.empty() || clean.empty()) return;
    auto cfg = get_configs();
    std::string sc = scope_override.empty() ? current_write_scope(cfg.ai_mode) : scope_override;

    int assigned_idx = 0;
    {
      std::lock_guard<std::mutex> lock(db_mtx_);
      if (!db_) return;

      sqlite3_exec(db_, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr);
      int next_idx = 1;
      sqlite3_stmt *stmt = nullptr;
      if (sqlite3_prepare_v2(
              db_,
              "SELECT COALESCE(MAX(idx), 0) + 1 FROM game_memory WHERE game_id = ?;",
              -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
        if (sqlite3_step(stmt) == SQLITE_ROW) next_idx = sqlite3_column_int(stmt, 0);
        sqlite3_finalize(stmt);
      }

      if (sqlite3_prepare_v2(
              db_,
              "INSERT OR IGNORE INTO game_memory "
              "(game_id, idx, category, content, time, scope) VALUES (?, ?, ?, ?, ?, ?);",
              -1, &stmt, nullptr) == SQLITE_OK) {
        sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
        sqlite3_bind_int(stmt, 2, next_idx);
        sqlite3_bind_text(stmt, 3, category.c_str(), -1, SQLITE_TRANSIENT);
        sqlite3_bind_text(stmt, 4, clean.c_str(), -1, SQLITE_TRANSIENT);
        sqlite3_bind_double(stmt, 5, now_sec());
        sqlite3_bind_text(stmt, 6, sc.c_str(), -1, SQLITE_TRANSIENT);
        sqlite3_step(stmt);
        sqlite3_finalize(stmt);
        if (sqlite3_changes(db_) > 0) assigned_idx = next_idx;
      }
      sqlite3_exec(db_, "COMMIT;", nullptr, nullptr, nullptr);
    }

    if (assigned_idx > 0) {
      std::cout << " [" << gid << "] Saved game fact #" << assigned_idx
                << ": " << clean << "\n";
      log_event("game_memory_fact", gid + ": " + clean, sc);
    }
  }

  bool delete_game_fact(const std::string &game_id, int target_idx, const std::string &scope_filter = "") {
    std::string gid = trim_str(game_id);
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_ || gid.empty() || target_idx <= 0)
      return false;

    sqlite3_exec(db_, "BEGIN IMMEDIATE;", nullptr, nullptr, nullptr);
    sqlite3_stmt *stmt = nullptr;
    const char *sql = scope_filter.empty()
        ? "DELETE FROM game_memory WHERE game_id = ? AND idx = ?;"
        : "DELETE FROM game_memory WHERE game_id = ? AND idx = ? AND COALESCE(scope, 'shared') = ?;";
    if (sqlite3_prepare_v2(db_, sql, -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_bind_int(stmt, 2, target_idx);
      if (!scope_filter.empty())
        sqlite3_bind_text(stmt, 3, scope_filter.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
    if (sqlite3_changes(db_) == 0) {
      sqlite3_exec(db_, "ROLLBACK;", nullptr, nullptr, nullptr);
      return false;
    }

    if (sqlite3_prepare_v2(db_,
                           "UPDATE game_memory SET idx = idx - 1 "
                           "WHERE game_id = ? AND idx > ?;",
                           -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_bind_int(stmt, 2, target_idx);
      sqlite3_step(stmt);
      sqlite3_finalize(stmt);
    }
    sqlite3_exec(db_, "COMMIT;", nullptr, nullptr, nullptr);
    return true;
  }

  int clear_game_facts_by_scope(const std::string &game_id, const std::string &scope_filter) {
    std::string gid = trim_str(game_id);
    if (gid.empty() || (scope_filter != "local" && scope_filter != "shared"))
      return 0;
    std::lock_guard<std::mutex> lock(db_mtx_);
    if (!db_)
      return 0;
    int removed = 0;
    sqlite3_stmt *stmt = nullptr;
    if (sqlite3_prepare_v2(
            db_,
            "DELETE FROM game_memory WHERE game_id = ? AND COALESCE(scope, 'shared') = ?;",
            -1, &stmt, nullptr) == SQLITE_OK) {
      sqlite3_bind_text(stmt, 1, gid.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_bind_text(stmt, 2, scope_filter.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_step(stmt);
      removed = sqlite3_changes(db_);
      sqlite3_finalize(stmt);
    }
    if (removed > 0)
      compact_game_memory_locked();
    return removed;
  }

  void start_live_dialog() {
    auto cfg = reload_configs();
    if (cloud_paused_.load() || cfg.ai_mode.mode == "offline" ||
        cfg.ai_mode.mode == "private") {
      std::string reason = (cfg.ai_mode.mode == "offline" || cfg.ai_mode.mode == "private")
                               ? "Live Audio disabled in private/offline mode"
                               : "Cloud is paused!";
      hud_notify(cfg.daemon.hud_path, "key", cfg.persona.badge, reason);
      return;
    }
    if (in_live_dialog_.exchange(true)) return;
    std::ofstream f(cfg.daemon.live_flag_file, std::ios::trunc);
    f << "1";
    std::cout << " Live Audio dialog (Live API): ACTIVE\n";
    hud_notify(cfg.daemon.hud_path, "key_hold", cfg.persona.badge,
               "Connecting Live...");
    std::thread(&NitraAgent::live_dialog_loop, this).detach();
  }

  void stop_live_dialog(bool announce) {
    if (!in_live_dialog_.exchange(false))
      return;
    auto cfg = get_configs();
    if (fs::exists(cfg.daemon.live_flag_file))
      fs::remove(cfg.daemon.live_flag_file);
    std::cout << " Live Audio dialog: STOPPED\n";
    hud_notify(cfg.daemon.hud_path, "key_hold_clear", cfg.persona.badge,
               "Dialog ended");
    set_ai_state(cloud_paused_.load() ? "paused" : "idle", "", "", "live_stop",
                 "", 0);
    if (announce) {
      auto persona = cfg.persona;
      std::thread([persona]() {
        speak_text_sync("Exiting voice mode.", persona);
      }).detach();
    }
  }

  void add_user_message(std::string text) {
    std::string cmd_clean = trim_str(text);
    if (cmd_clean.empty())
      return;

    std::smatch tty_match;
    if (std::regex_match(cmd_clean, tty_match, re_cache::TTY_PREFIX)) {
      last_tty_ = tty_match[1].str();
      cmd_clean = trim_str(tty_match[2].str());
    } else {
      last_tty_.clear();
    }

    if (cmd_clean == "/reload" || cmd_clean == "/reload_config") {
      auto cfg = reload_configs(true);
      reload_api_keys(cfg.providers);
      log_message("cmd", "Configs and model cache reloaded");
      return;
    }

    std::smatch m_cmd;
    if (std::regex_match(cmd_clean, m_cmd, re_cache::SLASH_FORGET)) {
      std::string sc = m_cmd[1].str();
      std::string arg = m_cmd[2].str();
      if (arg == "all") {
        if (sc.empty()) {
          log_message("cmd", "Specify scope: /forget local all or /forget shared all");
        } else {
          int n = clear_memory_by_scope(sc, "facts");
          log_message("cmd", "Cleared facts [" + sc + "]: " + std::to_string(n), sc);
        }
      } else {
        try {
          int fid = std::stoi(arg);
          bool ok = delete_long_term_fact(fid, sc);
          std::string tag = sc.empty() ? "" : (" [" + sc + "]");
          log_message(
              "cmd",
              ok ? ("Deleted fact #" + std::to_string(fid) + tag + " (reindexed)")
                 : ("Fact #" + std::to_string(fid) + tag + " not found"),
              sc);
        } catch (...) {
        }
      }
      return;
    }
    if (std::regex_match(cmd_clean, m_cmd, re_cache::SLASH_FORGET_GAME)) {
      std::string sc = m_cmd[1].str();
      std::string gid = m_cmd[2].str();
      std::string arg = m_cmd[3].str();
      if (arg == "all") {
        if (sc.empty()) {
          log_message("cmd", "Specify scope: /forget_game local " + gid + " all");
        } else {
          int n = clear_game_facts_by_scope(gid, sc);
          log_message("cmd", "[" + gid + "/" + sc + "] Deleted facts: " + std::to_string(n), sc);
        }
      } else {
        try {
          int gidx = std::stoi(arg);
          bool ok = delete_game_fact(gid, gidx, sc);
          std::string tag = sc.empty() ? "" : ("/" + sc);
          log_message("cmd", ok ? ("[" + gid + tag + "] Deleted fact #" +
                                   std::to_string(gidx) + " (reindexed)")
                                : ("[" + gid + tag + "] Fact #" + std::to_string(gidx) +
                                   " not found"),
                      sc);
        } catch (...) {
        }
      }
      return;
    }
    if (std::regex_match(cmd_clean, m_cmd, re_cache::SLASH_COMPACT_DB)) {
      std::string sc = m_cmd[1].str();
      auto cfg = get_configs();
      int cnt_facts = 0, cnt_msgs = 0;
      {
        std::lock_guard<std::mutex> lock(db_mtx_);
        compact_facts_locked();
        compact_game_memory_locked();
        prune_old_messages_locked(cfg.daemon.max_dynamic_messages);
        if (!sc.empty() && db_) {
          sqlite3_stmt *st = nullptr;
          if (sqlite3_prepare_v2(db_, "SELECT COUNT(*) FROM facts WHERE COALESCE(scope,'shared')=?;", -1, &st, nullptr) == SQLITE_OK) {
            sqlite3_bind_text(st, 1, sc.c_str(), -1, SQLITE_TRANSIENT);
            if (sqlite3_step(st) == SQLITE_ROW) cnt_facts = sqlite3_column_int(st, 0);
            sqlite3_finalize(st);
          }
          if (sqlite3_prepare_v2(db_, "SELECT COUNT(*) FROM messages WHERE COALESCE(scope,'shared')=?;", -1, &st, nullptr) == SQLITE_OK) {
            sqlite3_bind_text(st, 1, sc.c_str(), -1, SQLITE_TRANSIENT);
            if (sqlite3_step(st) == SQLITE_ROW) cnt_msgs = sqlite3_column_int(st, 0);
            sqlite3_finalize(st);
          }
        }
      }
      if (sc.empty()) {
        log_message("cmd", "memory.db compacted and reindexed");
      } else {
        log_message("cmd", "DB [" + sc + "] compacted (facts: " + std::to_string(cnt_facts) + ", messages: " + std::to_string(cnt_msgs) + ")", sc);
      }
      return;
    }
    if (std::regex_match(cmd_clean, m_cmd, re_cache::SLASH_CLEAR_MEM)) {
      std::string sc = m_cmd[1].str();
      std::string target = m_cmd[2].str();
      if (target.empty())
        target = "all";
      int n = clear_memory_by_scope(sc, target);
      log_message("cmd", "Memory cleared [" + sc + "/" + target + "]: removed " + std::to_string(n) + " rows", sc);
      return;
    }

    if (cmd_clean == "[PAUSE]" || cmd_clean == "[CLOUD_PAUSE]" ||
        cmd_clean == "/pause") {
      set_cloud_paused(true);
      return;
    }
    if (cmd_clean == "[RESUME]" || cmd_clean == "[CLOUD_RESUME]" ||
        cmd_clean == "/resume") {
      set_cloud_paused(false);
      return;
    }
    if (cmd_clean == "[PAUSE_TOGGLE]" || cmd_clean == "/toggle_pause") {
      set_cloud_paused(!cloud_paused_.load());
      return;
    }

    if (cmd_clean == "[DIALOG_START]") {
      start_live_dialog();
      return;
    }
    if (cmd_clean == "[DIALOG_STOP]" || cmd_clean == "[DIALOG_TOGGLE]") {
      if (in_live_dialog_.load())
        stop_live_dialog(true);
      else
        start_live_dialog();
      return;
    }
    if (cmd_clean == "[TYPING:1]") {
      user_is_typing_ = true;
      response_timer_.cancel();
      return;
    }
    if (cmd_clean == "[TYPING:0]") {
      user_is_typing_ = false;
      if (!msg_queue_.empty() && !is_generation_blocked(get_configs().ai_mode)) {
        schedule_response(2500);
      }
      return;
    }

    if (is_generation_blocked(get_configs().ai_mode)) {
      log_message("user", cmd_clean);
      log_message("nitra",
                  " Cloud requests are currently paused. Send /resume to re-enable.");
      return;
    }

    int delay_ms = 1500;
    if (cmd_clean.rfind("[VOICE]", 0) == 0) {
      std::string wav_path = trim_str(cmd_clean.substr(7));
      cmd_clean = "[VOICE_FILE:" + wav_path + "]";
      last_voice_msg_id_ = log_message("user", " [Voice message...]");
      delay_ms = 400;
    } else {
      log_message("user", cmd_clean);
    }

    user_is_typing_ = false;
    msg_queue_.push_back(cmd_clean);
    last_proactive_time_.store(now_sec());
    if (!is_generating_.load()) {
      set_ai_state("queued", "Queued", "", "queued", "", 0);
    }

    std::cout << " Queued message: '" << cmd_clean << "' -> delay "
              << delay_ms << " ms...\n";
    schedule_response(delay_ms);
  }

  void start_watch_loop() {
    watch_timer_.expires_after(std::chrono::seconds(4));
    watch_timer_.async_wait([this](const boost::system::error_code &ec) {
      if (!ec) {
        check_environment();
        start_watch_loop();
      }
    });
  }
};

class Session : public std::enable_shared_from_this<Session> {
  stream_protocol::socket socket_;
  NitraAgent &agent_;
  asio::streambuf buffer_;

public:
  Session(stream_protocol::socket sock, NitraAgent &agent)
      : socket_(std::move(sock)), agent_(agent) {}

  void start() {
    auto self(shared_from_this());
    asio::async_read(socket_, buffer_, asio::transfer_at_least(1),
                     [this, self](boost::system::error_code ec, std::size_t) {
                       if (!ec || ec == asio::error::eof) {
                         std::istream is(&buffer_);
                         std::string msg((std::istreambuf_iterator<char>(is)),
                                         std::istreambuf_iterator<char>());
                         if (!msg.empty())
                           agent_.add_user_message(msg);
                         do_write("OK\n");
                       }
                     });
  }

private:
  void do_write(const std::string &response) {
    auto self(shared_from_this());
    asio::async_write(socket_, asio::buffer(response),
                      [this, self](boost::system::error_code, std::size_t) {
                        boost::system::error_code ignored;
                        socket_.close(ignored);
                      });
  }
};

class NitraServer {
  stream_protocol::acceptor acceptor_;
  BridgeHub bridge_hub_;
  NitraAgent agent_;

public:
  NitraServer(asio::io_context &ioc, const fs::path &data_dir,
              const nitra::DaemonConfig &dcfg)
      : acceptor_(ioc), bridge_hub_(ioc, dcfg.bridge_ws_port),
        agent_(ioc, bridge_hub_, data_dir) {

    ::unlink(dcfg.sock_path.c_str());
    stream_protocol::endpoint ep(dcfg.sock_path);
    acceptor_.open(ep.protocol());
    acceptor_.bind(ep);
    acceptor_.listen();

    if (!fs::exists(dcfg.ui_trigger_path)) {
      std::ofstream f(dcfg.ui_trigger_path);
    }

    do_accept();
    std::cout
        << " Nitra C++ Daemon (External Config + Multi-AI + Antigravity + Live WebSocket + BridgeHub + Vision + Delegate + Cloud Pause) started: "
        << dcfg.sock_path << "\n";
  }

private:
  void do_accept() {
    acceptor_.async_accept(
        [this](boost::system::error_code ec, stream_protocol::socket socket) {
          if (!ec)
            std::make_shared<Session>(std::move(socket), agent_)->start();
          do_accept();
        });
  }
};

int main() {
  std::signal(SIGPIPE, SIG_IGN);
  curl_global_init(CURL_GLOBAL_ALL);
  try {
    fs::path data_dir = nitra::resolve_data_dir();
    nitra::DaemonConfig boot_cfg = nitra::load_daemon_config(data_dir);
    nitra::PersonaConfig boot_persona = nitra::load_persona(data_dir);
    if (!boot_persona.daemon_name.empty()) {
      std::string pn = boot_persona.daemon_name.substr(0, 15);
      ::prctl(PR_SET_NAME, pn.c_str(), 0, 0, 0);
    }

    asio::io_context ioc;
    asio::signal_set signals(ioc, SIGINT, SIGTERM);
    signals.async_wait([&](const boost::system::error_code &, int) {
      ::unlink(boot_cfg.sock_path.c_str());
      ::unlink(boot_cfg.live_flag_file.c_str());
      ::unlink(boot_cfg.pause_flag_file.c_str());
      std::cout << "\n " << boot_persona.daemon_name << " stopped cleanly.\n";
      ioc.stop();
    });

    NitraServer server(ioc, data_dir, boot_cfg);
    ioc.run();
  } catch (const std::exception &e) {
    std::cerr << "Fatal error: " << e.what() << "\n";
  }
  curl_global_cleanup();
  return 0;
}
