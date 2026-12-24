#include "content_store.hpp"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <regex>
#include <set>
#include <sqlite3.h>
#include <sstream>
#include <sys/stat.h>

namespace sonara {

namespace {

constexpr size_t MAX_QML_BYTES = 512 * 1024;

double dir_mtime(const fs::path &p) {
    struct stat st{};
    if (::stat(p.c_str(), &st) != 0) return 0.0;
    return static_cast<double>(st.st_mtim.tv_sec) + static_cast<double>(st.st_mtim.tv_nsec) * 1e-9;
}

std::string to_lower(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return char(std::tolower(c)); });
    return s;
}

bool natural_less(const std::string &a, const std::string &b) {
    size_t i = 0, j = 0;
    while (i < a.size() && j < b.size()) {
        if (std::isdigit(static_cast<unsigned char>(a[i])) &&
            std::isdigit(static_cast<unsigned char>(b[j]))) {
            size_t i2 = i, j2 = j;
            while (i2 < a.size() && std::isdigit(static_cast<unsigned char>(a[i2]))) ++i2;
            while (j2 < b.size() && std::isdigit(static_cast<unsigned char>(b[j2]))) ++j2;
            uint64_t na = 0, nb = 0;
            try { na = std::stoull(a.substr(i, i2 - i)); nb = std::stoull(b.substr(j, j2 - j)); } catch (...) {}
            if (na != nb) return na < nb;
            if ((i2 - i) != (j2 - j)) return (i2 - i) < (j2 - j);
            i = i2; j = j2;
        } else {
            char ca = char(std::tolower(static_cast<unsigned char>(a[i])));
            char cb = char(std::tolower(static_cast<unsigned char>(b[j])));
            if (ca != cb) return ca < cb;
            ++i; ++j;
        }
    }
    return a.size() < b.size();
}

std::string strip_qml_comments(const std::string &code) {
    std::string out;
    out.reserve(code.size());
    size_t i = 0, n = code.size();
    char in_str = 0;
    while (i < n) {
        char ch = code[i];
        if (in_str) {
            out.push_back(ch);
            if (ch == '\\' && i + 1 < n) { out.push_back(code[i + 1]); i += 2; continue; }
            if (ch == in_str) in_str = 0;
            ++i;
            continue;
        }
        if (ch == '"' || ch == '\'') { in_str = ch; out.push_back(ch); ++i; continue; }
        if (ch == '/' && i + 1 < n && code[i + 1] == '/') {
            while (i < n && code[i] != '\n') ++i;
            continue;
        }
        if (ch == '/' && i + 1 < n && code[i + 1] == '*') {
            i += 2;
            while (i + 1 < n && !(code[i] == '*' && code[i + 1] == '/')) {
                if (code[i] == '\n') out.push_back('\n');
                ++i;
            }
            i = std::min(n, i + 2);
            continue;
        }
        out.push_back(ch);
        ++i;
    }
    return out;
}

std::string scss_color_to_qml(std::string raw, const std::string &fallback) {
    raw = trim(raw);
    if (!raw.empty() && raw.back() == ';') raw.pop_back();
    static const std::regex re_rgba(R"(rgba\(\s*#([0-9a-fA-F]{6})\s*,\s*([0-9.]+)\s*\))");
    static const std::regex re_hex(R"(#([0-9a-fA-F]{6,8}))");
    std::smatch m;
    if (std::regex_match(raw, m, re_rgba)) {
        try {
            int alpha = std::clamp(static_cast<int>(std::lround(std::stod(m[2].str()) * 255.0)), 0, 255);
            char buf[16];
            std::snprintf(buf, sizeof(buf), "#%02x%s", alpha, m[1].str().c_str());
            return buf;
        } catch (...) {}
    }
    if (std::regex_search(raw, m, re_hex)) return "#" + m[1].str();
    return fallback;
}

} // namespace

