#!/usr/bin/env python3
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

CANVAS_DIR = os.path.expanduser("~/.config/quickshell-canvas")
CANVAS_ICON_DIR = os.path.expanduser("~/Pictures/CanvasPreviews")
CANVAS_STATE_FILE = os.path.expanduser("~/.cache/qs_canvas_wp")
USER_CFG_FILE = os.path.join(CANVAS_DIR, ".user_cfg.json")
SOURCE_CFG_FILE = os.path.join(CANVAS_DIR, ".workshop_source.json")
INDEX_CACHE_FILE = os.path.expanduser("~/.cache/sonara_workshop_index.json")
WP_CUR_FILE = "/tmp/qs_wp_current"
CMD_FILE = "/tmp/qs_bridge_cmd"
LANG_FILE = os.path.expanduser("~/.config/sonara/lang")

DEFAULT_INDEX_URL = "https://raw.githubusercontent.com/D1maS22/Sonara/workshop/index.json"
MAX_QML_BYTES = 512 * 1024
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,63}$")

ALLOWED_IMPORTS = {
    "QtQuick",
    "QtQuick.Shapes",
    "QtQuick.Effects",
    "QtQuick.Particles",
    "QtQuick.VectorImage",
    "QtQuick.Layouts",
}

FORBIDDEN_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("err_forbidden_quickshell", re.compile(r"\bQuickshell\b")),
    ("err_forbidden_process", re.compile(r"\bProcess\b")),
    ("err_forbidden_fileview", re.compile(r"\bFileView\b")),
    ("err_forbidden_loader", re.compile(r"\bLoader\b")),
    ("err_forbidden_network", re.compile(r"\b(XMLHttpRequest|WebSocket)\b")),
    ("err_forbidden_worker", re.compile(r"\bWorkerScript\b")),
    ("err_forbidden_dynamic_qml", re.compile(r"\bQt\.(createQmlObject|createComponent|openUrlExternally|quit|exit)\b")),
    ("err_forbidden_eval", re.compile(r"(\beval\s*\(|\bnew\s+Function\b)")),
]

URL_SCHEME_RE = re.compile(r"(https?|wss?|ftp|file)://", re.IGNORECASE)

