#pragma once

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <memory>
#include <regex>
#include <sstream>
#include <string>
#include <pwd.h>
#include <unistd.h>
#include <unordered_map>
#include <vector>

#include <nlohmann/json.hpp>

namespace nitra {

namespace fs = std::filesystem;
using json = nlohmann::json;

inline constexpr const char *DEFAULT_FORBIDDEN_REGEX =
    R"((?:\brm\s+(?:-[a-zA-Z]*[rf][a-zA-Z]*|--recursive|--force)|\bmkfs|\bdd\s+if=|\bshutdown\b|\breboot\b|\bpoweroff\b|:\(\)\{))";

struct PersonaConfig {
  std::string name = "auto";
  std::string badge = "auto";
  std::string daemon_name = "auto";
  std::string user_name = "User";
  std::string user_handle = "";
  std::string machine_name = "auto";
  std::string lang = "auto";
  std::string live_voice = "Aoede";
  std::string tts_rate = "+8%";
  std::unordered_map<std::string, std::string> tts_voices = {
      {"ru", "ru-RU-SvetlanaNeural"},
      {"uk", "uk-UA-PolinaNeural"},
      {"en", "en-US-AvaNeural"},
      {"ja", "ja-JP-NanamiNeural"},
      {"ko", "ko-KR-SunHiNeural"},
      {"tr", "tr-TR-EmelNeural"},
      {"zh_TW", "zh-TW-HsiaoChenNeural"},
  };
};

struct ProvidersConfig {
  double temperature = 0.75;
  int max_tokens = 4096;
  long curl_timeout_sec = 50;
  size_t cmd_escalate_bytes = 600;

  std::string google_models_url =
      "https://generativelanguage.googleapis.com/v1beta/models";
  std::vector<std::string> google_key_names = {"GOOGLE_API_KEY", "GEMINI_API_KEY"};
  std::vector<std::string> google_chat_targets = {
      "gemini-3-flash",        "gemini-3.8-flash",
      "gemini-3.6-flash",      "gemini-4-hydrogen",
      "gemini-2.5-flash",      "gemini-3.5-flash-lite",
      "gemini-3.1-flash-lite", "gemini-2.5-flash-lite",
      "gemma-4-31b",           "gemma-4-26b"};
  std::vector<std::string> google_chat_fallback = {
      "gemini-3-flash-preview", "gemini-3.8-flash",
      "gemini-3.6-flash",       "gemini-4-hydrogen",
      "gemini-2.5-flash",       "gemini-3.5-flash-lite",
      "gemini-3.1-flash-lite",  "gemma-4-31b-it"};
  std::vector<std::string> google_live_fallback = {
      "gemini-3.8-live", "gemini-2.5-flash-native-audio-dialog",
      "gemini-3-flash-live"};

  std::string nvidia_base_url = "https://integrate.api.nvidia.com/v1";
  std::vector<std::string> nvidia_key_names = {"NVIDIA_API_KEY"};
  std::vector<std::string> nvidia_pinned = {
      "nvidia/nemotron-3.5-super-vl-120b-a12b",
      "nvidia/nemotron-3-ultra-550b-a55b"};
  std::vector<std::string> nvidia_prefixes = {"deepseek", "qwen"};

  std::string openrouter_base_url = "https://openrouter.ai/api/v1";
  std::vector<std::string> openrouter_key_names = {"OPENROUTER_API_KEY"};
  std::vector<std::string> openrouter_prefs = {"deepseek", "qwen", "llama-3.3",
                                               "mistral"};
  bool openrouter_append_free = true;

  std::string ollama_base_url = "http://127.0.0.1:11434";
  long ollama_timeout_sec = 120;
  std::string ollama_keep_alive = "5m";
  std::vector<std::string> ollama_vision_hints = {
      "vision", "-vl", "llava", "minicpm", "bakllava",
      "moondream", "gemma3", "qwen2.5vl", "qwen3-vl"};

  std::string deep_cli = "agy";
  std::string deep_model = "gemini-4-carbon-high";
  std::string deep_timeout = "90s";