ContentStore::ContentStore(const ProfileStyle &style)
    : style_(style), home_(home_dir()) {
    fs::path h(home_);
    wall_dir_ = h / "Pictures/Wallpapers";
    db_path_ = h / ".local/share/nitra/memory.db";
    colors_scss_ = h / ".cache/sonara/colors.scss";
    fallback_colors_ = h / ".config/quickshell/colors.scss";
    profiles_dir_ = h / ".config/quickshell-profiles";
    active_qs_link_ = h / ".config/quickshell";
    themes_icon_dir_ = h / "Pictures/ThemesIcons";
    canvas_dir_ = h / ".config/quickshell-canvas";
    canvas_icon_dir_ = h / "Pictures/CanvasPreviews";
    canvas_state_file_ = h / ".cache/qs_canvas_wp";
    user_cfg_file_ = canvas_dir_ / ".user_cfg.json";
    locale_dir_ = h / ".local/share/sonara/locales";
    lang_file_ = h / ".config/sonara/lang";
    snapshot_file_ = h / ".cache/qs_bridge_snapshot.json";
    apps_cache_file_ = h / ".cache/qs_apps_cache.json";
}

std::pair<std::string, json> ContentStore::reload_i18n() {
    std::error_code ec;
    std::string lang = trim(read_text(lang_file_));
    if (lang.empty() || !fs::is_regular_file(locale_dir_ / (lang + ".json"), ec)) {
        lang = "ru";
    }
    json merged = json::object();
    for (const std::string &code : {std::string("en"), lang}) {
        fs::path p = locale_dir_ / (code + ".json");
        if (!fs::is_regular_file(p, ec)) continue;
        auto j = json::parse(read_text(p), nullptr, false);
        if (j.is_object()) {
            for (auto &[k, v] : j.items()) {
                if (v.is_string()) merged[k] = v;
            }
        }
    }
    std::lock_guard<std::mutex> lk(mtx_);
    cur_lang_ = lang;
    i18n_ = merged;
    return {cur_lang_, i18n_};
}

std::string ContentStore::tr(const std::string &key, const std::string &fallback) const {
    std::lock_guard<std::mutex> lk(mtx_);
    if (i18n_.contains(key) && i18n_[key].is_string()) {
        std::string v = i18n_[key].get<std::string>();
        if (!v.empty()) return v;
    }
    return fallback.empty() ? key : fallback;
}

std::string ContentStore::lang_code() const {
    std::lock_guard<std::mutex> lk(mtx_);
    return cur_lang_;
}

json ContentStore::parse_colors() const {
    json res = {
        {"bg", "#e0121318"},
        {"accent", "#b3c5ff"},
        {"accentDim", "#40b3c5ff"},
        {"dim", "#c5c6d0"},
    };
    std::error_code ec;
    fs::path target = fs::exists(colors_scss_, ec) ? colors_scss_ : fallback_colors_;
    std::ifstream f(target);
    if (!f.is_open()) return res;
    std::string line;
    while (std::getline(f, line)) {
        line = trim(line);
        auto col = line.find(':');
        if (col == std::string::npos) continue;
        std::string val = line.substr(col + 1);
        if (line.rfind("$bg:", 0) == 0) res["bg"] = scss_color_to_qml(val, res["bg"]);
        else if (line.rfind("$accent-dim:", 0) == 0) res["accentDim"] = scss_color_to_qml(val, res["accentDim"]);
        else if (line.rfind("$accent:", 0) == 0) res["accent"] = scss_color_to_qml(val, res["accent"]);
        else if (line.rfind("$dim:", 0) == 0) res["dim"] = scss_color_to_qml(val, res["dim"]);
    }
    return res;
}

json ContentStore::load_wallpapers() const {
    std::vector<fs::path> files;
    std::error_code ec;
    for (const auto &entry : fs::directory_iterator(wall_dir_, ec)) {
        if (!entry.is_regular_file(ec)) continue;
        std::string ext = to_lower(entry.path().extension().string());
        if (ext == ".jpg" || ext == ".jpeg" || ext == ".png" || ext == ".webp") {
            files.push_back(entry.path());
        }
    }
    std::sort(files.begin(), files.end(), [](const fs::path &a, const fs::path &b) {
        return natural_less(a.filename().string(), b.filename().string());
    });
    json arr = json::array();
    for (const auto &p : files) {
        arr.push_back({
            {"name", p.filename().string()},
            {"shortName", p.stem().string()},
            {"path", p.string()},
        });
    }
    return arr;
}

std::string ContentStore::find_legacy_thumb(const fs::path &dir, const std::string &id) const {
    std::error_code ec;
    if (!fs::is_directory(dir, ec)) return "";
    for (const char *ext : {".png", ".jpg", ".jpeg", ".webp"}) {
        fs::path c = dir / (id + ext);
        if (fs::is_regular_file(c, ec)) return c.string();
    }
    return "";
}