BUILTIN_MANIFESTS: dict[str, dict[str, Any]] = {
    "ambi-orbs": {
        "schema": 1,
        "id": "ambi-orbs",
        "version": "1.0.0",
        "author": "D1maS22",
        "title": {"ru": "Амби-Сферы", "en": "Ambi-Orbs", "uk": "Амбі-Сфери"},
        "description": {
            "ru": "Диски с аддитивным смешиванием на пустом столе и мягкий амбилайт по краям окон.",
            "en": "Additive blending discs on empty desktop and soft ambilight around open windows.",
            "uk": "Диски з адитивним змішуванням на порожньому столі та м'який амбілайт по краях вікон.",
        },
        "tags": ["ambilight", "interactive", "minimal"],
        "entry": "main.qml",
        "preview": "preview.png",
        "settings": [
            {"type": "section", "label": {"ru": "Сферы", "en": "Orbs", "uk": "Сфери"}},
            {"key": "orbCount", "type": "slider", "label": {"ru": "Количество сфер", "en": "Orb count", "uk": "Кількість сфер"}, "min": 40, "max": 130, "step": 4, "default": 88},
            {"key": "blurScale", "type": "slider", "label": {"ru": "Размер ореола", "en": "Glow size", "uk": "Розмір ореолу"}, "min": 0.7, "max": 1.5, "step": 0.05, "default": 1.0},
            {"type": "section", "label": {"ru": "Движение и курсор", "en": "Motion & cursor", "uk": "Рух і курсор"}},
            {"key": "colorSpeed", "type": "slider", "label": {"ru": "Скорость смены цвета", "en": "Color speed", "uk": "Швидкість зміни кольору"}, "min": 0.5, "max": 2.0, "step": 0.1, "default": 1.0},
            {"key": "driftFreedom", "type": "slider", "label": {"ru": "Свобода дрейфа", "en": "Drift freedom", "uk": "Свобода дрейфу"}, "min": 0.5, "max": 2.0, "step": 0.1, "default": 1.0},
            {"key": "cursorReact", "type": "toggle", "label": {"ru": "Реакция на курсор", "en": "Cursor interaction", "uk": "Реакція на курсор"}, "default": True},
        ],
    },
    "audio-grid": {
        "schema": 1,
        "id": "audio-grid",
        "version": "1.0.0",
        "author": "D1maS22",
        "title": {"ru": "Кибер-горизонт", "en": "Cyber Horizon", "uk": "Кібер-горизонт"},
        "description": {
            "ru": "Закат Вайс-Сити с полосатым солнцем, небоскрёбами, пальмами и 3D аудио-сеткой.",
            "en": "Vice City sunset with striped sun, skyline, palms and 3D audio-reactive grid.",
            "uk": "Захід Вайс-Сіті зі смугастим сонцем, хмарочосами, пальмами та 3D аудіо-сіткою.",
        },
        "tags": ["retro", "audio", "parallax"],
        "entry": "main.qml",
        "preview": "preview.png",
        "settings": [
            {"type": "section", "label": {"ru": "Солнце", "en": "Sun", "uk": "Сонце"}},
            {"key": "sunSize", "type": "slider", "label": {"ru": "Размер солнца", "en": "Sun size", "uk": "Розмір сонця"}, "min": 0.10, "max": 0.21, "step": 0.005, "default": 0.145},
            {"key": "sunLift", "type": "slider", "label": {"ru": "Высота солнца", "en": "Sun elevation", "uk": "Висота сонця"}, "min": 0.70, "max": 1.50, "step": 0.05, "default": 1.12},
            {"key": "sunStripeSpeed", "type": "slider", "label": {"ru": "Скорость полос солнца", "en": "Sun stripe speed", "uk": "Швидкість смуг сонця"}, "min": 0.0, "max": 2.5, "step": 0.1, "default": 1.0},
            {"type": "section", "label": {"ru": "Трасса и цвета", "en": "Grid & colors", "uk": "Траса та кольори"}},
            {"key": "gridSpeed", "type": "slider", "label": {"ru": "Скорость трассы", "en": "Grid speed", "uk": "Швидкість траси"}, "min": 0.4, "max": 2.0, "step": 0.1, "default": 1.0},
            {"key": "accentMix", "type": "slider", "label": {"ru": "Подмешивание акцента", "en": "Accent tint mix", "uk": "Підмішування акценту"}, "min": 0.0, "max": 0.6, "step": 0.05, "default": 0.15},
            {"type": "section", "label": {"ru": "Окружение", "en": "Scenery", "uk": "Оточення"}},
            {"key": "showPalms", "type": "toggle", "label": {"ru": "Пальмы по краям", "en": "Side palms", "uk": "Пальми по краях"}, "default": True},
            {"key": "showClouds", "type": "toggle", "label": {"ru": "Облака-дымки", "en": "Haze clouds", "uk": "Хмари-серпанки"}, "default": True},
        ],
    },
    "bass-nebula": {
        "schema": 1,
        "id": "bass-nebula",
        "version": "1.0.0",
        "author": "D1maS22",
        "title": {"ru": "Бас-Аура", "en": "Bass Nebula", "uk": "Бас-Аура"},
        "description": {
            "ru": "Акустический пульсар с жидкими кольцами спектра, ударными волнами и орбитами искр.",
            "en": "Acoustic pulsar with fluid spectrum rings, shockwaves and orbiting sparks.",
            "uk": "Акустичний пульсар із рідкими кільцями спектра, ударними хвилями та орбітами іскор.",
        },
        "tags": ["audio", "cosmic", "interactive"],
        "entry": "main.qml",
        "preview": "preview.png",
        "settings": [
            {"type": "section", "label": {"ru": "Спектр и свечение", "en": "Spectrum & glow", "uk": "Спектр і світіння"}},
            {"key": "ringIntensity", "type": "slider", "label": {"ru": "Амплитуда колец", "en": "Ring amplitude", "uk": "Амплітуда кілець"}, "min": 0.4, "max": 2.0, "step": 0.1, "default": 1.0},
            {"key": "nebulaGlow", "type": "slider", "label": {"ru": "Яркость туманности", "en": "Nebula glow", "uk": "Яскравість туманності"}, "min": 0.4, "max": 1.8, "step": 0.1, "default": 1.0},
            {"key": "sparkSpeed", "type": "slider", "label": {"ru": "Скорость искр", "en": "Spark speed", "uk": "Швидкість іскор"}, "min": 0.3, "max": 2.2, "step": 0.1, "default": 1.0},
            {"type": "section", "label": {"ru": "Эффекты и курсор", "en": "Effects & cursor", "uk": "Ефекти та курсор"}},
            {"key": "shockwaves", "type": "toggle", "label": {"ru": "Ударные волны баса", "en": "Bass shockwaves", "uk": "Ударні хвилі басу"}, "default": True},
            {"key": "cursorGravity", "type": "toggle", "label": {"ru": "Гравитация курсора", "en": "Cursor gravity", "uk": "Гравітація курсора"}, "default": True},
        ],
    },
    "constellation": {
        "schema": 1,
        "id": "constellation",
        "version": "1.0.0",
        "author": "D1maS22",
        "title": {"ru": "Созвездия", "en": "Constellation", "uk": "Сузір'я"},
        "description": {
            "ru": "Интерактивная звёздная сеть узлов, реагирующая на курсор и звук.",
            "en": "Interactive constellation graph reacting to cursor and audio.",
            "uk": "Інтерактивна зоряна мережа вузлів із реакцією на курсор і звук.",
        },
        "tags": ["minimal", "interactive", "network"],
        "entry": "main.qml",
        "preview": "preview.png",
        "settings": [
            {"key": "speed", "type": "slider", "label": {"ru": "Скорость дрейфа", "en": "Drift speed", "uk": "Швидкість дрейфу"}, "min": 0.3, "max": 2.0, "step": 0.1, "default": 1.0},
            {"key": "linkDist", "type": "slider", "label": {"ru": "Дальность связей", "en": "Link distance", "uk": "Дальність зв'язків"}, "min": 0.6, "max": 1.6, "step": 0.1, "default": 1.0},
            {"key": "cursorLinks", "type": "toggle", "label": {"ru": "Связи с курсором", "en": "Cursor links", "uk": "Зв'язки з курсором"}, "default": True},
        ],
    },
}


def pick_i18n(val: Any, lang: str = "ru", fallback: str = "") -> str:
    if isinstance(val, str):
        return val.strip() or fallback
    if isinstance(val, dict):
        for k in (lang, "en", "ru", "uk"):
            v = val.get(k)
            if isinstance(v, str) and v.strip():
                return v.strip()
        for v in val.values():
            if isinstance(v, str) and v.strip():
                return v.strip()
    return fallback


def atomic_write_text(path: str, text: str) -> None:
    parent = os.path.dirname(path) or "."
    os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(dir=parent, prefix=".tmp_")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def atomic_write_json(path: str, data: Any) -> None:
    atomic_write_text(path, json.dumps(data, ensure_ascii=False, indent=2))


