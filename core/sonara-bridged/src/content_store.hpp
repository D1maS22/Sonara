#pragma once

#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include "common.hpp"

namespace sonara {

struct CanvasBundle {
    json items = json::array();
    std::string active;
    json cfg = json::object();
};

class ContentStore {
public:
    explicit ContentStore(const ProfileStyle &style);

    std::pair<std::string, json> reload_i18n();
    std::string tr(const std::string &key, const std::string &fallback) const;
    std::string lang_code() const;

    json parse_colors() const;
    json load_wallpapers() const;
    std::pair<json, std::string> load_themes() const;

    std::string read_active_canvas() const;
    std::string read_wall_name() const;
    CanvasBundle load_canvases();
    json fast_reload_canvas_cfg();
    CanvasBundle fast_sync_active_canvas();
    bool set_canvas_cfg(const std::string &cid, const std::string &key, const json &val);

    json load_cached_apps_fast() const;
    std::pair<bool, json> load_apps(bool force);
    json load_chat() const;

    json load_snapshot() const;
    void save_snapshot(const json &patch);

private:
    std::string resolve_icon_path(const std::string &icon_name);
    json load_user_cfg() const;
    json validate_qml_file(const fs::path &path, const fs::path *pkg_root) const;
    json validate_qml_source(const std::string &code) const;
    std::string pick_i18n(const json &val, const std::string &fallback) const;
    json normalize_settings(const json &raw) const;
    json coerce_setting(const json &spec, const json &raw) const;
    json merge_scene_cfg(const json &settings, const json &overrides) const;
    std::string find_legacy_thumb(const fs::path &dir, const std::string &id) const;
    std::string parse_legacy_title(const fs::path &path, const std::string &fallback) const;

    ProfileStyle style_;
    std::string home_;

    fs::path wall_dir_;
    fs::path db_path_;
    fs::path colors_scss_;
    fs::path fallback_colors_;
    fs::path profiles_dir_;
    fs::path active_qs_link_;
    fs::path themes_icon_dir_;
    fs::path canvas_dir_;
    fs::path canvas_icon_dir_;
    fs::path canvas_state_file_;
    fs::path user_cfg_file_;
    fs::path locale_dir_;
    fs::path lang_file_;
    fs::path snapshot_file_;
    fs::path apps_cache_file_;

    mutable std::mutex mtx_;
    std::string cur_lang_ = "ru";
    json i18n_ = json::object();
    json canvases_cache_ = json::array();
    json canvas_cfg_cache_ = json::object();
    std::string last_active_canvas_;
    std::unordered_map<std::string, std::string> icon_cache_;
    json apps_cache_ = json::array();
    std::vector<double> apps_sig_;
};

} // namespace sonara