std::pair<json, std::string> ContentStore::load_themes() const {
    json arr = json::array();
    std::string active_name;
    std::error_code ec;

    fs::path prof_root = profiles_dir_;
    fs::path act_link = active_qs_link_;
    fs::path new_root = active_qs_link_ / "profiles";
    if (fs::is_directory(new_root, ec)) {
        prof_root = new_root;
        act_link = new_root / "active";
    }

    fs::path real_active = fs::weakly_canonical(act_link, ec);
    std::vector<std::string> names;
    for (const auto &entry : fs::directory_iterator(prof_root, ec)) {
        std::string n = entry.path().filename().string();
        if (n.empty() || n[0] == '.' || n == "active") continue;
        bool has_entry = fs::is_regular_file(entry.path() / "Profile.qml", ec) ||
                         fs::is_regular_file(entry.path() / "shell.qml", ec);
        if (entry.is_directory(ec) && has_entry) {
            names.push_back(n);
        }
    }
    std::sort(names.begin(), names.end(), [](const std::string &a, const std::string &b) {
        return to_lower(a) < to_lower(b);
    });
    for (const auto &n : names) {
        fs::path full = prof_root / n;
        bool act = (!real_active.empty() && fs::weakly_canonical(full, ec) == real_active);
        if (act) active_name = n;
        arr.push_back({
            {"name", n},
            {"active", act},
            {"thumb", find_legacy_thumb(themes_icon_dir_, n)},
        });
    }
    return {arr, active_name};
}

std::string ContentStore::read_active_canvas() const {
    return trim(read_text(canvas_state_file_));
}

std::string ContentStore::read_wall_name() const {
    std::string cv = read_active_canvas();
    if (!cv.empty()) return style_.canvas + " " + cv;
    std::ifstream f("/tmp/qs_wp_current");
    std::string l1, l2;
    if (std::getline(f, l1) && std::getline(f, l2)) {
        l2 = trim(l2);
        if (!l2.empty()) return style_.wall + " " + fs::path(l2).stem().string();
    }
    return style_.wall + " " + tr("wall_title", "Wallpaper");
}