  std::string delegate_primary = "agy";
  std::string delegate_fallback = "opencode";
};

struct AiModeConfig {
  std::string mode = "normal"; // normal | cloud_only | private | offline
  bool unload_on_battery = true;
  std::string ollama_url = "http://127.0.0.1:11434";
  std::string ollama_text_model;
  std::string ollama_vision_model;
};

struct DaemonConfig {
  std::string sock_path = "/tmp/nitra.sock";
  std::string ui_trigger_path = "/tmp/qs_nitra_msg";
  std::string hud_path = "/tmp/qs_hud";
  std::string state_path = "/tmp/qs_nitra_state";
  std::string live_flag_file = "/tmp/nitra_live_active";
  std::string pause_flag_file = "/tmp/nitra_paused";
  std::string agy_cwd = "/tmp/nitra_agy_cwd";

  uint16_t bridge_ws_port = 18420;
  int max_dynamic_messages = 100000;
  int history_limit = 14;
  int events_limit = 6;
  double proactive_idle_sec = 9000.0;
  bool speak_per_paragraph = true;
  bool voice_turn_speak_all = false;

  std::vector<std::string> game_processes = {
      "steam_app", "wine", "wineserver", "gamescope", "heroic", "lutris"};
  std::vector<std::string> build_processes = {"gcc",     "g++",     "clang",
                                              "clang++", "rustc",   "cargo",
                                              "ninja",   "makepkg", "cmake"};
  std::shared_ptr<const std::regex> forbidden_cmd_re =
      std::make_shared<const std::regex>(DEFAULT_FORBIDDEN_REGEX,
                                         std::regex::icase);
};

struct ConfigBundle {
  PersonaConfig persona;
  ProvidersConfig providers;
  DaemonConfig daemon;
  AiModeConfig ai_mode;
};

struct CleanMessage {
  std::string text;
  bool speak = false;
};

inline std::string trim_copy(const std::string &s) {
  auto start = s.find_first_not_of(" \t\r\n");
  if (start == std::string::npos)
    return "";
  auto end = s.find_last_not_of(" \t\r\n");
  return s.substr(start, end - start + 1);
}

inline std::string read_text_file(const fs::path &p) {
  std::ifstream f(p);
  if (!f.is_open())
    return "";
  std::ostringstream ss;
  ss << f.rdbuf();
  return ss.str();
}

inline json read_json_file(const fs::path &p) {
  std::ifstream f(p);
  if (!f.is_open())
    return json::object();
  auto j = json::parse(f, nullptr, false);
  return (j.is_discarded() || !j.is_object()) ? json::object() : j;
}

inline std::vector<std::string>
read_str_array(const json &j, const char *key,
               const std::vector<std::string> &def) {
  if (!j.contains(key) || !j[key].is_array())
    return def;
  std::vector<std::string> out;
  for (const auto &el : j[key]) {
    if (el.is_string())
      out.push_back(el.get<std::string>());
  }
  return out.empty() ? def : out;
}

inline std::string detect_machine_name() {
  std::string dmi =
      trim_copy(read_text_file("/sys/devices/virtual/dmi/id/product_name"));
  std::string low = dmi;
  std::transform(low.begin(), low.end(), low.begin(), ::tolower);
  if (!dmi.empty() && low.find("o.e.m") == std::string::npos &&
      low.find("standard pc") == std::string::npos &&
      low.find("unknown") == std::string::npos) {
    return dmi;
  }
  char host[128]{};
  if (::gethostname(host, sizeof(host) - 1) == 0 && host[0] != '\0')
    return std::string(host);
  return "Arch Linux PC";
}

inline fs::path resolve_home_dir() {
  if (const char *home = std::getenv("HOME"); home && *home) {
    return fs::path(home);
  }
  if (struct passwd *pw = ::getpwuid(::getuid()); pw && pw->pw_dir && *pw->pw_dir) {
    return fs::path(pw->pw_dir);
  }
  return fs::path("/tmp");
}

inline fs::path resolve_data_dir() {
  if (const char *env_dir = std::getenv("NITRA_DATA_DIR"); env_dir && *env_dir) {
    return fs::path(env_dir);
  }
  return resolve_home_dir() / ".local/share/nitra";
}

inline std::string detect_ui_lang() {
  std::string l = trim_copy(read_text_file(resolve_home_dir() / ".config/sonara/lang"));
  return l.empty() ? "en" : l;
}

inline std::string resolve_auto_ai_name() {
  char host[128]{};
  std::string h;
  if (::gethostname(host, sizeof(host) - 1) == 0 && host[0] != '\0') {
    h = host;
  }
  auto dot = h.find('.');
  if (dot != std::string::npos) h = h.substr(0, dot);
  std::string clean;
  for (unsigned char c : h) {
    if (std::isalnum(c) || c == '-' || c == '_') clean.push_back(static_cast<char>(c));
  }
  std::string low = clean;
  std::transform(low.begin(), low.end(), low.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  if (low.empty() || low == "localhost" || low == "archlinux" || low == "archiso" || low == "arch" || low == "linux" || low == "unknown") {
    return "Sonara";
  }
  clean[0] = static_cast<char>(std::toupper(static_cast<unsigned char>(clean[0])));
  return clean;
}

inline std::string make_daemon_name(const std::string &ai_name) {
  std::string out;
  for (unsigned char c : ai_name) {
    if (std::isalnum(c) || c == '-' || c == '_') out.push_back(static_cast<char>(std::tolower(c)));
  }
  if (out.empty()) out = "sonara";
  if (out.back() != 'd') out.push_back('d');
  return out;
}

inline std::string make_auto_badge(const std::string &ai_name) {
  for (unsigned char c : ai_name) {
    if (std::isalnum(c)) {
      std::string b = "{";
      b.push_back(static_cast<char>(std::toupper(c)));
      b.push_back('}');
      return b;
    }
  }
  return "{S}";
}

inline PersonaConfig load_persona(const fs::path &data_dir) {
  PersonaConfig cfg;
  auto j = read_json_file(data_dir / "persona.json");
  cfg.name = trim_copy(j.value("name", cfg.name));
  if (cfg.name.empty() || cfg.name == "auto") cfg.name = resolve_auto_ai_name();
  cfg.badge = trim_copy(j.value("badge", cfg.badge));
  if (cfg.badge.empty() || cfg.badge == "auto") cfg.badge = make_auto_badge(cfg.name);
  cfg.daemon_name = trim_copy(j.value("daemon_name", cfg.daemon_name));
  if (cfg.daemon_name.empty() || cfg.daemon_name == "auto") cfg.daemon_name = make_daemon_name(cfg.name);

  cfg.user_name = trim_copy(j.value("user_name", cfg.user_name));
  if (cfg.user_name.empty() || cfg.user_name == "auto") {
    const char *u = std::getenv("USER");
    cfg.user_name = (u && *u) ? u : "User";
  }

  cfg.user_handle = trim_copy(j.value("user_handle", cfg.user_handle));
  if (cfg.user_handle.empty() || cfg.user_handle == "auto") {
    const char *u = std::getenv("USER");
    char host[128]{};
    std::string h = (::gethostname(host, sizeof(host) - 1) == 0 && host[0] != '\0') ? host : "linux";
    cfg.user_handle = std::string((u && *u) ? u : "user") + "@" + h;
  }

  cfg.machine_name = trim_copy(j.value("machine_name", cfg.machine_name));
  if (cfg.machine_name.empty() || cfg.machine_name == "auto")
    cfg.machine_name = detect_machine_name();

  cfg.lang = trim_copy(j.value("lang", cfg.lang));
  if (cfg.lang.empty() || cfg.lang == "auto")
    cfg.lang = detect_ui_lang();

  cfg.live_voice = trim_copy(j.value("live_voice", cfg.live_voice));
  cfg.tts_rate = trim_copy(j.value("tts_rate", cfg.tts_rate));

  if (j.contains("tts_voices") && j["tts_voices"].is_object()) {
    for (auto &[k, v] : j["tts_voices"].items()) {
      if (v.is_string() && !v.get<std::string>().empty())
        cfg.tts_voices[k] = v.get<std::string>();
    }
  }
  return cfg;
}

inline ProvidersConfig load_providers(const fs::path &data_dir) {
  ProvidersConfig cfg;
  auto j = read_json_file(data_dir / "providers.json");
  cfg.temperature = j.value("temperature", cfg.temperature);
  cfg.max_tokens = j.value("max_tokens", cfg.max_tokens);
  cfg.curl_timeout_sec = j.value("curl_timeout_sec", cfg.curl_timeout_sec);
  cfg.cmd_escalate_bytes = j.value("cmd_escalate_bytes", cfg.cmd_escalate_bytes);

  if (j.contains("google") && j["google"].is_object()) {
    const auto &g = j["google"];
    cfg.google_models_url = g.value("models_url", cfg.google_models_url);
    cfg.google_key_names = read_str_array(g, "env_keys", cfg.google_key_names);
    cfg.google_chat_targets = read_str_array(g, "chat_targets", cfg.google_chat_targets);
    cfg.google_chat_fallback = read_str_array(g, "chat_fallback", cfg.google_chat_fallback);
    cfg.google_live_fallback = read_str_array(g, "live_fallback", cfg.google_live_fallback);
  }
  if (j.contains("nvidia") && j["nvidia"].is_object()) {
    const auto &nv = j["nvidia"];
    cfg.nvidia_base_url = nv.value("base_url", cfg.nvidia_base_url);
    cfg.nvidia_key_names = read_str_array(nv, "env_keys", cfg.nvidia_key_names);
    cfg.nvidia_pinned = read_str_array(nv, "pinned_models", cfg.nvidia_pinned);
    cfg.nvidia_prefixes = read_str_array(nv, "auto_discover_prefixes", cfg.nvidia_prefixes);
  }
  if (j.contains("openrouter") && j["openrouter"].is_object()) {
    const auto &o = j["openrouter"];
    cfg.openrouter_base_url = o.value("base_url", cfg.openrouter_base_url);
    cfg.openrouter_key_names = read_str_array(o, "env_keys", cfg.openrouter_key_names);
    cfg.openrouter_prefs = read_str_array(o, "free_preferences", cfg.openrouter_prefs);
    cfg.openrouter_append_free = o.value("append_router_free", cfg.openrouter_append_free);
  }
  if (j.contains("ollama") && j["ollama"].is_object()) {
    const auto &ol = j["ollama"];
    cfg.ollama_base_url = ol.value("base_url", cfg.ollama_base_url);
    cfg.ollama_timeout_sec = ol.value("timeout_sec", cfg.ollama_timeout_sec);
    cfg.ollama_keep_alive = ol.value("keep_alive", cfg.ollama_keep_alive);
    cfg.ollama_vision_hints = read_str_array(ol, "vision_hints", cfg.ollama_vision_hints);
  }
  if (j.contains("deep") && j["deep"].is_object()) {
    const auto &d = j["deep"];
    cfg.deep_cli = d.value("cli_binary", cfg.deep_cli);
    cfg.deep_model = d.value("model", cfg.deep_model);
    cfg.deep_timeout = d.value("timeout", cfg.deep_timeout);
  }
  if (j.contains("delegate") && j["delegate"].is_object()) {
    const auto &del = j["delegate"];
    cfg.delegate_primary = del.value("primary_binary", cfg.delegate_primary);
    cfg.delegate_fallback = del.value("fallback_binary", cfg.delegate_fallback);
  }
  return cfg;
}

inline AiModeConfig load_ai_mode(const fs::path &home_dir,
                                 const ProvidersConfig &prov) {
  AiModeConfig cfg;
  cfg.ollama_url = prov.ollama_base_url;
  auto j = read_json_file(home_dir / ".config/sonara/ai_mode.json");
  if (!j.is_object()) return cfg;
  std::string m = trim_copy(j.value("mode", cfg.mode));
  if (m == "normal" || m == "cloud_only" || m == "private" || m == "offline") {
    cfg.mode = m;
  }
  cfg.unload_on_battery = j.value("unloadOnBattery", cfg.unload_on_battery);
  std::string u = trim_copy(j.value("ollamaUrl", cfg.ollama_url));
  if (!u.empty()) cfg.ollama_url = u;
  cfg.ollama_text_model = trim_copy(j.value("ollamaTextModel", cfg.ollama_text_model));
  cfg.ollama_vision_model = trim_copy(j.value("ollamaVisionModel", cfg.ollama_vision_model));
  return cfg;
}

inline DaemonConfig load_daemon_config(const fs::path &data_dir) {
  DaemonConfig cfg;
  auto j = read_json_file(data_dir / "daemon.json");
  cfg.sock_path = j.value("sock_path", cfg.sock_path);
  cfg.ui_trigger_path = j.value("ui_trigger_path", cfg.ui_trigger_path);
  cfg.hud_path = j.value("hud_path", cfg.hud_path);
  cfg.state_path = j.value("state_path", cfg.state_path);
  cfg.live_flag_file = j.value("live_flag_file", cfg.live_flag_file);
  cfg.pause_flag_file = j.value("pause_flag_file", cfg.pause_flag_file);
  cfg.agy_cwd = j.value("agy_cwd", cfg.agy_cwd);

  cfg.bridge_ws_port = static_cast<uint16_t>(
      j.value("bridge_ws_port", static_cast<int>(cfg.bridge_ws_port)));
  cfg.max_dynamic_messages =
      j.value("max_dynamic_messages", cfg.max_dynamic_messages);
  cfg.history_limit = std::max(1, j.value("history_limit", cfg.history_limit));
  cfg.events_limit = std::max(1, j.value("events_limit", cfg.events_limit));
  cfg.proactive_idle_sec =
      j.value("proactive_idle_sec", cfg.proactive_idle_sec);
  cfg.speak_per_paragraph =
      j.value("speak_per_paragraph", cfg.speak_per_paragraph);
  cfg.voice_turn_speak_all =
      j.value("voice_turn_speak_all", cfg.voice_turn_speak_all);
  cfg.game_processes = read_str_array(j, "game_processes", cfg.game_processes);
  cfg.build_processes =
      read_str_array(j, "build_processes", cfg.build_processes);

  if (j.contains("forbidden_cmd_regex") &&
      j["forbidden_cmd_regex"].is_string()) {
    std::string pat = j["forbidden_cmd_regex"].get<std::string>();
    if (!pat.empty()) {
      try {
        cfg.forbidden_cmd_re =
            std::make_shared<const std::regex>(pat, std::regex::icase);
      } catch (const std::regex_error &) {
      }
    }
  }
  return cfg;
}

inline std::string
render_template(std::string tpl,
                const std::unordered_map<std::string, std::string> &vars) {
  for (const auto &[k, v] : vars) {
    const std::string token = "{{" + k + "}}";
    size_t pos = 0;
    while ((pos = tpl.find(token, pos)) != std::string::npos) {
      tpl.replace(pos, token.size(), v);
      pos += v.size();
    }
  }
  return tpl;
}

inline std::unordered_map<std::string, std::string>
make_persona_vars(const PersonaConfig &p) {
  return {{"assistant_name", p.name},       {"assistant_badge", p.badge}, {"daemon_name", p.daemon_name},
          {"user_name", p.user_name},       {"user_handle", p.user_handle},
          {"machine_name", p.machine_name}, {"lang", p.lang}};
}

inline std::string escape_regex_literal(const std::string &s) {
  static const std::string specials = R"(\.^$|()[]{}*+?)";
  std::string out;
  out.reserve(s.size() * 2);
  for (char c : s) {
    if (specials.find(c) != std::string::npos)
      out.push_back('\\');
    out.push_back(c);
  }
  return out;
}

inline std::string pick_tts_voice(const std::string &text, const PersonaConfig &persona) {
  bool has_cyrillic = false;
  for (size_t i = 0; i + 1 < text.size(); ++i) {
    unsigned char b0 = static_cast<unsigned char>(text[i]);
    unsigned char b1 = static_cast<unsigned char>(text[i + 1]);
    if ((b0 == 0xD0 && (b1 == 0x84 || b1 == 0x86 || b1 == 0x87)) ||
        (b0 == 0xD1 && (b1 == 0x94 || b1 == 0x96 || b1 == 0x97)) ||
        (b0 == 0xD2 && (b1 == 0x90 || b1 == 0x91))) {
      if (auto it = persona.tts_voices.find("uk"); it != persona.tts_voices.end())
        return it->second;
    }
    if (b0 == 0xD0 || b0 == 0xD1)
      has_cyrillic = true;
  }
  if (has_cyrillic) {
    if (auto it = persona.tts_voices.find("ru"); it != persona.tts_voices.end())
      return it->second;
  }
  if (auto it = persona.tts_voices.find(persona.lang); it != persona.tts_voices.end())
    return it->second;
  if (auto it = persona.tts_voices.find("en"); it != persona.tts_voices.end())
    return it->second;
  return "en-US-AvaNeural";
}

} // namespace nitra