def notify_bridge(cmd: str) -> None:
    try:
        atomic_write_text(CMD_FILE, cmd)
    except Exception:
        pass


def strip_qml_comments(code: str) -> str:
    out: list[str] = []
    i = 0
    n = len(code)
    in_str = ""
    while i < n:
        ch = code[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(code[i + 1])
                i += 2
                continue
            if ch == in_str:
                in_str = ""
            i += 1
            continue
        if ch in ('"', "'"):
            in_str = ch
            out.append(ch)
            i += 1
            continue
        if ch == "/" and i + 1 < n and code[i + 1] == "/":
            while i < n and code[i] != "\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and code[i + 1] == "*":
            i += 2
            while i + 1 < n and not (code[i] == "*" and code[i + 1] == "/"):
                if code[i] == "\n":
                    out.append("\n")
                i += 1
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def validate_qml_source(code: str) -> dict[str, Any]:
    issues: list[dict[str, str]] = []
    raw_bytes = code.encode("utf-8", errors="ignore")
    if len(raw_bytes) > MAX_QML_BYTES:
        issues.append({"code": "err_file_too_large", "detail": f"{len(raw_bytes)} > {MAX_QML_BYTES}"})
        return {"safe": False, "issues": issues}

    clean = strip_qml_comments(code)

    for line_no, line in enumerate(clean.splitlines(), 1):
        s = line.strip()
        if not s.startswith("import "):
            continue
        rest = s[len("import "):].strip().rstrip(";")
        if rest.startswith(('"', "'")):
            issues.append({"code": "err_import_local_path", "detail": f"L{line_no}: {rest}"})
            continue
        mod = rest.split()[0] if rest.split() else ""
        if mod not in ALLOWED_IMPORTS:
            issues.append({"code": "err_import_not_allowed", "detail": f"L{line_no}: {mod}"})

    for err_code, pat in FORBIDDEN_PATTERNS:
        m = pat.search(clean)
        if m:
            issues.append({"code": err_code, "detail": m.group(0)})

    for m in re.finditer(r'(["\'])(?:\\.|(?!\1).)*\1', clean):
        lit = m.group(0)[1:-1]
        if URL_SCHEME_RE.search(lit):
            issues.append({"code": "err_forbidden_url", "detail": lit[:64]})
        elif "../" in lit or "..\\" in lit:
            issues.append({"code": "err_path_traversal", "detail": lit[:64]})

    return {"safe": len(issues) == 0, "issues": issues}


def validate_qml_file(path: str, pkg_root: str | None = None) -> dict[str, Any]:
    if not os.path.isfile(path):
        return {"safe": False, "issues": [{"code": "err_missing_entry", "detail": path}]}
    if pkg_root is not None:
        real_root = os.path.realpath(pkg_root)
        real_file = os.path.realpath(path)
        if not (real_file == real_root or real_file.startswith(real_root + os.sep)):
            return {"safe": False, "issues": [{"code": "err_symlink_escape", "detail": path}]}
    try:
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            return validate_qml_source(f.read())
    except Exception as e:
        return {"safe": False, "issues": [{"code": "err_read_failed", "detail": str(e)}]}


def load_user_cfg() -> dict[str, dict[str, Any]]:
    try:
        if os.path.isfile(USER_CFG_FILE):
            with open(USER_CFG_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                return {k: v for k, v in data.items() if isinstance(k, str) and isinstance(v, dict)}
    except Exception:
        pass
    return {}


def coerce_setting_value(spec: dict[str, Any], raw: Any) -> Any:
    stype = spec.get("type", "slider")
    default = spec.get("default")
    if stype == "toggle":
        if isinstance(raw, bool):
            return raw
        if isinstance(raw, str):
            return raw.lower() in ("1", "true", "yes", "on")
        return bool(default)
    if stype == "slider":
        try:
            v = float(raw)
        except (TypeError, ValueError):
            v = float(default if default is not None else 0.0)
        lo = float(spec.get("min", v))
        hi = float(spec.get("max", v))
        v = max(lo, min(hi, v))
        step = spec.get("step")
        if step and float(step) > 0:
            s = float(step)
            v = round((v - lo) / s) * s + lo
            v = max(lo, min(hi, v))
            if float(step).is_integer() and lo.is_integer():
                return int(round(v))
            return round(v, 4)
        return round(v, 4)
    if stype == "select":
        opts = [o.get("value") if isinstance(o, dict) else o for o in spec.get("options", [])]
        return raw if raw in opts else default
    if stype == "color":
        if isinstance(raw, str) and re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", raw):
            return raw
        return default
    return raw if raw is not None else default


def normalize_settings(raw_settings: Any, lang: str = "ru") -> list[dict[str, Any]]:
    if not isinstance(raw_settings, list):
        return []
    res: list[dict[str, Any]] = []
    for item in raw_settings:
        if not isinstance(item, dict):
            continue
        if str(item.get("type") or "").strip().lower() == "section":
            sec_lbl = pick_i18n(item.get("label"), lang, str(item.get("title") or "").strip())
            if sec_lbl:
                res.append({"type": "section", "label": sec_lbl})
            continue
        key = item.get("key")
        stype = item.get("type", "slider")
        if not isinstance(key, str) or not key or stype not in ("slider", "toggle", "select", "color"):
            continue
        entry: dict[str, Any] = {
            "key": key,
            "type": stype,
            "label": pick_i18n(item.get("label"), lang, key),
            "default": item.get("default"),
        }
        if stype == "slider":
            entry["min"] = item.get("min", 0)
            entry["max"] = item.get("max", 1)
            entry["step"] = item.get("step", 0.1)
        elif stype == "select":
            opts = []
            for o in item.get("options", []):
                if isinstance(o, dict):
                    opts.append({"value": o.get("value"), "label": pick_i18n(o.get("label"), lang, str(o.get("value", "")))})
                else:
                    opts.append({"value": o, "label": str(o)})
            entry["options"] = opts
        res.append(entry)
    return res


def merge_canvas_cfg(settings: list[dict[str, Any]], overrides: dict[str, Any]) -> dict[str, Any]:
    merged: dict[str, Any] = {}
    for spec in settings:
        if spec.get("type") == "section" or "key" not in spec:
            continue
        k = spec["key"]
        raw = overrides[k] if k in overrides else spec.get("default")
        merged[k] = coerce_setting_value(spec, raw)
    return merged


def merge_all_cfg(items: list[dict[str, Any]], user_cfg: dict[str, dict[str, Any]] | None = None) -> dict[str, dict[str, Any]]:
    ucfg = load_user_cfg() if user_cfg is None else user_cfg
    out: dict[str, dict[str, Any]] = {}
    for it in items:
        cid = it["id"]
        settings = it.get("settings") or []
        out[cid] = merge_canvas_cfg(settings, ucfg.get(cid, {})) if settings else dict(ucfg.get(cid, {}))
    return out


def find_legacy_thumb(cid: str) -> str:
    if not os.path.isdir(CANVAS_ICON_DIR):
        return ""
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        cand = os.path.join(CANVAS_ICON_DIR, cid + ext)
        if os.path.isfile(cand):
            return cand
    return ""


def parse_legacy_title(path: str, fallback: str) -> str:
    try:
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            for _ in range(5):
                ln = f.readline()
                if not ln:
                    break
                m = re.match(r"^\s*//\s*@title:\s*(.+)$", ln)
                if m:
                    return m.group(1).strip()
    except Exception:
        pass
    return fallback.replace("-", " ").replace("_", " ").title()


def read_active_canvas() -> str:
    try:
        if os.path.isfile(CANVAS_STATE_FILE):
            return open(CANVAS_STATE_FILE, "r", encoding="utf-8").read().strip()
    except Exception:
        pass
    return ""


def load_canvases(lang: str = "ru") -> tuple[list[dict[str, Any]], str, dict[str, dict[str, Any]]]:
    items: list[dict[str, Any]] = []
    all_cfg: dict[str, dict[str, Any]] = {}
    user_cfg = load_user_cfg()
    seen_ids: set[str] = set()

    if os.path.isdir(CANVAS_DIR):
        entries = sorted(os.listdir(CANVAS_DIR), key=lambda s: s.lower())

        for name in entries:
            if name.startswith("."):
                continue
            pkg_dir = os.path.join(CANVAS_DIR, name)
            if not os.path.isdir(pkg_dir):
                continue
            manifest_path = os.path.join(pkg_dir, "manifest.json")
            manifest: dict[str, Any] = {}
            if os.path.isfile(manifest_path):
                try:
                    with open(manifest_path, "r", encoding="utf-8") as f:
                        loaded = json.load(f)
                    if isinstance(loaded, dict):
                        manifest = loaded
                except Exception:
                    manifest = {}
            entry_rel = str(manifest.get("entry") or "main.qml")
            entry_path = os.path.join(pkg_dir, entry_rel)
            if not os.path.isfile(entry_path):
                continue

            cid = name
            seen_ids.add(cid)
            val = validate_qml_file(entry_path, pkg_root=pkg_dir)
            settings = normalize_settings(manifest.get("settings"), lang)
            merged_cfg = merge_canvas_cfg(settings, user_cfg.get(cid, {}))
            all_cfg[cid] = merged_cfg

            thumb = ""
            prev_rel = manifest.get("preview")
            if isinstance(prev_rel, str) and prev_rel:
                cand = os.path.join(pkg_dir, prev_rel)
                if os.path.isfile(cand):
                    thumb = cand
            if not thumb:
                for ext in (".png", ".jpg", ".jpeg", ".webp"):
                    cand = os.path.join(pkg_dir, "preview" + ext)
                    if os.path.isfile(cand):
                        thumb = cand
                        break
            if not thumb:
                thumb = find_legacy_thumb(cid)

            items.append({
                "id": cid,
                "name": pick_i18n(manifest.get("title"), lang, parse_legacy_title(entry_path, cid)),
                "description": pick_i18n(manifest.get("description"), lang, ""),
                "author": str(manifest.get("author") or "Local"),
                "version": str(manifest.get("version") or "1.0.0"),
                "tags": [str(t) for t in manifest.get("tags", []) if isinstance(t, str)],
                "path": entry_path,
                "thumb": thumb,
                "isPackage": True,
                "safe": val["safe"],
                "issues": val["issues"],
                "settings": settings,
                "cfg": merged_cfg,
            })

        for fn in entries:
            if fn.startswith(".") or not fn.endswith(".qml"):
                continue
            full = os.path.join(CANVAS_DIR, fn)
            if not os.path.isfile(full):
                continue
            cid = os.path.splitext(fn)[0]
            if cid in seen_ids:
                continue
            seen_ids.add(cid)
            val = validate_qml_file(full)
            all_cfg[cid] = user_cfg.get(cid, {})
            items.append({
                "id": cid,
                "name": parse_legacy_title(full, cid),
                "description": "",
                "author": "Local",
                "version": "1.0.0",
                "tags": ["local"],
                "path": full,
                "thumb": find_legacy_thumb(cid),
                "isPackage": False,
                "safe": val["safe"],
                "issues": val["issues"],
                "settings": [],
                "cfg": all_cfg[cid],
            })

    cur = read_active_canvas()
    safe_ids = {it["id"] for it in items if it["safe"]}
    if cur not in safe_ids:
        cur = ""
    return items, cur, all_cfg


def set_canvas_cfg(cid: str, key: str, raw_value: Any) -> dict[str, Any]:
    if not ID_RE.match(cid):
        return {"ok": False, "code": "err_invalid_id", "id": cid}

    # Быстрый путь: читаем только manifest.json целевой сцены без пересканирования всех QML
    spec: dict[str, Any] | None = None
    manifest_path = os.path.join(CANVAS_DIR, cid, "manifest.json")
    if os.path.isfile(manifest_path):
        try:
            with open(manifest_path, "r", encoding="utf-8") as f:
                manifest = json.load(f)
            if isinstance(manifest, dict) and isinstance(manifest.get("settings"), list):
                for s in manifest["settings"]:
                    if isinstance(s, dict) and s.get("key") == key:
                        spec = s
                        break
        except Exception:
            pass
    elif not os.path.isfile(os.path.join(CANVAS_DIR, cid + ".qml")):
        return {"ok": False, "code": "err_not_found", "id": cid}

    val = coerce_setting_value(spec, raw_value) if spec else raw_value
    cfg = load_user_cfg()
    cfg.setdefault(cid, {})[key] = val
    # Атомарная запись USER_CFG_FILE напрямую ловится inotify в qs_bridge.py (CMD_FILE не трогаем)
    atomic_write_json(USER_CFG_FILE, cfg)
    return {"ok": True, "id": cid, "key": key, "value": val}


def reset_canvas_cfg(cid: str) -> dict[str, Any]:
    cfg = load_user_cfg()
    if cid in cfg:
        del cfg[cid]
    atomic_write_json(USER_CFG_FILE, cfg)
    return {"ok": True, "id": cid}


def apply_canvas(cid: str) -> dict[str, Any]:
    if not ID_RE.match(cid):
        return {"ok": False, "code": "err_invalid_id", "id": cid}

    pkg_dir = os.path.join(CANVAS_DIR, cid)
    entry_path = ""
    pkg_root: str | None = None
    if os.path.isdir(pkg_dir):
        entry_rel = "main.qml"
        mp = os.path.join(pkg_dir, "manifest.json")
        if os.path.isfile(mp):
            try:
                loaded = json.load(open(mp, "r", encoding="utf-8"))
                if isinstance(loaded, dict) and loaded.get("entry"):
                    entry_rel = str(loaded["entry"])
            except Exception:
                pass
        entry_path = os.path.join(pkg_dir, entry_rel)
        pkg_root = pkg_dir
    else:
        cand = os.path.join(CANVAS_DIR, cid + ".qml")
        if os.path.isfile(cand):
            entry_path = cand

    if not entry_path or not os.path.isfile(entry_path):
        return {"ok": False, "code": "err_not_found", "id": cid}

    val = validate_qml_file(entry_path, pkg_root=pkg_root)
    if not val["safe"]:
        return {"ok": False, "code": "err_sandbox_blocked", "id": cid, "issues": val["issues"]}

    try:
        subprocess.run(["pkill", "-x", "mpvpaper"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1.0, check=False)
    except Exception:
        pass

    atomic_write_text(CANVAS_STATE_FILE, cid)
    try:
        atomic_write_text(WP_CUR_FILE, f"canvas\n{cid}\n")
    except Exception:
        pass
    notify_bridge("refresh_canvases")
    return {"ok": True, "id": cid}


def clear_canvas() -> dict[str, Any]:
    for p in (CANVAS_STATE_FILE, WP_CUR_FILE):
        try:
            if os.path.exists(p):
                os.remove(p)
        except OSError:
            pass
    notify_bridge("refresh_canvases")
    return {"ok": True}


def get_index_url() -> str:
    env_url = os.environ.get("SONARA_WORKSHOP_INDEX", "").strip()
    if env_url:
        return env_url
    try:
        if os.path.isfile(SOURCE_CFG_FILE):
            with open(SOURCE_CFG_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict) and isinstance(data.get("indexUrl"), str) and data["indexUrl"].strip():
                return data["indexUrl"].strip()
    except Exception:
        pass
    return DEFAULT_INDEX_URL


def _bust_https_url(url: str, token: str | None = None) -> str:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "https":
        return url
    qs = urllib.parse.parse_qs(parsed.query, keep_blank_values=True)
    qs["cb"] = [str(token if token is not None else int(time.time()))]
    new_q = urllib.parse.urlencode(qs, doseq=True)
    return urllib.parse.urlunparse(parsed._replace(query=new_q))


def fetch_bytes(url: str, timeout: float = 8.0) -> bytes:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("https", "file"):
        raise ValueError(f"Unsupported URL scheme: {parsed.scheme}")
    req = urllib.request.Request(_bust_https_url(url), headers={"User-Agent": "Sonara-Workshop/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read(2 * 1024 * 1024)


def fetch_catalog(lang: str = "ru", force_refresh: bool = False) -> dict[str, Any]:
    url = get_index_url()
    raw_index: dict[str, Any] | None = None
    offline = False
    err_msg = ""

    if not force_refresh and os.path.isfile(INDEX_CACHE_FILE):
        try:
            if time.time() - os.path.getmtime(INDEX_CACHE_FILE) < 120:
                with open(INDEX_CACHE_FILE, "r", encoding="utf-8") as f:
                    raw_index = json.load(f)
        except Exception:
            raw_index = None

    if raw_index is None:
        try:
            data = fetch_bytes(url, timeout=8.0)
            raw_index = json.loads(data.decode("utf-8"))
            atomic_write_json(INDEX_CACHE_FILE, raw_index)
        except Exception as e:
            err_msg = str(e)
            offline = True
            if os.path.isfile(INDEX_CACHE_FILE):
                try:
                    with open(INDEX_CACHE_FILE, "r", encoding="utf-8") as f:
                        raw_index = json.load(f)
                except Exception:
                    raw_index = None

    local_items, _, _ = load_canvases(lang)
    local_map = {it["id"]: it for it in local_items}

    if not isinstance(raw_index, dict) or not isinstance(raw_index.get("items"), list):
        return {
            "ok": False,
            "code": "err_catalog_unavailable",
            "detail": err_msg,
            "offline": offline,
            "indexUrl": url,
            "items": [],
        }

    base_url = raw_index.get("baseUrl")
    if not isinstance(base_url, str) or not base_url:
        base_url = url.rsplit("/", 1)[0] + "/"
    elif not base_url.endswith("/"):
        base_url += "/"

    out_items: list[dict[str, Any]] = []
    for entry in raw_index["items"]:
        if not isinstance(entry, dict):
            continue
        cid = str(entry.get("id") or "")
        if not ID_RE.match(cid):
            continue
        loc = local_map.get(cid)
        rem_ver = str(entry.get("version") or "1.0.0")
        prev_rel = str(entry.get("preview") or f"scenes/{cid}/preview.png")
        prev_url = prev_rel if prev_rel.startswith(("https://", "file://")) else urllib.parse.urljoin(base_url, prev_rel)
        _prev_hash = str(entry.get("sha256") or (entry.get("files") or {}).get("mainSha256") or (entry.get("files") or {}).get("sha256") or "")[:12]
        prev_url = _bust_https_url(prev_url, f"{rem_ver}_{_prev_hash}" if _prev_hash else rem_ver)

        out_items.append({
            "id": cid,
            "name": pick_i18n(entry.get("title"), lang, cid),
            "description": pick_i18n(entry.get("description"), lang, ""),
            "author": str(entry.get("author") or "Community"),
            "version": rem_ver,
            "tags": [str(t) for t in entry.get("tags", []) if isinstance(t, str)],
            "previewUrl": prev_url,
            "installed": loc is not None,
            "installedVersion": loc["version"] if loc else "",
            "updateAvailable": bool(loc and loc["version"] != rem_ver),
            "files": entry.get("files") or {},
            "archive": str(entry.get("archive") or (entry.get("files") or {}).get("archive") or (entry.get("files") or {}).get("zip") or ""),
            "sha256": str(entry.get("sha256") or (entry.get("files") or {}).get("sha256") or ""),
            "sizeKB": entry.get("sizeKB", 0),
            "baseUrl": base_url,
        })

    return {
        "ok": True,
        "code": "ok",
        "offline": offline,
        "indexUrl": url,
        "items": out_items,
    }


def _fetch_archive_bytes(url: str, max_bytes: int = 32 * 1024 * 1024, timeout: int = 30) -> bytes:
    if not url.startswith(("https://", "file://")):
        raise ValueError("Unsupported archive URL scheme")
    req = urllib.request.Request(_bust_https_url(url), headers={"User-Agent": "Sonara-Workshop/1.1"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        chunks = []
        total = 0
        while True:
            buf = resp.read(65536)
            if not buf:
                break
            total += len(buf)
            if total > max_bytes:
                raise ValueError(f"Archive exceeds {max_bytes // (1024 * 1024)} MB limit")
            chunks.append(buf)
        return b"".join(chunks)


def _extract_canvas_zip(zip_bytes: bytes, cid: str, tmp_dir: str, max_uncompressed: int = 64 * 1024 * 1024) -> None:
    import io
    import zipfile
    prefix = cid + "/"
    total_out = 0
    tmp_real = os.path.realpath(tmp_dir)
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        infos = zf.infolist()
        if not infos:
            raise ValueError("Empty archive")
        has_prefixed = all(
            (i.filename == cid or i.filename.startswith(prefix))
            for i in infos if not i.is_dir()
        )
        for info in infos:
            raw_name = info.filename.replace("\\", "/")
            if not raw_name or raw_name.endswith("/"):
                continue
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                continue
            rel = raw_name[len(prefix):] if (has_prefixed and raw_name.startswith(prefix)) else raw_name
            rel = rel.lstrip("/")
            parts = [p for p in rel.split("/") if p]
            if not parts or any(p in (".", "..") for p in parts):
                raise ValueError(f"Unsafe archive path: {raw_name}")
            if any(p.startswith(".") or ".bak" in p.lower() or "_bak" in p.lower() for p in parts):
                continue
            total_out += info.file_size
            if total_out > max_uncompressed:
                raise ValueError("Archive uncompressed size limit exceeded")
            dst = os.path.realpath(os.path.join(tmp_dir, *parts))
            if not (dst == tmp_real or dst.startswith(tmp_real + os.sep)):
                raise ValueError(f"Path traversal blocked: {raw_name}")
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with zf.open(info, "r") as src_f, open(dst, "wb") as dst_f:
                shutil.copyfileobj(src_f, dst_f)


def install_canvas(cid: str, lang: str = "ru") -> dict[str, Any]:
    if not ID_RE.match(cid):
        return {"ok": False, "code": "err_invalid_id", "id": cid}

    cat = fetch_catalog(lang=lang, force_refresh=False)
    if not cat.get("ok"):
        return {"ok": False, "code": cat.get("code", "err_catalog_unavailable"), "detail": cat.get("detail", "")}

    entry = next((it for it in cat["items"] if it["id"] == cid), None)
    if not entry:
        return {"ok": False, "code": "err_not_in_catalog", "id": cid}

    base_url = entry["baseUrl"]
    files = entry.get("files") or {}
    archive_rel = str(entry.get("archive") or files.get("archive") or files.get("zip") or "").strip()
    archive_sha = str(entry.get("sha256") or files.get("sha256") or "").strip()
    manifest_rel = files.get("manifest") or f"scenes/{cid}/manifest.json"
    main_rel = files.get("main") or f"scenes/{cid}/main.qml"
    preview_rel = files.get("preview") or f"scenes/{cid}/preview.png"
    expected_sha = files.get("mainSha256") or ""

    def resolve_u(rel: str) -> str:
        return rel if rel.startswith(("https://", "file://")) else urllib.parse.urljoin(base_url, rel)

    os.makedirs(CANVAS_DIR, exist_ok=True)
    tmp_dir = tempfile.mkdtemp(dir=CANVAS_DIR, prefix=f".install_{cid}_")
    try:
        if archive_rel:
            zip_bytes = _fetch_archive_bytes(resolve_u(archive_rel))
            if archive_sha:
                actual_sha = hashlib.sha256(zip_bytes).hexdigest()
                if actual_sha.lower() != archive_sha.lower():
                    return {"ok": False, "code": "err_checksum_mismatch", "id": cid}

            _extract_canvas_zip(zip_bytes, cid, tmp_dir)

            man_p = os.path.join(tmp_dir, "manifest.json")
            if not os.path.isfile(man_p):
                return {"ok": False, "code": "err_bad_manifest", "id": cid}
            with open(man_p, "r", encoding="utf-8") as mf:
                manifest = json.load(mf)
            if not isinstance(manifest, dict):
                return {"ok": False, "code": "err_bad_manifest", "id": cid}

            entry_name = os.path.basename(str(manifest.get("entry") or "main.qml"))
            entry_p = os.path.join(tmp_dir, entry_name)
            if not os.path.isfile(entry_p):
                return {"ok": False, "code": "err_install_failed", "id": cid, "detail": f"Missing {entry_name} in archive"}

            for r_dir, _dirs, r_files in os.walk(tmp_dir):
                for fn in r_files:
                    if fn.lower().endswith(".qml"):
                        qp = os.path.join(r_dir, fn)
                        with open(qp, "r", encoding="utf-8", errors="ignore") as qf:
                            val = validate_qml_source(qf.read())
                        if not val["safe"]:
                            return {"ok": False, "code": "err_sandbox_blocked", "id": cid, "issues": val["issues"]}
        else:
            manifest_bytes = fetch_bytes(resolve_u(manifest_rel))
            manifest = json.loads(manifest_bytes.decode("utf-8"))
            if not isinstance(manifest, dict):
                return {"ok": False, "code": "err_bad_manifest", "id": cid}

            qml_bytes = fetch_bytes(resolve_u(main_rel))
            if expected_sha:
                actual_sha = hashlib.sha256(qml_bytes).hexdigest()
                if actual_sha.lower() != str(expected_sha).lower():
                    return {"ok": False, "code": "err_checksum_mismatch", "id": cid}

            val = validate_qml_source(qml_bytes.decode("utf-8", errors="ignore"))
            if not val["safe"]:
                return {"ok": False, "code": "err_sandbox_blocked", "id": cid, "issues": val["issues"]}

            entry_name = os.path.basename(str(manifest.get("entry") or "main.qml"))
            with open(os.path.join(tmp_dir, "manifest.json"), "wb") as f:
                f.write(manifest_bytes)
            with open(os.path.join(tmp_dir, entry_name), "wb") as f:
                f.write(qml_bytes)

            try:
                prev_bytes = fetch_bytes(resolve_u(preview_rel))
                prev_name = os.path.basename(str(manifest.get("preview") or "preview.png"))
                with open(os.path.join(tmp_dir, prev_name), "wb") as f:
                    f.write(prev_bytes)
            except Exception:
                pass

        dest_dir = os.path.join(CANVAS_DIR, cid)
        backup_dir = dest_dir + ".old_swap"
        if os.path.exists(backup_dir):
            shutil.rmtree(backup_dir, ignore_errors=True)
        if os.path.exists(dest_dir):
            os.replace(dest_dir, backup_dir)
        os.replace(tmp_dir, dest_dir)
        if os.path.exists(backup_dir):
            shutil.rmtree(backup_dir, ignore_errors=True)

        legacy_qml = os.path.join(CANVAS_DIR, cid + ".qml")
        if os.path.isfile(legacy_qml):
            os.remove(legacy_qml)

        notify_bridge("refresh_canvases")
        return {"ok": True, "code": "ok_installed", "id": cid, "version": entry["version"]}
    except Exception as e:
        return {"ok": False, "code": "err_install_failed", "id": cid, "detail": str(e)}
    finally:
        if os.path.isdir(tmp_dir):
            shutil.rmtree(tmp_dir, ignore_errors=True)


def remove_canvas(cid: str) -> dict[str, Any]:
    if not ID_RE.match(cid):
        return {"ok": False, "code": "err_invalid_id", "id": cid}

    removed = False
    pkg_dir = os.path.join(CANVAS_DIR, cid)
    legacy_qml = os.path.join(CANVAS_DIR, cid + ".qml")

    if os.path.isdir(pkg_dir):
        shutil.rmtree(pkg_dir)
        removed = True
    if os.path.isfile(legacy_qml):
        os.remove(legacy_qml)
        removed = True

    if not removed:
        return {"ok": False, "code": "err_not_found", "id": cid}

    if read_active_canvas() == cid:
        try:
            os.remove(CANVAS_STATE_FILE)
        except OSError:
            pass

    notify_bridge("refresh_canvases")
    return {"ok": True, "code": "ok_removed", "id": cid}


def migrate_legacy_scenes() -> dict[str, Any]:
    os.makedirs(CANVAS_DIR, exist_ok=True)
    backup_dir = os.path.join(CANVAS_DIR, ".legacy_backup")
    migrated: list[dict[str, Any]] = []
    skipped: list[str] = []

    for fn in sorted(os.listdir(CANVAS_DIR)):
        if fn.startswith(".") or not fn.endswith(".qml"):
            continue
        src_qml = os.path.join(CANVAS_DIR, fn)
        if not os.path.isfile(src_qml):
            continue
        cid = os.path.splitext(fn)[0]
        if not ID_RE.match(cid):
            skipped.append(fn)
            continue

        pkg_dir = os.path.join(CANVAS_DIR, cid)
        dest_qml = os.path.join(pkg_dir, "main.qml")
        if os.path.isfile(dest_qml):
            skipped.append(cid)
            continue

        os.makedirs(backup_dir, exist_ok=True)
        os.makedirs(pkg_dir, exist_ok=True)
        shutil.copy2(src_qml, os.path.join(backup_dir, fn))
        shutil.move(src_qml, dest_qml)

        thumb = find_legacy_thumb(cid)
        prev_name = "preview.png"
        if thumb:
            ext = os.path.splitext(thumb)[1].lower() or ".png"
            prev_name = "preview" + ext
            shutil.copy2(thumb, os.path.join(pkg_dir, prev_name))

        if cid in BUILTIN_MANIFESTS:
            manifest = json.loads(json.dumps(BUILTIN_MANIFESTS[cid]))
            manifest["preview"] = prev_name
        else:
            title = parse_legacy_title(dest_qml, cid)
            manifest = {
                "schema": 1,
                "id": cid,
                "version": "1.0.0",
                "author": "Local",
                "title": {"ru": title, "en": title},
                "description": {"ru": "", "en": ""},
                "tags": ["local"],
                "entry": "main.qml",
                "preview": prev_name,
                "settings": [],
            }
        atomic_write_json(os.path.join(pkg_dir, "manifest.json"), manifest)
        val = validate_qml_file(dest_qml, pkg_root=pkg_dir)
        migrated.append({"id": cid, "safe": val["safe"], "issues": val["issues"], "preview": prev_name if thumb else ""})

    notify_bridge("refresh_canvases")
    return {"ok": True, "migrated": migrated, "skipped": skipped, "backupDir": backup_dir}


def resolve_lang() -> str:
    env_lang = os.environ.get("SONARA_LANG", "").strip()
    if env_lang:
        return env_lang
    try:
        if os.path.isfile(LANG_FILE):
            code = open(LANG_FILE, "r", encoding="utf-8").read().strip()
            if code:
                return code
    except Exception:
        pass
    return "ru"


def cli_main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "list"
    lang = resolve_lang()

    if cmd == "list":
        items, active, all_cfg = load_canvases(lang)
        print(json.dumps({"ok": True, "activeCanvas": active, "items": items, "canvasCfg": all_cfg}, ensure_ascii=False))
        return 0
    if cmd == "catalog":
        force = ("--refresh" in argv)
        print(json.dumps(fetch_catalog(lang=lang, force_refresh=force), ensure_ascii=False))
        return 0
    if cmd == "install" and len(argv) >= 3:
        print(json.dumps(install_canvas(argv[2], lang=lang), ensure_ascii=False))
        return 0
    if cmd == "remove" and len(argv) >= 3:
        print(json.dumps(remove_canvas(argv[2]), ensure_ascii=False))
        return 0
    if cmd == "apply" and len(argv) >= 3:
        print(json.dumps(apply_canvas(argv[2]), ensure_ascii=False))
        return 0
    if cmd == "clear":
        print(json.dumps(clear_canvas(), ensure_ascii=False))
        return 0
    if cmd == "set-cfg" and len(argv) >= 5:
        try:
            parsed_val = json.loads(argv[4])
        except Exception:
            parsed_val = argv[4]
        print(json.dumps(set_canvas_cfg(argv[2], argv[3], parsed_val), ensure_ascii=False))
        return 0
    if cmd == "reset-cfg" and len(argv) >= 3:
        print(json.dumps(reset_canvas_cfg(argv[2]), ensure_ascii=False))
        return 0
    if cmd == "validate" and len(argv) >= 3:
        print(json.dumps(validate_qml_file(argv[2]), ensure_ascii=False))
        return 0
    if cmd == "migrate":
        print(json.dumps(migrate_legacy_scenes(), ensure_ascii=False, indent=2))
        return 0

    print(json.dumps({"ok": False, "code": "err_usage", "usage": "list|catalog [--refresh]|install <id>|remove <id>|apply <id>|clear|set-cfg <id> <key> <json>|reset-cfg <id>|validate <file>|migrate"}))
    return 1


if __name__ == "__main__":
    sys.exit(cli_main(sys.argv))