json ContentStore::validate_qml_source(const std::string &code) const {
    json issues = json::array();
    if (code.size() > MAX_QML_BYTES) {
        issues.push_back({{"code", "err_file_too_large"}, {"detail", std::to_string(code.size())}});
        return {{"safe", false}, {"issues", issues}};
    }
    std::string clean = strip_qml_comments(code);
    static const std::set<std::string> allowed = {
        "QtQuick", "QtQuick.Shapes", "QtQuick.Effects",
        "QtQuick.Particles", "QtQuick.VectorImage", "QtQuick.Layouts"
    };
    std::istringstream iss(clean);
    std::string line;
    int lno = 0;
    while (std::getline(iss, line)) {
        ++lno;
        std::string s = trim(line);
        if (s.rfind("import ", 0) != 0) continue;
        std::string rest = trim(s.substr(7));
        if (!rest.empty() && rest.back() == ';') rest.pop_back();
        if (!rest.empty() && (rest[0] == '"' || rest[0] == '\'')) {
            issues.push_back({{"code", "err_import_local_path"}, {"detail", "L" + std::to_string(lno)}});
            continue;
        }
        std::string mod;
        std::istringstream(rest) >> mod;
        if (!allowed.count(mod)) {
            issues.push_back({{"code", "err_import_not_allowed"}, {"detail", "L" + std::to_string(lno) + ": " + mod}});
        }
    }
    static const std::vector<std::pair<std::string, std::regex>> forbidden = {
        {"err_forbidden_quickshell", std::regex(R"(\bQuickshell\b)")},
        {"err_forbidden_process", std::regex(R"(\bProcess\b)")},
        {"err_forbidden_fileview", std::regex(R"(\bFileView\b)")},
        {"err_forbidden_loader", std::regex(R"(\bLoader\b)")},
        {"err_forbidden_network", std::regex(R"(\b(XMLHttpRequest|WebSocket)\b)")},
        {"err_forbidden_worker", std::regex(R"(\bWorkerScript\b)")},
        {"err_forbidden_dynamic_qml", std::regex(R"(\bQt\.(createQmlObject|createComponent|openUrlExternally|quit|exit)\b)")},
        {"err_forbidden_eval", std::regex(R"((\beval\s*\(|\bnew\s+Function\b))")},
    };
    for (const auto &[code_name, re] : forbidden) {
        std::smatch m;
        if (std::regex_search(clean, m, re)) {
            issues.push_back({{"code", code_name}, {"detail", m.str(0)}});
        }
    }
    static const std::regex str_re(R"((["'])(?:\\.|(?!\1).)*\1)");
    static const std::regex url_re(R"((https?|wss?|ftp|file)://)", std::regex::icase);
    for (auto it = std::sregex_iterator(clean.begin(), clean.end(), str_re);
         it != std::sregex_iterator(); ++it) {
        std::string lit = (*it).str();
        if (lit.size() >= 2) lit = lit.substr(1, lit.size() - 2);
        if (std::regex_search(lit, url_re)) {
            issues.push_back({{"code", "err_forbidden_url"}, {"detail", lit.substr(0, 64)}});
        } else if (lit.find("../") != std::string::npos || lit.find("..\\") != std::string::npos) {
            issues.push_back({{"code", "err_path_traversal"}, {"detail", lit.substr(0, 64)}});
        }
    }
    return {{"safe", issues.empty()}, {"issues", issues}};
}

json ContentStore::validate_qml_file(const fs::path &path, const fs::path *pkg_root) const {
    std::error_code ec;
    if (!fs::is_regular_file(path, ec)) {
        return {{"safe", false}, {"issues", json::array({{{"code", "err_missing_entry"}, {"detail", path.string()}}})}};
    }
    if (pkg_root) {
        auto r_root = fs::weakly_canonical(*pkg_root, ec).string();
        auto r_file = fs::weakly_canonical(path, ec).string();
        if (r_file != r_root && r_file.rfind(r_root + "/", 0) != 0) {
            return {{"safe", false}, {"issues", json::array({{{"code", "err_symlink_escape"}, {"detail", path.string()}}})}};
        }
    }
    return validate_qml_source(read_text(path));
}

std::string ContentStore::pick_i18n(const json &val, const std::string &fallback) const {
    if (val.is_string()) {
        std::string s = trim(val.get<std::string>());
        return s.empty() ? fallback : s;
    }
    if (val.is_object()) {
        std::string lang = lang_code();
        for (const std::string &k : {lang, std::string("en"), std::string("ru"), std::string("uk")}) {
            if (val.contains(k) && val[k].is_string()) {
                std::string s = trim(val[k].get<std::string>());
                if (!s.empty()) return s;
            }
        }
        for (const auto &[_, v] : val.items()) {
            if (v.is_string()) {
                std::string s = trim(v.get<std::string>());
                if (!s.empty()) return s;
            }
        }
    }
    return fallback;
}

json ContentStore::coerce_setting(const json &spec, const json &raw) const {
    std::string stype = spec.value("type", "slider");
    json def = spec.contains("default") ? spec["default"] : json();
    if (stype == "toggle") {
        if (raw.is_boolean()) return raw;
        if (raw.is_string()) {
            std::string s = to_lower(raw.get<std::string>());
            return (s == "1" || s == "true" || s == "yes" || s == "on");
        }
        return def.is_boolean() ? def : json(false);
    }
    if (stype == "slider") {
        double v = 0.0;
        if (raw.is_number()) v = raw.get<double>();
        else if (def.is_number()) v = def.get<double>();
        double lo = spec.value("min", v);
        double hi = spec.value("max", v);
        v = std::clamp(v, lo, hi);
        double st = spec.value("step", 0.0);
        if (st > 0.0) {
            v = std::clamp(std::round((v - lo) / st) * st + lo, lo, hi);
            if (std::abs(st - std::round(st)) < 1e-6 && std::abs(lo - std::round(lo)) < 1e-6) {
                return static_cast<int>(std::lround(v));
            }
        }
        return std::round(v * 10000.0) / 10000.0;
    }
    if (stype == "select") {
        if (spec.contains("options") && spec["options"].is_array()) {
            for (const auto &o : spec["options"]) {
                json ov = o.is_object() ? o.value("value", json()) : o;
                if (ov == raw) return raw;
            }
        }
        return def;
    }
    if (stype == "color") {
        static const std::regex hex_re(R"(^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$)");
        if (raw.is_string() && std::regex_match(raw.get<std::string>(), hex_re)) return raw;
        return def;
    }
    return raw.is_null() ? def : raw;
}

json ContentStore::normalize_settings(const json &raw) const {
    json out = json::array();
    if (!raw.is_array()) return out;
    for (const auto &it : raw) {
        if (!it.is_object()) continue;
        std::string key = it.value("key", "");
        std::string stype = it.value("type", "slider");
        if (key.empty() || (stype != "slider" && stype != "toggle" && stype != "select" && stype != "color"))
            continue;
        json e = {
            {"key", key},
            {"type", stype},
            {"label", it.contains("label") ? pick_i18n(it["label"], key) : key},
            {"default", it.contains("default") ? it["default"] : json()},
        };
        if (stype == "slider") {
            e["min"] = it.value("min", 0.0);
            e["max"] = it.value("max", 1.0);
            e["step"] = it.value("step", 0.1);
        } else if (stype == "select" && it.contains("options") && it["options"].is_array()) {
            json opts = json::array();
            for (const auto &o : it["options"]) {
                if (o.is_object()) {
                    json ov = o.contains("value") ? o["value"] : json("");
                    std::string fb = ov.is_string() ? ov.get<std::string>() : ov.dump();
                    opts.push_back({{"value", ov}, {"label", o.contains("label") ? pick_i18n(o["label"], fb) : fb}});
                } else {
                    std::string fb = o.is_string() ? o.get<std::string>() : o.dump();
                    opts.push_back({{"value", o}, {"label", fb}});
                }
            }
            e["options"] = opts;
        }
        out.push_back(std::move(e));
    }
    return out;
}

json ContentStore::merge_scene_cfg(const json &settings, const json &overrides) const {
    json merged = json::object();
    for (const auto &spec : settings) {
        std::string k = spec.value("key", "");
        if (k.empty()) continue;
        json raw = (overrides.is_object() && overrides.contains(k))
            ? overrides[k]
            : (spec.contains("default") ? spec["default"] : json());
        merged[k] = coerce_setting(spec, raw);
    }
    return merged;
}

json ContentStore::load_user_cfg() const {
    auto j = json::parse(read_text(user_cfg_file_), nullptr, false);
    return j.is_object() ? j : json::object();
}

std::string ContentStore::parse_legacy_title(const fs::path &path, const std::string &fallback) const {
    std::ifstream f(path);
    std::string ln;
    static const std::regex re(R"(^\s*//\s*@title:\s*(.+)$)");
    for (int i = 0; i < 5 && std::getline(f, ln); ++i) {
        std::smatch m;
        if (std::regex_match(ln, m, re)) return trim(m[1].str());
    }
    std::string out = fallback;
    bool cap = true;
    for (char &c : out) {
        if (c == '-' || c == '_') { c = ' '; cap = true; }
        else if (cap) { c = char(std::toupper(static_cast<unsigned char>(c))); cap = false; }
    }
    return out;
}

CanvasBundle ContentStore::load_canvases() {
    CanvasBundle res;
    json user_cfg = load_user_cfg();
    std::set<std::string> seen;
    std::set<std::string> safe_ids;

    std::error_code ec;
    std::vector<std::string> names;
    for (const auto &entry : fs::directory_iterator(canvas_dir_, ec)) {
        std::string n = entry.path().filename().string();
        if (!n.empty() && n[0] != '.') names.push_back(n);
    }
    std::sort(names.begin(), names.end(), [](const std::string &a, const std::string &b) {
        return to_lower(a) < to_lower(b);
    });

    for (const auto &name : names) {
        fs::path pkg_dir = canvas_dir_ / name;
        if (!fs::is_directory(pkg_dir, ec)) continue;
        json manifest = json::object();
        fs::path mp = pkg_dir / "manifest.json";
        if (fs::is_regular_file(mp, ec)) {
            auto parsed = json::parse(read_text(mp), nullptr, false);
            if (parsed.is_object()) manifest = parsed;
        }
        std::string entry_rel = manifest.value("entry", "main.qml");
        fs::path entry_path = pkg_dir / entry_rel;
        if (!fs::is_regular_file(entry_path, ec)) continue;

        seen.insert(name);
        json val = validate_qml_file(entry_path, &pkg_dir);
        bool is_safe = val.value("safe", false);
        if (is_safe) safe_ids.insert(name);

        json settings = normalize_settings(manifest.contains("settings") ? manifest["settings"] : json::array());
        json ov = user_cfg.contains(name) ? user_cfg[name] : json::object();
        json merged = merge_scene_cfg(settings, ov);
        res.cfg[name] = merged;

        std::string thumb;
        if (manifest.contains("preview") && manifest["preview"].is_string()) {
            fs::path cand = pkg_dir / manifest["preview"].get<std::string>();
            if (fs::is_regular_file(cand, ec)) thumb = cand.string();
        }
        if (thumb.empty()) thumb = find_legacy_thumb(pkg_dir, "preview");
        if (thumb.empty()) thumb = find_legacy_thumb(canvas_icon_dir_, name);

        json tags = json::array();
        if (manifest.contains("tags") && manifest["tags"].is_array()) {
            for (const auto &t : manifest["tags"]) if (t.is_string()) tags.push_back(t);
        }

        res.items.push_back({
            {"id", name},
            {"name", manifest.contains("title") ? pick_i18n(manifest["title"], parse_legacy_title(entry_path, name)) : parse_legacy_title(entry_path, name)},
            {"description", manifest.contains("description") ? pick_i18n(manifest["description"], "") : ""},
            {"author", manifest.value("author", "Local")},
            {"version", manifest.value("version", "1.0.0")},
            {"tags", tags},
            {"path", entry_path.string()},
            {"thumb", thumb},
            {"isPackage", true},
            {"safe", is_safe},
            {"issues", val["issues"]},
            {"settings", settings},
            {"cfg", merged},
        });
    }

    for (const auto &fn : names) {
        fs::path full = canvas_dir_ / fn;
        if (full.extension() != ".qml" || !fs::is_regular_file(full, ec)) continue;
        std::string cid = full.stem().string();
        if (seen.count(cid)) continue;
        seen.insert(cid);
        json val = validate_qml_file(full, nullptr);
        bool is_safe = val.value("safe", false);
        if (is_safe) safe_ids.insert(cid);
        json ov = user_cfg.contains(cid) && user_cfg[cid].is_object() ? user_cfg[cid] : json::object();
        res.cfg[cid] = ov;
        res.items.push_back({
            {"id", cid},
            {"name", parse_legacy_title(full, cid)},
            {"description", ""},
            {"author", "Local"},
            {"version", "1.0.0"},
            {"tags", json::array({"local"})},
            {"path", full.string()},
            {"thumb", find_legacy_thumb(canvas_icon_dir_, cid)},
            {"isPackage", false},
            {"safe", is_safe},
            {"issues", val["issues"]},
            {"settings", json::array()},
            {"cfg", ov},
        });
    }

    std::string cur = read_active_canvas();
    res.active = safe_ids.count(cur) ? cur : "";

    std::lock_guard<std::mutex> lk(mtx_);
    canvases_cache_ = res.items;
    canvas_cfg_cache_ = res.cfg;
    last_active_canvas_ = res.active;
    return res;
}

json ContentStore::fast_reload_canvas_cfg() {
    json items_copy;
    {
        std::lock_guard<std::mutex> lk(mtx_);
        items_copy = canvases_cache_;
    }
    if (items_copy.empty()) return load_canvases().cfg;

    json ucfg = load_user_cfg();
    json out = json::object();
    for (const auto &it : items_copy) {
        std::string cid = it.value("id", "");
        if (cid.empty()) continue;
        json ov = (ucfg.contains(cid) && ucfg[cid].is_object()) ? ucfg[cid] : json::object();
        if (it.contains("settings") && it["settings"].is_array() && !it["settings"].empty()) {
            out[cid] = merge_scene_cfg(it["settings"], ov);
        } else {
            out[cid] = ov;
        }
    }
    std::lock_guard<std::mutex> lk(mtx_);
    canvas_cfg_cache_ = out;
    return out;
}

CanvasBundle ContentStore::fast_sync_active_canvas() {
    std::string raw_cur = read_active_canvas();
    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (raw_cur.empty()) {
            last_active_canvas_.clear();
            return {canvases_cache_, "", canvas_cfg_cache_};
        }
        for (const auto &it : canvases_cache_) {
            if (it.value("id", "") == raw_cur) {
                std::string cur = it.value("safe", true) ? raw_cur : "";
                last_active_canvas_ = cur;
                return {canvases_cache_, cur, canvas_cfg_cache_};
            }
        }
    }
    return load_canvases();
}

bool ContentStore::set_canvas_cfg(const std::string &cid, const std::string &key, const json &val) {
    if (cid.empty() || key.empty()) return false;
    json ucfg = load_user_cfg();
    if (!ucfg.contains(cid) || !ucfg[cid].is_object()) ucfg[cid] = json::object();
    ucfg[cid][key] = val;
    return atomic_write(user_cfg_file_, ucfg.dump(2));
}

std::string ContentStore::resolve_icon_path(const std::string &icon_name) {
    if (icon_name.empty()) return "";
    if (auto it = icon_cache_.find(icon_name); it != icon_cache_.end()) return it->second;

    std::error_code ec;
    if (icon_name[0] == '/' && fs::exists(icon_name, ec)) {
        return icon_cache_[icon_name] = "file://" + icon_name;
    }
    static const char *exts[] = {".svg", ".png", ".xpm", ""};
    for (const char *ext : exts) {
        fs::path c = fs::path("/usr/share/pixmaps") / (icon_name + ext);
        if (fs::is_regular_file(c, ec)) return icon_cache_[icon_name] = "file://" + c.string();
    }
    static const char *sizes[] = {"scalable/apps", "48x48/apps", "32x32/apps", "64x64/apps", "128x128/apps", "256x256/apps"};
    for (const char *sz : sizes) {
        for (const char *ext : exts) {
            fs::path c = fs::path("/usr/share/icons/hicolor") / sz / (icon_name + ext);
            if (fs::is_regular_file(c, ec)) return icon_cache_[icon_name] = "file://" + c.string();
        }
    }
    for (const fs::path &base : {fs::path(home_) / ".local/share/icons", fs::path("/usr/share/icons")}) {
        if (!fs::is_directory(base, ec)) continue;
        for (const auto &entry : fs::recursive_directory_iterator(base, fs::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            if (entry.path().parent_path().filename() != "apps") continue;
            std::string fn = entry.path().filename().string();
            if (fn == icon_name + ".svg" || fn == icon_name + ".png") {
                return icon_cache_[icon_name] = "file://" + entry.path().string();
            }
        }
    }
    return icon_cache_[icon_name] = "";
}

json ContentStore::load_cached_apps_fast() const {
    auto j = json::parse(read_text(apps_cache_file_), nullptr, false);
    if (j.is_object() && j.contains("apps") && j["apps"].is_array()) return j["apps"];
    return json::array();
}

std::pair<bool, json> ContentStore::load_apps(bool force) {
    std::vector<fs::path> dirs = {
        fs::path(home_) / ".local/share/applications",
        "/usr/local/share/applications",
        "/usr/share/applications",
    };
    std::vector<double> sig;
    for (const auto &d : dirs) sig.push_back(dir_mtime(d));

    {
        std::lock_guard<std::mutex> lk(mtx_);
        if (!force && !apps_cache_.empty() && sig == apps_sig_) return {false, apps_cache_};
    }
    if (!force) {
        auto cached = json::parse(read_text(apps_cache_file_), nullptr, false);
        if (cached.is_object() && cached.contains("sig") && cached["sig"].is_array() &&
            cached.contains("apps") && cached["apps"].is_array() && cached["sig"].size() == sig.size()) {
            bool match = true;
            for (size_t i = 0; i < sig.size(); ++i) {
                if (std::abs(cached["sig"][i].get<double>() - sig[i]) > 1e-3) { match = false; break; }
            }
            if (match) {
                std::lock_guard<std::mutex> lk(mtx_);
                apps_cache_ = cached["apps"];
                apps_sig_ = sig;
                return {false, apps_cache_};
            }
        }
    }

    static const std::regex field_re(R"(%[fFuUdDnNickvm])");
    std::set<std::string> seen;
    std::vector<json> items;
    std::error_code ec;

    for (const auto &d : dirs) {
        if (!fs::is_directory(d, ec)) continue;
        for (const auto &entry : fs::recursive_directory_iterator(d, fs::directory_options::skip_permission_denied, ec)) {
            if (!entry.is_regular_file(ec)) continue;
            std::string fn = entry.path().filename().string();
            if (entry.path().extension() != ".desktop" || seen.count(fn)) continue;
            seen.insert(fn);

            std::ifstream f(entry.path());
            std::string line, name, exec_cmd, icon, etype;
            bool in_entry = false, nodisplay = false, hidden = false;
            while (std::getline(f, line)) {
                std::string s = trim(line);
                if (s == "[Desktop Entry]") { in_entry = true; continue; }
                if (!s.empty() && s[0] == '[' && in_entry) break;
                if (!in_entry) continue;
                auto eq = s.find('=');
                if (eq == std::string::npos) continue;
                std::string k = trim(s.substr(0, eq));
                std::string v = trim(s.substr(eq + 1));
                if (k == "Type") etype = v;
                else if (k == "Name" && name.empty()) name = v;
                else if (k == "Exec" && exec_cmd.empty()) exec_cmd = v;
                else if (k == "Icon" && icon.empty()) icon = v;
                else if (k == "NoDisplay" && to_lower(v) == "true") nodisplay = true;
                else if (k == "Hidden" && to_lower(v) == "true") hidden = true;
            }
            if (etype == "Application" && !name.empty() && !exec_cmd.empty() && !nodisplay && !hidden) {
                std::string clean_cmd = trim(std::regex_replace(exec_cmd, field_re, ""));
                if (!clean_cmd.empty()) {
                    items.push_back({
                        {"name", name},
                        {"icon", icon.empty() ? "application-x-executable" : icon},
                        {"iconPath", resolve_icon_path(icon)},
                        {"cmd", clean_cmd},
                    });
                }
            }
        }
    }

    std::sort(items.begin(), items.end(), [](const json &a, const json &b) {
        return to_lower(a["name"].get<std::string>()) < to_lower(b["name"].get<std::string>());
    });

    json arr = json::array();
    for (auto &it : items) arr.push_back(std::move(it));

    atomic_write(apps_cache_file_, json({{"sig", sig}, {"apps", arr}}).dump());

    std::lock_guard<std::mutex> lk(mtx_);
    apps_cache_ = arr;
    apps_sig_ = sig;
    return {true, apps_cache_};
}

json ContentStore::load_chat() const {
  json arr = json::array();
  std::error_code ec;
  if (!fs::is_regular_file(db_path_, ec))
    return arr;
  sqlite3 *db = nullptr;
  if (sqlite3_open_v2(db_path_.c_str(), &db, SQLITE_OPEN_READONLY, nullptr) != SQLITE_OK || !db) {
    if (db)
      sqlite3_close(db);
    return arr;
  }
  sqlite3_busy_timeout(db, 1500);
  sqlite3_stmt *stmt = nullptr;
  const char *sql_scope =
      "SELECT id, role, content, strftime('%H:%M', datetime(time, 'unixepoch', 'localtime')), "
      "COALESCE(scope, 'shared') "
      "FROM (SELECT * FROM messages ORDER BY id DESC LIMIT 30) ORDER BY id ASC;";
  const char *sql_legacy =
      "SELECT id, role, content, strftime('%H:%M', datetime(time, 'unixepoch', 'localtime')) "
      "FROM (SELECT * FROM messages ORDER BY id DESC LIMIT 30) ORDER BY id ASC;";
  bool has_scope = true;
  int rc = sqlite3_prepare_v2(db, sql_scope, -1, &stmt, nullptr);
  if (rc != SQLITE_OK) {
    has_scope = false;
    rc = sqlite3_prepare_v2(db, sql_legacy, -1, &stmt, nullptr);
  }
  if (rc == SQLITE_OK && stmt) {
    while (sqlite3_step(stmt) == SQLITE_ROW) {
      auto col_s = [&](int c) -> std::string {
        const unsigned char *p = sqlite3_column_text(stmt, c);
        return p ? reinterpret_cast<const char *>(p) : "";
      };
      std::string sc = has_scope ? col_s(4) : "shared";
      if (sc.empty())
        sc = "shared";
      arr.push_back({
          {"id", sqlite3_column_int(stmt, 0)},
          {"role", col_s(1)},
          {"content", col_s(2)},
          {"time", col_s(3)},
          {"scope", sc},
      });
    }
    sqlite3_finalize(stmt);
  }
  sqlite3_close(db);
  return arr;
}

json ContentStore::load_snapshot() const {
    auto j = json::parse(read_text(snapshot_file_), nullptr, false);
    return j.is_object() ? j : json::object();
}

void ContentStore::save_snapshot(const json &patch) {
    static const char *keys[] = {
        "kb", "wall", "bri", "vol", "volPct", "volMuted", "mic", "micPct", "micMuted",
        "bat", "hasBattery", "batPct", "batCharging", "cpuPct", "ramPct", "powerProfile",
        "wifi", "bt", "notif", "focusedId", "activeWin", "lang"
    };
    json cur = load_snapshot();
    for (const char *k : keys) {
        if (patch.contains(k)) cur[k] = patch[k];
    }
    atomic_write(snapshot_file_, cur.dump());
}

} // namespace sonara
