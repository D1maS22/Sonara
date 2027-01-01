#!/usr/bin/env python3
from __future__ import annotations

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

HOME = Path.home()

_I18N_CACHE: dict[str, dict[str, str]] = {}


def _i18n_tr(key: str, fallback: str, **kwargs) -> str:
    lang = os.environ.get("SONARA_LANG", "").strip()
    if not lang:
        try:
            lf = Path.home() / ".cache" / "qs_lang"
            if lf.is_file():
                lang = lf.read_text(encoding="utf-8", errors="ignore").strip()
        except Exception:
            lang = ""
    if not lang:
        lang = "en"
    loc_dir = Path.home() / ".local" / "share" / "sonara" / "locales"
    if lang not in _I18N_CACHE:
        merged: dict[str, str] = {}
        for cand in ("en", lang):
            p = loc_dir / f"{cand}.json"
            if p.is_file():
                try:
                    d = json.loads(p.read_text(encoding="utf-8"))
                    if isinstance(d, dict):
                        merged.update(d)
                except Exception:
                    pass
        _I18N_CACHE[lang] = merged
    s = str(_I18N_CACHE[lang].get(key) or fallback)
    for k, v in kwargs.items():
        s = s.replace("{" + k + "}", str(v))
    return s

CANVAS_DIR = HOME / ".config" / "quickshell-canvas"
STATE_JSON = HOME / ".config" / "sonara" / "state.json"
COLORS_JSON = HOME / ".cache" / "matugen_colors.json"
THEME_FILE = HOME / ".cache" / "qs_theme"
LANG_FILE = HOME / ".cache" / "qs_lang"
WORKSHOP_TOOL = HOME / ".config" / "hypr" / "scripts" / "workshop_tool.py"
SETTINGS_TOOL = HOME / ".config" / "hypr" / "scripts" / "settings_tool.py"
DRAFT_ROOT = Path("/tmp/sonara_studio_preview")
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{1,40}$")

STARTER_QML = '''// @title: __TITLE__
import QtQuick

Item {
    id: root
    anchors.fill: parent

    // === CANVAS_API v1.1 inputs ===
    property var bars: []
    property color accent: "#d8a6ff"
    property color bg: "#0e1018"
    property real cursorX: 0
    property real cursorY: 0
    property bool cursorActive: false
    property real clickX: 0
    property real clickY: 0
    property int clickButton: 0
    property int clickSeq: 0
    property string inputMode: "clicks"
    property var winRects: []
    property real worldX: 0
    property real worldY: 0
    property string activeWin: ""
    property string profileName: "chroma-stack"
    property bool paused: false
    property var cfg: ({})

    readonly property real pulseSpeed: (cfg && cfg.pulseSpeed !== undefined) ? Number(cfg.pulseSpeed) : 1.0
    readonly property real ringScale: (cfg && cfg.ringScale !== undefined) ? Number(cfg.ringScale) : 1.0

    property real t: 0
    property var ripples: []

    readonly property real bass: {
        if (!bars || bars.length === 0) return 0
        let s = 0
        const n = Math.min(6, bars.length)
        let mx = 0
        for (let i = 0; i < n; i++) s += Number(bars[i] || 0)
        for (let i = 0; i < n; i++) mx = Math.max(mx, Number(bars[i] || 0))
        return Math.min(1, (s / Math.max(1, n)) * (mx > 1.5 ? 0.01 : 1.0))
    }

    onClickSeqChanged: {
        if (clickSeq <= 0 || inputMode !== "clicks") return
        const next = ripples.slice(-11)
        next.push({ x: clickX, y: clickY, age: 0.0, btn: clickButton })
        ripples = next
    }

    Timer {
        interval: 16
        repeat: true
        running: !root.paused
        onTriggered: {
            root.t += 0.016 * root.pulseSpeed
            if (root.ripples.length > 0) {
                const kept = []
                for (let i = 0; i < root.ripples.length; i++) {
                    const r = root.ripples[i]
                    const na = r.age + 0.018
                    if (na < 1.0) kept.push({ x: r.x, y: r.y, age: na, btn: r.btn })
                }
                root.ripples = kept
            }
            stageCanvas.requestPaint()
        }
    }

    Canvas {
        id: stageCanvas
        anchors.fill: parent
        antialiasing: true
        onPaint: {
            const ctx = getContext("2d")
            if (!ctx || width <= 0 || height <= 0) return

            const grd = ctx.createRadialGradient(
                width * (0.5 - root.worldX * 0.08),
                height * (0.5 - root.worldY * 0.08),
                20,
                width * 0.5, height * 0.5, Math.max(width, height) * 0.72
            )
            grd.addColorStop(0.0, Qt.rgba(root.accent.r * 0.22 + root.bg.r * 0.78, root.accent.g * 0.22 + root.bg.g * 0.78, root.accent.b * 0.22 + root.bg.b * 0.78, 1.0))
            grd.addColorStop(1.0, Qt.rgba(root.bg.r * 0.55, root.bg.g * 0.55, root.bg.b * 0.55, 1.0))
            ctx.fillStyle = grd
            ctx.fillRect(0, 0, width, height)

            const cx = width * 0.5 - root.worldX * 70
            const cy = height * 0.5 - root.worldY * 50

            const barCount = Math.max(16, (root.bars && root.bars.length) ? root.bars.length : 32)
            const baseR = Math.min(width, height) * 0.22 * root.ringScale * (1.0 + root.bass * 0.16)
            ctx.save()
            ctx.translate(cx, cy)
            for (let i = 0; i < barCount; i++) {
                const a = (i / barCount) * Math.PI * 2 + root.t * 0.35
                const v = (root.bars && i < root.bars.length) ? Number(root.bars[i] || 0) : (0.12 + 0.08 * Math.sin(root.t * 2 + i * 0.5))
                const r0 = baseR
                const r1 = baseR + 18 + v * 120
                ctx.beginPath()
                ctx.moveTo(Math.cos(a) * r0, Math.sin(a) * r0)
                ctx.lineTo(Math.cos(a) * r1, Math.sin(a) * r1)
                ctx.lineWidth = 3.5
                ctx.lineCap = "round"
                ctx.strokeStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.35 + v * 0.65)
                ctx.stroke()
            }
            ctx.restore()

            if (root.winRects && root.winRects.length > 0) {
                for (let i = 0; i < root.winRects.length; i++) {
                    const w = root.winRects[i]
                    if (!w) continue
                    ctx.save()
                    ctx.strokeStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
                    ctx.lineWidth = 2.5
                    ctx.strokeRect(Number(w.x || 0) - 4, Number(w.y || 0) - 4, Number(w.w || 0) + 8, Number(w.h || 0) + 8)
                    ctx.restore()
                }
            }

            if (root.cursorActive) {
                const cg = ctx.createRadialGradient(root.cursorX, root.cursorY, 2, root.cursorX, root.cursorY, 110)
                cg.addColorStop(0.0, Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.38))
                cg.addColorStop(1.0, Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.0))
                ctx.fillStyle = cg
                ctx.beginPath()
                ctx.arc(root.cursorX, root.cursorY, 110, 0, Math.PI * 2)
                ctx.fill()
            }

            for (let i = 0; i < root.ripples.length; i++) {
                const rp = root.ripples[i]
                const rad = 16 + rp.age * 240
                const alpha = (1.0 - rp.age) * 0.85
                ctx.beginPath()
                ctx.arc(rp.x, rp.y, rad, 0, Math.PI * 2)
                ctx.lineWidth = 3.5 * (1.0 - rp.age * 0.6)
                ctx.strokeStyle = rp.btn === 2
                    ? Qt.rgba(1.0, 0.52, 0.72, alpha)
                    : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, alpha)
                ctx.stroke()
            }
        }
    }
}
'''


def emit(obj: Any) -> None:
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def read_json_safe(p: Path, default: Any) -> Any:
    try:
        if p.is_file():
            return json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        pass
    return default


def resolve_colors_and_profile() -> dict[str, Any]:
    profile = "chroma-stack"
    lang = "en"
    state = read_json_safe(STATE_JSON, {})
    if isinstance(state, dict) and state.get("activeProfile"):
        profile = str(state["activeProfile"])
    elif THEME_FILE.is_file():
        t = THEME_FILE.read_text(encoding="utf-8").strip()
        if t:
            profile = t

    lang = _read_latest_lang("en")

    colors = {"bg": "#e0121318", "accent": "#d8a6ff", "accentDim": "#40d8a6ff", "dim": "#c5c6d0"}
    if SETTINGS_TOOL.is_file():
        try:
            r = subprocess.run(["python3", str(SETTINGS_TOOL), "init"], capture_output=True, text=True, timeout=4)
            if r.returncode == 0 and r.stdout.strip():
                d = json.loads(r.stdout)
                if isinstance(d.get("colors"), dict):
                    for k in ("bg", "accent", "accentDim", "dim"):
                        if d["colors"].get(k):
                            colors[k] = str(d["colors"][k])
                if d.get("activeProfile"):
                    profile = str(d["activeProfile"])
                if d.get("langCode"):
                    lang = str(d["langCode"])
        except Exception:
            pass

    if COLORS_JSON.is_file():
        mc = read_json_safe(COLORS_JSON, {})
        if isinstance(mc, dict):
            if mc.get("accent"):
                colors["accent"] = str(mc["accent"])
            if mc.get("bg"):
                colors["bg"] = str(mc["bg"])

    ai_enabled = bool(state.get("aiEnabled", True)) if isinstance(state, dict) else True
    return {
        "activeProfile": profile,
        "langCode": lang,
        "colors": colors,
        "aiEnabled": ai_enabled,
    }


def list_canvases(lang: str) -> tuple[list[dict[str, Any]], str]:
    if WORKSHOP_TOOL.is_file():
        try:
            env = dict(os.environ)
            env["SONARA_LANG"] = lang
            r = subprocess.run(["python3", str(WORKSHOP_TOOL), "list-local"], capture_output=True, text=True, env=env, timeout=5)
            if r.returncode == 0 and r.stdout.strip():
                d = json.loads(r.stdout)
                items = d.get("items") or []
                active = str(d.get("active") or "")
                return items, active
        except Exception:
            pass

    items: list[dict[str, Any]] = []
    if CANVAS_DIR.is_dir():
        for entry in sorted(CANVAS_DIR.iterdir()):
            if entry.is_dir() and (entry / "main.qml").is_file():
                man = read_json_safe(entry / "manifest.json", {})
                title = man.get("title")
                if isinstance(title, dict):
                    title = title.get(lang) or title.get("en") or entry.name
                items.append({
                    "id": entry.name,
                    "name": str(title or entry.name),
                    "version": str(man.get("version") or "1.0.0"),
                    "path": str(entry / "main.qml"),
                    "isPackage": True,
                    "safe": True,
                    "settings": man.get("settings") or [],
                })
    return items, ""


def sandbox_check(qml_path: Path, pkg_root: Path | None = None) -> tuple[bool, list[str]]:
    if WORKSHOP_TOOL.is_file():
        try:
            spec = importlib.util.spec_from_file_location("_sonara_wt", str(WORKSHOP_TOOL))
            if spec and spec.loader:
                mod = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(mod)
                res = mod.validate_qml_file(str(qml_path), pkg_root=str(pkg_root) if pkg_root else None)
                raw_issues = list(res.get("issues") or [])
                fmt_issues = []
                for it in raw_issues:
                    if isinstance(it, dict):
                        msg = it.get("msg") or it.get("message") or it.get("detail") or it.get("code") or json.dumps(it, ensure_ascii=False)
                        line = it.get("line")
                        fmt_issues.append(f"L{line}: {msg}" if line else str(msg))
                    else:
                        fmt_issues.append(str(it))
                return bool(res.get("safe", True)), fmt_issues
        except Exception:
            pass
    txt = qml_path.read_text(encoding="utf-8", errors="replace")
    issues: list[str] = []
    if "Quickshell.Io" in txt or "Process {" in txt:
        issues.append("Forbidden Quickshell.Io / Process in canvas sandbox")
    return len(issues) == 0, issues


def resolve_canvas_paths(cid: str) -> tuple[Path, Path | None, Path | None]:
    pkg_dir = CANVAS_DIR / cid
    if pkg_dir.is_dir() and (pkg_dir / "main.qml").is_file():
        return pkg_dir / "main.qml", pkg_dir / "manifest.json", pkg_dir
    single = CANVAS_DIR / f"{cid}.qml"
    if single.is_file():
        return single, None, None
    raise FileNotFoundError(f"Canvas '{cid}' not found")


def read_code_from_stdin(one_line_json: bool) -> str:
    if one_line_json:
        raw = sys.stdin.readline()
        data = json.loads(raw)
        return str(data.get("code", ""))
    return sys.stdin.read()



LOCALES_DIR = HOME / ".local" / "share" / "sonara" / "locales"


def load_locale_dict(lang_code: str) -> dict[str, str]:
    merged: dict[str, str] = {}
    en_p = LOCALES_DIR / "en.json"
    if en_p.is_file():
        d = read_json_safe(en_p, {})
        if isinstance(d, dict):
            for k, v in d.items():
                if isinstance(v, str):
                    merged[str(k)] = v
    lc = str(lang_code or "en").strip()
    if lc and lc != "en":
        lp = LOCALES_DIR / f"{lc}.json"
        if lp.is_file():
            d = read_json_safe(lp, {})
            if isinstance(d, dict):
                for k, v in d.items():
                    if isinstance(v, str) and v != "":
                        merged[str(k)] = v
    return merged


def cmd_init() -> None:
    meta = resolve_colors_and_profile()
    items, active = list_canvases(meta["langCode"])
    meta["canvases"] = items
    meta["activeCanvas"] = active
    meta["i18n"] = load_locale_dict(meta.get("langCode", "en"))
    emit(meta)


def cmd_load(cid: str) -> None:
    try:
        qml_path, man_path, pkg_dir = resolve_canvas_paths(cid)
        code = qml_path.read_text(encoding="utf-8")
        manifest = read_json_safe(man_path, {}) if man_path else {}
        assets: list[str] = []
        if pkg_dir and (pkg_dir / "assets").is_dir():
            assets = sorted(p.name for p in (pkg_dir / "assets").iterdir() if p.is_file())
        safe, issues = sandbox_check(qml_path, pkg_dir)
        emit({
            "ok": True,
            "id": cid,
            "path": str(qml_path),
            "code": code,
            "manifest": manifest,
            "assets": assets,
            "studio": read_json_safe(pkg_dir / "studio.json", None) if pkg_dir else None,
            "safe": safe,
            "issues": issues,
        })
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def _write_revision_draft(cid: str, rev: str, code: str) -> tuple[Path, Path]:
    safe_cid = re.sub(r"[^a-zA-Z0-9_-]", "_", cid or "scratch")
    safe_rev = re.sub(r"[^0-9]", "", rev or "1") or "1"
    base_dir = DRAFT_ROOT / safe_cid
    base_dir.mkdir(parents=True, exist_ok=True)

    for old in base_dir.glob("draft_*.qml"):
        try:
            old.unlink()
        except Exception:
            pass
    for old_dir in base_dir.glob("r*"):
        if old_dir.is_dir() and old_dir.name != f"r{safe_rev}":
            shutil.rmtree(old_dir, ignore_errors=True)

    rev_dir = base_dir / f"r{safe_rev}"
    rev_dir.mkdir(parents=True, exist_ok=True)

    src_pkg = CANVAS_DIR / cid
    if src_pkg.is_dir():
        for child in src_pkg.iterdir():
            if child.name in ("main.qml", "main.qml.bak"):
                continue
            dst = rev_dir / child.name
            if not dst.exists() and not dst.is_symlink():
                try:
                    dst.symlink_to(child)
                except Exception:
                    pass

    draft_path = rev_dir / "main.qml"
    src_assets = CANVAS_DIR / cid / "assets"
    dst_assets = rev_dir / "assets"
    if src_assets.is_dir() and not dst_assets.exists():
        try:
            dst_assets.symlink_to(src_assets)
        except Exception:
            pass
    draft_path.write_text(code, encoding="utf-8")
    return draft_path, rev_dir


def cmd_save_draft(cid: str, rev: str, one_line_json: bool = False) -> None:
    try:
        code = read_code_from_stdin(one_line_json)
        draft_path, rev_dir = _write_revision_draft(cid, rev, code)
        safe, issues = sandbox_check(draft_path, rev_dir)
        emit({"ok": True, "path": str(draft_path), "safe": safe, "issues": issues})
    except Exception as e:
        emit({"ok": False, "error": str(e)})

def cmd_save_canvas(cid: str, one_line_json: bool = False) -> None:
    try:
        code = read_code_from_stdin(one_line_json)
        qml_path, _, pkg_dir = resolve_canvas_paths(cid)
        bak = qml_path.with_suffix(".qml.bak")
        if qml_path.is_file():
            shutil.copy2(qml_path, bak)
        tmp = qml_path.with_suffix(".qml.tmp")
        tmp.write_text(code, encoding="utf-8")
        tmp.replace(qml_path)
        safe, issues = sandbox_check(qml_path, pkg_dir)
        emit({"ok": True, "path": str(qml_path), "safe": safe, "issues": issues})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_new_canvas(cid: str, title: str) -> None:
    cid = cid.strip().lower()
    if not ID_RE.match(cid):
        emit({"ok": False, "error": "Invalid canvas id (use a-z, 0-9, -, _)"})
        return
    pkg_dir = CANVAS_DIR / cid
    if pkg_dir.exists():
        emit({"ok": False, "error": f"Canvas '{cid}' already exists"})
        return
    pkg_dir.mkdir(parents=True, exist_ok=True)
    clean_title = title.strip() or cid.replace("-", " ").title()
    manifest = {
        "schema": 1,
        "id": cid,
        "version": "0.1.0",
        "author": os.environ.get("USER", "Local"),
        "title": {"en": clean_title, "ru": clean_title, "uk": clean_title},
        "description": {
            "en": "Created in Sonara Studio (CANVAS_API v1.1).",
            "ru": "Создано в Sonara Studio (CANVAS_API v1.1).",
            "uk": "Створено в Sonara Studio (CANVAS_API v1.1).",
        },
        "tags": ["interactive", "clicks", "studio"],
        "entry": "main.qml",
        "preview": "preview.png",
        "settings": [
            {"type": "section", "label": {"en": "Cursor & controls", "ru": "Курсор и управление", "uk": "Курсор та керування"}},
            {
                "key": "inputMode",
                "type": "select",
                "label": {"en": "Cursor interaction", "ru": "Реакция на курсор", "uk": "Реакція на курсор"},
                "options": [
                    {"value": "off", "label": "Off"},
                    {"value": "hover", "label": "Hover"},
                    {"value": "clicks", "label": "Hover + clicks"},
                ],
                "default": "clicks",
            },
        ],
    }
    (pkg_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    studio_init = {
        "version": 1,
        "bgMode": "solid",
        "coordOrigin": "center",
        "coordUnit": "pct_h",
        "coordYMode": "math",
        "refW": 1920,
        "refH": 1080,
        "objects": [],
    }
    (pkg_dir / "studio.json").write_text(json.dumps(studio_init, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    blank_qml = compile_studio_to_qml(studio_init, clean_title, [])
    (pkg_dir / "main.qml").write_text(blank_qml, encoding="utf-8")
    emit({"ok": True, "id": cid, "path": str(pkg_dir / "main.qml")})



def cmd_rename_canvas(old_cid: str, new_cid: str, new_title: str) -> None:
    old_cid = old_cid.strip()
    new_cid = new_cid.strip().lower()
    clean_title = new_title.strip()

    if not old_cid:
        emit({"ok": False, "error": "Missing source canvas id"})
        return
    if not ID_RE.match(new_cid):
        emit({"ok": False, "error": "Invalid canvas id (2-41 chars: a-z, 0-9, -, _; must start with a-z/0-9)"})
        return

    old_dir = CANVAS_DIR / old_cid
    if not old_dir.is_dir() or not (old_dir / "main.qml").is_file():
        emit({"ok": False, "error": f"Canvas '{old_cid}' not found"})
        return

    if not clean_title:
        clean_title = new_cid.replace("-", " ").replace("_", " ").title()

    new_dir = CANVAS_DIR / new_cid
    if new_cid != old_cid:
        if new_dir.exists():
            emit({"ok": False, "error": f"Canvas ID '{new_cid}' is already taken"})
            return
        try:
            old_dir.rename(new_dir)
        except Exception as e:
            emit({"ok": False, "error": f"Failed to rename folder: {e}"})
            return

        old_safe = re.sub(r"[^a-zA-Z0-9_-]", "_", old_cid)
        shutil.rmtree(DRAFT_ROOT / old_safe, ignore_errors=True)

        for st_path in (
            STATE_JSON,
            HOME / ".config" / "sonara" / "canvas_cfg.json",
            HOME / ".config" / "quickshell-canvas" / "config.json",
        ):
            if st_path.is_file():
                try:
                    st_data = json.loads(st_path.read_text(encoding="utf-8"))
                    if isinstance(st_data, dict):
                        changed = False
                        for k in ("activeCanvas", "active_canvas", "canvas"):
                            if st_data.get(k) == old_cid:
                                st_data[k] = new_cid
                                changed = True
                        for ck in ("canvasCfg", "canvas_cfg"):
                            if isinstance(st_data.get(ck), dict) and old_cid in st_data[ck]:
                                st_data[ck][new_cid] = st_data[ck].pop(old_cid)
                                changed = True
                        if old_cid in st_data and isinstance(st_data[old_cid], dict):
                            st_data[new_cid] = st_data.pop(old_cid)
                            changed = True
                        if changed:
                            st_path.write_text(json.dumps(st_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
                except Exception:
                    pass

        qs_cache = HOME / ".cache" / "qs_canvas"
        if qs_cache.is_file():
            try:
                if qs_cache.read_text(encoding="utf-8").strip() == old_cid:
                    qs_cache.write_text(new_cid + "\n", encoding="utf-8")
            except Exception:
                pass

    man_path = new_dir / "manifest.json"
    man = read_json_safe(man_path, {}) if man_path.is_file() else {}
    if not isinstance(man, dict):
        man = {}
    man["schema"] = man.get("schema", 1)
    man["id"] = new_cid
    if isinstance(man.get("title"), dict):
        tdict = dict(man["title"])
        for lc in set(list(tdict.keys()) + ["en", "ru", "uk"]):
            tdict[lc] = clean_title
        man["title"] = tdict
    else:
        man["title"] = {"en": clean_title, "ru": clean_title, "uk": clean_title}
    if not man.get("entry"):
        man["entry"] = "main.qml"
    man_path.write_text(json.dumps(man, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    qml_path = new_dir / "main.qml"
    try:
        qtxt = qml_path.read_text(encoding="utf-8")
        if re.match(r"^//\s*@title:[^\n]*", qtxt):
            qtxt2 = re.sub(r"^//\s*@title:[^\n]*", f"// @title: {clean_title}", qtxt, count=1)
        else:
            qtxt2 = f"// @title: {clean_title}\n" + qtxt
        if qtxt2 != qtxt:
            qml_path.write_text(qtxt2, encoding="utf-8")
    except Exception:
        pass

    emit({
        "ok": True,
        "oldId": old_cid,
        "id": new_cid,
        "title": clean_title,
        "path": str(qml_path),
        "manifest": man,
    })


def cmd_save_preview(cid: str, tmp_png: str) -> None:
    try:
        pkg_dir = CANVAS_DIR / cid
        src = Path(tmp_png)
        if not pkg_dir.is_dir() or not src.is_file():
            emit({"ok": False, "error": "Missing package or captured PNG"})
            return
        dst = pkg_dir / "preview.png"
        shutil.move(str(src), str(dst))
        emit({"ok": True, "preview": str(dst)})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def _publish_live_canvas_rev(cid: str) -> int:
    import time
    ts_ms = int(time.time() * 1000)
    rev_meta = Path("/tmp/sonara_canvas_rev")
    payload = json.dumps({"id": cid, "rev": ts_ms}, ensure_ascii=False)
    with open(rev_meta, "w", encoding="utf-8") as f:
        f.write(payload)
        f.flush()
    return ts_ms


def cmd_apply(cid: str) -> None:
    if not WORKSHOP_TOOL.is_file():
        emit({"ok": False, "error": "workshop_tool.py not found"})
        return
    r = subprocess.run(["python3", str(WORKSHOP_TOOL), "apply", cid], capture_output=True, text=True, timeout=5)
    rev_num = 0
    if r.returncode == 0:
        try:
            rev_num = _publish_live_canvas_rev(cid)
        except Exception:
            rev_num = 0
    emit({"ok": r.returncode == 0, "stdout": r.stdout.strip(), "stderr": r.stderr.strip(), "rev": rev_num})


def cmd_watch(cid: str) -> None:
    import time
    try:
        qml_path, _, pkg_dir = resolve_canvas_paths(cid)
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return
    last_ns = qml_path.stat().st_mtime_ns if qml_path.is_file() else 0
    emit({"watching": True, "id": cid, "path": str(qml_path)})
    while True:
        time.sleep(0.25)
        try:
            if not qml_path.is_file():
                continue
            cur_ns = qml_path.stat().st_mtime_ns
            if cur_ns != last_ns:
                last_ns = cur_ns
                code = qml_path.read_text(encoding="utf-8")
                safe, issues = sandbox_check(qml_path, pkg_dir)
                emit({"changed": True, "id": cid, "code": code, "safe": safe, "issues": issues})
        except BrokenPipeError:
            break
        except Exception:
            pass


def cmd_open_nvim(cid: str) -> None:
    try:
        qml_path, _, _ = resolve_canvas_paths(cid)
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return
    editor = shutil.which("nvim") or shutil.which("vim") or "vi"
    term = shutil.which("kitty") or shutil.which("foot") or shutil.which("alacritty")
    if not term:
        emit({"ok": False, "error": "Terminal (kitty/foot/alacritty) not found"})
        return
    cmd = ["setsid", "-f", term]
    if Path(term).name == "kitty":
        cmd += ["--title", f"Sonara Nvim — {cid}", "-e", editor, str(qml_path)]
    else:
        cmd += ["-e", editor, str(qml_path)]
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    emit({"ok": True, "editor": Path(editor).name, "path": str(qml_path)})






PROX_CURVES = {"smooth", "linear", "lin", "ease_in", "quad", "sharp", "ease_out", "soft", "step", "hard"}
_DANGEROUS_EXPR_RE = re.compile(r"\b(eval|Function|Process|Qt\.quit|window|document|import|require)\b")
_MATH_SHORTHAND_RE = re.compile(r"(?<![.\w])(max|min|abs|sin|cos|sqrt|pow|round|floor|ceil)\s*\(")
_CLAMP_SHORTHAND_RE = re.compile(r"(?<![.\w])clamp\s*\(")


def _is_basic_safe_expr(expr: str) -> bool:
    s = (expr or "").strip()
    if not s:
        return False
    if _DANGEROUS_EXPR_RE.search(s):
        return False
    return bool(re.match(r"^[0-9a-zA-Z_.*+\-/(),\s]+$", s))


def _rewrite_math_shorthands(expr: str) -> str:
    s = _MATH_SHORTHAND_RE.sub(r"Math.\1(", expr)
    s = _CLAMP_SHORTHAND_RE.sub("root._clamp(", s)
    return s


def _compile_prox_call_js(arg_str: str) -> str | None:
    parts = _split_top_args(arg_str)
    if not parts or len(parts) > 3:
        return None

    target_js = '"@cursor"'
    rad_raw = "25"
    curve = "smooth"

    def _norm_curve(raw_c: str) -> str | None:
        c = raw_c.strip().strip('"').strip("'").lower()
        return c if c in PROX_CURVES else None

    if len(parts) == 1:
        rad_raw = parts[0]
    else:
        a0 = parts[0].strip()
        a1 = parts[1].strip()
        a2 = parts[2].strip() if len(parts) >= 3 else ""

        # Вариант 1: координаты точки (x, y) или [x, y]
        if (a0.startswith("(") and a0.endswith(")")) or (a0.startswith("[") and a0.endswith("]")):
            coords = _split_top_args(a0[1:-1])
            if len(coords) != 2:
                return None
            cx = _rewrite_math_shorthands(_subst_mouse_only(coords[0]))
            cy = _rewrite_math_shorthands(_subst_mouse_only(coords[1]))
            if not _is_basic_safe_expr(cx) or not _is_basic_safe_expr(cy):
                return None
            target_js = f"[({cx}), ({cy})]"
            rad_raw = a1
            if a2:
                cv = _norm_curve(a2)
                if not cv:
                    return None
                curve = cv
        # Вариант 2: prox(25, linear) — цель cursor по умолчанию + кривая
        elif len(parts) == 2 and _norm_curve(a1) is not None and _is_basic_safe_expr(_rewrite_math_shorthands(_subst_mouse_only(a0))):
            rad_raw = a0
            curve = _norm_curve(a1) or "smooth"
        # Вариант 3: prox(target, radius[, curve])
        else:
            t_raw = a0.strip().strip('"').strip("'")
            if not t_raw or len(t_raw) > 64 or any(c in t_raw for c in ("\n", "\r", "\\", '"', "'")):
                return None
            t_low = t_raw.lower()
            if t_low == "cursor":
                target_js = '"@cursor"'
            elif t_low in ("window", "win"):
                target_js = '"@win"'
            else:
                target_js = json.dumps(t_raw, ensure_ascii=False)
            rad_raw = a1
            if a2:
                cv = _norm_curve(a2)
                if not cv:
                    return None
                curve = cv

    rad_js = _rewrite_math_shorthands(_subst_mouse_only(rad_raw))
    if not _is_basic_safe_expr(rad_js):
        return None
    return f'root.calcProx({target_js}, ({rad_js}), "{curve}", ox, oy)'


def _expand_prox_calls(expr: str) -> str | None:
    s = str(expr or "")
    if "prox" not in s:
        return s
    out: list[str] = []
    i = 0
    n = len(s)
    in_q: str | None = None
    esc = False
    while i < n:
        ch = s[i]
        if in_q:
            out.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_q:
                in_q = None
            i += 1
            continue
        if ch in ('"', "'"):
            in_q = ch
            out.append(ch)
            i += 1
            continue
        if s.startswith("prox", i) and (i == 0 or not (s[i - 1].isalnum() or s[i - 1] in ("_", "."))):
            j = i + 4
            while j < n and s[j] in " \t":
                j += 1
            if j < n and s[j] == "(":
                depth = 1
                k = j + 1
                q2: str | None = None
                e2 = False
                while k < n and depth > 0:
                    c2 = s[k]
                    if q2:
                        if e2:
                            e2 = False
                        elif c2 == "\\":
                            e2 = True
                        elif c2 == q2:
                            q2 = None
                    else:
                        if c2 in ('"', "'"):
                            q2 = c2
                        elif c2 == "(":
                            depth += 1
                        elif c2 == ")":
                            depth -= 1
                    k += 1
                if depth != 0:
                    return None
                compiled = _compile_prox_call_js(s[j + 1 : k - 1])
                if compiled is None:
                    return None
                out.append(compiled)
                i = k
                continue
        out.append(ch)
        i += 1
    return "".join(out)


def _mask_calc_prox_calls(expr: str) -> str | None:
    s = str(expr or "")
    if "root.calcProx(" not in s:
        return s
    out: list[str] = []
    i = 0
    n = len(s)
    marker = "root.calcProx("
    while i < n:
        idx = s.find(marker, i)
        if idx < 0:
            out.append(s[i:])
            break
        out.append(s[i:idx])
        k = idx + len(marker)
        depth = 1
        q: str | None = None
        esc = False
        while k < n and depth > 0:
            c = s[k]
            if q:
                if esc:
                    esc = False
                elif c == "\\":
                    esc = True
                elif c == q:
                    q = None
            else:
                if c in ('"', "'"):
                    q = c
                elif c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
            k += 1
        if depth != 0:
            return None
        inner = s[idx + len(marker) : k - 1]
        parts = _split_top_args(inner)
        if len(parts) != 5 or parts[3].strip() != "ox" or parts[4].strip() != "oy":
            return None
        t_part = parts[0].strip()
        if t_part.startswith('"') and t_part.endswith('"'):
            if "\\" in t_part or "\n" in t_part:
                return None
        elif t_part.startswith("[") and t_part.endswith("]"):
            cc = _split_top_args(t_part[1:-1])
            if len(cc) != 2 or not _is_basic_safe_expr(cc[0]) or not _is_basic_safe_expr(cc[1]):
                return None
        else:
            return None
        if not _is_basic_safe_expr(parts[1]):
            return None
        cv = parts[2].strip()
        if not (cv.startswith('"') and cv.endswith('"') and cv[1:-1] in PROX_CURVES):
            return None
        out.append("0.0")
        i = k
    return "".join(out)


def _subst_mouse_only(expr: str) -> str:
    s = str(expr or "")
    s = re.sub(r"\bcursor_x\b", "root.cursorUX", s)
    s = re.sub(r"\bcursor_y\b", "root.cursorUY", s)
    s = re.sub(r"\bclick_x\b", "root.clickUX", s)
    s = re.sub(r"\bclick_y\b", "root.clickUY", s)
    return s


def _subst_mouse_iso_vars(expr: str) -> str:
    s = _subst_mouse_only(expr)
    exp = _expand_prox_calls(s)
    if exp is not None:
        s = exp
    return _rewrite_math_shorthands(s)


def _safe_expr(expr: str) -> bool:
    if not expr or not expr.strip():
        return False
    s = str(expr).strip()
    if "prox" in s and "root.calcProx(" not in s:
        exp = _expand_prox_calls(_subst_mouse_only(s))
        if exp is None:
            return False
        s = _rewrite_math_shorthands(exp)
    masked = _mask_calc_prox_calls(s)
    if masked is None:
        return False
    return _is_basic_safe_expr(masked)


PRINT_VARS = {
    "time": 'Qt.formatTime(new Date(), "hh:mm:ss")',
    "clock": 'Qt.formatTime(new Date(), "hh:mm")',
    "date": 'Qt.formatDate(new Date(), "dd.MM.yyyy")',
    "day": 'Qt.formatDateTime(new Date(), "ddd, dd MMM")',
    "timer": '(t.toFixed(1) + "s")',
    "t": 't.toFixed(2)',
    "bass": '(Math.round(bass * 100) + "%")',
    "win": '(root.activeWin || "Desktop")',
    "profile": '(root.profileName || "Sonara")',
    "ws": '(Math.round(root.worldX) + "," + Math.round(root.worldY))',
}


def _split_top_args(arg_str: str) -> list[str]:
    if not arg_str or not arg_str.strip():
        return []
    parts: list[str] = []
    cur: list[str] = []
    depth_p = 0
    depth_b = 0
    in_q: str | None = None
    esc = False
    for ch in arg_str:
        if in_q:
            cur.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_q:
                in_q = None
            continue
        if ch in ('"', "'"):
            in_q = ch
            cur.append(ch)
        elif ch == "(":
            depth_p += 1
            cur.append(ch)
        elif ch == ")":
            depth_p = max(0, depth_p - 1)
            cur.append(ch)
        elif ch == "[":
            depth_b += 1
            cur.append(ch)
        elif ch == "]":
            depth_b = max(0, depth_b - 1)
            cur.append(ch)
        elif ch == "," and depth_p == 0 and depth_b == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if cur:
        parts.append("".join(cur).strip())
    return parts


def _compile_print_value(raw: str) -> str | None:
    s = (raw or "").strip()
    if not s:
        return '""'
    if len(s) >= 2 and s[0] == s[-1] and s[0] in ('"', "'"):
        inner = s[1:-1].replace("\\n", "\n").replace("\\t", "\t")
        return json.dumps(inner, ensure_ascii=False)
    if s in PRINT_VARS:
        return PRINT_VARS[s]
    if re.search(r"\b(eval|Function|Process|Qt\.quit|window|document|import|require)\b", s):
        return None
    tokens = re.split(r'("(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27)', s)
    for i in range(0, len(tokens), 2):
        seg = tokens[i]
        for k, v in PRINT_VARS.items():
            if k in ("t", "bass"):
                continue
            seg = re.sub(rf"\b{k}\b", f"({v})", seg)
        tokens[i] = seg
    return f"String({''.join(tokens)})"

def _compile_font_arg(raw: str) -> str:
    s = (raw or "").strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in ('"', "'"):
        s = s[1:-1]
    s = re.sub(r"[^0-9A-Za-zА-Яа-яЁёІіЇїЄє _-]", "", s).strip()
    return s or "JetBrainsMono Nerd Font"

def _parse_points_arg(raw: str) -> list[list[float]] | None:
    try:
        arr = json.loads(raw)
        if not isinstance(arr, list) or len(arr) < 2:
            return None
        pts: list[list[float]] = []
        for p in arr:
            if isinstance(p, (list, tuple)) and len(p) >= 2:
                pts.append([round(float(p[0]), 1), round(float(p[1]), 1)])
        return pts if len(pts) >= 2 else None
    except Exception:
        return None


BUILTIN_SFX_DURS = {
    "click": 0.06,
    "pop": 0.12,
    "chime": 0.65,
    "laser": 0.25,
    "kick": 0.28,
    "sparkle": 0.45,
}


def _parse_wait_seconds(args: list[str]) -> float | None:
    if not args or not args[0].strip():
        return 0.0
    raw_v = args[0].strip().strip('"').strip("'")
    m_suf = re.match(r"^([0-9]+(?:\.[0-9]+)?)\s*(ms|sec|s|min|m)?$", raw_v, re.I)
    if not m_suf:
        return None
    val = float(m_suf.group(1))
    unit = (m_suf.group(2) or "").lower()
    if len(args) >= 2 and args[1].strip():
        unit = args[1].strip().strip('"').strip("'").lower()
    mult = 0.001 if unit == "ms" else (60.0 if unit in ("m", "min") else 1.0)
    return max(0.0, val * mult)


def _calc_path_duration(pts: list[list[float]], speed_px: float, mode: str) -> float:
    import math as _m
    if not pts or len(pts) < 2 or speed_px <= 0.1:
        return 0.0
    closed = (mode == "loop")
    n = len(pts)
    segs = n if closed else (n - 1)
    total = 0.0
    for i in range(segs):
        a, b = pts[i], pts[(i + 1) % n]
        total += _m.hypot(b[0] - a[0], b[1] - a[1])
    if mode == "pingpong":
        total *= 2.0
    return total / max(1.0, speed_px)


def _guess_sound_dur(rel: str) -> float:
    stem = Path(str(rel or "")).stem.lower()
    if stem.startswith("sfx_"):
        stem = stem[4:]
    return BUILTIN_SFX_DURS.get(stem, 0.35)


DSL_FN_ALIASES = {
    "followPath": "follow_path",
    "moveTo": "move_to",
    "floatY": "float_y",
    "floatX": "float_x",
    "orbitWindow": "orbit_window",
    "avoidWindow": "avoid_window",
    "setScale": "set_scale",
    "setSize": "set_size", "setLayer": "set_layer",
    "setColor": "set_color",
    "colorMix": "color_mix",
    "hueShift": "hue_shift",
    "playSound": "play_sound",
    "cavaGain": "cava_gain",
    "cavaSpin": "cava_spin",
    "cavaMode": "cava_mode",
    "partSpeed": "part_speed",
    "partWind": "part_wind",
    "partGravity": "part_gravity",
    "setAsset": "set_asset",
    "wait": "sleep_for",
    "sleep": "sleep_for",
    "sleepUntil": "sleep_until",
    "waitAnim": "wait_until",
    "waitWhile": "wait_until",
    "waitAfter": "wait_until",
    "waitUntil": "wait_until",
    "stopAnim": "stop_anim",
}

DSL_VAR_MAP = {
    "scale": "sc",
    "scale_x": "sx", "scaleX": "sx",
    "scale_y": "sy", "scaleY": "sy",
    "alpha": "al",
    "rot": "rot",
    "ox": "ox", "oy": "oy",
    "radius": "rad",
    "hue": "hueOff",
    "life_time": "lifeTime", "lifeTime": "lifeTime",
    "layer": "zLayer", "zLayer": "zLayer",
}

THREAD_CONTROL_FNS = {"sleep_for", "wait", "sleep_until", "wait_until", "loop", "stop_anim", "stop_loop", "break", "despawn", "start_pos", "spawn"}


def _canon_fn(name: str) -> str:
    return DSL_FN_ALIASES.get(name, name)


def _compile_wait_cond(raw_cond: str) -> str | None:
    s = (raw_cond or "").strip()
    if not s:
        return "((t - _th.animStartT) >= _th.animDur)"
    s_exp = _expand_prox_calls(_subst_mouse_only(s))
    if s_exp is None:
        return None
    s_exp = _rewrite_math_shorthands(s_exp)
    masked = _mask_calc_prox_calls(s_exp)
    if masked is None:
        return None
    if _DANGEROUS_EXPR_RE.search(masked):
        return None
    if not re.match(r"^[0-9a-zA-Z_.*+\-/(),\s<>=!&|'\"]+$", masked):
        return None
    out = s_exp
    out = re.sub(r"\banim_done\b|\banimDone\b", "((t - _th.animStartT) >= _th.animDur)", out)
    out = re.sub(r"\bclicked\b", "(root.clickSeq > _th.waitClickSeq)", out)
    out = re.sub(r"\bcursor_active\b|\bcursorActive\b", "(root.cursorActive && root.inputMode !== 'off')", out)
    out = re.sub(r"\bhas_windows\b|\bhasWindows\b", "(root.winRects && root.winRects.length > 0)", out)
    return out


def _strip_dsl_comments(raw: str) -> str:
    out: list[str] = []
    in_str = None
    esc = False
    i = 0
    n = len(raw)
    while i < n:
        ch = raw[i]
        nxt = raw[i + 1] if i + 1 < n else ""
        if in_str:
            out.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
            i += 1
            continue
        if ch in ('"', "'"):
            in_str = ch
            out.append(ch)
            i += 1
            continue
        if ch == "/" and nxt == "/":
            while i < n and raw[i] != "\n":
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _parse_dsl_ast(raw: str, warnings: list[str] | None = None, ctx_name: str = "onTick") -> list[tuple]:
    s = _strip_dsl_comments(str(raw or ""))
    n = len(s)

    def parse_block(i: int, expect_close: bool) -> tuple[list[tuple], int]:
        nodes: list[tuple] = []
        buf: list[str] = []
        in_str = None
        esc = False
        paren = 0
        bracket = 0

        def flush_buf() -> None:
            stmt = "".join(buf).strip()
            buf.clear()
            if stmt:
                nodes.append(("stmt", stmt))

        while i < n:
            ch = s[i]
            if in_str:
                buf.append(ch)
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == in_str:
                    in_str = None
                i += 1
                continue
            if ch in ('"', "'"):
                in_str = ch
                buf.append(ch)
                i += 1
                continue
            if ch == "(":
                paren += 1
                buf.append(ch)
                i += 1
                continue
            if ch == ")":
                paren = max(0, paren - 1)
                buf.append(ch)
                i += 1
                continue
            if ch == "[":
                bracket += 1
                buf.append(ch)
                i += 1
                continue
            if ch == "]":
                bracket = max(0, bracket - 1)
                buf.append(ch)
                i += 1
                continue
            if paren == 0 and bracket == 0:
                if ch in (";", "\n"):
                    cur = "".join(buf).strip()
                    if cur and re.match(r"^(?:loop(?:\s*\(.*\))?|if\s*\(.+\)|(?:on|on_pass|on_way|spawn|proximity)\s*\(.+\))$", cur):
                        j = i + 1
                        while j < n and s[j] in " \t\r\n":
                            j += 1
                        if j < n and s[j] == "{":
                            i += 1
                            continue
                    flush_buf()
                    i += 1
                    continue
                if ch == "{":
                    header = "".join(buf).strip()
                    buf.clear()
                    body, i = parse_block(i + 1, True)
                    m_lp = re.match(r"^loop(?:\s*\(\s*(\d*)\s*\))?$", header)
                    m_if = re.match(r"^if\s*\((.+)\)$", header)
                    m_hb = re.match(r"^(on|on_pass|on_way)\s*\((.+)\)$", header)
                    m_sp = re.match(r"^spawn\s*\(([^)]*)\)$", header)
                    if m_lp:
                        cnt_s = (m_lp.group(1) or "").strip()
                        cnt = max(1, int(cnt_s)) if cnt_s.isdigit() else 0
                        nodes.append(("loop_block", cnt, body))
                    elif m_if:
                        nodes.append(("if_block", m_if.group(1).strip(), body))
                    elif m_hb:
                        hb_kind = m_hb.group(1)
                        hb_args = _split_top_args(m_hb.group(2))
                        zname = (hb_args[0] if len(hb_args) >= 1 else "").strip().strip('"').strip("'")
                        zsense = (hb_args[1] if len(hb_args) >= 2 else "").strip().strip('"').strip("'").lower()
                        if zsense not in ("", "object", "cursor", "click", "window"):
                            if warnings is not None:
                                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_hb_sense", "Unknown hitbox sense '{sense}' (use: object, cursor, click, window)", sense=zsense))
                            zsense = ""
                        if zname:
                            nodes.append(("hb_block", hb_kind, zname, zsense, body))
                        elif warnings is not None:
                            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_hb_req", "{kind}(name) requires a hitbox tag name", kind=hb_kind))
                    elif m_sp:
                        sp_t = (m_sp.group(1) or "").strip().strip('"').strip("'")
                        if sp_t:
                            nodes.append(("spawn_block", sp_t, body))
                        elif warnings is not None:
                            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_spawn_req", "spawn(name) requires a shape, layer name or asset"))
                    elif re.match(r"^proximity\s*\((.+)\)$", header):
                        m_px = re.match(r"^proximity\s*\((.+)\)$", header)
                        px_js = _compile_prox_call_js(m_px.group(1)) if m_px else None
                        if px_js:
                            nodes.append(("prox_block", px_js, body))
                        elif warnings is not None:
                            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_proximity_args", "proximity expects (target, radius[, curve]), e.g. proximity(cursor, 25) { ... }"))
                    else:
                        if warnings is not None:
                            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unknown_block", "Unknown block '{hdr} { ... }' (use: loop, if, proximity, on, on_pass, on_way, spawn)", hdr=header))
                        nodes.extend(body)
                    continue
                if ch == "}":
                    flush_buf()
                    if expect_close:
                        return nodes, i + 1
                    if warnings is not None:
                        warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_extra_brace", "Extra closing '}'"))
                    i += 1
                    continue
            buf.append(ch)
            i += 1

        flush_buf()
        if expect_close and warnings is not None:
            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unclosed_brace", "Unclosed '{' block ({n})", n=1))
        return nodes, i

    ast, _ = parse_block(0, False)
    return ast


def _ast_uses_thread(nodes: list[tuple]) -> bool:
    for nd in nodes:
        kind = nd[0]
        if kind in ("loop_block", "if_block", "spawn_block"):
            return True
        if kind == "stmt":
            s0 = nd[1].strip()
            if s0.startswith("start_pos[") or s0 in ("stop_loop", "stop_loop()", "break", "break()", "despawn", "despawn()"):
                return True
            mc = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*\(", nd[1])
            if mc and _canon_fn(mc.group(1)) in THREAD_CONTROL_FNS:
                return True
    return False



SPAWN_SHAPE_ALIASES = {
    "orb": "orb", "circle": "orb",
    "ring": "ring",
    "rect": "rect", "square": "rect", "box": "rect",
    "tri": "tri", "triangle": "tri",
    "hex": "hex", "hexagon": "hex",
    "star": "star",
    "diamond": "diamond", "diam": "diamond",
    "line": "line",
    "arc": "arc",
    "text": "text", "label": "text",
}


def _split_start_pos_entries(body: str) -> list[str]:
    entries: list[str] = []
    buf: list[str] = []
    in_str = None
    esc = False
    paren = 0
    for ch in body:
        if in_str:
            buf.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
            continue
        if ch in ('"', "'"):
            in_str = ch
            buf.append(ch)
            continue
        if ch == "(":
            paren += 1
            buf.append(ch)
            continue
        if ch == ")":
            paren = max(0, paren - 1)
            buf.append(ch)
            continue
        if paren == 0 and ch in (",", ";", "\n", "\r"):
            item = "".join(buf).strip()
            buf.clear()
            if item:
                entries.append(item)
            continue
        buf.append(ch)
    tail = "".join(buf).strip()
    if tail:
        entries.append(tail)
    return entries


def _compile_start_pos(
    raw_stmt: str,
    warnings: list[str] | None,
    ctx_name: str,
    thread_mode: bool = True,
) -> list[str]:
    m = re.match(r"^start_pos\s*\[([\s\S]*)\]$", raw_stmt.strip())
    if not m:
        return []
    out: list[str] = []
    p = "_th." if thread_mode else ""
    for entry in _split_start_pos_entries(m.group(1)):
        if "=" not in entry:
            if warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_start_pos_kv", "start_pos expects key=value, got '{val}'", val=entry))
            continue
        k_raw, v_raw = entry.split("=", 1)
        k = k_raw.strip().lower()
        v = v_raw.strip()
        if not v:
            continue
        if k in ("x", "ox"):
            if _safe_expr(v):
                if thread_mode:
                    out.append(f"_th.ox = root._cx + ({v}) * root._u; _th.dx = 0;")
                else:
                    out.append(f"ox = root._cx + ({v}) * root._u;")
        elif k in ("y", "oy"):
            if _safe_expr(v):
                if thread_mode:
                    out.append(f"_th.oy = root._cy + ({v}) * root._u * root._ySign; _th.dy = 0;")
                else:
                    out.append(f"oy = root._cy + ({v}) * root._u * root._ySign;")
        elif k in ("size", "radius"):
            if _safe_expr(v):
                out.append(f"{p}rad = Math.max(12, ({v}) * root._s);")
        elif k == "scale":
            if _safe_expr(v):
                out.append(f"{p}sc = Math.max(0.05, ({v}));")
        elif k in ("scale_x", "scalex"):
            if _safe_expr(v):
                out.append(f"{p}sx = Math.max(0.05, ({v}));")
        elif k in ("scale_y", "scaley"):
            if _safe_expr(v):
                out.append(f"{p}sy = Math.max(0.05, ({v}));")
        elif k == "rot":
            m_deg = re.match(r"^(.+?)deg$", v, flags=re.IGNORECASE)
            if m_deg and _safe_expr(m_deg.group(1).strip()):
                out.append(f"{p}rot = (({m_deg.group(1).strip()}) * 0.0174532925);")
            elif _safe_expr(v):
                out.append(f"{p}rot = ({v});")
        elif k in ("alpha", "opacity"):
            if _safe_expr(v):
                out.append(f"{p}al = Math.max(0, Math.min(1, ({v})));")
        elif k in ("col", "color"):
            c_clean = v.strip().strip('"').strip("'")
            if c_clean.lower() == "accent":
                out.append(f"{p}mixCol = root.accent; {p}mixAmt = 1.0;")
            elif re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", c_clean):
                out.append(f'{p}mixCol = Qt.color("{c_clean}"); {p}mixAmt = 1.0;')
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_start_pos_col", "start_pos col expects #RRGGBB or accent, got '{val}'", val=v))
        elif k in ("layer", "zlayer", "z"):
            if _safe_expr(v):
                out.append(f"{p}zLayer = Math.round({v});")
        elif k in ("life_time", "lifetime", "life"):
            if _safe_expr(v):
                out.append(f"{p}lifeTime = ({v});")
        elif k in ("text", "txt"):
            val_js = _compile_print_value(v)
            if val_js is not None:
                if thread_mode:
                    out.append(f"_th.txt = {val_js};")
                else:
                    out.append(f"txt = {val_js}; _printed = true;")
        elif k == "font":
            out.append(f"{p}fontFam = {json.dumps(_compile_font_arg(v), ensure_ascii=False)};")
        elif k == "style":
            st_c = v.strip().strip('"').strip("'").lower()
            if st_c in ("fill", "outline", "glow") and thread_mode:
                out.append(f'_th.styleOv = "{st_c}";')
        elif warnings is not None:
            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_start_pos_key", "Unknown start_pos key '{key}'", key=k))
    return out


def _resolve_spawn_template(
    target_raw: str,
    layer_templates: dict[str, dict] | None,
    warnings: list[str] | None,
    ctx_name: str,
) -> dict:
    t_clean = str(target_raw or "").strip().strip('"').strip("'")
    tl = t_clean.lower()
    if layer_templates and tl in layer_templates:
        return dict(layer_templates[tl])
    if tl in SPAWN_SHAPE_ALIASES:
        sh = SPAWN_SHAPE_ALIASES[tl]
        return {
            "type": sh,
            "size": 140.0,
            "scaleX": 1.0,
            "scaleY": 1.0,
            "baseRot": 0.0,
            "opacity": 0.9,
            "color": "",
            "shapeStyle": "glow" if sh in ("line", "arc") else "fill",
            "strokeWidth": 4.0,
            "cornerRadius": 0.18,
            "zLayer": None,
            "lifeTime": -1.0,
            "text": "SONARA" if sh == "text" else "",
            "font": "JetBrainsMono Nerd Font",
            "assetFile": "",
            "assetFlipX": False,
            "assetFlipY": False,
        }
    if re.search(r"\.(png|webp|svg|jpg|jpeg|gif)$", tl):
        rel = _sanitize_asset_rel(t_clean)
        return {
            "type": "asset",
            "size": 160.0,
            "scaleX": 1.0,
            "scaleY": 1.0,
            "baseRot": 0.0,
            "opacity": 1.0,
            "color": "",
            "shapeStyle": "fill",
            "strokeWidth": 4.0,
            "cornerRadius": 0.18,
            "zLayer": None,
            "lifeTime": -1.0,
            "text": "",
            "font": "JetBrainsMono Nerd Font",
            "assetFile": rel,
            "assetFlipX": False,
            "assetFlipY": False,
        }
    if warnings is not None:
        warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_spawn_unknown", "spawn({name}) — unknown shape, layer or asset", name=t_clean))
    return {
        "type": "orb",
        "size": 140.0,
        "scaleX": 1.0,
        "scaleY": 1.0,
        "baseRot": 0.0,
        "opacity": 0.9,
        "color": "",
        "shapeStyle": "fill",
        "strokeWidth": 4.0,
        "cornerRadius": 0.18,
        "zLayer": None,
        "lifeTime": -1.0,
        "text": "",
        "font": "JetBrainsMono Nerd Font",
        "assetFile": "",
        "assetFlipX": False,
        "assetFlipY": False,
    }


def _register_spawn_def(
    sp_target: str,
    sp_body: list[tuple],
    ctx_name: str,
    warnings: list[str] | None,
    layer_idx: int,
    spawn_defs: list[dict] | None,
    layer_templates: dict[str, dict] | None,
) -> str:
    if spawn_defs is None:
        return ""
    def_id = f"sp_{layer_idx}_{len(spawn_defs)}"
    tpl = _resolve_spawn_template(sp_target, layer_templates, warnings, ctx_name)
    body_lines = _compile_thread_coroutine(
        sp_body,
        f"{ctx_name}_spawn_{sp_target}",
        warnings,
        layer_idx,
        custom_th_key=def_id,
        spawn_defs=spawn_defs,
        layer_templates=layer_templates,
        spawn_mode=True,
    )
    spawn_defs.append({
        "id": def_id,
        "tpl": tpl,
        "body_lines": body_lines,
    })
    return def_id


def _compile_thread_coroutine(
    ast_nodes: list[tuple],
    ctx_name: str,
    warnings: list[str] | None,
    layer_idx: int,
    custom_th_key: str | None = None,
    spawn_defs: list[dict] | None = None,
    layer_templates: dict[str, dict] | None = None,
    spawn_mode: bool = False,
) -> list[str]:
    th_key = custom_th_key or f"th_{layer_idx}_{ctx_name}"
    top_loop_limit: int | None = None
    steps: list[list[str]] = [[]]
    explicit_loop_at_end = False
    loop_id_seq = [0]
    loop_exit_patches: list[list[tuple[int, int]]] = []

    def cur_step() -> list[str]:
        return steps[-1]

    def new_step() -> int:
        steps.append([])
        return len(steps) - 1

    work_nodes = list(ast_nodes)
    if work_nodes and work_nodes[0][0] == "stmt":
        m0 = re.match(r"^loop\s*\((.*)\)$", work_nodes[0][1])
        if m0:
            a0 = _split_top_args(m0.group(1))
            top_loop_limit = max(1, int(a0[0])) if (a0 and a0[0].isdigit()) else 0
            work_nodes = work_nodes[1:]

    def compile_stmt(s: str) -> None:
        nonlocal explicit_loop_at_end
        s_clean = s.strip()
        if s_clean in ("stop_loop", "stop_loop()", "break", "break()"):
            if loop_exit_patches:
                cur_step().append("__STOP_LOOP__")
                loop_exit_patches[-1].append((len(steps) - 1, len(cur_step()) - 1))
            elif top_loop_limit is not None:
                cur_step().append("_th.done = true; break;")
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_stop_loop_out", "stop_loop used outside a loop { ... } block"))
            return
        if s_clean in ("despawn", "despawn()"):
            if spawn_mode:
                cur_step().append("_sp.dead = true; _th.done = true; break;")
            else:
                cur_step().append("_th.lifeTime = 0; _th.done = true; break;")
            return
        if re.match(r"^start_pos\s*\[", s_clean):
            for _spl in _compile_start_pos(s_clean, warnings, ctx_name, thread_mode=True):
                cur_step().append(_spl)
            return
        m_asg = re.match(r"^(scale|scale_x|scale_y|scaleX|scaleY|alpha|rot|ox|oy|radius|hue|layer|zLayer|life_time|lifeTime)\s*(\+=|-=|\*=|=)\s*(.+)$", s)
        if m_asg:
            lhs = DSL_VAR_MAP[m_asg.group(1)]
            op = m_asg.group(2)
            rhs = _subst_mouse_iso_vars(m_asg.group(3).strip())
            if _safe_expr(rhs):
                if lhs == "zLayer":
                    if op == "=":
                        cur_step().append(f"_th.zLayer = Math.round({rhs});")
                    else:
                        cur_step().append(f"if (_th.zLayer === null) _th.zLayer = zLayer; _th.zLayer {op} ({rhs}); _th.zLayer = Math.round(_th.zLayer);")
                elif lhs == "ox":
                    if op == "=":
                        cur_step().append(f"_th.ox = root._cx + ({rhs}) * root._u;")
                    elif op == "*=":
                        cur_step().append(f"if (_th.ox === null) _th.ox = ox; _th.ox = root._cx + (_th.ox - root._cx) * ({rhs});")
                    else:
                        cur_step().append(f"if (_th.ox === null) _th.ox = ox; _th.ox {op} ({rhs}) * root._u;")
                elif lhs == "oy":
                    if op == "=":
                        cur_step().append(f"_th.oy = root._cy + ({rhs}) * root._u * root._ySign;")
                    elif op == "*=":
                        cur_step().append(f"if (_th.oy === null) _th.oy = oy; _th.oy = root._cy + (_th.oy - root._cy) * ({rhs});")
                    else:
                        cur_step().append(f"if (_th.oy === null) _th.oy = oy; _th.oy {op} ({rhs}) * root._u * root._ySign;")
                elif lhs == "rad":
                    if op == "=":
                        cur_step().append(f"_th.rad = ({rhs}) * root._s;")
                    elif op == "*=":
                        cur_step().append(f"if (_th.rad === null) _th.rad = rad; _th.rad *= ({rhs});")
                    else:
                        cur_step().append(f"if (_th.rad === null) _th.rad = rad; _th.rad {op} ({rhs}) * root._s;")
                elif op == "=":
                    cur_step().append(f"_th.{lhs} = ({rhs});")
                else:
                    cur_step().append(f"if (_th.{lhs} === null) _th.{lhs} = {lhs}; _th.{lhs} {op} ({rhs});")
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unsafe_expr", "Unsafe expression in '{stmt}'", stmt=s))
            return

        m_call = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)$", s)
        if not m_call:
            if warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_syntax_err", "Syntax error in '{stmt}'", stmt=s))
            return

        raw_fn = m_call.group(1)
        fn = _canon_fn(raw_fn)
        args = [_subst_mouse_iso_vars(a) for a in _split_top_args(m_call.group(2))]

        if fn == "sleep_for":
            sec = _parse_wait_seconds(args)
            if sec is None:
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_sleep_for", "sleep_for expects (number, s|ms|m), e.g. sleep_for(2, s);"))
                return
            wait_pc = new_step()
            steps[wait_pc - 1].append(f"_th.wakeT = t + {sec:.4f}; _th.pc = {wait_pc}; break;")
            next_pc = new_step()
            steps[wait_pc].append(f"if (t < _th.wakeT) break; _th.pc = {next_pc}; continue;")
            return

        if fn == "sleep_until":
            if not args or not args[0].strip():
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_sleep_until", 'sleep_until expects (number, s|ms|m) or ("HH:MM:SS")'))
                return
            a0 = args[0].strip().strip('"').strip("'")
            if re.match(r"^\d{1,2}:\d{2}(:\d{2})?$", a0):
                hhmmss = a0 if len(a0.split(":")) == 3 else (a0 + ":00")
                wait_pc = new_step()
                steps[wait_pc - 1].append(f"_th.pc = {wait_pc};")
                next_pc = new_step()
                steps[wait_pc].append(
                    f'if (Qt.formatTime(new Date(), "hh:mm:ss") < {json.dumps(hhmmss)}) break; _th.pc = {next_pc}; continue;'
                )
            else:
                sec = _parse_wait_seconds(args)
                if sec is None:
                    if warnings is not None:
                        warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_sleep_until_arg", "Invalid argument in sleep_until({arg})", arg=m_call.group(2)))
                    return
                wait_pc = new_step()
                steps[wait_pc - 1].append(f"_th.pc = {wait_pc};")
                next_pc = new_step()
                steps[wait_pc].append(f"if (root.t < {sec:.4f}) break; _th.pc = {next_pc}; continue;")
            return

        if fn == "wait_until":
            if raw_fn in ("waitAnim", "waitWhile", "waitAfter") and args and re.match(r"^[0-9]", args[0].strip()):
                extra = _parse_wait_seconds(args) or 0.0
                w1 = new_step()
                steps[w1 - 1].append(f"_th.pc = {w1};")
                n1 = new_step()
                steps[w1].append(f"if (!((t - _th.animStartT) >= _th.animDur)) break; _th.pc = {n1}; continue;")
                if extra > 0.0001:
                    w2 = new_step()
                    steps[n1].append(f"_th.wakeT = t + {extra:.4f}; _th.pc = {w2}; break;")
                    n2 = new_step()
                    steps[w2].append(f"if (t < _th.wakeT) break; _th.pc = {n2}; continue;")
                return

            cond_raw = args[0] if len(args) >= 1 and args[0].strip() else "anim_done"
            cond_js = _compile_wait_cond(cond_raw)
            if cond_js is None:
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_wait_until_cond", "Unsafe condition in wait_until({cond})", cond=cond_raw))
                return
            wait_pc = new_step()
            prep = "_th.waitClickSeq = root.clickSeq; " if "clicked" in cond_raw else ""
            steps[wait_pc - 1].append(f"{prep}_th.pc = {wait_pc};")
            next_pc = new_step()
            reset_anim = "_th.animDur = 0; " if "anim_done" in cond_raw else ""
            steps[wait_pc].append(f"if (!({cond_js})) break; {reset_anim}_th.pc = {next_pc}; continue;")
            return

        if fn == "loop":
            explicit_loop_at_end = True
            explicit_loop_limit = max(1, int(args[0])) if (args and args[0].strip().isdigit()) else 0
            if explicit_loop_limit > 0:
                cur_step().append(
                    f"_th.loopsDone += 1; if (_th.loopsDone < {explicit_loop_limit}) {{ _th.pc = 0; _th.anims = []; _th.pathCfg = null; _th.wakeT = -1; break; }} else {{ _th.done = true; break; }}"
                )
            else:
                cur_step().append("_th.pc = 0; _th.anims = []; _th.pathCfg = null; _th.wakeT = -1; break;")
            return

        if fn == "spawn":
            sp_t = (args[0] if len(args) >= 1 else "").strip().strip('"').strip("'")
            if sp_t:
                _sid = _register_spawn_def(sp_t, [], ctx_name, warnings, layer_idx, spawn_defs, layer_templates)
                if _sid:
                    cur_step().append(f'root.spawnObj("{_sid}", _th.ox !== null ? _th.ox : ox, _th.oy !== null ? _th.oy : oy, _th.mixCol, Math.round(_th.zLayer !== null ? _th.zLayer : zLayer));')
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_spawn_req", "spawn(name) requires a shape, layer name or asset"))
            return

        if fn == "stop_anim":
            cur_step().append("_th.anims = []; _th.pathCfg = null; _th.animDur = 0;")
            return

        if fn == "ripple":
            p0 = args[0] if len(args) >= 1 and args[0] else "1.0"
            if _safe_expr(p0):
                cur_step().append(f"root.spawnRipple(ox, oy, ({p0}), 1);")
            return

        if fn == "burst":
            c0 = args[0] if len(args) >= 1 and args[0] else "12"
            if _safe_expr(c0):
                cur_step().append(f"root.spawnBurst(ox, oy, ({c0}));")
            return

        if fn == "play_sound":
            s_raw = args[0] if len(args) >= 1 else ""
            s_rel = _resolve_sound_arg(s_raw)
            vol_a = args[1] if len(args) >= 2 and args[1] else "0.75"
            if s_rel and _safe_expr(vol_a):
                sdur = _guess_sound_dur(s_rel)
                cur_step().append(
                    f"root.playSound({json.dumps(s_rel, ensure_ascii=False)}, ({vol_a}), 40); "
                    f"_th.animStartT = t; _th.animDur = Math.max(_th.animDur, {sdur:.3f});"
                )
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_play_sound", "play_sound expects (SoundName, vol = 0.75)"))
            return

        if fn in ("print", "println"):
            val_raw = args[0] if len(args) >= 1 else '""'
            val_js = _compile_print_value(val_raw)
            if val_js is None:
                return
            if fn == "println":
                val_js = f'({val_js} + "\\n")'
            fp = ""
            if len(args) >= 2 and args[1].strip():
                fp = f" _th.fontFam = {json.dumps(_compile_font_arg(args[1]), ensure_ascii=False)};"
            cur_step().append(f"_th.txt = {val_js};{fp}")
            return

        if fn == "follow_path":
            pts = _parse_points_arg(args[0] if len(args) >= 1 else "")
            if not pts:
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_follow_path", "follow_path expects point array [[x1,y1],[x2,y2],...]"))
                return
            spd_expr = args[1] if len(args) >= 2 and args[1] else "24"
            if not _safe_expr(spd_expr):
                return
            mode_raw = (args[2] if len(args) >= 3 else "once").strip().strip('"').strip("'")
            if mode_raw not in ("loop", "pingpong", "once"):
                mode_raw = "once"
            pts_js = "[" + ", ".join(f"[{p[0]:.2f},{p[1]:.2f}]" for p in pts) + "]"
            try:
                spd_num = float(spd_expr)
            except Exception:
                spd_num = 24.0
            dur = _calc_path_duration(pts, spd_num, mode_raw)
            cur_step().append(
                f'_th.pathCfg = {{ pts: root.toScreenPts({pts_js}), spd: ({spd_expr}), mode: "{mode_raw}", startT: t }}; '
                f'_th.animStartT = t; _th.animDur = {dur:.4f};'
            )
            return

        if fn == "set_color":
            col_raw = (args[0] if len(args) >= 1 else "#ffffff").strip().strip('"').strip("'")
            if re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", col_raw):
                cur_step().append(f'_th.mixCol = Qt.color("{col_raw}"); _th.mixAmt = 1.0;')
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_set_color", "set_color expects #RRGGBB"))
            return

        if fn == "color_mix":
            col_raw = (args[0] if len(args) >= 1 else "#ffffff").strip().strip('"').strip("'")
            amt_a = args[1] if len(args) >= 2 and args[1] else "0.5"
            if re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", col_raw) and _safe_expr(amt_a):
                cur_step().append(f'_th.mixCol = Qt.color("{col_raw}"); _th.mixAmt = Math.max(0, Math.min(1, ({amt_a})));')
            return

        if fn == "hue_shift":
            h_a = args[0] if len(args) >= 1 and args[0] else "0.2"
            if _safe_expr(h_a):
                cur_step().append(f"_th.hueOff += ({h_a});")
            return

        if fn == "move":
            dx_a = args[0] if len(args) >= 1 and args[0] else "0"
            dy_a = args[1] if len(args) >= 2 and args[1] else "0"
            if _safe_expr(dx_a) and _safe_expr(dy_a):
                cur_step().append(f"_th.dx += ({dx_a}) * root._u; _th.dy += ({dy_a}) * root._u * root._ySign;")
            return

        if fn == "move_to":
            nx_a = args[0] if len(args) >= 1 and args[0] else "0"
            ny_a = args[1] if len(args) >= 2 and args[1] else "0"
            if _safe_expr(nx_a) and _safe_expr(ny_a):
                cur_step().append(f"_th.ox = root._cx + ({nx_a}) * root._u; _th.oy = root._cy + ({ny_a}) * root._u * root._ySign; _th.dx = 0; _th.dy = 0; _th.pathCfg = null;")
            return

        if fn == "set_scale":
            sx_a = args[0] if len(args) >= 1 and args[0] else "1.0"
            sy_a = args[1] if len(args) >= 2 and args[1] else sx_a
            if _safe_expr(sx_a) and _safe_expr(sy_a):
                cur_step().append(f"_th.sx = Math.max(0.05, ({sx_a})); _th.sy = Math.max(0.05, ({sy_a}));")
            return

        if fn == "set_layer":
            z_a = args[0] if len(args) >= 1 and args[0] else "0"
            if _safe_expr(z_a):
                cur_step().append(f"_th.zLayer = Math.round({z_a});")
            return

        if fn == "set_size":
            sz_a = args[0] if len(args) >= 1 and args[0] else "180"
            if _safe_expr(sz_a):
                cur_step().append(f"_th.rad = Math.max(16, ({sz_a})) * root._s;")
            return

        if fn == "set_asset":
            a_rel = _sanitize_asset_rel(args[0] if len(args) >= 1 else "")
            if a_rel:
                cur_step().append(f"_th.assetRel = {json.dumps(a_rel, ensure_ascii=False)};")
            return

        if fn == "flip":
            fx_js = "true" if (args[0] if len(args) >= 1 else "true").strip().lower() in ("true", "1", "yes") else "false"
            fy_js = "true" if (args[1] if len(args) >= 2 else "false").strip().lower() in ("true", "1", "yes") else "false"
            cur_step().append(f"_th.flipX = {fx_js}; _th.flipY = {fy_js};")
            return

        if fn == "cava_gain":
            g_a = args[0] if len(args) >= 1 and args[0] else "1.5"
            if _safe_expr(g_a):
                cur_step().append(f"_th.cavaGainMul = Math.max(0.1, ({g_a}));")
            return
        if fn == "cava_spin":
            sp_a = args[0] if len(args) >= 1 and args[0] else "0.6"
            if _safe_expr(sp_a):
                cur_step().append(f"_th.cavaSpinAdd = ({sp_a});")
            return
        if fn == "cava_mode":
            md_a = (args[0] if len(args) >= 1 else "bars").strip().strip('"').strip("'")
            if md_a in ("bars", "mirror", "led", "peaks", "wave", "radial"):
                cur_step().append(f'_th.cavaModeOv = "{md_a}";')
            return
        if fn == "part_speed":
            ps_a = args[0] if len(args) >= 1 and args[0] else "1.6"
            if _safe_expr(ps_a):
                cur_step().append(f"_th.partSpeedMul = Math.max(0.05, ({ps_a}));")
            return
        if fn == "part_wind":
            pw_a = args[0] if len(args) >= 1 and args[0] else "160"
            if _safe_expr(pw_a):
                cur_step().append(f"_th.partWindAdd = ({pw_a});")
            return
        if fn == "part_gravity":
            pg_a = args[0] if len(args) >= 1 and args[0] else "240"
            if _safe_expr(pg_a):
                cur_step().append(f"_th.partGravAdd = ({pg_a});")
            return

        if fn == "proximity":
            rad_a = args[0] if len(args) >= 1 and args[0] else "25"
            bst_a = args[1] if len(args) >= 2 and args[1] else "1.0"
            min_a = args[2] if len(args) >= 3 and args[2] else "0.0"
            if _safe_expr(rad_a) and _safe_expr(bst_a) and _safe_expr(min_a):
                cur_step().append(f'_th.anims = _th.anims.filter(a => a.fn !== "proximity"); _th.anims.push({{ fn: "proximity", a0: ({rad_a}), a1: ({bst_a}), a2: ({min_a}), startT: t }});')
            return

        if fn in ("orbit", "float_y", "float_x", "wobble", "breathe", "spin", "pulse", "flicker", "shake", "attract", "repel", "parallax", "orbit_window", "avoid_window"):
            defs = {
                "orbit": ("10", "1.2"), "float_y": ("3", "1.6"), "float_x": ("3", "1.6"),
                "wobble": ("2", "2.2"), "breathe": ("0.18", "2.0"), "spin": ("1.2", "0"),
                "pulse": ("0.45", "0"), "flicker": ("0.35", "0"), "shake": ("1.5", "0"),
                "attract": ("0.18", "0"), "repel": ("22", "8"), "parallax": ("6", "0"),
                "orbit_window": ("5", "0.8"), "avoid_window": ("6", "0"),
            }
            d0, d1 = defs[fn]
            a0 = args[0] if len(args) >= 1 and args[0] else d0
            a1 = args[1] if len(args) >= 2 and args[1] else d1
            if _safe_expr(a0) and _safe_expr(a1):
                cur_step().append(f'_th.anims.push({{ fn: "{fn}", a0: ({a0}), a1: ({a1}), startT: t }});')
            return

        if warnings is not None:
            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unknown_fn", "Unknown function '{name}()' — open API tab", name=raw_fn))

    def compile_nodes(nodes: list[tuple]) -> None:
        for nd in nodes:
            kind = nd[0]
            if kind == "stmt":
                compile_stmt(nd[1])
            elif kind == "loop_block":
                cnt = int(nd[1])
                body = nd[2]
                lid = loop_id_seq[0]
                loop_id_seq[0] += 1
                loop_exit_patches.append([])
                if cnt > 0:
                    cur_step().append(f"_th.lc[{lid}] = 0;")
                body_start = new_step()
                steps[body_start - 1].append(f"_th.pc = {body_start}; continue;")
                compile_nodes(body)
                if cnt > 0:
                    after_pc = new_step()
                    steps[after_pc - 1].append(
                        f"_th.lc[{lid}] = (_th.lc[{lid}] || 0) + 1; "
                        f"if (_th.lc[{lid}] < {cnt}) {{ _th.pc = {body_start}; break; }} "
                        f"else {{ _th.pc = {after_pc}; continue; }}"
                    )
                else:
                    cur_step().append(f"_th.pc = {body_start}; break;")
                    after_pc = new_step()
                for _si, _li in loop_exit_patches.pop():
                    steps[_si][_li] = f"_th.pc = {after_pc}; continue;"
            elif kind == "spawn_block":
                _sid = _register_spawn_def(nd[1], nd[2], ctx_name, warnings, layer_idx, spawn_defs, layer_templates)
                if _sid:
                    cur_step().append(f'root.spawnObj("{_sid}", _th.ox !== null ? _th.ox : ox, _th.oy !== null ? _th.oy : oy, _th.mixCol, Math.round(_th.zLayer !== null ? _th.zLayer : zLayer));')
            elif kind == "if_block":
                cond_raw = str(nd[1])
                body = nd[2]
                cond_js = _compile_wait_cond(cond_raw)
                if cond_js is None:
                    if warnings is not None:
                        warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_if_cond", "Unsafe condition in if ({cond})", cond=cond_raw))
                    continue
                check_step_idx = len(steps) - 1
                body_start = new_step()
                compile_nodes(body)
                after_pc = new_step()
                steps[check_step_idx].append(
                    f"if ({cond_js}) {{ _th.pc = {body_start}; continue; }} else {{ _th.pc = {after_pc}; continue; }}"
                )
                steps[after_pc - 1].append(f"_th.pc = {after_pc}; continue;")
            elif kind == "prox_block":
                px_js = str(nd[1])
                body = nd[2]
                sub_lines = _compile_trigger_lines(
                    "", ctx_name, warnings, layer_idx=layer_idx,
                    spawn_defs=spawn_defs, layer_templates=layer_templates,
                    _ast_override=body, _force_direct=True,
                )
                if sub_lines:
                    cur_step().append("{ const p = " + px_js + "; " + " ".join(sub_lines) + " }")

    compile_nodes(work_nodes)

    if not explicit_loop_at_end:
        if top_loop_limit is not None:
            if top_loop_limit > 0:
                cur_step().append(
                    f"_th.loopsDone += 1; if (_th.loopsDone < {top_loop_limit}) {{ _th.pc = 0; _th.anims = []; _th.pathCfg = null; _th.wakeT = -1; break; }} else {{ _th.done = true; break; }}"
                )
            else:
                cur_step().append("_th.pc = 0; _th.anims = []; _th.pathCfg = null; _th.wakeT = -1; break;")
        else:
            cur_step().append("_th.done = true; break;")

    out: list[str] = [
        "const _th = _sp.th;" if spawn_mode else f'const _th = root.getThread("{th_key}");',
        "if (t >= 0) for (let _guard = 0; _guard < 24 && !_th.done; _guard++) {" if spawn_mode else "if (t > 0.001) for (let _guard = 0; _guard < 24 && !_th.done; _guard++) {",
        "    switch (_th.pc) {",
    ]
    for pc_i, slines in enumerate(steps):
        out.append(f"    case {pc_i}:")
        for sl in slines:
            out.append("        " + sl)
        if not slines or not (slines[-1].endswith("break;") or slines[-1].endswith("continue;")):
            out.append(f"        _th.pc = {pc_i + 1}; continue;")
    out.extend([
        "    default: _th.done = true; break;",
        "    }",
        "}",
        "if (_th.ox !== null) ox = _th.ox; if (_th.oy !== null) oy = _th.oy;",
        "ox += _th.dx; oy += _th.dy;",
        "if (_th.sc !== null) sc = _th.sc;",
        "if (_th.sx !== null) sx = _th.sx; if (_th.sy !== null) sy = _th.sy;",
        "if (_th.rot !== null) rot = _th.rot;",
        "if (_th.al !== null) al = _th.al;",
        "if (_th.rad !== null) rad = _th.rad;",
        "if (_th.zLayer !== null) zLayer = _th.zLayer;",
        "if (_th.lifeTime !== undefined && _th.lifeTime !== null) lifeTime = _th.lifeTime;",
        "hueOff += _th.hueOff;",
        "if (_th.mixCol !== null) { mixCol = _th.mixCol; mixAmt = _th.mixAmt; }",
        "if (_th.txt !== null) { txt = _th.txt; _printed = true; }",
        "if (_th.fontFam !== null) fontFam = _th.fontFam;",
        "if (_th.assetRel !== null) assetRel = _th.assetRel;",
        "if (_th.flipX !== null) flipX = _th.flipX; if (_th.flipY !== null) flipY = _th.flipY;",
        "if (_th.cavaGainMul !== 1.0) cavaGainMul *= _th.cavaGainMul;",
        "cavaSpinAdd += _th.cavaSpinAdd;",
        "if (_th.cavaModeOv) cavaModeOv = _th.cavaModeOv;",
        "if (_th.partSpeedMul !== 1.0) partSpeedMul *= _th.partSpeedMul;",
        "partWindAdd += _th.partWindAdd; partGravAdd += _th.partGravAdd;",
        "if (_th.pathCfg) { const _fp = root.samplePathDist(_th.pathCfg.pts, Math.max(0, t - _th.pathCfg.startT) * _th.pathCfg.spd * root._u, _th.pathCfg.mode); ox = _fp[0]; oy = _fp[1]; }",
        "for (let _ai = 0; _ai < _th.anims.length; _ai++) {",
        "    const _af = _th.anims[_ai]; const _at = Math.max(0, t - _af.startT);",
        '    if (_af.fn === "orbit") { ox += Math.cos(_at * _af.a1) * _af.a0 * root._u; oy += Math.sin(_at * _af.a1) * _af.a0 * root._u * root._ySign; }',
        '    else if (_af.fn === "float_y") { oy += Math.sin(_at * _af.a1) * _af.a0 * root._u * root._ySign; }',
        '    else if (_af.fn === "float_x") { ox += Math.cos(_at * _af.a1) * _af.a0 * root._u; }',
        '    else if (_af.fn === "wobble") { ox += Math.sin(_at * _af.a1) * _af.a0 * root._u; oy += Math.cos(_at * _af.a1 * 1.3) * _af.a0 * root._u * root._ySign; }',
        '    else if (_af.fn === "breathe") { sc += Math.sin(_at * _af.a1) * _af.a0; }',
        '    else if (_af.fn === "proximity") { if (root.cursorActive && root.inputMode !== "off") { const _pd = Math.hypot(root.cursorX - ox, root.cursorY - oy); al = Math.max(_af.a2, Math.min(1.0, _af.a1 - _pd / Math.max(1.0, _af.a0 * root._u))); } else { al = Math.max(0.0, Math.min(1.0, _af.a2)); } }',
        '    else if (_af.fn === "spin") { rot += _at * _af.a0; }',
        '    else if (_af.fn === "pulse") { sc += bass * _af.a0; }',
        '    else if (_af.fn === "flicker") { al = Math.max(0.08, Math.min(1.0, al * (1.0 - _af.a0 * (0.5 + 0.5 * Math.sin(_at * 19.0))))); }',
        '    else if (_af.fn === "shake") { ox += Math.sin(_at * 47.0) * _af.a0 * root._u * Math.max(0.25, bass); oy += Math.cos(_at * 53.0) * _af.a0 * root._u * Math.max(0.25, bass); }',
        '    else if (_af.fn === "attract") { if (root.cursorActive) { ox += (root.cursorX - ox) * _af.a0; oy += (root.cursorY - oy) * _af.a0; } }',
        '    else if (_af.fn === "repel") { if (root.cursorActive) { const _radR = _af.a0 * root._u; const _dx = ox - root.cursorX, _dy = oy - root.cursorY, _d = Math.hypot(_dx, _dy); if (_d > 1 && _d < _radR) { const _k = (1 - _d / _radR) * _af.a1 * root._u; ox += (_dx / _d) * _k; oy += (_dy / _d) * _k; } } }',
        '    else if (_af.fn === "parallax") { ox -= root.worldX * _af.a0 * root._u; oy -= root.worldY * _af.a0 * 0.72 * root._u; }',
        '    else if (_af.fn === "orbit_window") { if (root.winRects && root.winRects.length > 0) { const _w = root.winRects[0]; const _pad = _af.a0 * root._u; ox = _w.x + _w.w * 0.5 + Math.cos(_at * _af.a1) * (_w.w * 0.5 + _pad); oy = _w.y + _w.h * 0.5 + Math.sin(_at * _af.a1) * (_w.h * 0.5 + _pad); } }',
        '    else if (_af.fn === "avoid_window") { if (root.winRects && root.winRects.length > 0) { const _w = root.winRects[0]; const _pad = _af.a0 * root._u; if (ox > _w.x - _pad && ox < _w.x + _w.w + _pad && oy > _w.y - _pad && oy < _w.y + _w.h + _pad) oy = Math.max(40 * root._s, _w.y - _pad); } }',
        "}",
    ])
    return out


def _compile_hitbox_block_list(
    hb_nodes: list[tuple],
    ctx_name: str,
    warnings: list[str] | None,
    layer_idx: int,
    is_round_hb: bool,
    self_hb_tag: str = "",
    self_hb_sense: str = "object",
    spawn_defs: list[dict] | None = None,
    layer_templates: dict[str, dict] | None = None,
) -> list[str]:
    out_lines: list[str] = []
    is_r_js = "true" if is_round_hb else "false"
    for hbi, nd in enumerate(hb_nodes):
        _tag, kind, zname, zsense, body = nd
        eff_sense = zsense or self_hb_sense or "object"
        if self_hb_tag and zname == self_hb_tag and eff_sense == "object":
            if warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_hb_self", "Hitbox '{tag}' (Sense: Obj) cannot collide with itself — attach {kind}({tag}) to another object or switch Sense to Cursor / Click / Win", tag=zname, kind=kind))
            continue
        hb_key = f"hb_{layer_idx}_{ctx_name}_{hbi}"
        z_js = json.dumps(zname, ensure_ascii=False)
        s_js = json.dumps(zsense, ensure_ascii=False)
        k_js = json.dumps(hb_key, ensure_ascii=False)
        uses_th = _ast_uses_thread(body) or any(ch[0] in ("loop_block", "if_block", "spawn_block") for ch in body)

        out_lines.append("{")
        out_lines.append(
            f"    const _hb = root.evalHitboxTrigger({k_js}, {z_js}, {s_js}, {layer_idx}, "
            f"ox, oy, Math.max(14, rad * 0.5 * sc * sx), Math.max(14, rad * 0.5 * sc * sy), rot, {is_r_js});"
        )
        if kind in ("on_pass", "on_way"):
            ev_prop = "_hb.enter" if kind == "on_pass" else "_hb.exit"
            th_lines = _compile_thread_coroutine(body, f"{ctx_name}_{kind}{hbi}", warnings, layer_idx, custom_th_key=hb_key, spawn_defs=spawn_defs, layer_templates=layer_templates)
            out_lines.append(f"    if ({ev_prop}) {{")
            out_lines.append(f"        delete root._thStates[{k_js}];")
            out_lines.append(f"        root._hbActive[{k_js}] = true;")
            out_lines.append(f"        root.clearDoneHbSiblings({layer_idx}, {z_js}, {k_js});")
            out_lines.append("    }")
            out_lines.append(f"    if (root._hbActive[{k_js}]) {{")
            for tl in th_lines:
                out_lines.append("        " + tl)
            out_lines.append("    }")
        else:
            # on(name): активен всё время, пока объект в контакте с зоной
            if uses_th:
                th_lines = _compile_thread_coroutine(body, f"{ctx_name}_on{hbi}", warnings, layer_idx, custom_th_key=hb_key, spawn_defs=spawn_defs, layer_templates=layer_templates)
                out_lines.append("    if (_hb.isClick) {")
                out_lines.append(f"        if (_hb.enter) {{ delete root._thStates[{k_js}]; root._hbActive[{k_js}] = true; }}")
                out_lines.append("    } else if (_hb.now) {")
                out_lines.append(f"        if (!root._hbActive[{k_js}]) {{ delete root._thStates[{k_js}]; root._hbActive[{k_js}] = true; }}")
                out_lines.append(f"    }} else if (root._hbActive[{k_js}]) {{")
                out_lines.append(f"        delete root._thStates[{k_js}];")
                out_lines.append(f"        root._hbActive[{k_js}] = false;")
                out_lines.append("    }")
                out_lines.append(f"    if (root._hbActive[{k_js}]) {{")
                for tl in th_lines:
                    out_lines.append("        " + tl)
                out_lines.append("    }")
            else:
                direct_code = "\n".join(ch[1] + ";" for ch in body if ch[0] == "stmt")
                d_lines = _compile_trigger_lines(direct_code, f"{ctx_name}_on{hbi}", warnings, layer_idx=layer_idx, spawn_defs=spawn_defs, layer_templates=layer_templates)
                out_lines.append("    if (_hb.now) {")
                for dl in d_lines:
                    out_lines.append("        " + dl)
                out_lines.append("    }")
        out_lines.append("}")
    return out_lines


def _compile_hitbox_slot(
    raw_code: str,
    ctx_name: str,
    warnings: list[str] | None,
    layer_idx: int,
    is_round_hb: bool,
    self_hb_tag: str = "",
    self_hb_sense: str = "object",
    spawn_defs: list[dict] | None = None,
    layer_templates: dict[str, dict] | None = None,
) -> list[str]:
    if not raw_code or not str(raw_code).strip():
        return []
    ast_nodes = _parse_dsl_ast(str(raw_code), warnings, ctx_name)
    if not ast_nodes:
        return []
    hb_nodes = [nd for nd in ast_nodes if nd[0] == "hb_block"]
    if not hb_nodes:
        if warnings is not None:
            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_hb_usage", "Use on(name) { ... }, on_pass(name) { ... } or on_way(name) { ... }"))
        return []
    return _compile_hitbox_block_list(hb_nodes, ctx_name, warnings, layer_idx, is_round_hb, self_hb_tag, self_hb_sense, spawn_defs, layer_templates)


def _compile_trigger_lines(
    raw_code: str,
    ctx_name: str,
    warnings: list[str] | None = None,
    layer_idx: int = 0,
    time_sec: float = 0.0,
    time_every: bool = False,
    spawn_defs: list[dict] | None = None,
    layer_templates: dict[str, dict] | None = None,
    _ast_override: list[tuple] | None = None,
    _force_direct: bool = False,
) -> list[str]:
    if _ast_override is not None:
        ast_nodes = list(_ast_override)
    else:
        if not raw_code or not str(raw_code).strip():
            return []
        ast_nodes = _parse_dsl_ast(str(raw_code), warnings, ctx_name)
    if not ast_nodes:
        return []

    if not _force_direct and ctx_name in ("onTick", "onTime") and _ast_uses_thread(ast_nodes):
        prox_top = [nd for nd in ast_nodes if nd[0] == "prox_block"]
        core_top = [nd for nd in ast_nodes if nd[0] != "prox_block"]
        out_th = _compile_thread_coroutine(core_top, ctx_name, warnings, layer_idx, spawn_defs=spawn_defs, layer_templates=layer_templates) if core_top else []
        if prox_top:
            out_th.extend(_compile_trigger_lines(
                "", ctx_name, warnings, layer_idx=layer_idx,
                time_sec=time_sec, time_every=time_every,
                spawn_defs=spawn_defs, layer_templates=layer_templates,
                _ast_override=prox_top, _force_direct=True,
            ))
        return out_th

    work_items = [nd for nd in ast_nodes if nd[0] in ("stmt", "spawn_block", "prox_block", "if_block")]
    if not work_items:
        return []

    stages: list[tuple[float, list[str]]] = [(0.0, [])]
    tl_cur = 0.0
    last_anim_end = 0.0
    stmt_counter = 0

    def emit_line(js_line: str) -> None:
        stages[-1][1].append(js_line)

    def push_stage(new_t: float) -> None:
        nonlocal tl_cur
        tl_cur = max(tl_cur, new_t)
        if abs(tl_cur - stages[-1][0]) > 0.0001:
            stages.append((tl_cur, []))

    for _nd in work_items:
        stmt_counter += 1
        if _nd[0] == "spawn_block":
            _sid = _register_spawn_def(_nd[1], _nd[2], ctx_name, warnings, layer_idx, spawn_defs, layer_templates)
            if _sid:
                if ctx_name == "onClick":
                    emit_line(f'root.spawnObjFromLayer("{_sid}", {layer_idx}, root.clickX, root.clickY);')
                else:
                    emit_line(f'root.spawnObj("{_sid}", ox, oy, mixCol, Math.round(zLayer));')
            continue
        if _nd[0] == "prox_block":
            px_js = str(_nd[1])
            sub_lines = _compile_trigger_lines(
                "", ctx_name, warnings, layer_idx=layer_idx,
                spawn_defs=spawn_defs, layer_templates=layer_templates,
                _ast_override=_nd[2], _force_direct=True,
            )
            if sub_lines:
                emit_line("{")
                emit_line(f"    const p = {px_js};")
                for _sl in sub_lines:
                    emit_line("    " + _sl)
                emit_line("}")
            continue
        if _nd[0] == "if_block":
            cond_raw = str(_nd[1])
            cond_js = _compile_wait_cond(cond_raw)
            if cond_js is None:
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_if_cond", "Unsafe condition in if ({cond})", cond=cond_raw))
                continue
            sub_lines = _compile_trigger_lines(
                "", ctx_name, warnings, layer_idx=layer_idx,
                spawn_defs=spawn_defs, layer_templates=layer_templates,
                _ast_override=_nd[2], _force_direct=True,
            )
            if sub_lines:
                emit_line(f"if ({cond_js}) {{")
                for _sl in sub_lines:
                    emit_line("    " + _sl)
                emit_line("}")
            continue
        s = _nd[1]
        s_clean = s.strip()
        if s_clean in ("despawn", "despawn()"):
            if ctx_name != "onClick":
                emit_line("lifeTime = 0;")
            continue
        if re.match(r"^start_pos\s*\[", s_clean):
            for _spl in _compile_start_pos(s_clean, warnings, ctx_name, thread_mode=False):
                emit_line(_spl)
            continue
        m_asg = re.match(r"^(scale|scale_x|scale_y|scaleX|scaleY|alpha|rot|ox|oy|radius|hue|layer|zLayer|life_time|lifeTime)\s*(\+=|-=|\*=|=)\s*(.+)$", s)
        if m_asg:
            lhs = DSL_VAR_MAP[m_asg.group(1)]
            op = m_asg.group(2)
            rhs = _subst_mouse_iso_vars(m_asg.group(3).strip())
            if _safe_expr(rhs):
                if lhs == "zLayer":
                    if ctx_name == "onClick":
                        if op == "=":
                            emit_line(f'root._layerOv[{layer_idx}] = Math.round({rhs}); if (root._thStates["th_{layer_idx}_onTick"]) root._thStates["th_{layer_idx}_onTick"].zLayer = null;')
                        else:
                            emit_line(f'{{ let _cz = (root._hitBoxes[{layer_idx}] && root._hitBoxes[{layer_idx}].z !== undefined) ? root._hitBoxes[{layer_idx}].z : (root._layerOv[{layer_idx}] !== undefined ? root._layerOv[{layer_idx}] : 0); _cz {op} ({rhs}); root._layerOv[{layer_idx}] = Math.round(_cz); if (root._thStates["th_{layer_idx}_onTick"]) root._thStates["th_{layer_idx}_onTick"].zLayer = null; }}')
                    else:
                        if op == "=":
                            emit_line(f"zLayer = Math.round({rhs});")
                        else:
                            emit_line(f"zLayer {op} ({rhs}); zLayer = Math.round(zLayer);")
                else:
                    if lhs == "ox":
                        if op == "=": emit_line(f"ox = root._cx + ({rhs}) * root._u;")
                        elif op == "*=": emit_line(f"ox = root._cx + (ox - root._cx) * ({rhs});")
                        else: emit_line(f"ox {op} ({rhs}) * root._u;")
                    elif lhs == "oy":
                        if op == "=": emit_line(f"oy = root._cy + ({rhs}) * root._u * root._ySign;")
                        elif op == "*=": emit_line(f"oy = root._cy + (oy - root._cy) * ({rhs});")
                        else: emit_line(f"oy {op} ({rhs}) * root._u * root._ySign;")
                    elif lhs == "rad":
                        if op == "=": emit_line(f"rad = ({rhs}) * root._s;")
                        elif op == "*=": emit_line(f"rad *= ({rhs});")
                        else: emit_line(f"rad {op} ({rhs}) * root._s;")
                    else:
                        emit_line(f"{lhs} {op} ({rhs});")
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unsafe_expr", "Unsafe expression in '{stmt}'", stmt=s))
            continue

        m_call = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)$", s)
        if not m_call:
            if warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_syntax_err", "Syntax error in '{stmt}'", stmt=s))
            continue

        raw_fn = m_call.group(1)
        fn = _canon_fn(raw_fn)
        if fn == "spawn":
            sp_t = (args[0] if len(args) >= 1 else "").strip().strip('"').strip("'")
            if sp_t:
                _sid = _register_spawn_def(sp_t, [], ctx_name, warnings, layer_idx, spawn_defs, layer_templates)
                if _sid:
                    if ctx_name == "onClick":
                        emit_line(f'root.spawnObjFromLayer("{_sid}", {layer_idx}, root.clickX, root.clickY);')
                    else:
                        emit_line(f'root.spawnObj("{_sid}", ox, oy, mixCol, Math.round(zLayer));')
            continue

        args = [_subst_mouse_iso_vars(a) for a in _split_top_args(m_call.group(2))]

        if fn == "sleep_for":
            sec = _parse_wait_seconds(args)
            if sec is not None:
                push_stage(tl_cur + sec)
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_sleep_for", "sleep_for expects (number, s|ms|m), e.g. sleep_for(2, s);"))
            continue

        if fn == "wait_until":
            extra = _parse_wait_seconds(args) if (args and re.match(r"^[0-9]", args[0].strip())) else 0.0
            push_stage(max(tl_cur, last_anim_end) + (extra or 0.0))
            continue

        if fn == "play_sound":
            s_raw = args[0] if len(args) >= 1 else ""
            s_rel = _resolve_sound_arg(s_raw)
            vol_a = args[1] if len(args) >= 2 and args[1] else "0.75"
            def_cd = "60" if ctx_name == "onClick" else ("320" if ctx_name in ("onBeat", "onTick") else "220")
            cd_a = args[2] if len(args) >= 3 and args[2] else def_cd
            if s_rel and _safe_expr(vol_a) and _safe_expr(cd_a):
                last_anim_end = max(last_anim_end, tl_cur + _guess_sound_dur(s_rel))
                if ctx_name == "onClick":
                    emit_line(f"root.playSound({json.dumps(s_rel, ensure_ascii=False)}, ({vol_a}), ({cd_a}));")
                elif ctx_name == "onTime":
                    cue_key = f"t_{layer_idx}_{stmt_counter}"
                    emit_line(
                        f"root.playSoundCue({json.dumps(cue_key)}, {json.dumps(s_rel, ensure_ascii=False)}, "
                        f"({vol_a}), {tl_cur:.4f}, {'true' if time_every else 'false'}, {time_sec:.4f});"
                    )
                else:
                    emit_line(f"root.playSound({json.dumps(s_rel, ensure_ascii=False)}, ({vol_a}), ({cd_a}));")
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_play_sound", "play_sound expects (SoundName, vol = 0.75)"))
            continue

        if fn in ("print", "println"):
            val_raw = args[0] if len(args) >= 1 else '""'
            val_js = _compile_print_value(val_raw)
            if val_js is None:
                continue
            if fn == "println":
                val_js = f'({val_js} + "\\n")'
            font_part = ""
            if len(args) >= 2 and args[1].strip():
                font_part = f" fontFam = {json.dumps(_compile_font_arg(args[1]), ensure_ascii=False)};"
            emit_line(f"if (!_printed) {{ txt = {val_js}; _printed = true; }} else {{ txt += {val_js}; }}{font_part}")
            continue

        if fn == "follow_path":
            pts = _parse_points_arg(args[0] if len(args) >= 1 else "")
            if not pts:
                if warnings is not None:
                    warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_follow_path", "follow_path expects point array [[x1,y1],[x2,y2],...]"))
                continue
            spd_expr = args[1] if len(args) >= 2 and args[1] else "24"
            if not _safe_expr(spd_expr):
                continue
            mode_raw = (args[2] if len(args) >= 3 else "loop").strip().strip('"').strip("'")
            if mode_raw not in ("loop", "pingpong", "once"):
                mode_raw = "loop"
            pts_js = "[" + ", ".join(f"[{p[0]:.2f},{p[1]:.2f}]" for p in pts) + "]"
            emit_line(f'const _fp = root.samplePathDist(root.toScreenPts({pts_js}), t * ({spd_expr}) * root._u, "{mode_raw}"); ox = _fp[0]; oy = _fp[1];')
            continue

        if fn == "set_asset":
            a_rel = _sanitize_asset_rel(args[0] if len(args) >= 1 else "")
            if a_rel:
                emit_line(f"assetRel = {json.dumps(a_rel, ensure_ascii=False)};")
            continue
        if fn == "flip":
            fx_js = "true" if (args[0] if len(args) >= 1 else "true").strip().lower() in ("true", "1", "yes") else "false"
            fy_js = "true" if (args[1] if len(args) >= 2 else "false").strip().lower() in ("true", "1", "yes") else "false"
            emit_line(f"flipX = {fx_js}; flipY = {fy_js};")
            continue

        if fn == "cava_gain":
            g_a = args[0] if len(args) >= 1 and args[0] else "1.5"
            if _safe_expr(g_a): emit_line(f"cavaGainMul = Math.max(0.1, ({g_a}));")
            continue
        if fn == "cava_spin":
            sp_a = args[0] if len(args) >= 1 and args[0] else "0.6"
            if _safe_expr(sp_a): emit_line(f"cavaSpinAdd += ({sp_a});")
            continue
        if fn == "cava_mode":
            md_a = (args[0] if len(args) >= 1 else "bars").strip().strip('"').strip("'")
            if md_a in ("bars", "mirror", "led", "peaks", "wave", "radial"): emit_line(f'cavaModeOv = "{md_a}";')
            continue
        if fn == "part_speed":
            ps_a = args[0] if len(args) >= 1 and args[0] else "1.6"
            if _safe_expr(ps_a): emit_line(f"partSpeedMul = Math.max(0.05, ({ps_a}));")
            continue
        if fn == "part_wind":
            pw_a = args[0] if len(args) >= 1 and args[0] else "160"
            if _safe_expr(pw_a): emit_line(f"partWindAdd += ({pw_a});")
            continue
        if fn == "part_gravity":
            pg_a = args[0] if len(args) >= 1 and args[0] else "22"
            if _safe_expr(pg_a): emit_line(f"partGravAdd += ({pg_a});")
            continue

        if fn == "set_scale":
            sx_a = args[0] if len(args) >= 1 and args[0] else "1.0"
            sy_a = args[1] if len(args) >= 2 and args[1] else sx_a
            if _safe_expr(sx_a) and _safe_expr(sy_a): emit_line(f"sx = Math.max(0.05, ({sx_a})); sy = Math.max(0.05, ({sy_a}));")
            continue
        if fn == "set_layer":
            z_a = args[0] if len(args) >= 1 and args[0] else "0"
            if _safe_expr(z_a):
                if ctx_name == "onClick":
                    emit_line(f'root._layerOv[{layer_idx}] = Math.round({z_a}); if (root._thStates["th_{layer_idx}_onTick"]) root._thStates["th_{layer_idx}_onTick"].zLayer = null;')
                else:
                    emit_line(f"zLayer = Math.round({z_a});")
            continue
        if fn == "set_size":
            sz_a = args[0] if len(args) >= 1 and args[0] else "180"
            if _safe_expr(sz_a): emit_line(f"rad = Math.max(16, ({sz_a})) * root._s;")
            continue
        if fn == "move":
            dx_a = args[0] if len(args) >= 1 and args[0] else "0"
            dy_a = args[1] if len(args) >= 2 and args[1] else "0"
            if _safe_expr(dx_a) and _safe_expr(dy_a): emit_line(f"ox += ({dx_a}) * root._u; oy += ({dy_a}) * root._u * root._ySign;")
            continue
        if fn == "move_to":
            nx_a = args[0] if len(args) >= 1 and args[0] else "0"
            ny_a = args[1] if len(args) >= 2 and args[1] else "0"
            if _safe_expr(nx_a) and _safe_expr(ny_a): emit_line(f"ox = root._cx + ({nx_a}) * root._u; oy = root._cy + ({ny_a}) * root._u * root._ySign;")
            continue
        if fn == "set_color":
            col_raw = (args[0] if len(args) >= 1 else "#ffffff").strip().strip('"').strip("'")
            if re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", col_raw): emit_line(f'mixCol = Qt.color("{col_raw}"); mixAmt = 1.0;')
            continue
        if fn == "color_mix":
            col_raw = (args[0] if len(args) >= 1 else "#ffffff").strip().strip('"').strip("'")
            amt_a = args[1] if len(args) >= 2 and args[1] else "0.5"
            if re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", col_raw) and _safe_expr(amt_a):
                emit_line(f'mixCol = Qt.color("{col_raw}"); mixAmt = Math.max(0, Math.min(1, ({amt_a})));')
            continue
        if fn == "hue_shift":
            h_a = args[0] if len(args) >= 1 and args[0] else "0.2"
            if _safe_expr(h_a): emit_line(f"hueOff += ({h_a});")
            continue
        if fn == "attract":
            a0 = args[0] if len(args) >= 1 and args[0] else "0.18"
            if _safe_expr(a0): emit_line(f"ox += (root.cursorX - ox) * ({a0}); oy += (root.cursorY - oy) * ({a0});")
            continue
        if fn == "repel":
            rad_a = args[0] if len(args) >= 1 and args[0] else "22"
            str_a = args[1] if len(args) >= 2 and args[1] else "8"
            if _safe_expr(rad_a) and _safe_expr(str_a):
                emit_line(f"const _dx = ox - root.cursorX, _dy = oy - root.cursorY, _d = Math.hypot(_dx, _dy); if (_d > 1 && _d < ({rad_a})) {{ const _k = (1 - _d / ({rad_a})) * ({str_a}); ox += (_dx / _d) * _k; oy += (_dy / _d) * _k; }}")
            continue
        if fn == "proximity":
            rad_a = args[0] if len(args) >= 1 and args[0] else "25"
            bst_a = args[1] if len(args) >= 2 and args[1] else "1.0"
            min_a = args[2] if len(args) >= 3 and args[2] else "0.0"
            if _safe_expr(rad_a) and _safe_expr(bst_a) and _safe_expr(min_a):
                emit_line(
                    f'if (root.cursorActive && root.inputMode !== "off") {{ '
                    f'const _pd = Math.hypot(root.cursorX - ox, root.cursorY - oy); '
                    f'al = Math.max(({min_a}), Math.min(1.0, ({bst_a}) - _pd / Math.max(1.0, ({rad_a}) * root._u))); '
                    f'}} else {{ al = Math.max(0.0, Math.min(1.0, ({min_a}))); }}'
                )
            continue
        if fn == "orbit":
            rad_a = args[0] if len(args) >= 1 and args[0] else "10"
            spd_a = args[1] if len(args) >= 2 and args[1] else "1.2"
            if _safe_expr(rad_a) and _safe_expr(spd_a): emit_line(f"ox += Math.cos(t * ({spd_a})) * ({rad_a}) * root._u; oy += Math.sin(t * ({spd_a})) * ({rad_a}) * root._u * root._ySign;")
            continue
        if fn == "float_y":
            amp_a = args[0] if len(args) >= 1 and args[0] else "3"
            spd_a = args[1] if len(args) >= 2 and args[1] else "1.6"
            if _safe_expr(amp_a) and _safe_expr(spd_a): emit_line(f"oy += Math.sin(t * ({spd_a})) * ({amp_a}) * root._u * root._ySign;")
            continue
        if fn == "float_x":
            amp_a = args[0] if len(args) >= 1 and args[0] else "3"
            spd_a = args[1] if len(args) >= 2 and args[1] else "1.6"
            if _safe_expr(amp_a) and _safe_expr(spd_a): emit_line(f"ox += Math.cos(t * ({spd_a})) * ({amp_a}) * root._u;")
            continue
        if fn == "wobble":
            amp_a = args[0] if len(args) >= 1 and args[0] else "2"
            spd_a = args[1] if len(args) >= 2 and args[1] else "2.2"
            if _safe_expr(amp_a) and _safe_expr(spd_a): emit_line(f"ox += Math.sin(t * ({spd_a})) * ({amp_a}) * root._u; oy += Math.cos(t * ({spd_a}) * 1.3) * ({amp_a}) * root._u * root._ySign;")
            continue
        if fn == "breathe":
            amp_a = args[0] if len(args) >= 1 and args[0] else "0.18"
            spd_a = args[1] if len(args) >= 2 and args[1] else "2.0"
            if _safe_expr(amp_a) and _safe_expr(spd_a): emit_line(f"sc += Math.sin(t * ({spd_a})) * ({amp_a});")
            continue
        if fn == "shake":
            amp_a = args[0] if len(args) >= 1 and args[0] else "1.5"
            if _safe_expr(amp_a): emit_line(f"ox += Math.sin(t * 47.0) * ({amp_a}) * Math.max(0.25, bass); oy += Math.cos(t * 53.0) * ({amp_a}) * Math.max(0.25, bass);")
            continue
        if fn == "spin":
            spd_a = args[0] if len(args) >= 1 and args[0] else "1.2"
            if _safe_expr(spd_a): emit_line(f"rot += t * ({spd_a});")
            continue
        if fn == "pulse":
            amp_a = args[0] if len(args) >= 1 and args[0] else "0.45"
            if _safe_expr(amp_a): emit_line(f"sc += bass * ({amp_a});")
            continue
        if fn == "flicker":
            amp_a = args[0] if len(args) >= 1 and args[0] else "0.35"
            if _safe_expr(amp_a): emit_line(f"al = Math.max(0.08, Math.min(1.0, al * (1.0 - ({amp_a}) * (0.5 + 0.5 * Math.sin(t * 19.0)))));")
            continue
        if fn == "parallax":
            a0 = args[0] if len(args) >= 1 and args[0] else "6"
            if _safe_expr(a0): emit_line(f"ox -= root.worldX * ({a0}) * root._u; oy -= root.worldY * ({a0}) * 0.72 * root._u;")
            continue
        if fn == "orbit_window":
            pad_a = args[0] if len(args) >= 1 and args[0] else "5"
            spd_a = args[1] if len(args) >= 2 and args[1] else "0.8"
            if _safe_expr(pad_a) and _safe_expr(spd_a):
                emit_line(f"if (root.winRects && root.winRects.length > 0) {{ const _w = root.winRects[0]; ox = _w.x + _w.w * 0.5 + Math.cos(t * ({spd_a})) * (_w.w * 0.5 + ({pad_a}) * root._u); oy = _w.y + _w.h * 0.5 + Math.sin(t * ({spd_a})) * (_w.h * 0.5 + ({pad_a}) * root._u); }}")
            continue
        if fn == "avoid_window":
            pad_a = args[0] if len(args) >= 1 and args[0] else "6"
            if _safe_expr(pad_a):
                emit_line(f"if (root.winRects && root.winRects.length > 0) {{ const _w = root.winRects[0]; if (ox > _w.x - ({pad_a}) && ox < _w.x + _w.w + ({pad_a}) && oy > _w.y - ({pad_a}) && oy < _w.y + _w.h + ({pad_a})) {{ oy = Math.max(40, _w.y - ({pad_a})); }} }}")
            continue
        if fn == "ripple":
            if ctx_name == "onClick":
                p0 = args[0] if len(args) >= 1 and args[0] else "1.0"
                if _safe_expr(p0):
                    emit_line(f"root.spawnRipple(_cx, _cy, ({p0}), _cb);")
                    last_anim_end = max(last_anim_end, tl_cur + 0.85)
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_click_only", "{name}() works only in onClick / onHitbox", name="ripple"))
            continue
        if fn == "burst":
            if ctx_name == "onClick":
                c0 = args[0] if len(args) >= 1 and args[0] else "12"
                if _safe_expr(c0):
                    emit_line(f"root.spawnBurst(_cx, _cy, ({c0}));")
                    last_anim_end = max(last_anim_end, tl_cur + 0.70)
            elif warnings is not None:
                warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_click_only", "{name}() works only in onClick / onHitbox", name="burst"))
            continue

        if warnings is not None:
            warnings.append(f"{ctx_name}: " + _i18n_tr("studio_dsl_unknown_fn", "Unknown function '{name}()' — open API tab", name=raw_fn))

    if ctx_name == "onClick":
        out_click: list[str] = []
        if any(st_lines for _, st_lines in stages):
            out_click.append("const _cx = root.clickX, _cy = root.clickY, _cb = root.clickButton;")
            for off, st_lines in stages:
                if not st_lines:
                    continue
                if off <= 0.0001:
                    out_click.extend(st_lines)
                else:
                    body = " ".join(st_lines)
                    out_click.append(f"root.scheduleTask({off:.4f}, function() {{ {body} }});")
        return out_click

    return stages[0][1]

def _blank_canvas_qml(title: str) -> str:
    safe_title = str(title or "Untitled Canvas").replace("\n", " ").strip()
    return f"""// @title: {safe_title}
// Blank Sonara Canvas (CANVAS_API v1.1)
import QtQuick

Item {{
    id: root
    anchors.fill: parent

    property var bars: []
    property color accent: "#d8a6ff"
    property color bg: "#0e1018"
    property real cursorX: 0
    property real cursorY: 0
    property bool cursorActive: false
    property real clickX: 0
    property real clickY: 0
    property int clickButton: 0
    property int clickSeq: 0
    property string inputMode: "clicks"
    property var winRects: []
    property real worldX: 0
    property real worldY: 0
    property string activeWin: ""
    property string profileName: "chroma-stack"
    property bool paused: false
    property var cfg: ({{}})
    property real t: 0

    Rectangle {{
        anchors.fill: parent
        color: root.bg
    }}
}}
"""

def _build_cava_draw_lines(idx: int, obj: dict[str, Any]) -> list[str]:
    mode = str(obj.get("cavaMode") or "bars")
    if mode not in ("bars", "mirror", "led", "peaks", "wave", "radial"):
        mode = "bars"
    cnt = max(2, min(256, int(obj.get("cavaCount", 32))))
    gain = max(0.05, min(50.0, float(obj.get("cavaGain", 1.20))))
    smooth = max(0.0, min(0.99, float(obj.get("cavaSmooth", 0.68))))
    gap = max(0.0, min(0.95, float(obj.get("cavaGap", 0.28))))
    band = str(obj.get("cavaBand") or "full")
    if band not in ("full", "bass", "mid", "high"):
        band = "full"
    sym = str(obj.get("cavaSym") or "center")
    if sym not in ("lr", "center", "rl"):
        sym = "center"
    cmode = str(obj.get("cavaColorMode") or "grad")
    if cmode not in ("solid", "grad", "rainbow", "reactive"):
        cmode = "grad"
    spin_spd = max(-50.0, min(50.0, float(obj.get("cavaSpin", 0.0))))
    arc_deg = max(10.0, min(360.0, float(obj.get("cavaArc", 360.0))))
    rdir = str(obj.get("cavaDir") or "out")
    if rdir not in ("out", "in", "both"):
        rdir = "out"
    glow_on = bool(obj.get("cavaGlow", True))
    min_h = max(0.0, min(0.25, float(obj.get("cavaMinH", 0.04))))

    b0, b1 = 0.0, 1.0
    if band == "bass":
        b0, b1 = 0.0, 0.26
    elif band == "mid":
        b0, b1 = 0.22, 0.66
    elif band == "high":
        b0, b1 = 0.58, 1.0

    return [
        f'                const _cm = cavaModeOv || "{mode}";',
        f"                const _cnt = {cnt};",
        f"                const _gain = {gain:.3f} * cavaGainMul;",
        f"                const _sm = {smooth:.3f};",
        f"                const _gap = {gap:.3f};",
        f'                const _sym = "{sym}";',
        f'                const _cstyle = "{cmode}";',
        f"                const _spin = ({spin_spd:.3f}) + cavaSpinAdd;",
        f"                const _arcRad = ({arc_deg:.1f}) * 0.017453292519943295;",
        f'                const _rdir = "{rdir}";',
        f"                const _glow = {'true' if glow_on else 'false'};",
        f"                const _minH = {min_h:.3f};",
        f"                const _st = root.stepCavaState({idx}, _cnt, {b0:.3f}, {b1:.3f}, _sym, _gain, _sm, _minH);",
        "                const _vals = _st.vals;",
        "                const _peaks = _st.peaks;",
        "                const _bw = Math.max(32, rad * sx * sc);",
        "                const _bh = Math.max(24, rad * sy * sc);",
        "                function _barColor(bi, v, alphaScale) {",
        "                    const frac = _cnt > 1 ? (bi / (_cnt - 1)) : 0;",
        '                    if (_cstyle === "rainbow") {',
        "                        const _hh = ((frac + hueOff + t * 0.06) % 1 + 1) % 1;",
        "                        const _cc = Qt.hsla(_hh, 0.85, 0.58, 1.0);",
        "                        return Qt.rgba(_cc.r, _cc.g, _cc.b, Math.min(1, al * alphaScale));",
        '                    } else if (_cstyle === "reactive") {',
        "                        const _hh = ((col.hslHue + v * 0.24) % 1 + 1) % 1;",
        "                        const _cc = Qt.hsla(_hh, Math.max(0.55, col.hslSaturation), Math.min(0.82, 0.44 + v * 0.34), 1.0);",
        "                        return Qt.rgba(_cc.r, _cc.g, _cc.b, Math.min(1, al * alphaScale * (0.45 + v * 0.55)));",
        "                    }",
        "                    return Qt.rgba(col.r, col.g, col.b, Math.min(1, al * alphaScale));",
        "                }",
        "                ctx.save();",
        "                ctx.translate(ox, oy);",
        "                if (rot !== 0) ctx.rotate(rot);",
        '                if (_cm === "radial") {',
        "                    if (sx !== 1.0 || sy !== 1.0) ctx.scale(sx, sy);",
        "                    const _rad = Math.max(18, rad * sc * 0.34);",
        "                    const _maxLen = Math.max(24, rad * sc * 0.54);",
        "                    const _startA = -Math.PI * 0.5 - _arcRad * 0.5 + t * _spin;",
        "                    const _closed = (_arcRad >= 6.26);",
        "                    const _bwPx = Math.max(2.0, ((_arcRad * _rad) / _cnt) * (1.0 - _gap));",
        "                    for (let bi = 0; bi < _cnt; bi++) {",
        "                        const _u = _closed ? (bi / _cnt) : (_cnt > 1 ? (bi / (_cnt - 1)) : 0.5);",
        "                        const _a = _startA + _u * _arcRad;",
        "                        const _v = _vals[bi];",
        "                        const _len = Math.max(3, _v * _maxLen);",
        '                        const _r0 = _rdir === "in" ? Math.max(4, _rad - _len) : (_rdir === "both" ? Math.max(4, _rad - _len * 0.42) : _rad);',
        '                        const _r1 = _rdir === "in" ? _rad : (_rdir === "both" ? (_rad + _len * 0.68) : (_rad + _len));',
        "                        const _ca = Math.cos(_a), _sa = Math.sin(_a);",
        "                        if (_glow && _v > 0.12) {",
        "                            ctx.beginPath(); ctx.moveTo(_ca * _r0, _sa * _r0); ctx.lineTo(_ca * _r1, _sa * _r1);",
        '                            ctx.lineWidth = _bwPx * 2.2; ctx.lineCap = "round";',
        "                            ctx.strokeStyle = _barColor(bi, _v, 0.22); ctx.stroke();",
        "                        }",
        "                        ctx.beginPath(); ctx.moveTo(_ca * _r0, _sa * _r0); ctx.lineTo(_ca * _r1, _sa * _r1);",
        '                        ctx.lineWidth = _bwPx; ctx.lineCap = "round";',
        "                        ctx.strokeStyle = _barColor(bi, _v, 0.96); ctx.stroke();",
        "                    }",
        '                } else if (_cm === "wave") {',
        "                    const _x0 = -_bw * 0.5, _yBot = _bh * 0.5;",
        "                    const _ptsX = new Array(_cnt), _ptsY = new Array(_cnt);",
        "                    for (let bi = 0; bi < _cnt; bi++) {",
        "                        _ptsX[bi] = _x0 + (_cnt > 1 ? (bi / (_cnt - 1)) * _bw : _bw * 0.5);",
        "                        _ptsY[bi] = _yBot - _vals[bi] * _bh;",
        "                    }",
        "                    ctx.beginPath();",
        "                    ctx.moveTo(_ptsX[0], _ptsY[0]);",
        "                    for (let bi = 0; bi < _cnt - 1; bi++) {",
        "                        const _mx = (_ptsX[bi] + _ptsX[bi + 1]) * 0.5;",
        "                        const _my = (_ptsY[bi] + _ptsY[bi + 1]) * 0.5;",
        "                        ctx.quadraticCurveTo(_ptsX[bi], _ptsY[bi], _mx, _my);",
        "                    }",
        "                    ctx.lineTo(_ptsX[_cnt - 1], _ptsY[_cnt - 1]);",
        "                    ctx.save();",
        "                    ctx.lineTo(_ptsX[_cnt - 1], _yBot); ctx.lineTo(_ptsX[0], _yBot); ctx.closePath();",
        "                    const _wg = ctx.createLinearGradient(0, -_bh * 0.5, 0, _yBot);",
        "                    _wg.addColorStop(0.0, Qt.rgba(col.r, col.g, col.b, Math.min(0.62, al * 0.58)));",
        "                    _wg.addColorStop(1.0, Qt.rgba(col.r, col.g, col.b, 0.02));",
        "                    ctx.fillStyle = _wg; ctx.fill();",
        "                    ctx.restore();",
        "                    ctx.beginPath(); ctx.moveTo(_ptsX[0], _ptsY[0]);",
        "                    for (let bi = 0; bi < _cnt - 1; bi++) {",
        "                        ctx.quadraticCurveTo(_ptsX[bi], _ptsY[bi], (_ptsX[bi] + _ptsX[bi + 1]) * 0.5, (_ptsY[bi] + _ptsY[bi + 1]) * 0.5);",
        "                    }",
        "                    ctx.lineTo(_ptsX[_cnt - 1], _ptsY[_cnt - 1]);",
        '                    ctx.lineJoin = "round"; ctx.lineCap = "round";',
        "                    if (_glow) { ctx.lineWidth = 8.0; ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.24); ctx.stroke(); }",
        "                    ctx.lineWidth = 3.0; ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke();",
        "                } else {",
        "                    const _step = _bw / _cnt;",
        "                    const _barW = Math.max(2.0, _step * (1.0 - _gap));",
        "                    const _xOff = -_bw * 0.5 + (_step - _barW) * 0.5;",
        "                    const _yBot = _bh * 0.5;",
        "                    let _gradFill = null;",
        '                    if (_cstyle === "grad") {',
        "                        const _h2 = ((col.hslHue + 0.14) % 1 + 1) % 1;",
        "                        const _cTop = Qt.hsla(_h2, Math.min(1.0, col.hslSaturation + 0.12), Math.min(0.84, col.hslLightness + 0.18), 1.0);",
        "                        _gradFill = ctx.createLinearGradient(0, -_bh * 0.5, 0, _yBot);",
        "                        _gradFill.addColorStop(0.0, Qt.rgba(_cTop.r, _cTop.g, _cTop.b, Math.min(1, al)));",
        '                        if (_cm === "mirror") {',
        "                            _gradFill.addColorStop(0.5, Qt.rgba(col.r, col.g, col.b, Math.min(1, al * 0.92)));",
        "                            _gradFill.addColorStop(1.0, Qt.rgba(_cTop.r, _cTop.g, _cTop.b, Math.min(1, al)));",
        "                        } else {",
        "                            _gradFill.addColorStop(1.0, Qt.rgba(col.r, col.g, col.b, Math.min(1, al * 0.65)));",
        "                        }",
        "                    }",
        "                    for (let bi = 0; bi < _cnt; bi++) {",
        "                        const _v = _vals[bi];",
        "                        const _bx = _xOff + bi * _step;",
        '                        const _fillCol = (_cstyle === "grad" && _gradFill) ? _gradFill : _barColor(bi, _v, 0.95);',
        '                        if (_cm === "led") {',
        "                            const _segs = Math.max(6, Math.min(20, Math.round(_bh / 11)));",
        "                            const _segH = _bh / _segs;",
        "                            const _lit = Math.max(1, Math.round(_v * _segs));",
        "                            for (let si = 0; si < _lit; si++) {",
        "                                const _sy = _yBot - (si + 1) * _segH + 1.2;",
        "                                const _sh = Math.max(2.0, _segH - 2.6);",
        '                                ctx.fillStyle = (_cstyle === "grad" && _gradFill) ? _gradFill : _barColor(bi, (si + 1) / _segs, 0.95);',
        "                                ctx.fillRect(_bx, _sy, _barW, _sh);",
        "                            }",
        "                            const _pkSeg = Math.min(_segs - 1, Math.floor(_peaks[bi] * _segs));",
        "                            const _pkY = _yBot - (_pkSeg + 1) * _segH + 1.2;",
        "                            ctx.fillStyle = Qt.rgba(1, 1, 1, Math.min(1, al * 0.92));",
        "                            ctx.fillRect(_bx, _pkY, _barW, Math.max(2.2, _segH * 0.52));",
        '                        } else if (_cm === "mirror") {',
        "                            const _hh = Math.max(4, _v * _bh);",
        "                            const _by = -_hh * 0.5;",
        "                            if (_glow && _v > 0.14) {",
        "                                ctx.fillStyle = _barColor(bi, _v, 0.22);",
        "                                ctx.fillRect(_bx - 2, _by - 3, _barW + 4, _hh + 6);",
        "                            }",
        "                            ctx.fillStyle = _fillCol;",
        "                            ctx.fillRect(_bx, _by, _barW, _hh);",
        "                        } else {",
        "                            const _hh = Math.max(3, _v * _bh);",
        "                            const _by = _yBot - _hh;",
        "                            if (_glow && _v > 0.14) {",
        "                                ctx.fillStyle = _barColor(bi, _v, 0.22);",
        "                                ctx.fillRect(_bx - 2, _by - 3, _barW + 4, _hh + 3);",
        "                            }",
        "                            ctx.fillStyle = _fillCol;",
        "                            ctx.fillRect(_bx, _by, _barW, _hh);",
        '                            if (_cm === "peaks") {',
        "                                const _py = _yBot - Math.max(4, _peaks[bi] * _bh);",
        "                                ctx.fillStyle = Qt.rgba(1, 1, 1, Math.min(1, al * 0.95));",
        "                                ctx.fillRect(_bx, _py - 3.5, _barW, 3.2);",
        "                            }",
        "                        }",
        "                    }",
        "                }",
        "                ctx.restore();",
    ]


def _build_particles_draw_lines(idx: int, obj: dict[str, Any]) -> list[str]:
    emitter = str(obj.get("partEmitter") or "box")
    if emitter not in ("box", "point", "ring", "screen"):
        emitter = "box"
    shape = str(obj.get("partShape") or "glow")
    if shape not in ("dot", "glow", "streak", "star", "ring"):
        shape = "glow"
    cnt = max(1, min(1000, int(obj.get("partCount", 65))))
    speed = max(5.0, min(1200.0, float(obj.get("partSpeed", 70.0))))
    dir_deg = float(obj.get("partDir", 270.0)) % 360.0
    spread_deg = max(0.0, min(360.0, float(obj.get("partSpread", 360.0))))
    grav = max(-600.0, min(1200.0, float(obj.get("partGravity", -12.0))))
    wind = max(-600.0, min(600.0, float(obj.get("partWind", 0.0))))
    life = max(0.3, min(12.0, float(obj.get("partLife", 4.2))))
    psz = max(1.5, min(28.0, float(obj.get("partSize", 7.0))))
    cmode = str(obj.get("partColorMode") or "hue")
    if cmode not in ("solid", "hue", "rainbow", "fade"):
        cmode = "hue"
    win_bounce = bool(obj.get("partWinBounce", True))
    audio_boost = max(0.0, min(2.5, float(obj.get("partAudioReact", 0.55))))
    cur_mode_str = str(obj.get("partCursorMode") or "repel")
    cur_mode = 1 if cur_mode_str == "repel" else (2 if cur_mode_str == "attract" else 0)

    return [
        f"                const _pbw = Math.max(24, rad * sx * sc);",
        f"                const _pbh = Math.max(24, rad * sy * sc);",
        f"                const _pSpd = ({speed:.1f}) * root._s * partSpeedMul * (1.0 + bass * ({audio_boost:.2f}));",
        f"                const _pDir = ({dir_deg:.1f}) * 0.017453292519943295 + rot;",
        f"                const _pSpr = ({spread_deg:.1f}) * 0.017453292519943295;",
        f"                const _pGrav = (({grav:.1f}) + partGravAdd) * root._s;",
        f"                const _pWind = (({wind:.1f}) + partWindAdd) * root._s;",
        f'                const _pool = root.stepParticleState({idx}, ox, oy, _pbw, _pbh, "{emitter}", {cnt}, _pSpd, _pSpr, _pDir, _pGrav, _pWind, {life:.2f}, ({psz:.2f}) * root._s, {"true" if win_bounce else "false"}, {cur_mode});',
        f'                const _psh = "{shape}";',
        f'                const _pcm = "{cmode}";',
        f"                const _pSzBoost = 1.0 + bass * ({audio_boost:.2f}) * 0.45;",
        "                ctx.save();",
        "                for (let pi = 0; pi < _pool.length; pi++) {",
        "                    const _p = _pool[pi];",
        "                    const _prog = Math.max(0, Math.min(1, _p.age / Math.max(0.05, _p.life)));",
        "                    const _fade = _prog < 0.12 ? (_prog / 0.12) : (_prog > 0.72 ? (1.0 - (_prog - 0.72) / 0.28) : 1.0);",
        "                    const _pa = Math.max(0, Math.min(1, al * _fade));",
        "                    if (_pa <= 0.015) continue;",
        "                    const _pr = Math.max(1.0, _p.sz * _pSzBoost);",
        "                    let _pc = col;",
        '                    if (_pcm === "hue") {',
        "                        const _hh = ((col.hslHue + (_p.seed - 0.5) * 0.18) % 1 + 1) % 1;",
        "                        _pc = Qt.hsla(_hh, Math.max(0.45, col.hslSaturation), Math.max(0.45, Math.min(0.82, col.hslLightness + (_p.seed - 0.5) * 0.12)), 1.0);",
        '                    } else if (_pcm === "rainbow") {',
        "                        const _hh = ((_p.seed + hueOff + t * 0.08) % 1 + 1) % 1;",
        "                        _pc = Qt.hsla(_hh, 0.85, 0.62, 1.0);",
        '                    } else if (_pcm === "fade") {',
        "                        const _w = Math.max(0, 1.0 - _prog * 1.45);",
        "                        _pc = Qt.rgba(col.r + (1.0 - col.r) * _w, col.g + (1.0 - col.g) * _w, col.b + (1.0 - col.b) * _w, 1.0);",
        "                    }",
        '                    if (_psh === "glow") {',
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr * 2.2, 0, Math.PI * 2);",
        "                        ctx.fillStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa * 0.20); ctx.fill();",
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr * 1.1, 0, Math.PI * 2);",
        "                        ctx.fillStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa * 0.55); ctx.fill();",
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr * 0.48, 0, Math.PI * 2);",
        "                        ctx.fillStyle = Qt.rgba(1, 1, 1, _pa * 0.88); ctx.fill();",
        '                    } else if (_psh === "streak") {',
        "                        const _tail = 0.036 + _pr * 0.004;",
        "                        const _tx = _p.x - _p.vx * _tail;",
        "                        const _ty = _p.y - _p.vy * _tail;",
        "                        ctx.beginPath(); ctx.moveTo(_p.x, _p.y); ctx.lineTo(_tx, _ty);",
        '                        ctx.lineWidth = Math.max(1.2, _pr * 0.62); ctx.lineCap = "round";',
        "                        ctx.strokeStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa); ctx.stroke();",
        '                    } else if (_psh === "star") {',
        "                        const _sr = _pr * 1.45;",
        "                        ctx.beginPath();",
        "                        ctx.moveTo(_p.x - _sr, _p.y); ctx.lineTo(_p.x + _sr, _p.y);",
        "                        ctx.moveTo(_p.x, _p.y - _sr); ctx.lineTo(_p.x, _p.y + _sr);",
        '                        ctx.lineWidth = Math.max(1.2, _pr * 0.34); ctx.lineCap = "round";',
        "                        ctx.strokeStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa); ctx.stroke();",
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr * 0.42, 0, Math.PI * 2);",
        "                        ctx.fillStyle = Qt.rgba(1, 1, 1, _pa * 0.92); ctx.fill();",
        '                    } else if (_psh === "ring") {',
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr * 1.15, 0, Math.PI * 2);",
        "                        ctx.lineWidth = Math.max(1.2, _pr * 0.28);",
        "                        ctx.strokeStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa); ctx.stroke();",
        "                    } else {",
        "                        ctx.beginPath(); ctx.arc(_p.x, _p.y, _pr, 0, Math.PI * 2);",
        "                        ctx.fillStyle = Qt.rgba(_pc.r, _pc.g, _pc.b, _pa); ctx.fill();",
        "                    }",
        "                }",
        "                ctx.restore();",
    ]


IMAGE_ASSET_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".svg", ".gif", ".avif"}
AUDIO_ASSET_EXTS = {".wav", ".ogg", ".mp3", ".flac"}


def _sanitize_asset_rel(raw: str) -> str:
    s = str(raw or "").strip().strip('"').strip("'").replace("\\", "/")
    if not s:
        return ""
    if s.startswith("assets/"):
        s = s[7:]
    base = Path(s).name
    if not base or base in (".", "..") or "/" in base:
        return ""
    return f"assets/{base}"


def _list_canvas_assets(cid: str) -> list[dict[str, Any]]:
    assets_dir = CANVAS_DIR / cid / "assets"
    if not assets_dir.is_dir():
        return []
    items: list[dict[str, Any]] = []
    for p in sorted(assets_dir.iterdir(), key=lambda x: x.name.lower()):
        if not p.is_file() or p.name.startswith("."):
            continue
        ext = p.suffix.lower()
        if ext in IMAGE_ASSET_EXTS:
            kind = "gif" if ext == ".gif" else "image"
        elif ext in AUDIO_ASSET_EXTS:
            kind = "audio"
        else:
            continue
        try:
            sz_kb = round(p.stat().st_size / 1024.0, 1)
        except Exception:
            sz_kb = 0.0
        items.append({
            "name": p.name,
            "alias": _sound_display_alias(p.name) if kind == "audio" else p.stem,
            "rel": f"assets/{p.name}",
            "kind": kind,
            "path": str(p),
            "url": p.as_uri(),
            "sizeKB": sz_kb,
        })
    return items


def _import_asset_file(cid: str, src_path_str: str) -> dict[str, Any]:
    src = Path(os.path.expanduser(str(src_path_str or "").strip())).resolve()
    if not src.is_file():
        return {"ok": False, "error": f"File not found: {src}"}
    ext = src.suffix.lower()
    if ext not in IMAGE_ASSET_EXTS and ext not in AUDIO_ASSET_EXTS:
        return {"ok": False, "error": f"Unsupported file type: {ext} (use PNG, WebP, SVG, GIF, JPG, WAV, OGG, MP3)"}
    assets_dir = CANVAS_DIR / cid / "assets"
    assets_dir.mkdir(parents=True, exist_ok=True)
    stem = re.sub(r"[^0-9A-Za-zА-Яа-яЁёІіЇїЄє._-]", "_", src.stem).strip("._") or "asset"
    dest = assets_dir / f"{stem}{ext}"
    if dest.exists() and dest.resolve() != src:
        idx = 2
        while (assets_dir / f"{stem}_{idx}{ext}").exists():
            idx += 1
        dest = assets_dir / f"{stem}_{idx}{ext}"
    if dest.resolve() != src:
        shutil.copy2(src, dest)
    assets = _list_canvas_assets(cid)
    imported = next((a for a in assets if a["name"] == dest.name), None)
    return {"ok": True, "imported": imported, "assets": assets}


def cmd_assets_list(cid: str) -> None:
    emit({"ok": True, "assets": _list_canvas_assets(cid)})


def cmd_asset_pick(cid: str) -> None:
    try:
        picked = ""
        start_dir = str(HOME / "Pictures") if (HOME / "Pictures").is_dir() else str(HOME)
        if shutil.which("zenity"):
            r = subprocess.run(
                [
                    "zenity", "--file-selection",
                    "--title=Import Asset into Sonara Studio",
                    f"--filename={start_dir}/",
                    "--file-filter=Images & GIF | *.png *.webp *.svg *.gif *.jpg *.jpeg *.avif",
                    "--file-filter=All files | *",
                ],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        elif shutil.which("kdialog"):
            r = subprocess.run(
                [
                    "kdialog", "--getopenfilename", start_dir,
                    "Images & GIF (*.png *.webp *.svg *.gif *.jpg *.jpeg *.avif)",
                ],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        elif shutil.which("yad"):
            r = subprocess.run(
                ["yad", "--file", "--title=Import Asset into Sonara Studio", f"--filename={start_dir}/"],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        else:
            emit({"ok": False, "error": "Install zenity or kdialog, or use the Path button to paste a file path."})
            return

        if not picked:
            emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
            return
        emit(_import_asset_file(cid, picked))
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_asset_import_path(cid: str, src_path: str) -> None:
    try:
        emit(_import_asset_file(cid, src_path))
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_asset_delete(cid: str, name: str) -> None:
    try:
        assets_dir = (CANVAS_DIR / cid / "assets").resolve()
        target = (assets_dir / Path(str(name or "")).name).resolve()
        if target.parent == assets_dir and target.is_file():
            target.unlink()
        emit({"ok": True, "assets": _list_canvas_assets(cid)})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def _synthesize_wav(dest: Path, preset: str) -> None:
    import math as _m
    import struct as _st
    import wave as _w

    sr = 44100
    samples: list[float] = []
    if preset == "click":
        dur = 0.055
        n = int(sr * dur)
        for i in range(n):
            t = i / sr
            env = _m.exp(-t * 95.0)
            s = (_m.sin(2 * _m.pi * (1450 - 700 * t / dur) * t) * 0.7 + _m.sin(2 * _m.pi * 2900 * t) * 0.3) * env
            samples.append(s)
    elif preset == "pop":
        dur = 0.11
        n = int(sr * dur)
        phase = 0.0
        for i in range(n):
            t = i / sr
            freq = 220.0 + 460.0 * _m.exp(-t * 28.0)
            phase += 2 * _m.pi * freq / sr
            env = _m.sin(min(1.0, t / 0.008) * _m.pi * 0.5) * _m.exp(-t * 32.0)
            samples.append(_m.sin(phase) * env * 0.85)
    elif preset == "chime":
        dur = 0.65
        n = int(sr * dur)
        for i in range(n):
            t = i / sr
            env = _m.sin(min(1.0, t / 0.01) * _m.pi * 0.5) * _m.exp(-t * 5.2)
            s = (_m.sin(2 * _m.pi * 880 * t) * 0.5 + _m.sin(2 * _m.pi * 1318.5 * t) * 0.32 + _m.sin(2 * _m.pi * 1760 * t) * 0.18) * env
            samples.append(s * 0.85)
    elif preset == "laser":
        dur = 0.24
        n = int(sr * dur)
        phase = 0.0
        for i in range(n):
            t = i / sr
            freq = 160.0 + 1450.0 * _m.exp(-t * 14.0)
            phase += 2 * _m.pi * freq / sr
            env = _m.exp(-t * 11.0)
            samples.append(_m.tanh(_m.sin(phase) * 1.8) * env * 0.65)
    elif preset == "kick":
        dur = 0.28
        n = int(sr * dur)
        phase = 0.0
        for i in range(n):
            t = i / sr
            freq = 48.0 + 140.0 * _m.exp(-t * 34.0)
            phase += 2 * _m.pi * freq / sr
            env = _m.exp(-t * 11.5)
            samples.append(_m.tanh(_m.sin(phase) * 1.6) * env * 0.9)
    else:
        dur = 0.45
        n = int(sr * dur)
        notes = (1046.5, 1318.5, 1568.0, 2093.0)
        for i in range(n):
            t = i / sr
            val = 0.0
            for k, f in enumerate(notes):
                dt = t - k * 0.055
                if dt >= 0:
                    val += _m.sin(2 * _m.pi * f * dt) * _m.exp(-dt * 9.5) * 0.28
            samples.append(val)

    raw = bytearray()
    for s in samples:
        v = max(-32767, min(32767, int(s * 30000)))
        raw.extend(_st.pack("<h", v))
    with _w.open(str(dest), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(bytes(raw))


def _spawn_audio_player(audio_path: Path, vol: float) -> bool:
    v = max(0.0, min(1.0, float(vol)))
    if v <= 0.001 or not audio_path.is_file():
        return False
    ext = audio_path.suffix.lower()
    cmd: list[str] | None = None
    if shutil.which("pw-play") and ext in (".wav", ".ogg", ".flac", ".mp3"):
        cmd = ["pw-play", f"--volume={v:.3f}", str(audio_path)]
    elif shutil.which("ffplay"):
        cmd = ["ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", "-volume", str(int(round(v * 100))), str(audio_path)]
    elif shutil.which("mpv"):
        cmd = ["mpv", "--no-video", "--really-quiet", f"--volume={int(round(v * 100))}", str(audio_path)]
    elif shutil.which("paplay"):
        cmd = ["paplay", f"--volume={int(round(v * 65536))}", str(audio_path)]
    if not cmd:
        return False
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return True


def cmd_sound_pick(cid: str) -> None:
    try:
        picked = ""
        start_dir = str(HOME / "Music") if (HOME / "Music").is_dir() else str(HOME)
        if shutil.which("zenity"):
            r = subprocess.run(
                [
                    "zenity", "--file-selection",
                    "--title=Import Sound into Sonara Studio",
                    f"--filename={start_dir}/",
                    "--file-filter=Audio SFX | *.wav *.ogg *.mp3 *.flac",
                    "--file-filter=All files | *",
                ],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        elif shutil.which("kdialog"):
            r = subprocess.run(
                ["kdialog", "--getopenfilename", start_dir, "Audio SFX (*.wav *.ogg *.mp3 *.flac)"],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        elif shutil.which("yad"):
            r = subprocess.run(
                ["yad", "--file", "--title=Import Sound into Sonara Studio", f"--filename={start_dir}/"],
                capture_output=True, text=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
            else:
                emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
                return
        else:
            emit({"ok": False, "error": "Install zenity or kdialog, or use Path / Built-in Synth SFX."})
            return
        if not picked:
            emit({"ok": False, "canceled": True, "assets": _list_canvas_assets(cid)})
            return
        emit(_import_asset_file(cid, picked))
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_sound_gen(cid: str, preset: str) -> None:
    try:
        pr = str(preset or "click").strip().lower()
        if pr not in ("click", "pop", "chime", "laser", "kick", "sparkle"):
            pr = "click"
        assets_dir = CANVAS_DIR / cid / "assets"
        assets_dir.mkdir(parents=True, exist_ok=True)
        dest = assets_dir / f"sfx_{pr}.wav"
        _synthesize_wav(dest, pr)
        _spawn_audio_player(dest, 0.72)
        assets = _list_canvas_assets(cid)
        created = next((a for a in assets if a["name"] == dest.name), None)
        emit({"ok": True, "generated": created, "assets": assets})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


BUILTIN_SFX_ALIASES = {
    "click": "sfx_click.wav",
    "pop": "sfx_pop.wav",
    "chime": "sfx_chime.wav",
    "laser": "sfx_laser.wav",
    "kick": "sfx_kick.wav",
    "sparkle": "sfx_sparkle.wav",
}


def _sound_display_alias(filename: str) -> str:
    stem = Path(str(filename or "")).stem
    low = stem.lower()
    if low.startswith("sfx_") and low[4:] in BUILTIN_SFX_ALIASES:
        return low[4:].capitalize()
    if low in BUILTIN_SFX_ALIASES:
        return low.capitalize()
    return stem or filename


def _resolve_sound_arg(raw: str, cid: str = "") -> str:
    s = str(raw or "").strip().strip('"').strip("'").replace("\\", "/")
    if not s:
        return ""
    if s.startswith("assets/"):
        s = s[7:]
    low = s.lower()
    if low in BUILTIN_SFX_ALIASES:
        return f"assets/{BUILTIN_SFX_ALIASES[low]}"
    if low.startswith("sfx_") and low[4:] in BUILTIN_SFX_ALIASES:
        return f"assets/{BUILTIN_SFX_ALIASES[low[4:]]}"
    if cid:
        assets_dir = CANVAS_DIR / cid / "assets"
        if assets_dir.is_dir():
            for p in sorted(assets_dir.iterdir()):
                if not p.is_file() or p.suffix.lower() not in AUDIO_ASSET_EXTS:
                    continue
                if p.name.lower() == low or p.stem.lower() == low or _sound_display_alias(p.name).lower() == low:
                    return f"assets/{p.name}"
    base = Path(s).name
    if not base or base in (".", ".."):
        return ""
    if Path(base).suffix.lower() in AUDIO_ASSET_EXTS:
        return f"assets/{base}"
    clean = re.sub(r"[^0-9A-Za-zА-Яа-яЁёІіЇїЄє._-]", "_", base)
    return f"assets/{clean}.wav" if clean else ""


def _resolve_existing_audio_path(cid: str, rel_or_alias: str) -> Path | None:
    assets_dir = (CANVAS_DIR / cid / "assets").resolve()
    raw = str(rel_or_alias or "").strip().strip('"').strip("'").replace("\\", "/")
    if raw.startswith("assets/"):
        raw = raw[7:]
    low = raw.lower()
    stem_low = Path(raw).stem.lower()

    builtin_key = ""
    if low in BUILTIN_SFX_ALIASES:
        builtin_key = low
    elif stem_low in BUILTIN_SFX_ALIASES:
        builtin_key = stem_low
    elif stem_low.startswith("sfx_") and stem_low[4:] in BUILTIN_SFX_ALIASES:
        builtin_key = stem_low[4:]

    if builtin_key:
        assets_dir.mkdir(parents=True, exist_ok=True)
        dest = (assets_dir / BUILTIN_SFX_ALIASES[builtin_key]).resolve()
        if not dest.is_file():
            _synthesize_wav(dest, builtin_key)
        return dest

    if not assets_dir.is_dir():
        return None
    cand = (assets_dir / Path(raw).name).resolve()
    if cand.parent == assets_dir and cand.is_file():
        return cand
    for p in sorted(assets_dir.iterdir()):
        if not p.is_file() or p.suffix.lower() not in AUDIO_ASSET_EXTS:
            continue
        if p.name.lower() == low or p.stem.lower() == stem_low or _sound_display_alias(p.name).lower() == stem_low:
            return p.resolve()
    return None


def cmd_sound_play(cid: str, rel_or_name: str, vol_str: str = "0.75") -> None:
    try:
        target = _resolve_existing_audio_path(cid, rel_or_name)
        if not target:
            emit({"ok": False, "error": f"Sound not found: {rel_or_name}"})
            return
        try:
            vol = float(vol_str)
        except Exception:
            vol = 0.75
        ok = _spawn_audio_player(target, vol)
        emit({"ok": ok, "file": target.name})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_sound_daemon() -> None:
    while True:
        line = sys.stdin.readline()
        if not line:
            break
        s = line.strip()
        if not s:
            continue
        try:
            d = json.loads(s)
            cid = str(d.get("cid") or "")
            rel = str(d.get("file") or "")
            vol = float(d.get("vol", 0.75))
            target = _resolve_existing_audio_path(cid, rel)
            if target:
                _spawn_audio_player(target, vol)
        except Exception:
            pass

def compile_studio_to_qml(studio: dict[str, Any], title: str = "Studio Scene", dsl_warnings: list[str] | None = None) -> str:
    _coord_y_mode = str((studio or {}).get("coordYMode") or "math")
    if _coord_y_mode not in ("math", "screen"):
        _coord_y_mode = "math"
    _y_sign = -1 if _coord_y_mode == "math" else 1
    _is_pct_h = str((studio or {}).get("coordUnit") or "") == "pct_h"
    _ref_w = max(320.0, float((studio or {}).get("refW") or 1920.0))
    _ref_h = max(240.0, float((studio or {}).get("refH") or 1080.0))
    _u_ref = _ref_h / 100.0
    objects = studio.get("objects") if isinstance(studio.get("objects"), list) else []
    bg_mode = str(studio.get("bgMode") or "solid")
    click_lines: list[str] = []
    hb_blocks: list[str] = []
    draw_blocks: list[str] = []
    spawn_defs: list[dict] = []
    layer_templates: dict[str, dict] = {}
    for _tobj in objects:
        if isinstance(_tobj, dict):
            _tn = str(_tobj.get("name") or "").strip().lower()
            if _tn and _tn not in layer_templates:
                layer_templates[_tn] = {
                    "type": str(_tobj.get("type") or "orb"),
                    "size": float(_tobj.get("size", 160)),
                    "scaleX": float(_tobj.get("scaleX", 1.0)),
                    "scaleY": float(_tobj.get("scaleY", 1.0)),
                    "baseRot": float(_tobj.get("baseRot", 0.0)),
                    "opacity": float(_tobj.get("opacity", 0.85)),
                    "color": str(_tobj.get("color") or ""),
                    "shapeStyle": str(_tobj.get("shapeStyle") or "fill"),
                    "strokeWidth": float(_tobj.get("strokeWidth", 4.0)),
                    "cornerRadius": float(_tobj.get("cornerRadius", 0.18)),
                    "zLayer": int(round(float(_tobj.get("zLayer", 0)))),
                    "lifeTime": float(_tobj.get("lifeTime", _tobj.get("life_time", -1.0))),
                    "text": str(_tobj.get("text") or ""),
                    "font": str(_tobj.get("font") or "JetBrainsMono Nerd Font"),
                    "assetFile": _sanitize_asset_rel(str(_tobj.get("assetFile") or "")),
                    "assetFlipX": bool(_tobj.get("assetFlipX", False)),
                    "assetFlipY": bool(_tobj.get("assetFlipY", False)),
                }
    text_items: list[str] = []

    for idx, obj in enumerate(objects):
        if not isinstance(obj, dict) or not obj.get("visible", True):
            continue
        otype = str(obj.get("type") or "orb")
        base_z = int(round(float(obj.get("zLayer", 0) or 0)))
        ox = float(obj.get("x", 960))
        oy = float(obj.get("y", 540))
        sz = float(obj.get("size", 160))
        sx_init = max(0.1, min(6.0, float(obj.get("scaleX", 1.0))))
        sy_init = max(0.1, min(6.0, float(obj.get("scaleY", 1.0))))
        base_rot_rad = float(obj.get("baseRot", 0.0)) * 0.017453292519943295
        sh_style = str(obj.get("shapeStyle") or "fill")
        sw_val = max(1.5, min(32.0, float(obj.get("strokeWidth", 4.0))))
        cr_val = max(0.0, min(0.95, float(obj.get("cornerRadius", 0.18))))
        op = float(obj.get("opacity", 0.85))
        lt_init = float(obj.get("lifeTime", obj.get("life_time", -1.0)))
        cmode = str(obj.get("colorMode") or "accent")
        ccol = str(obj.get("color") or "#d8a6ff")
        path_pts = obj.get("path") if isinstance(obj.get("path"), list) else []
        trigs = obj.get("triggers") if isinstance(obj.get("triggers"), dict) else {}

        is_round_hb = (
            otype in ("orb", "ring", "arc")
            or (otype == "hitbox" and str(obj.get("hbShape") or "rect") == "circle")
            or (otype == "cava_ring" and str(obj.get("cavaMode") or "bars") == "radial")
            or (otype == "particles" and str(obj.get("partEmitter") or "box") == "ring")
        )
        if trigs.get("onClick"):
            _cl = _compile_trigger_lines(str(trigs["onClick"]), "onClick", dsl_warnings, layer_idx=idx, spawn_defs=spawn_defs, layer_templates=layer_templates)
            if _cl:
                click_lines.append(f"if (root.hitTestLayer({idx}, root.clickX, root.clickY)) {{")
                for _c_stmt in _cl:
                    click_lines.append("    " + _c_stmt)
                click_lines.append("}")

        has_print = (otype == "text") or any(("print(" in str(v or "") or "println(" in str(v or "")) for v in trigs.values())
        init_txt = str(obj.get("text") or obj.get("name") or "SONARA") if otype == "text" else ""
        init_font = str(obj.get("font") or "JetBrainsMono Nerd Font")
        init_asset_rel_0 = _sanitize_asset_rel(str(obj.get("assetFile") or ""))
        init_fx_0 = "true" if obj.get("assetFlipX") else "false"
        init_fy_0 = "true" if obj.get("assetFlipY") else "false"

        lines: list[str] = [
            f"            // Layer #{idx + 1}: {obj.get('name', otype)} ({otype})",
            "            (function() {",
            f"                let ox = root._cx + ({(ox - _ref_w * 0.5) / _u_ref:.2f}) * root._u, oy = root._cy + ({((oy - _ref_h * 0.5) * _y_sign) / _u_ref:.2f}) * root._u * root._ySign, sc = 1.0, sx = {sx_init:.3f}, sy = {sy_init:.3f}, rot = {base_rot_rad:.4f}, al = {op:.3f}, zLayer = (root._layerOv[{idx}] !== undefined ? root._layerOv[{idx}] : {base_z}), rad = ({sz:.1f}) * root._s, hueOff = 0.0, mixAmt = 0.0, mixCol = null, lifeTime = {lt_init:.3f}, _printed = false, cavaGainMul = 1.0, cavaSpinAdd = 0.0, partSpeedMul = 1.0, partWindAdd = 0.0, partGravAdd = 0.0, assetRel = {json.dumps(init_asset_rel_0, ensure_ascii=False)}, flipX = {init_fx_0}, flipY = {init_fy_0}, cavaModeOv = '', txt = {json.dumps(init_txt, ensure_ascii=False)}, fontFam = {json.dumps(init_font, ensure_ascii=False)};",
        ]

        has_dsl_path = any(("follow_path(" in str(v or "") or "followPath(" in str(v or "")) for v in trigs.values())
        if len(path_pts) >= 2 and not has_dsl_path:
            pspd_raw = float(obj.get("pathSpeedPx", 24 if _is_pct_h else 260))
            pspd_u = pspd_raw if (_is_pct_h or pspd_raw <= 120.0) else (pspd_raw / _u_ref)
            pmode = str(obj.get("pathMode") or "loop")
            if pmode not in ("loop", "pingpong", "once"):
                pmode = "loop"
            pts_js = "[" + ", ".join(f"[{(float(p[0]) - _ref_w * 0.5) / _u_ref:.2f},{((float(p[1]) - _ref_h * 0.5) * _y_sign) / _u_ref:.2f}]" for p in path_pts if isinstance(p, (list, tuple)) and len(p) >= 2) + "]"
            lines.append(f'                const _pt = root.samplePathDist(root.toScreenPts({pts_js}), t * ({pspd_u:.2f}) * root._u, "{pmode}");')
            lines.append("                ox = _pt[0]; oy = _pt[1];")

        deferred_hb_from_tick: list[tuple] = []
        if trigs.get("onTick"):
            _tick_ast = _parse_dsl_ast(str(trigs["onTick"]), dsl_warnings, "onTick")
            deferred_hb_from_tick = [nd for nd in _tick_ast if nd[0] == "hb_block"]
            _non_hb_tick = [nd for nd in _tick_ast if nd[0] != "hb_block"]
            if _non_hb_tick:
                _t_lines = _compile_trigger_lines(
                    "", "onTick", dsl_warnings, layer_idx=idx,
                    spawn_defs=spawn_defs, layer_templates=layer_templates,
                    _ast_override=_non_hb_tick,
                )
                for tl in _t_lines:
                    lines.append("                " + tl)

        if trigs.get("onTime"):
            t_val = max(0.0, float(obj.get("timeValue", 3.0)))
            t_unit = str(obj.get("timeUnit") or "s")
            t_mode = str(obj.get("timeMode") or "after")
            t_mult = 0.001 if t_unit == "ms" else (60.0 if t_unit == "m" else 1.0)
            t_sec = t_val * t_mult
            t_lines = _compile_trigger_lines(str(trigs["onTime"]), "onTime", dsl_warnings, layer_idx=idx, time_sec=t_sec, time_every=(t_mode == "every"), spawn_defs=spawn_defs, layer_templates=layer_templates)
            if t_lines:
                if t_mode == "every" and t_sec > 0.001:
                    lines.append("                {")
                    lines.append(f"                    const t = root.t % {t_sec:.4f};")
                    for tl in t_lines:
                        lines.append("                    " + tl)
                    lines.append("                }")
                else:
                    lines.append(f"                if (root.t >= {t_sec:.4f}) {{")
                    lines.append(f"                    const t = root.t - {t_sec:.4f};")
                    for tl in t_lines:
                        lines.append("                    " + tl)
                    lines.append("                }")

        for tkey, cond in (
            ("onBeat", "bass > 0.02"),
            ("onCursor", 'root.cursorActive && root.inputMode !== "off"'),
            ("onWorld", "Math.abs(root.worldX) > 0.001 || Math.abs(root.worldY) > 0.001"),
            ("onWindow", "root.winRects && root.winRects.length > 0"),
        ):
            if trigs.get(tkey):
                t_lines = _compile_trigger_lines(str(trigs[tkey]), tkey, dsl_warnings, layer_idx=idx, spawn_defs=spawn_defs, layer_templates=layer_templates)
                if t_lines:
                    lines.append(f"                if ({cond}) {{")
                    for tl in t_lines:
                        lines.append("                    " + tl)
                    lines.append("                }")

        col_expr = "root.accent" if cmode == "accent" else f'Qt.color("{ccol}")'
        lines.append(f"                let col = {col_expr};")
        lines.append("                if (hueOff !== 0) { const _h = ((col.hslHue + hueOff) % 1 + 1) % 1; col = Qt.hsla(_h, Math.max(0.45, col.hslSaturation), Math.max(0.45, Math.min(0.75, col.hslLightness)), 1.0); }")
        lines.append("                if (mixCol && mixAmt > 0.001) { col = Qt.rgba(col.r + (mixCol.r - col.r) * mixAmt, col.g + (mixCol.g - col.g) * mixAmt, col.b + (mixCol.b - col.b) * mixAmt, 1.0); }")
        lines.append("                const r = Math.max(8, rad * sc * 0.5);")
        lines.append(f"                root.updateHitBox({idx}, ox, oy, Math.max(14, r * sx), Math.max(14, r * sy), rot, {'true' if is_round_hb else 'false'}, Math.round(zLayer));")
        lines.append(f"                root.updateLayerPos({json.dumps(str(obj.get('name') or ''), ensure_ascii=False)}, {idx}, ox, oy);")

        lines.append("                if (lifeTime >= 0 && t >= lifeTime) {")
        lines.append(f"                    delete root._hitBoxes[{idx}];")
        if otype == "asset":
            lines.append(f"                    layerObj_{idx}.visible = false;")
        if has_print:
            lines.append(f"                    layerTxt_{idx}.visible = false;")
        lines.append("                    return;")
        lines.append("                }")
        if otype == "hitbox":
            hb_tag = str(obj.get("hbTag") or obj.get("name") or f"zone_{idx + 1}").strip()
            hb_sense = str(obj.get("hbSense") or "object").strip().lower()
            if hb_sense not in ("object", "cursor", "click", "window"):
                hb_sense = "object"
            lines.append("                const _hrx = Math.max(14, rad * 0.5 * sc * sx);")
            lines.append("                const _hry = Math.max(14, rad * 0.5 * sc * sy);")
            lines.append(f"                root.updateHitBox({idx}, ox, oy, _hrx, _hry, rot, {'true' if is_round_hb else 'false'}, Math.round(zLayer));")
            lines.append(f"                root.updateLayerPos({json.dumps(str(obj.get('name') or ''), ensure_ascii=False)}, {idx}, ox, oy);")
            lines.append(f"                root.updateHitboxZone({json.dumps(hb_tag, ensure_ascii=False)}, {idx}, ox, oy, _hrx, _hry, rot, {'true' if is_round_hb else 'false'}, {json.dumps(hb_sense, ensure_ascii=False)});")
            if deferred_hb_from_tick:
                for _hbl in _compile_hitbox_block_list(deferred_hb_from_tick, "onTick", dsl_warnings, idx, is_round_hb, hb_tag, hb_sense, spawn_defs=spawn_defs, layer_templates=layer_templates):
                    lines.append("                " + _hbl)
            if trigs.get("onHitbox"):
                for _hbl in _compile_hitbox_slot(str(trigs["onHitbox"]), "onHitbox", dsl_warnings, idx, is_round_hb, hb_tag, hb_sense, spawn_defs=spawn_defs, layer_templates=layer_templates):
                    lines.append("                " + _hbl)
            lines.append("            })();")
            hb_blocks.append("\n".join(lines))
            continue

        if deferred_hb_from_tick:
            for _hbl in _compile_hitbox_block_list(deferred_hb_from_tick, "onTick", dsl_warnings, idx, is_round_hb, spawn_defs=spawn_defs, layer_templates=layer_templates):
                lines.append("                " + _hbl)
        if trigs.get("onHitbox"):
            for _hbl in _compile_hitbox_slot(str(trigs["onHitbox"]), "onHitbox", dsl_warnings, idx, is_round_hb, spawn_defs=spawn_defs, layer_templates=layer_templates):
                lines.append("                " + _hbl)

        lines.append(f"                const _effZ = Math.round(zLayer) * 1000 + {idx};")
        if otype == "asset":
            lines.append(f"                layerObj_{idx}.z = _effZ + 0.1;")
            lines.append("                _qmlZs.push(_effZ + 0.1);")
        lines.append(f"                _drawQueue.push({{ z: _effZ, ord: {idx}, draw: function(ctx) {{")
        if otype == "cava_ring":
            lines.extend(_build_cava_draw_lines(idx, obj))
        elif otype == "particles":
            lines.extend(_build_particles_draw_lines(idx, obj))
        elif otype == "asset":
            init_asset_rel = _sanitize_asset_rel(str(obj.get("assetFile") or ""))
            fit_mode = str(obj.get("assetFit") or "fit")
            fill_enum = "Image.Stretch" if fit_mode == "stretch" else ("Image.PreserveAspectCrop" if fit_mode == "cover" else "Image.PreserveAspectFit")
            is_pixel = bool(obj.get("assetPixelArt", False))
            has_glow = bool(obj.get("assetGlow", False))
            all_trigs_txt = " ".join(str(v or "") for v in trigs.values()).lower()
            is_anim = init_asset_rel.lower().endswith(".gif") or (".gif" in all_trigs_txt)
            qtype = "AnimatedImage" if is_anim else "Image"
            oid = f"layerObj_{idx}"

            if has_glow:
                lines.extend([
                    "                ctx.save();",
                    "                ctx.translate(ox, oy);",
                    "                if (rot !== 0) ctx.rotate(rot);",
                    "                if (sx !== 1.0 || sy !== 1.0) ctx.scale(sx, sy);",
                    "                const _ag = ctx.createRadialGradient(0, 0, r * 0.12, 0, 0, r * 1.15);",
                    "                _ag.addColorStop(0.0, Qt.rgba(col.r, col.g, col.b, Math.min(0.65, al * 0.55)));",
                    "                _ag.addColorStop(1.0, Qt.rgba(col.r, col.g, col.b, 0.0));",
                    "                ctx.fillStyle = _ag; ctx.beginPath(); ctx.arc(0, 0, r * 1.15, 0, Math.PI * 2); ctx.fill();",
                    "                ctx.restore();",
                ])

            lines.extend([
                "                if (!assetRel) {",
                "                    ctx.save();",
                "                    ctx.translate(ox, oy);",
                "                    if (rot !== 0) ctx.rotate(rot);",
                "                    const _pw = Math.max(36, rad * sx * sc), _ph = Math.max(36, rad * sy * sc);",
                "                    ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(0.8, al));",
                "                    ctx.lineWidth = 2.2; ctx.strokeRect(-_pw * 0.5, -_ph * 0.5, _pw, _ph);",
                "                    ctx.beginPath(); ctx.moveTo(-_pw * 0.25, -_ph * 0.25); ctx.lineTo(_pw * 0.25, _ph * 0.25);",
                "                    ctx.moveTo(_pw * 0.25, -_ph * 0.25); ctx.lineTo(-_pw * 0.25, _ph * 0.25); ctx.stroke();",
                "                    ctx.restore();",
                f"                    {oid}.visible = false;",
                "                } else {",
                f"                    const _aUrl = Qt.resolvedUrl(assetRel);",
                f"                    if ({oid}.source != _aUrl) {oid}.source = _aUrl;",
                f"                    {oid}.visible = true;",
                f"                    const _aw = Math.max(16, rad * sx);",
                f"                    const _ah = Math.max(16, rad * sy);",
                f"                    if (Math.abs({oid}.width - _aw) > 0.5) {oid}.width = _aw;",
                f"                    if (Math.abs({oid}.height - _ah) > 0.5) {oid}.height = _ah;",
                f"                    {oid}.x = ox - _aw * 0.5;",
                f"                    {oid}.y = oy - _ah * 0.5;",
                f"                    {oid}.opacity = Math.max(0, Math.min(1, al));",
                f"                    {oid}.rotation = rot * 57.2957795;",
                f"                    {oid}Scale.xScale = (flipX ? -1 : 1) * Math.max(0.05, sc);",
                f"                    {oid}Scale.yScale = (flipY ? -1 : 1) * Math.max(0.05, sc);",
                "                }",
            ])

            init_url_expr = f"Qt.resolvedUrl({json.dumps(init_asset_rel, ensure_ascii=False)})" if init_asset_rel else '""'
            extra_anim = "\n        playing: !root.paused" if is_anim else ""
            text_items.append(f"""    {qtype} {{
        id: {oid}
        z: {5 + idx}
        visible: {str(bool(init_asset_rel)).lower()}
        source: {init_url_expr}
        width: ({max(16.0, sz * sx_init):.1f}) * root._s
        height: ({max(16.0, sz * sy_init):.1f}) * root._s
        x: root._cx + ({(ox - _ref_w * 0.5) / _u_ref:.2f}) * root._u - width * 0.5
        y: root._cy + ({((oy - _ref_h * 0.5) * _y_sign) / _u_ref:.2f}) * root._u * root._ySign - height * 0.5
        opacity: {op:.3f}
        fillMode: {fill_enum}
        smooth: {str(not is_pixel).lower()}
        mipmap: {str(not is_pixel).lower()}
        asynchronous: false{extra_anim}
        transform: Scale {{
            id: {oid}Scale
            origin.x: {oid}.width * 0.5
            origin.y: {oid}.height * 0.5
            xScale: {-1 if obj.get("assetFlipX") else 1}
            yScale: {-1 if obj.get("assetFlipY") else 1}
        }}
    }}""")
        elif otype != "text":
            lines.append("                ctx.save();")
            lines.append("                ctx.translate(ox, oy);")
            lines.append("                if (rot !== 0) ctx.rotate(rot);")
            lines.append("                if (sx !== 1.0 || sy !== 1.0) ctx.scale(sx, sy);")
            if otype == "orb":
                lines.extend([
                    "                const g = ctx.createRadialGradient(0, 0, r * 0.08, 0, 0, r);",
                    "                g.addColorStop(0.0, Qt.rgba(col.r, col.g, col.b, Math.min(1, al)));",
                    "                g.addColorStop(0.55, Qt.rgba(col.r, col.g, col.b, al * 0.42));",
                    "                g.addColorStop(1.0, Qt.rgba(col.r, col.g, col.b, 0.0));",
                    "                ctx.fillStyle = g;",
                    "                ctx.beginPath(); ctx.arc(0, 0, r, 0, Math.PI * 2); ctx.fill();",
                ])
            elif otype == "ring":
                lines.extend([
                    "                ctx.beginPath(); ctx.arc(0, 0, r, 0, Math.PI * 2);",
                    f"                ctx.lineWidth = Math.max(1.5, {sw_val:.1f});",
                    "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al));",
                    "                ctx.stroke();",
                    "                ctx.beginPath(); ctx.arc(0, 0, r * 0.76, 0, Math.PI * 2);",
                    "                ctx.lineWidth = 1.6;",
                    "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.45);",
                    "                ctx.stroke();",
                ])
            elif otype in ("rect", "tri", "hex", "star", "diamond", "line", "arc"):
                if otype == "rect":
                    lines.extend([
                        f"                const _rr = Math.min(r * 0.98, r * ({cr_val:.3f}));",
                        "                ctx.beginPath();",
                        "                ctx.moveTo(-r + _rr, -r); ctx.lineTo(r - _rr, -r); ctx.quadraticCurveTo(r, -r, r, -r + _rr);",
                        "                ctx.lineTo(r, r - _rr); ctx.quadraticCurveTo(r, r, r - _rr, r);",
                        "                ctx.lineTo(-r + _rr, r); ctx.quadraticCurveTo(-r, r, -r, r - _rr);",
                        "                ctx.lineTo(-r, -r + _rr); ctx.quadraticCurveTo(-r, -r, -r + _rr, -r); ctx.closePath();",
                    ])
                elif otype == "tri":
                    lines.extend([
                        "                ctx.beginPath();",
                        "                for (let _k = 0; _k < 3; _k++) { const _a = -Math.PI * 0.5 + _k * (Math.PI * 2 / 3); if (_k === 0) ctx.moveTo(Math.cos(_a) * r, Math.sin(_a) * r); else ctx.lineTo(Math.cos(_a) * r, Math.sin(_a) * r); }",
                        "                ctx.closePath();",
                    ])
                elif otype == "hex":
                    lines.extend([
                        "                ctx.beginPath();",
                        "                for (let _k = 0; _k < 6; _k++) { const _a = _k * (Math.PI / 3); if (_k === 0) ctx.moveTo(Math.cos(_a) * r, Math.sin(_a) * r); else ctx.lineTo(Math.cos(_a) * r, Math.sin(_a) * r); }",
                        "                ctx.closePath();",
                    ])
                elif otype == "star":
                    lines.extend([
                        "                ctx.beginPath();",
                        "                for (let _k = 0; _k < 10; _k++) { const _a = -Math.PI * 0.5 + _k * (Math.PI / 5); const _sr = (_k % 2 === 0) ? r : (r * 0.44); if (_k === 0) ctx.moveTo(Math.cos(_a) * _sr, Math.sin(_a) * _sr); else ctx.lineTo(Math.cos(_a) * _sr, Math.sin(_a) * _sr); }",
                        "                ctx.closePath();",
                    ])
                elif otype == "diamond":
                    lines.extend([
                        "                ctx.beginPath(); ctx.moveTo(0, -r); ctx.lineTo(r, 0); ctx.lineTo(0, r); ctx.lineTo(-r, 0); ctx.closePath();",
                    ])
                elif otype == "line":
                    lines.extend([
                        '                ctx.beginPath(); ctx.moveTo(-r, 0); ctx.lineTo(r, 0); ctx.lineCap = "round";',
                    ])
                elif otype == "arc":
                    lines.extend([
                        '                ctx.beginPath(); ctx.arc(0, 0, r, -Math.PI * 0.78, Math.PI * 0.22); ctx.lineCap = "round";',
                    ])

                if otype in ("line", "arc"):
                    if sh_style == "glow":
                        lines.extend([
                            f"                ctx.lineWidth = Math.max(4, {sw_val:.1f} * 2.6);",
                            "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.24); ctx.stroke();",
                        ])
                    lines.extend([
                        f"                ctx.lineWidth = Math.max(2, {sw_val:.1f});",
                        "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke();",
                    ])
                elif sh_style == "outline":
                    lines.extend([
                        f"                ctx.lineWidth = Math.max(1.5, {sw_val:.1f});",
                        "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke();",
                    ])
                elif sh_style == "glow":
                    lines.extend([
                        "                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, al * 0.24); ctx.fill();",
                        f"                ctx.lineWidth = Math.max(4, {sw_val:.1f} * 2.4);",
                        "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.22); ctx.stroke();",
                        f"                ctx.lineWidth = Math.max(2, {sw_val:.1f});",
                        "                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke();",
                    ])
                else:
                    lines.extend([
                        "                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.fill();",
                    ])
            lines.append("                ctx.restore();")

        lines.append("                }});")
        if has_print:
            tid = f"layerTxt_{idx}"
            txt_col_js = "col" if otype == "text" else '"#ffffff"'
            px_scale = "0.28" if otype == "text" else "0.21"
            lines.extend([
                f"                {tid}.z = _effZ + 0.25;",
                "                _qmlZs.push(_effZ + 0.25);",
                f"                {tid}.visible = (txt.length > 0);",
                f"                if (txt.length > 0) {{",
                f"                    if ({tid}.text !== txt) {tid}.text = txt;",
                f"                    const _px = Math.round(Math.max(16, rad * {px_scale}));",
                f"                    if ({tid}.font.pixelSize !== _px) {tid}.font.pixelSize = _px;",
                f"                    if ({tid}.font.family !== fontFam) {tid}.font.family = fontFam;",
                f"                    {tid}.color = {txt_col_js};",
                f"                    {tid}.opacity = Math.max(0, Math.min(1, al));",
                f"                    {tid}Scale.xScale = Math.max(0.1, sc * sx);"
                f"                    {tid}Scale.yScale = Math.max(0.1, sc * sy);",
                f"                    {tid}.rotation = rot * 57.2957795;",
                f"                    {tid}.x = ox - {tid}.implicitWidth * 0.5;",
                f"                    {tid}.y = oy - {tid}.implicitHeight * 0.5;",
                f"                    root.updateHitBox({idx}, ox, oy, Math.max(r * sx, {tid}.implicitWidth * 0.5 * Math.max(0.1, sc * sx)), Math.max(r * sy, {tid}.implicitHeight * 0.5 * Math.max(0.1, sc * sy)), rot, false, Math.round(zLayer));",
                "                }",
            ])
            text_items.append(f"""    Text {{
        id: {tid}
        z: {10 + idx}
        visible: {str(bool(init_txt)).lower()}
        text: {json.dumps(init_txt, ensure_ascii=False)}
        x: root._cx + ({(ox - _ref_w * 0.5) / _u_ref:.2f}) * root._u - implicitWidth * 0.5
        y: root._cy + ({((oy - _ref_h * 0.5) * _y_sign) / _u_ref:.2f}) * root._u * root._ySign - implicitHeight * 0.5
        color: {col_expr if otype == "text" else '"#ffffff"'}
        opacity: {op:.3f}
        font.family: {json.dumps(init_font, ensure_ascii=False)}
        font.pixelSize: {max(16, int(round(sz * (0.28 if otype == "text" else 0.21))))}
        font.bold: true
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        renderType: Text.QtRendering
        transform: Scale {{
            id: {tid}Scale
            origin.x: {tid}.implicitWidth * 0.5
            origin.y: {tid}.implicitHeight * 0.5
            xScale: {sx_init:.3f}
            yScale: {sy_init:.3f}
        }}
    }}""")

        lines.append("            })();")
        draw_blocks.append("\n".join(lines))

    if not click_lines:
        click_lines.append("// No onClick triggers defined")

    click_body = "\n        ".join(click_lines)
    spawn_runners_parts: list[str] = []
    for _sd in spawn_defs:
        _sid = _sd["id"]
        _tp = _sd["tpl"]
        _st_type = _tp["type"]
        _st_sz = float(_tp["size"])
        _st_sx = float(_tp["scaleX"])
        _st_sy = float(_tp["scaleY"])
        _st_rot = float(_tp["baseRot"]) * 0.0174532925
        _st_op = float(_tp["opacity"])
        _st_col = str(_tp["color"] or "")
        _st_style = str(_tp["shapeStyle"] or "fill")
        _st_sw = float(_tp["strokeWidth"])
        _st_cr = float(_tp["cornerRadius"])
        _st_lt = float(_tp["lifeTime"])
        _st_txt = str(_tp["text"] or "")
        _st_font = str(_tp["font"] or "JetBrainsMono Nerd Font")
        _st_asset = str(_tp["assetFile"] or "")
        _st_fx = "true" if _tp.get("assetFlipX") else "false"
        _st_fy = "true" if _tp.get("assetFlipY") else "false"
        _st_zl_expr = str(int(_tp["zLayer"])) if _tp["zLayer"] is not None else "_sp.zLayer"
        _base_col_js = f'Qt.color("{_st_col}")' if re.match(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$", _st_col) else "(_sp.col || root.accent)"
        _body_ind = "\n".join("            " + _bl for _bl in _sd["body_lines"])
        spawn_runners_parts.append(
            f'        "{_sid}": function(_sp, bass, _drawQueue) {{\n'
            "            const t = Math.max(0, root.t - _sp.bornT);\n"
            f"            let ox = _sp.ox, oy = _sp.oy, sc = 1.0, sx = {_st_sx:.3f}, sy = {_st_sy:.3f}, rot = {_st_rot:.4f}, al = {_st_op:.3f}, rad = ({_st_sz:.1f}) * root._s, zLayer = {_st_zl_expr}, hueOff = 0.0, mixAmt = 0.0, mixCol = null, lifeTime = {_st_lt:.3f}, _printed = false, cavaGainMul = 1.0, cavaSpinAdd = 0.0, partSpeedMul = 1.0, partWindAdd = 0.0, partGravAdd = 0.0, assetRel = {json.dumps(_st_asset, ensure_ascii=False)}, flipX = {_st_fx}, flipY = {_st_fy}, cavaModeOv = '', txt = {json.dumps(_st_txt, ensure_ascii=False)}, fontFam = {json.dumps(_st_font, ensure_ascii=False)};\n"
            f"{_body_ind}\n"
            "            if (_sp.dead || (lifeTime >= 0 && t >= lifeTime)) { _sp.dead = true; return; }\n"
            f"            let col = {_base_col_js};\n"
            "            if (mixCol && mixAmt > 0.001) { const k = Math.max(0, Math.min(1, mixAmt)); col = Qt.rgba(col.r*(1-k)+mixCol.r*k, col.g*(1-k)+mixCol.g*k, col.b*(1-k)+mixCol.b*k, 1.0); }\n"
            "            if (Math.abs(hueOff) > 0.0005) { col = Qt.hsla((col.hslHue + hueOff % 1 + 1) % 1, col.hslSaturation, col.hslLightness, 1.0); }\n"
            "            const r = Math.max(4, rad * 0.5 * Math.max(0.05, sc));\n"
            f"            const _stOv = (_sp.th && _sp.th.styleOv) ? _sp.th.styleOv : {json.dumps(_st_style, ensure_ascii=False)};\n"
            "            const _effZ = Math.round(zLayer) * 1000 + 500;\n"
            f"            _drawQueue.push({{ z: _effZ, ord: 10000 + _sp.seq, draw: function(ctx) {{ root.drawPrimitiveShape(ctx, {json.dumps(_st_type, ensure_ascii=False)}, _stOv, {_st_sw:.1f}, {_st_cr:.3f}, ox, oy, r, sx, sy, rot, al, col, txt, fontFam, assetRel, flipX, flipY); }} }});\n"
            "        }"
        )
    spawn_runners_js = "{\n" + ",\n".join(spawn_runners_parts) + "\n    }" if spawn_runners_parts else "{}"

    all_blocks = hb_blocks + draw_blocks
    draw_body = "\n\n".join(all_blocks) if all_blocks else "            // Clean canvas"
    text_items_qml = ("\n\n" + "\n\n".join(text_items)) if text_items else ""
    band_count = len(text_items)
    has_s_scale = True
    rip_rad_expr = "(16 + rp.age * 240 * rp.power) * root._s" if has_s_scale else "16 + rp.age * 240 * rp.power"
    burst_rad_expr = "4.0 * root._s * (1.0 - p.age * 0.5)" if has_s_scale else "4.0 * (1.0 - p.age * 0.5)"
    fx_draw_js = (
        "            for (let i = 0; i < root.ripples.length; i++) {\n"
        "                const rp = root.ripples[i]\n"
        "                ctx.beginPath()\n"
        f"                ctx.arc(rp.x, rp.y, {rip_rad_expr}, 0, Math.PI * 2)\n"
        "                ctx.lineWidth = 3.2 * (1.0 - rp.age * 0.6)\n"
        "                ctx.strokeStyle = rp.btn === 2\n"
        "                    ? Qt.rgba(1.0, 0.52, 0.72, (1.0 - rp.age) * 0.85)\n"
        "                    : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, (1.0 - rp.age) * 0.85)\n"
        "                ctx.stroke()\n"
        "            }\n"
        "            for (let i = 0; i < root.bursts.length; i++) {\n"
        "                const p = root.bursts[i]\n"
        "                ctx.beginPath()\n"
        f"                ctx.arc(p.x, p.y, {burst_rad_expr}, 0, Math.PI * 2)\n"
        "                ctx.fillStyle = Qt.rgba(root.accent.r, root.accent.g, root.accent.b, (1.0 - p.age) * 0.9)\n"
        "                ctx.fill()\n"
        "            }"
    )
    band_paint_calls: list[str] = ["        studioCanvas.requestPaint()"]
    band_canvases: list[str] = []
    for _bi in range(1, band_count + 1):
        is_top = (_bi == band_count)
        top_cond = " || root.ripples.length > 0 || root.bursts.length > 0" if is_top else ""
        band_paint_calls.append(
            f"        if ((_bQueues[{_bi}] && _bQueues[{_bi}].length > 0) || studioBand_{_bi}._wasNonEmpty{top_cond}) studioBand_{_bi}.requestPaint()"
        )
        top_fx = ("\n" + fx_draw_js) if is_top else ""
        was_expr = f"(q.length > 0) || root.ripples.length > 0 || root.bursts.length > 0" if is_top else "(q.length > 0)"
        band_canvases.append(
            f"""    Canvas {{
        id: studioBand_{_bi}
        anchors.fill: parent
        z: (root._bandZs && root._bandZs[{_bi}] !== undefined) ? root._bandZs[{_bi}] : {_bi * 10000}
        antialiasing: true
        property bool _wasNonEmpty: false
        onAvailableChanged: if (available) requestPaint()
        onPaint: {{
            const ctx = getContext("2d")
            if (!ctx || width <= 0 || height <= 0) return
            ctx.clearRect(0, 0, width, height)
            const q = (root._zRt && root._zRt.queues && root._zRt.queues[{_bi}]) ? root._zRt.queues[{_bi}] : []
            for (let _qi = 0; _qi < q.length; _qi++) q[_qi].draw(ctx){top_fx}
            _wasNonEmpty = {was_expr}
        }}
    }}"""
        )
    band_paint_calls_js = "\n".join(band_paint_calls)
    band_canvases_qml = ("\n\n" + "\n\n".join(band_canvases)) if band_canvases else ""
    studio_canvas_fx_js = fx_draw_js if band_count == 0 else "            // Ripples & bursts rendered on topmost Z-band"


    bg_code = (
        '            const grd = ctx.createRadialGradient(width * 0.5, height * 0.5, 40, width * 0.5, height * 0.5, Math.max(width, height) * 0.72);\n'
        '            grd.addColorStop(0.0, Qt.rgba(root.accent.r * 0.16 + root.bg.r * 0.84, root.accent.g * 0.16 + root.bg.g * 0.84, root.accent.b * 0.16 + root.bg.b * 0.84, 1.0));\n'
        '            grd.addColorStop(1.0, Qt.rgba(root.bg.r * 0.55, root.bg.g * 0.55, root.bg.b * 0.55, 1.0));\n'
        '            ctx.fillStyle = grd; ctx.fillRect(0, 0, width, height);'
        if bg_mode == "radial"
        else '            ctx.fillStyle = root.bg; ctx.fillRect(0, 0, width, height);'
    )

    return f"""// @title: {title}
// Generated by Sonara Studio Underlayer Compiler (CANVAS_API v1.1)
import QtQuick

Item {{
    id: root
    anchors.fill: parent

    property var bars: []
    property color accent: "#d8a6ff"
    property color bg: "#0e1018"
    property real cursorX: 0
    property real cursorY: 0
    property bool cursorActive: false
    property real clickX: 0
    property real clickY: 0
    property int clickButton: 0
    property int clickSeq: 0
    property string inputMode: "clicks"
    property var winRects: []
    property real worldX: 0
    property real worldY: 0
    property string activeWin: ""
    property string profileName: "chroma-stack"
    property bool paused: false
    property var cfg: ({{}})

    // Единая изотропная сетка %H: (0, 0) = центр экрана; 1 ед. = 1% высоты экрана
    readonly property real _cx: width * 0.5
    readonly property real _cy: height * 0.5
    readonly property real _u: Math.max(1.0, height) / 100.0
    readonly property real _s: Math.max(1.0, height) / 1080.0
    readonly property real _ySign: {_y_sign}
    readonly property real cursorUX: (cursorX - _cx) / _u
    readonly property real cursorUY: ((cursorY - _cy) * _ySign) / _u
    readonly property real clickUX: (clickX - _cx) / _u
    readonly property real clickUY: ((clickY - _cy) * _ySign) / _u
    function toScreenX(ux) {{ return root._cx + Number(ux || 0) * root._u }}
    function toScreenY(uy) {{ return root._cy + Number(uy || 0) * root._u * root._ySign }}
    function toScreenPts(pts) {{
        if (!pts) return []
        const out = new Array(pts.length)
        for (let i = 0; i < pts.length; i++) {{
            const p = pts[i]
            out[i] = [root._cx + Number(p[0] || 0) * root._u, root._cy + Number(p[1] || 0) * root._u * root._ySign]
        }}
        return out
    }}

    property real t: 0
    property var ripples: []
    property var bursts: []

    readonly property real bass: {{
        if (!bars || bars.length === 0) return 0
        let s = 0, mx = 0
        const n = Math.min(6, bars.length)
        for (let i = 0; i < n; i++) {{ const v = Number(bars[i] || 0); s += v; if (v > mx) mx = v }}
        return Math.min(1, (s / Math.max(1, n)) * (mx > 1.5 ? 0.01 : 1.0))
    }}

    property var _cavaStates: ({{}})

    function stepCavaState(idx, cnt, b0, b1, sym, gain, smooth, minH) {{
        let st = _cavaStates[idx]
        if (!st || st.vals.length !== cnt) {{
            st = {{ vals: new Array(cnt).fill(minH), peaks: new Array(cnt).fill(minH), hold: new Array(cnt).fill(0) }}
            _cavaStates[idx] = st
        }}
        const src = (bars && bars.length > 0) ? bars : null
        const nSrc = src ? src.length : 0
        let _bMax = 0
        for (let _bi = 0; _bi < nSrc; _bi++) _bMax = Math.max(_bMax, Number(src[_bi] || 0))
        const _bNorm = _bMax > 1.5 ? 0.01 : 1.0
        const atk = Math.max(0.25, 1.0 - smooth * 0.55)
        const rel = Math.max(0.05, 1.0 - smooth)
        for (let i = 0; i < cnt; i++) {{
            let u = cnt > 1 ? (i / (cnt - 1)) : 0
            if (sym === "center") u = Math.abs(u * 2.0 - 1.0)
            else if (sym === "rl") u = 1.0 - u
            const freqU = b0 + u * (b1 - b0)
            let raw = 0
            if (nSrc > 0) {{
                const fIdx = Math.max(0, Math.min(nSrc - 1, freqU * (nSrc - 1)))
                const i0 = Math.floor(fIdx)
                const i1 = Math.min(nSrc - 1, i0 + 1)
                const kf = fIdx - i0
                raw = (Number(src[i0] || 0) * (1.0 - kf) + Number(src[i1] || 0) * kf) * _bNorm
            }}
            const tgt = Math.max(minH, Math.min(1.0, raw * gain))
            const cur = st.vals[i]
            const nextV = tgt > cur ? (cur + (tgt - cur) * atk) : (cur + (tgt - cur) * rel)
            st.vals[i] = nextV
            if (nextV >= st.peaks[i]) {{
                st.peaks[i] = nextV
                st.hold[i] = 14
            }} else if (st.hold[i] > 0) {{
                st.hold[i] -= 1
            }} else {{
                st.peaks[i] = Math.max(nextV, st.peaks[i] - 0.018)
            }}
        }}
        return st
    }}

    property var _partStates: ({{}})

    function _spawnOneParticle(ox, oy, bw, bh, emitter, spd, spr, dirRad, life, baseSz, prewarm) {{
        let x = ox, y = oy, ang = dirRad + (Math.random() - 0.5) * spr
        if (emitter === "box") {{
            x = ox + (Math.random() - 0.5) * bw
            y = oy + (Math.random() - 0.5) * bh
        }} else if (emitter === "ring") {{
            const ra = Math.random() * Math.PI * 2.0
            x = ox + Math.cos(ra) * bw * 0.5
            y = oy + Math.sin(ra) * bh * 0.5
            if (spr >= 5.9) ang = ra
        }} else if (emitter === "screen") {{
            if (prewarm) {{
                x = Math.random() * root.width
                y = Math.random() * root.height
            }} else if (Math.sin(dirRad) > 0.35) {{
                x = Math.random() * (root.width + 200) - 100
                y = -18
            }} else if (Math.sin(dirRad) < -0.35) {{
                x = Math.random() * (root.width + 200) - 100
                y = root.height + 18
            }} else {{
                x = Math.random() * root.width
                y = Math.random() * root.height
            }}
        }}
        const sp = spd * (0.65 + Math.random() * 0.70)
        const pl = Math.max(0.25, life * (0.65 + Math.random() * 0.70))
        const p = {{
            x: x,
            y: y,
            vx: Math.cos(ang) * sp,
            vy: Math.sin(ang) * sp,
            age: prewarm ? (Math.random() * pl) : 0.0,
            life: pl,
            sz: Math.max(1.2, baseSz * (0.65 + Math.random() * 0.70)),
            seed: Math.random(),
            splashed: 0
        }}
        if (prewarm && emitter !== "screen") {{
            const simT = p.age * 0.35
            p.x += p.vx * simT
            p.y += p.vy * simT
        }}
        return p
    }}

    function stepParticleState(idx, ox, oy, bw, bh, emitter, cnt, spd, spr, dirRad, grav, wind, life, baseSz, winBounce, cursorMode) {{
        let pool = _partStates[idx]
        if (!pool) {{
            pool = []
            for (let i = 0; i < cnt; i++) {{
                pool.push(_spawnOneParticle(ox, oy, bw, bh, emitter, spd, spr, dirRad, life, baseSz, true))
            }}
            _partStates[idx] = pool
            return pool
        }}
        while (pool.length < cnt) {{
            pool.push(_spawnOneParticle(ox, oy, bw, bh, emitter, spd, spr, dirRad, life, baseSz, false))
        }}
        if (pool.length > cnt) pool.length = cnt

        const dt = 0.016
        const wins = (winBounce && winRects && winRects.length > 0) ? winRects : null
        const curOn = (cursorMode > 0 && cursorActive && inputMode !== "off")

        for (let i = 0; i < pool.length; i++) {{
            const p = pool[i]
            p.age += dt
            const prevY = p.y
            p.vx += wind * dt
            p.vy += grav * dt

            if (curOn) {{
                const cdx = p.x - cursorX
                const cdy = p.y - cursorY
                const cd = Math.hypot(cdx, cdy)
                if (cd > 2.0 && cd < (220.0 * root._s)) {{
                    const cf = (1.0 - cd / (220.0 * root._s)) * 680.0 * root._s * dt
                    if (cursorMode === 1) {{ p.vx += (cdx / cd) * cf; p.vy += (cdy / cd) * cf }}
                    else {{ p.vx -= (cdx / cd) * cf; p.vy -= (cdy / cd) * cf }}
                }}
            }}

            p.x += p.vx * dt
            p.y += p.vy * dt

            if (wins && p.splashed === 0 && p.vy > 10) {{
                for (let wi = 0; wi < wins.length; wi++) {{
                    const wr = wins[wi]
                    if (wr && prevY <= wr.y && p.y >= wr.y && p.x >= wr.x && p.x <= (wr.x + wr.w)) {{
                        p.y = wr.y - 1
                        p.vy = -Math.max(45, Math.abs(p.vy) * 0.30)
                        p.vx = (Math.random() - 0.5) * 190
                        p.age = Math.max(p.age, p.life * 0.72)
                        p.splashed = 1
                        break
                    }}
                }}
            }}

            if (p.age >= p.life || p.x < -160 || p.x > (root.width + 160) || p.y < -160 || p.y > (root.height + 160)) {{
                pool[i] = _spawnOneParticle(ox, oy, bw, bh, emitter, spd, spr, dirRad, life, baseSz, false)
            }}
        }}
        return pool
    }}

    // Безопасный CANVAS_API v1.1 SFX-канал + планировщик wait()/waitAnim() для onClick
    property string soundFile: ""
    property real soundVol: 0.75
    property int soundSeq: 0
    property var _soundCd: ({{}})
    property var _soundAtState: ({{}})
    property var _delayedTasks: []

    function scheduleTask(delaySec, fn) {{
        if (typeof fn !== "function") return
        const next = _delayedTasks.slice(-31)
        next.push({{ due: root.t + Math.max(0, Number(delaySec || 0)), fn: fn }})
        _delayedTasks = next
    }}

    function playSound(rel, vol, cdMs) {{
        if (!rel || paused) return
        const now = Date.now()
        const minGap = Math.max(40, Number(cdMs !== undefined ? cdMs : 160))
        const last = _soundCd[rel] || 0
        if ((now - last) < minGap) return
        _soundCd[rel] = now
        soundFile = String(rel)
        soundVol = Math.max(0.0, Math.min(1.0, Number(vol !== undefined ? vol : 0.75)))
        soundSeq += 1
    }}

    function playSoundCue(key, rel, vol, offsetSec, isEvery, periodSec) {{
        if (!rel || paused) return
        if (isEvery && periodSec > 0.001) {{
            const cy = Math.floor(root.t / periodSec)
            if (offsetSec <= 0.0001 && cy <= 0) {{ _soundAtState[key] = 0; return }}
            if (_soundAtState[key] === cy) return
            _soundAtState[key] = cy
            playSound(rel, vol, 40)
        }} else {{
            if (_soundAtState[key] === true) return
            _soundAtState[key] = true
            playSound(rel, vol, 40)
        }}
    }}

    // Виртуальные потоки / корутины слоёв (sleep_for / sleep_until / wait_until / loop / stop_anim)
    property var _thStates: ({{}})

    function resetState() {{
        root.t = 0
        for (const k in _thStates) delete _thStates[k]
        for (const k in _layerOv) delete _layerOv[k]
        for (const k in _hbPrev) delete _hbPrev[k]
        for (const k in _hbActive) delete _hbActive[k]
        for (const k in _hbClickSeq) delete _hbClickSeq[k]
        for (const k in _hbZoneKeys) delete _hbZoneKeys[k]
        _spawns = []
        for (const k in _soundAtState) delete _soundAtState[k]
        for (const k in _soundCd) delete _soundCd[k]
        for (const k in _partStates) delete _partStates[k]
        _delayedTasks = []
    }}

    function getThread(key) {{
        let th = _thStates[key]
        if (!th) {{
            th = {{
                pc: 0, wakeT: -1, waitClickSeq: -1, animStartT: 0, animDur: 0,
                loopsDone: 0, lc: ({{}}), done: false,
                ox: null, oy: null, dx: 0, dy: 0,
                sc: null, sx: null, sy: null, rot: null, al: null, rad: null, zLayer: null,
                hueOff: 0.0, mixCol: null, mixAmt: 0.0,
                txt: null, fontFam: null, assetRel: null, flipX: null, flipY: null,
                cavaGainMul: 1.0, cavaSpinAdd: 0.0, cavaModeOv: "",
                partSpeedMul: 1.0, partWindAdd: 0.0, partGravAdd: 0.0,
                pathCfg: null, anims: []
            }}
            _thStates[key] = th
        }}
        return th
    }}

    // Живые хитбоксы слоёв для точечного onClick (круглый/эллиптический для orb/ring/arc/radial + прямоугольный с поворотом)
    property var _layerOv: ({{}})
    property var _hbZones: ({{}})
    property var _layerPos: ({{}})
    property int _curLayerIdx: -1
    property var _spawns: []
    property int _spawnSeq: 0
    property var _spawnRunners: ({spawn_runners_js})

    function _makeSpawnTh() {{
        return {{
            pc: 0, wakeT: -1, animStartT: 0, animDur: 0, waitClickSeq: 0,
            loopsDone: 0, done: false, lc: {{}},
            ox: null, oy: null, dx: 0, dy: 0, sc: null, sx: null, sy: null,
            rot: null, al: null, rad: null, zLayer: null, lifeTime: null, styleOv: null,
            hueOff: 0, mixCol: null, mixAmt: 0, txt: null, fontFam: null,
            assetRel: null, flipX: null, flipY: null,
            cavaGainMul: 1.0, cavaSpinAdd: 0.0, cavaModeOv: "",
            partSpeedMul: 1.0, partWindAdd: 0.0, partGravAdd: 0.0,
            pathCfg: null, anims: []
        }}
    }}

    function spawnObj(defId, ox, oy, col, zLayer) {{
        if (!defId || !_spawnRunners[defId]) return
        if (_spawns.length >= 64) _spawns.shift()
        _spawnSeq += 1
        _spawns.push({{
            id: defId,
            seq: _spawnSeq,
            bornT: root.t,
            ox: (ox !== undefined && ox !== null) ? Number(ox) : root._cx,
            oy: (oy !== undefined && oy !== null) ? Number(oy) : root._cy,
            col: col || root.accent,
            zLayer: (zLayer !== undefined && zLayer !== null) ? Math.round(zLayer) : 0,
            dead: false,
            th: _makeSpawnTh()
        }})
    }}

    function spawnObjFromLayer(defId, layerIdx, fx, fy) {{
        const hb = _hitBoxes[layerIdx]
        const sx = hb ? hb.x : ((fx !== undefined) ? fx : root._cx)
        const sy = hb ? hb.y : ((fy !== undefined) ? fy : root._cy)
        const zl = hb ? Math.round(hb.z || 0) : 0
        spawnObj(defId, sx, sy, root.accent, zl)
    }}

    function drawPrimitiveShape(ctx, otype, shStyle, swVal, crVal, ox, oy, r, sx, sy, rot, al, col, txt, fontFam, assetRel, flipX, flipY) {{
        if (al <= 0.004 || r <= 0.5) return
        if (otype === "text") {{
            const s = String(txt || "")
            if (!s) return
            ctx.save()
            ctx.translate(ox, oy)
            if (rot !== 0) ctx.rotate(rot)
            if (sx !== 1.0 || sy !== 1.0) ctx.scale(sx, sy)
            const px = Math.max(10, Math.round(r * 0.65))
            ctx.font = "bold " + px + "px '" + String(fontFam || "JetBrainsMono Nerd Font") + "'"
            ctx.textAlign = "center"
            ctx.textBaseline = "middle"
            ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al))
            const lines = s.split("\\n")
            const lh = px * 1.2
            const y0 = -(lines.length - 1) * lh * 0.5
            for (let i = 0; i < lines.length; i++) ctx.fillText(lines[i], 0, y0 + i * lh)
            ctx.restore()
            return
        }}
        if (otype === "asset" && assetRel) {{
            const u = Qt.resolvedUrl(assetRel)
            const cv = ctx.canvas
            if (cv && !cv.isImageLoaded(u)) {{
                cv.loadImage(u)
                return
            }}
            ctx.save()
            ctx.translate(ox, oy)
            if (rot !== 0) ctx.rotate(rot)
            ctx.scale((flipX ? -1 : 1) * sx, (flipY ? -1 : 1) * sy)
            ctx.globalAlpha = Math.max(0, Math.min(1, al))
            ctx.drawImage(u, -r, -r, r * 2, r * 2)
            ctx.restore()
            return
        }}
        ctx.save()
        ctx.translate(ox, oy)
        if (rot !== 0) ctx.rotate(rot)
        if (sx !== 1.0 || sy !== 1.0) ctx.scale(sx, sy)
        if (otype === "orb") {{
            const g = ctx.createRadialGradient(0, 0, r * 0.08, 0, 0, r)
            g.addColorStop(0.0, Qt.rgba(col.r, col.g, col.b, Math.min(1, al)))
            g.addColorStop(0.55, Qt.rgba(col.r, col.g, col.b, al * 0.42))
            g.addColorStop(1.0, Qt.rgba(col.r, col.g, col.b, 0.0))
            ctx.fillStyle = g
            ctx.beginPath(); ctx.arc(0, 0, r, 0, Math.PI * 2); ctx.fill()
        }} else if (otype === "ring") {{
            ctx.beginPath(); ctx.arc(0, 0, r, 0, Math.PI * 2)
            ctx.lineWidth = Math.max(1.5, swVal)
            ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al))
            ctx.stroke()
            ctx.beginPath(); ctx.arc(0, 0, r * 0.76, 0, Math.PI * 2)
            ctx.lineWidth = 1.6
            ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.45)
            ctx.stroke()
        }} else {{
            if (otype === "rect") {{
                const _rr = Math.min(r * 0.98, r * crVal)
                ctx.beginPath()
                ctx.moveTo(-r + _rr, -r); ctx.lineTo(r - _rr, -r); ctx.quadraticCurveTo(r, -r, r, -r + _rr)
                ctx.lineTo(r, r - _rr); ctx.quadraticCurveTo(r, r, r - _rr, r)
                ctx.lineTo(-r + _rr, r); ctx.quadraticCurveTo(-r, r, -r, r - _rr)
                ctx.lineTo(-r, -r + _rr); ctx.quadraticCurveTo(-r, -r, -r + _rr, -r); ctx.closePath()
            }} else if (otype === "tri") {{
                ctx.beginPath()
                for (let k = 0; k < 3; k++) {{ const a = -Math.PI * 0.5 + k * (Math.PI * 2 / 3); if (k === 0) ctx.moveTo(Math.cos(a) * r, Math.sin(a) * r); else ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r) }}
                ctx.closePath()
            }} else if (otype === "hex") {{
                ctx.beginPath()
                for (let k = 0; k < 6; k++) {{ const a = k * (Math.PI / 3); if (k === 0) ctx.moveTo(Math.cos(a) * r, Math.sin(a) * r); else ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r) }}
                ctx.closePath()
            }} else if (otype === "star") {{
                ctx.beginPath()
                for (let k = 0; k < 10; k++) {{ const a = -Math.PI * 0.5 + k * (Math.PI / 5); const sr = (k % 2 === 0) ? r : (r * 0.44); if (k === 0) ctx.moveTo(Math.cos(a) * sr, Math.sin(a) * sr); else ctx.lineTo(Math.cos(a) * sr, Math.sin(a) * sr) }}
                ctx.closePath()
            }} else if (otype === "diamond") {{
                ctx.beginPath(); ctx.moveTo(0, -r); ctx.lineTo(r, 0); ctx.lineTo(0, r); ctx.lineTo(-r, 0); ctx.closePath()
            }} else if (otype === "line") {{
                ctx.beginPath(); ctx.moveTo(-r, 0); ctx.lineTo(r, 0); ctx.lineCap = "round"
            }} else if (otype === "arc") {{
                ctx.beginPath(); ctx.arc(0, 0, r, -Math.PI * 0.78, Math.PI * 0.22); ctx.lineCap = "round"
            }}
            if (otype === "line" || otype === "arc") {{
                if (shStyle === "glow") {{
                    ctx.lineWidth = Math.max(4, swVal * 2.6)
                    ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, al * 0.24); ctx.stroke()
                }}
                ctx.lineWidth = Math.max(2, swVal)
                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke()
            }} else if (shStyle === "outline") {{
                ctx.lineWidth = Math.max(1.5, swVal)
                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke()
            }} else if (shStyle === "glow") {{
                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, al * 0.24); ctx.fill()
                ctx.lineWidth = Math.max(1.5, swVal)
                ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.stroke()
            }} else {{
                ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, Math.min(1, al)); ctx.fill()
            }}
        }}
        ctx.restore()
    }}

    function _stepSpawns(bass, _drawQueue) {{
        if (!_spawns || _spawns.length === 0) return
        const alive = []
        for (let i = 0; i < _spawns.length; i++) {{
            const sp = _spawns[i]
            if (!sp || sp.dead) continue
            const fn = _spawnRunners[sp.id]
            if (!fn) continue
            fn(sp, bass, _drawQueue)
            if (!sp.dead) alive.push(sp)
        }}
        _spawns = alive
    }}

    property var _hbPrev: ({{}})
    property var _hbActive: ({{}})
    property var _hbClickSeq: ({{}})
    property var _hbZoneKeys: ({{}})

    function updateHitboxZone(tag, idx, x, y, rx, ry, rotRad, isRound, sense) {{
        const key = String(tag || "").trim()
        if (!key) return
        _hbZones[key] = {{
            idx: idx, x: x, y: y,
            rx: Math.max(8, rx), ry: Math.max(8, ry),
            rot: rotRad || 0, round: !!isRound,
            sense: String(sense || "object")
        }}
    }}

    function _ptInZone(z, px, py) {{
        const dx = px - z.x, dy = py - z.y
        let lx = dx, ly = dy
        if (Math.abs(z.rot) > 0.0001) {{
            const c = Math.cos(-z.rot), s = Math.sin(-z.rot)
            lx = dx * c - dy * s
            ly = dx * s + dy * c
        }}
        const nx = lx / Math.max(8, z.rx), ny = ly / Math.max(8, z.ry)
        if (z.round) return (nx * nx + ny * ny) <= 1.0
        return Math.abs(nx) <= 1.0 && Math.abs(ny) <= 1.0
    }}

    function _obbOverlap(ax, ay, arx, ary, arot, bx, by, brx, bry, brot) {{
        const ca = Math.cos(arot), sa = Math.sin(arot)
        const cb = Math.cos(brot), sb = Math.sin(brot)
        const dx = bx - ax, dy = by - ay
        const axes = [
            [ca, sa], [-sa, ca],
            [cb, sb], [-sb, cb]
        ]
        for (let i = 0; i < 4; i++) {{
            const ux = axes[i][0], uy = axes[i][1]
            const dist = Math.abs(dx * ux + dy * uy)
            const ra = arx * Math.abs(ca * ux + sa * uy) + ary * Math.abs(-sa * ux + ca * uy)
            const rb = brx * Math.abs(cb * ux + sb * uy) + bry * Math.abs(-sb * ux + cb * uy)
            if (dist > ra + rb) return false
        }}
        return true
    }}

    function _circleRectOverlap(cx, cy, crx, cry, crot, rx0, ry0, rrx, rry, rrot) {{
        const dx = cx - rx0, dy = cy - ry0
        const cr = Math.cos(-rrot), sr = Math.sin(-rrot)
        const lx = dx * cr - dy * sr
        const ly = dx * sr + dy * cr
        const clx = Math.max(-rrx, Math.min(rrx, lx))
        const cly = Math.max(-rry, Math.min(rry, ly))
        const px = lx - clx, py = ly - cly
        if (px * px + py * py <= 0.0001) return true
        const dAng = Math.atan2(py, px) + rrot - crot
        const effR = Math.hypot(Math.cos(dAng) * crx, Math.sin(dAng) * cry)
        return (px * px + py * py) <= effR * effR
    }}

    function _shapeOverlapZone(z, ox, oy, rx, ry, rot, isRound) {{
        if (z.round && isRound) {{
            const dx = ox - z.x, dy = oy - z.y
            const d2 = dx * dx + dy * dy
            if (d2 <= 0.0001) return true
            const ang = Math.atan2(dy, dx)
            const r1 = Math.hypot(Math.cos(ang - z.rot) * z.rx, Math.sin(ang - z.rot) * z.ry)
            const r2 = Math.hypot(Math.cos(ang - rot) * rx, Math.sin(ang - rot) * ry)
            return d2 <= (r1 + r2) * (r1 + r2)
        }}
        if (z.round && !isRound) return _circleRectOverlap(z.x, z.y, z.rx, z.ry, z.rot, ox, oy, rx, ry, rot)
        if (!z.round && isRound) return _circleRectOverlap(ox, oy, rx, ry, rot, z.x, z.y, z.rx, z.ry, z.rot)
        return _obbOverlap(z.x, z.y, z.rx, z.ry, z.rot, ox, oy, rx, ry, rot)
    }}

    function _rectOverlapZone(z, wx, wy, ww, wh) {{
        const cx = wx + ww * 0.5, cy = wy + wh * 0.5
        return _shapeOverlapZone(z, cx, cy, Math.max(4, ww * 0.5), Math.max(4, wh * 0.5), 0, false)
    }}

    function clearDoneHbSiblings(layerIdx, zname, keepKey) {{
        const grp = String(layerIdx) + ":" + String(zname)
        const arr = _hbZoneKeys[grp]
        if (!arr) return
        for (let i = 0; i < arr.length; i++) {{
            const k = arr[i]
            if (k === keepKey) continue
            const st = _thStates[k]
            if (st && st.done) {{
                delete _thStates[k]
                _hbActive[k] = false
            }}
        }}
    }}

    function _clamp(v, lo, hi) {{ return Math.max(lo, Math.min(hi, v)) }}

    function updateLayerPos(name, idx, x, y) {{
        const k = String(name || "").trim()
        if (!k) return
        const rec = {{ idx: idx, x: x, y: y }}
        _layerPos[k] = rec
        _layerPos[k.toLowerCase()] = rec
    }}

    function calcProx(target, radU, curve, ox, oy) {{
        const radPx = Math.max(1.0, Number(radU || 25) * root._u)
        let dist = 1e9
        if (Array.isArray(target) && target.length >= 2) {{
            const tx = root._cx + Number(target[0] || 0) * root._u
            const ty = root._cy + Number(target[1] || 0) * root._u * root._ySign
            dist = Math.hypot(tx - ox, ty - oy)
        }} else {{
            const tStr = String(target || "@cursor").trim()
            const tLow = tStr.toLowerCase()
            if (tLow === "@cursor" || tLow === "cursor" || tLow === "") {{
                if (!root.cursorActive || root.inputMode === "off") return 0.0
                dist = Math.hypot(root.cursorX - ox, root.cursorY - oy)
            }} else if (tLow === "@win" || tLow === "window" || tLow === "win") {{
                const ws = root.winRects || []
                if (ws.length === 0) return 0.0
                for (let i = 0; i < ws.length; i++) {{
                    const w = ws[i]
                    if (!w) continue
                    const wx = Number(w.x || 0), wy = Number(w.y || 0)
                    const ww = Number(w.w || 0), wh = Number(w.h || 0)
                    const cx = Math.max(wx, Math.min(ox, wx + ww))
                    const cy = Math.max(wy, Math.min(oy, wy + wh))
                    const d = Math.hypot(ox - cx, oy - cy)
                    if (d < dist) dist = d
                }}
            }} else {{
                const z = _hbZones[tStr]
                if (z && z.idx !== root._curLayerIdx) {{
                    dist = Math.hypot(z.x - ox, z.y - oy)
                }} else {{
                    const lp = _layerPos[tStr] || _layerPos[tLow]
                    if (lp && lp.idx !== root._curLayerIdx) {{
                        dist = Math.hypot(lp.x - ox, lp.y - oy)
                    }} else {{
                        return 0.0
                    }}
                }}
            }}
        }}
        const u = Math.max(0.0, Math.min(1.0, 1.0 - dist / radPx))
        const cv = String(curve || "smooth").toLowerCase()
        if (cv === "linear" || cv === "lin") return u
        if (cv === "ease_in" || cv === "quad" || cv === "sharp") return u * u
        if (cv === "ease_out" || cv === "soft") return 1.0 - (1.0 - u) * (1.0 - u)
        if (cv === "step" || cv === "hard") return u > 0 ? 1.0 : 0.0
        return u * u * (3.0 - 2.0 * u)
    }}

    function evalHitboxTrigger(hbKey, zname, senseOv, selfIdx, ox, oy, rx, ry, rot, isRound) {{
        const grp = String(selfIdx) + ":" + String(zname)
        if (!_hbZoneKeys[grp]) _hbZoneKeys[grp] = [hbKey]
        else if (_hbZoneKeys[grp].indexOf(hbKey) < 0) _hbZoneKeys[grp].push(hbKey)

        const z = _hbZones[zname]
        if (!z) return {{ now: false, enter: false, exit: false, isClick: false }}
        const mode = senseOv || z.sense || "object"
        if (mode === "click") {{
            const lastSeq = _hbClickSeq[hbKey] || 0
            let hit = false
            if (root.inputMode === "clicks" && root.clickSeq > lastSeq) {{
                _hbClickSeq[hbKey] = root.clickSeq
                hit = _ptInZone(z, root.clickX, root.clickY)
            }}
            return {{ now: hit, enter: hit, exit: false, isClick: true }}
        }}
        let now = false
        if (mode === "cursor") {{
            now = (root.inputMode !== "off" && root.cursorActive && _ptInZone(z, root.cursorX, root.cursorY))
        }} else if (mode === "window") {{
            const ws = root.winRects || []
            for (let i = 0; i < ws.length; i++) {{
                const w = ws[i]
                if (w && _rectOverlapZone(z, Number(w.x || 0), Number(w.y || 0), Number(w.w || 0), Number(w.h || 0))) {{ now = true; break }}
            }}
        }} else {{
            if (z.idx !== selfIdx) now = _shapeOverlapZone(z, ox, oy, rx, ry, rot, isRound)
        }}
        const prev = !!_hbPrev[hbKey]
        _hbPrev[hbKey] = now
        return {{ now: now, enter: (now && !prev), exit: (!now && prev), isClick: false }}
    }}

    property var _zRt: ({{ queues: [[]] }})
    property var _bandZs: [0]
    property real _bandZ0: 0
    property var _hitBoxes: ({{}})

    function updateHitBox(idx, x, y, rx, ry, rotRad, isRound, zVal) {{
        const zv = (zVal !== undefined) ? zVal : 0
        let hb = _hitBoxes[idx]
        if (!hb) {{
            hb = {{ x: x, y: y, rx: rx, ry: ry, rot: rotRad, round: !!isRound, z: zv }}
            _hitBoxes[idx] = hb
        }} else {{
            hb.x = x; hb.y = y; hb.rx = rx; hb.ry = ry; hb.rot = rotRad; hb.round = !!isRound; hb.z = zv
        }}
    }}

    function hitTestLayer(idx, px, py) {{
        const hb = _hitBoxes[idx]
        if (!hb) return false
        const dx = px - hb.x
        const dy = py - hb.y
        let lx = dx, ly = dy
        if (hb.rot && Math.abs(hb.rot) > 0.0001) {{
            const c = Math.cos(-hb.rot), s = Math.sin(-hb.rot)
            lx = dx * c - dy * s
            ly = dx * s + dy * c
        }}
        const rx = Math.max(14, Number(hb.rx || 40))
        const ry = Math.max(14, Number(hb.ry || 40))
        const nx = lx / rx
        const ny = ly / ry
        if (hb.round) return (nx * nx + ny * ny) <= 1.0
        return Math.abs(nx) <= 1.0 && Math.abs(ny) <= 1.0
    }}

    function samplePathDist(pts, distPx, mode) {{
        if (!pts || pts.length === 0) return [root._cx, root._cy]
        if (pts.length === 1) return pts[0]
        const closed = (mode === "loop")
        const n = pts.length
        const segCount = closed ? n : (n - 1)
        let total = 0
        const lens = new Array(segCount)
        for (let i = 0; i < segCount; i++) {{
            const a = pts[i], b = pts[(i + 1) % n]
            const d = Math.hypot(b[0] - a[0], b[1] - a[1])
            lens[i] = d
            total += d
        }}
        if (total < 0.001) return pts[0]
        let target = Math.max(0, Number(distPx || 0))
        if (mode === "pingpong") {{
            const span = total * 2.0
            const m = target % span
            target = (m <= total) ? m : (span - m)
        }} else if (mode === "once") {{
            target = Math.min(total, target)
        }} else {{
            target = target % total
        }}
        let acc = 0
        for (let i = 0; i < segCount; i++) {{
            const seg = lens[i]
            if (acc + seg >= target || i === segCount - 1) {{
                const a = pts[i], b = pts[(i + 1) % n]
                const k = seg > 0.0001 ? Math.max(0, Math.min(1, (target - acc) / seg)) : 0
                return [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k]
            }}
            acc += seg
        }}
        return pts[0]
    }}

    function spawnRipple(x, y, power, btn) {{
        const next = ripples.slice(-11)
        next.push({{ x: x, y: y, age: 0.0, power: power || 1.0, btn: btn || 1 }})
        ripples = next
    }}

    function spawnBurst(x, y, cnt) {{
        const next = bursts.slice(-40)
        const n = Math.min(24, Math.max(4, cnt || 10))
        for (let i = 0; i < n; i++) {{
            const a = (i / n) * Math.PI * 2 + Math.random() * 0.4
            const sp = (120 + Math.random() * 220) * root._s
            next.push({{ x: x, y: y, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp, age: 0.0 }})
        }}
        bursts = next
    }}

    onClickSeqChanged: {{
        if (clickSeq <= 0 || inputMode !== "clicks") return
        {click_body}
    }}

    Timer {{
        interval: 16
        repeat: true
        running: !root.paused
        onTriggered: {{
            const dt = 0.016
            root.t += dt
            if (root._delayedTasks.length > 0) {{
                const _rem = [], _run = []
                for (let _ti = 0; _ti < root._delayedTasks.length; _ti++) {{
                    const _tk = root._delayedTasks[_ti]
                    if (root.t >= _tk.due) _run.push(_tk.fn)
                    else _rem.push(_tk)
                }}
                if (_run.length > 0) {{
                    root._delayedTasks = _rem
                    for (let _ri = 0; _ri < _run.length; _ri++) _run[_ri]()
                }}
            }}
            if (root.ripples.length > 0) {{
                const kept = []
                for (let i = 0; i < root.ripples.length; i++) {{
                    const r = root.ripples[i]
                    const na = r.age + dt * 1.15
                    if (na < 1.0) kept.push({{ x: r.x, y: r.y, age: na, power: r.power, btn: r.btn }})
                }}
                root.ripples = kept
            }}
            if (root.bursts.length > 0) {{
                const kb = []
                for (let i = 0; i < root.bursts.length; i++) {{
                    const p = root.bursts[i]
                    const na = p.age + dt * 1.4
                    if (na < 1.0) kb.push({{ x: p.x + p.vx * dt, y: p.y + p.vy * dt, vx: p.vx * 0.96, vy: p.vy * 0.96, age: na }})
                }}
                root.bursts = kb
            }}
            root._stepScene()
        }}
    }}

    function _stepScene() {{
        const width = root.width
        const height = root.height
        if (width <= 0 || height <= 0) return
        const bass = root.bass
        const t = root.t
        const _drawQueue = [];
        const _qmlZs = [];
        root._hbZones = {{}};

{draw_body}

        root._stepSpawns(bass, _drawQueue);
        _drawQueue.sort(function(a, b) {{ return (a.z - b.z) || (a.ord - b.ord); }});
        const _bCnt = {band_count}
        const _bQueues = new Array(_bCnt + 1)
        for (let _bi = 0; _bi <= _bCnt; _bi++) _bQueues[_bi] = []
        if (_bCnt === 0) {{
            _bQueues[0] = _drawQueue;
        }} else {{
            _qmlZs.sort(function(a, b) {{ return a - b }})
            const _m = _qmlZs.length
            for (let _qi = 0; _qi < _drawQueue.length; _qi++) {{
                const _it = _drawQueue[_qi];
                let _slot = 0
                while (_slot < _m && _it.z > _qmlZs[_slot]) _slot++
                if (_slot > _bCnt) _slot = _bCnt
                _bQueues[_slot].push(_it)
            }}
            const _bz = new Array(_bCnt + 1)
            if (_m > 0) {{
                _bz[0] = _qmlZs[0] - 0.05
                for (let _k = 1; _k < _m; _k++) _bz[_k] = (_qmlZs[_k - 1] + _qmlZs[_k]) * 0.5
                for (let _k = _m; _k <= _bCnt; _k++) _bz[_k] = _qmlZs[_m - 1] + 0.5 + (_k - _m) * 0.1
            }} else {{
                for (let _k = 0; _k <= _bCnt; _k++) _bz[_k] = _k * 10
            }}
            root._bandZs = _bz
            root._bandZ0 = _bz[0]
        }}
        root._zRt.queues = _bQueues;
{band_paint_calls_js}
    }}

    onWidthChanged: if (paused) _stepScene()
    onHeightChanged: if (paused) _stepScene()
    onAccentChanged: if (paused) _stepScene()
    onBgChanged: if (paused) _stepScene()

    Canvas {{
        id: studioCanvas
        anchors.fill: parent
        z: root._bandZ0
        antialiasing: true
        onAvailableChanged: if (available) root._stepScene()
        onPaint: {{
            const ctx = getContext("2d")
            if (!ctx || width <= 0 || height <= 0) return

{bg_code}

            const q0 = (root._zRt && root._zRt.queues && root._zRt.queues[0]) ? root._zRt.queues[0] : []
            for (let _qi = 0; _qi < q0.length; _qi++) q0[_qi].draw(ctx)

{studio_canvas_fx_js}
        }}
    }}{band_canvases_qml}{text_items_qml}
}}
"""

def cmd_compile_studio_line(cid: str, rev: str) -> None:
    try:
        raw = sys.stdin.readline()
        studio = json.loads(raw)
        if not isinstance(studio, dict):
            raise ValueError("studio payload must be JSON object")
        pkg_dir = CANVAS_DIR / cid
        if pkg_dir.is_dir():
            (pkg_dir / "studio.json").write_text(json.dumps(studio, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        man = read_json_safe(pkg_dir / "manifest.json", {}) if pkg_dir.is_dir() else {}
        t = man.get("title")
        if isinstance(t, dict):
            t = t.get("en") or t.get("ru") or cid
        dsl_warnings: list[str] = []
        code = compile_studio_to_qml(studio, str(t or cid), dsl_warnings)
        draft_path, rev_dir = _write_revision_draft(cid, rev, code)
        safe, issues = sandbox_check(draft_path, rev_dir)
        emit({"ok": True, "path": str(draft_path), "code": code, "safe": safe, "issues": issues, "dslWarnings": dsl_warnings})
    except Exception as e:
        emit({"ok": False, "error": str(e)})

NITRA_DATA_DIR = HOME / ".local" / "share" / "nitra"
NITRA_STATE_FILE = Path("/tmp/qs_nitra_state")

CANVAS_API_SYSTEM_PROMPT = (
    "You are Sonara Studio's QML Canvas Builder for Hyprland + Quickshell (Qt6 QML).\n"
    "Output ONLY complete, valid Qt6 QML code for main.qml (no explanations outside code).\n"
    "Rules:\n"
    "1. Allowed imports ONLY: `import QtQuick` (and optionally `import QtQuick.Shapes`). "
    "NEVER import Quickshell, Quickshell.Io, QtQuick.Controls, QtQuick.Dialogs, Process, XMLHttpRequest, WebSocket, or FileDialog.\n"
    "2. Root must be `Item { id: root; anchors.fill: parent ... }`.\n"
    "3. Declare needed CANVAS_API v1.1 input properties on root:\n"
    "   - `property var bars: []` (32 floats 0..1 from CAVA)\n"
    "   - `property color accent: \"#d8a6ff\"`, `property color bg: \"#0e1018\"` (Matugen palette)\n"
    "   - `property real cursorX: 0`, `property real cursorY: 0`, `property bool cursorActive: false`\n"
    "   - `property real clickX: 0`, `property real clickY: 0`, `property int clickButton: 0`, `property int clickSeq: 0`, `property string inputMode: \"clicks\"`\n"
    "   - `property var winRects: []` (array of {x,y,w,h,title,focused})\n"
    "   - `property real worldX: 0`, `property real worldY: 0` (-1..1 for 3x3 workspace parallax)\n"
    "   - `property string activeWin: \"\"`, `property string profileName: \"chroma-stack\"`, `property bool paused: false`, `property var cfg: ({})`\n"
    "   - Optional SFX output: `property string soundFile: \"\"`, `property real soundVol: 0.75`, `property int soundSeq: 0`\n"
    "4. Pause all Timers when `root.paused` is true (`running: !root.paused`).\n"
    "5. Use Qt6 Canvas (`getContext(\"2d\")`) and/or pure QtQuick Items. Guard `if (!ctx || width <= 0 || height <= 0) return`.\n"
    "6. Never use external file paths or network URLs. Keep 60 FPS smooth and visually polished.\n"
)


def _read_env_file(p: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not p.is_file():
        return out
    try:
        for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
            s = line.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            if s.startswith("export "):
                s = s[7:].strip()
            k, v = s.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k and v:
                out[k] = v
    except Exception:
        pass
    return out


def _collect_ai_keys() -> dict[str, str]:
    merged: dict[str, str] = {}
    for cand in (
        NITRA_DATA_DIR / ".env",
        HOME / ".config" / "nitra" / ".env",
        HOME / ".config" / "sonara" / ".env",
    ):
        merged.update(_read_env_file(cand))
    for k in (
        "GOOGLE_API_KEY", "GEMINI_API_KEY",
        "NVIDIA_API_KEY", "OPENROUTER_API_KEY",
        "GROQ_API_KEY", "MISTRAL_API_KEY",
        "OLLAMA_HOST", "OLLAMA_URL", "OLLAMA_MODEL",
    ):
        ev = os.environ.get(k, "").strip()
        if ev:
            merged[k] = ev
    return merged


def _detect_ollama_models(base_url: str) -> list[str]:
    import urllib.request
    url = base_url.rstrip("/") + "/api/tags"
    try:
        req = urllib.request.Request(url, method="GET")
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            return [str(m.get("name") or "") for m in (data.get("models") or []) if m.get("name")]
    except Exception:
        return []


def _get_ai_identity() -> tuple[str, str]:
    name = "Sonara AI"
    badge = "AI"
    st = read_json_safe(NITRA_STATE_FILE, {})
    if isinstance(st, dict):
        if st.get("name"):
            name = str(st["name"])
        if st.get("badge"):
            badge = str(st["badge"])
    per = read_json_safe(NITRA_DATA_DIR / "persona.json", {})
    if isinstance(per, dict):
        if name == "Sonara AI" and per.get("name"):
            name = str(per["name"])
        if badge == "AI" and per.get("badge"):
            badge = str(per["badge"])
    return name, badge


def _available_ai_providers() -> tuple[list[dict[str, Any]], dict[str, str]]:
    keys = _collect_ai_keys()
    providers: list[dict[str, Any]] = []
    if keys.get("GOOGLE_API_KEY") or keys.get("GEMINI_API_KEY"):
        providers.append({"id": "gemini", "label": "Gemini", "model": "gemini-2.5-flash"})
    if keys.get("NVIDIA_API_KEY"):
        providers.append({"id": "nvidia", "label": "NVIDIA NIM", "model": "meta/llama-3.3-70b-instruct"})
    if keys.get("OPENROUTER_API_KEY"):
        providers.append({"id": "openrouter", "label": "OpenRouter", "model": "google/gemini-2.0-flash-001"})
    if keys.get("GROQ_API_KEY"):
        providers.append({"id": "groq", "label": "Groq", "model": "llama-3.3-70b-versatile"})
    if keys.get("MISTRAL_API_KEY"):
        providers.append({"id": "mistral", "label": "Mistral", "model": "mistral-small-latest"})

    ollama_url = keys.get("OLLAMA_HOST") or keys.get("OLLAMA_URL") or "http://127.0.0.1:11434"
    if not ollama_url.startswith("http"):
        ollama_url = "http://" + ollama_url
    ol_models = _detect_ollama_models(ollama_url)
    if ol_models:
        pref = keys.get("OLLAMA_MODEL") or ""
        chosen = pref if pref in ol_models else next((m for m in ol_models if any(k in m.lower() for k in ("qwen", "coder", "llama", "gemma", "mistral"))), ol_models[0])
        providers.append({"id": "ollama", "label": "Ollama", "model": chosen, "models": ol_models, "url": ollama_url})
    return providers, keys


def _extract_qml_from_llm(text: str) -> str:
    s = str(text or "").strip()
    m = re.search(r"```(?:qml|javascript|js)?\s*\n([\s\S]*?)```", s, re.IGNORECASE)
    if m:
        s = m.group(1).strip()
    idx = s.find("import QtQuick")
    if 0 < idx < 400:
        head = s[:idx].splitlines()
        title_lines = [ln for ln in head[-2:] if ln.strip().startswith("//")]
        s = ("\n".join(title_lines) + "\n" if title_lines else "") + s[idx:]
    return s.strip() + "\n"


def _call_http_json(url: str, payload: dict[str, Any], headers: dict[str, str], timeout: int = 60) -> dict[str, Any]:
    import urllib.error
    import urllib.request
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8", errors="replace"))
    except urllib.error.HTTPError as he:
        detail = ""
        try:
            detail = he.read().decode("utf-8", errors="replace")[:260]
        except Exception:
            pass
        raise RuntimeError(f"HTTP {he.code}: {detail or he.reason}")


def _call_ai_provider(prov: dict[str, Any], keys: dict[str, str], user_msg: str) -> str:
    pid = prov["id"]
    model = prov["model"]

    if pid == "gemini":
        key = keys.get("GOOGLE_API_KEY") or keys.get("GEMINI_API_KEY") or ""
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={key}"
        data = _call_http_json(
            url,
            {
                "system_instruction": {"parts": [{"text": CANVAS_API_SYSTEM_PROMPT}]},
                "contents": [{"role": "user", "parts": [{"text": user_msg}]}],
                "generationConfig": {"temperature": 0.35},
            },
            {"Content-Type": "application/json"},
        )
        cands = data.get("candidates") or []
        parts = ((cands[0].get("content") or {}).get("parts") or []) if cands else []
        txt = "".join(str(p.get("text") or "") for p in parts)
        if not txt.strip():
            raise RuntimeError("Empty Gemini response")
        return txt

    if pid == "ollama":
        url = str(prov.get("url") or "http://127.0.0.1:11434").rstrip("/") + "/api/chat"
        data = _call_http_json(
            url,
            {
                "model": model,
                "stream": False,
                "messages": [
                    {"role": "system", "content": CANVAS_API_SYSTEM_PROMPT},
                    {"role": "user", "content": user_msg},
                ],
            },
            {"Content-Type": "application/json"},
            timeout=90,
        )
        txt = str((data.get("message") or {}).get("content") or "")
        if not txt.strip():
            raise RuntimeError("Empty Ollama response")
        return txt

    endpoints = {
        "nvidia": ("https://integrate.api.nvidia.com/v1/chat/completions", keys.get("NVIDIA_API_KEY", "")),
        "openrouter": ("https://openrouter.ai/api/v1/chat/completions", keys.get("OPENROUTER_API_KEY", "")),
        "groq": ("https://api.groq.com/openai/v1/chat/completions", keys.get("GROQ_API_KEY", "")),
        "mistral": ("https://api.mistral.ai/v1/chat/completions", keys.get("MISTRAL_API_KEY", "")),
    }
    url, key = endpoints[pid]
    headers = {"Content-Type": "application/json", "Authorization": f"Bearer {key}"}
    if pid == "openrouter":
        headers["HTTP-Referer"] = "https://github.com/D1maS22/Sonara"
        headers["X-Title"] = "Sonara Studio"
    data = _call_http_json(
        url,
        {
            "model": model,
            "temperature": 0.35,
            "messages": [
                {"role": "system", "content": CANVAS_API_SYSTEM_PROMPT},
                {"role": "user", "content": user_msg},
            ],
        },
        headers,
    )
    choices = data.get("choices") or []
    txt = str(((choices[0].get("message") or {}).get("content")) or "") if choices else ""
    if not txt.strip():
        raise RuntimeError(f"Empty {pid} response")
    return txt


def cmd_ai_info() -> None:
    state = read_json_safe(STATE_JSON, {})
    ai_enabled = bool(state.get("aiEnabled", True)) if isinstance(state, dict) else True
    name, badge = _get_ai_identity()
    providers, _ = _available_ai_providers() if ai_enabled else ([], {})
    emit({
        "ok": True,
        "aiEnabled": ai_enabled,
        "name": name,
        "badge": badge,
        "providers": [{"id": p["id"], "label": p["label"], "model": p["model"]} for p in providers],
    })


def cmd_ai_build_line(cid: str, rev: str) -> None:
    try:
        state = read_json_safe(STATE_JSON, {})
        if isinstance(state, dict) and not bool(state.get("aiEnabled", True)):
            emit({"ok": False, "error": "AI is disabled (--no-ai mode). Enable it in Settings -> AI & Memory."})
            return

        payload = json.loads(sys.stdin.readline())
        prompt = str(payload.get("prompt") or "").strip()
        cur_code = str(payload.get("code") or "")
        err_text = str(payload.get("error") or "").strip()
        req_prov = str(payload.get("provider") or "auto").strip().lower()
        mode = str(payload.get("mode") or "generate").strip().lower()

        providers, keys = _available_ai_providers()
        if not providers:
            emit({"ok": False, "error": "No AI keys (~/.local/share/nitra/.env) or running Ollama found."})
            return

        chosen = providers[0]
        if req_prov and req_prov != "auto":
            match = next((p for p in providers if p["id"] == req_prov), None)
            if match:
                chosen = match

        if mode == "fix" or err_text:
            user_msg = (
                "Fix the following Qt6 QML canvas for Sonara Studio.\n"
                f"ERROR TO FIX:\n{err_text}\n\n"
                + (f"Original user goal: {prompt}\n\n" if prompt else "")
                + f"CURRENT BROKEN main.qml:\n```qml\n{cur_code[:18000]}\n```\n\n"
                "Return the COMPLETE fixed main.qml only."
            )
        else:
            if not prompt:
                emit({"ok": False, "error": "Prompt is empty"})
                return
            user_msg = (
                f"User request for canvas '{cid}': {prompt}\n\n"
                + (f"Current main.qml (modify or rebuild cleanly as requested):\n```qml\n{cur_code[:14000]}\n```\n\n" if cur_code.strip() else "")
                + "Return the COMPLETE valid Qt6 QML code for main.qml only."
            )

        raw_reply = _call_ai_provider(chosen, keys, user_msg)
        qml_code = _extract_qml_from_llm(raw_reply)
        if "import QtQuick" not in qml_code or "{" not in qml_code:
            raise RuntimeError("AI reply did not contain valid QtQuick QML")

        draft_path, rev_dir = _write_revision_draft(cid, rev, qml_code)
        safe, issues = sandbox_check(draft_path, rev_dir)
        emit({
            "ok": True,
            "path": str(draft_path),
            "code": qml_code,
            "safe": safe,
            "issues": issues,
            "provider": chosen["label"],
            "model": chosen["model"],
        })
    except Exception as e:
        emit({"ok": False, "error": str(e)})


# ==============================================================================
# SONARA STUDIO — WORKSHOP 1-CLICK PUBLISH & HELPERS
# ==============================================================================
STUDIO_PUBLISH_CFG_FILE = HOME / ".config" / "sonara" / "studio_publish.json"
DEFAULT_PUBLISH_CFG: dict[str, Any] = {
    "repoPath": "",
    "branch": "workshop",
    "remote": "origin",
    "autoPush": True,
    "githubRepo": "D1maS22/Sonara",
}


def _load_publish_cfg() -> dict[str, Any]:
    cfg = dict(DEFAULT_PUBLISH_CFG)
    raw = read_json_safe(STUDIO_PUBLISH_CFG_FILE, {})
    if isinstance(raw, dict):
        for k in DEFAULT_PUBLISH_CFG:
            if k in raw and raw[k] is not None:
                cfg[k] = raw[k]
    cfg["repoPath"] = str(cfg.get("repoPath") or "").strip()
    cfg["branch"] = str(cfg.get("branch") or "workshop").strip() or "workshop"
    cfg["remote"] = str(cfg.get("remote") or "origin").strip() or "origin"
    cfg["autoPush"] = bool(cfg.get("autoPush", True))
    cfg["githubRepo"] = str(cfg.get("githubRepo") or "D1maS22/Sonara").strip() or "D1maS22/Sonara"
    return cfg


def _save_publish_cfg(cfg: dict[str, Any]) -> dict[str, Any]:
    clean = dict(DEFAULT_PUBLISH_CFG)
    for k in DEFAULT_PUBLISH_CFG:
        if k in cfg and cfg[k] is not None:
            clean[k] = cfg[k]
    clean["repoPath"] = str(clean.get("repoPath") or "").strip()
    clean["branch"] = str(clean.get("branch") or "workshop").strip() or "workshop"
    clean["remote"] = str(clean.get("remote") or "origin").strip() or "origin"
    clean["autoPush"] = bool(clean.get("autoPush", True))
    clean["githubRepo"] = str(clean.get("githubRepo") or "D1maS22/Sonara").strip() or "D1maS22/Sonara"
    STUDIO_PUBLISH_CFG_FILE.parent.mkdir(parents=True, exist_ok=True)
    STUDIO_PUBLISH_CFG_FILE.write_text(json.dumps(clean, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return clean


def _inspect_workshop_repo(repo_str: str, expected_branch: str = "workshop") -> dict[str, Any]:
    rp_s = str(repo_str or "").strip()
    if not rp_s:
        return {"ready": False, "state": "empty", "currentBranch": "", "detail": "Select local workshop git directory"}
    rp = Path(rp_s).expanduser()
    if not rp.is_dir():
        return {"ready": False, "state": "missing", "currentBranch": "", "detail": f"Directory not found: {rp}"}
    try:
        r = subprocess.run(
            ["git", "-C", str(rp), "rev-parse", "--abbrev-ref", "HEAD"],
            text=True, capture_output=True, timeout=5,
        )
        if r.returncode != 0:
            return {"ready": False, "state": "not_git", "currentBranch": "", "detail": "Not a git repository/worktree"}
        cur_br = r.stdout.strip()
        if expected_branch and cur_br != expected_branch:
            return {
                "ready": False,
                "state": "wrong_branch",
                "currentBranch": cur_br,
                "detail": f"Branch is '{cur_br}', expected '{expected_branch}'",
            }
        return {"ready": True, "state": "ready", "currentBranch": cur_br, "detail": f"Git ready ({cur_br})"}
    except Exception as e:
        return {"ready": False, "state": "error", "currentBranch": "", "detail": str(e)}


def cmd_publish_config_get() -> None:
    cfg = _load_publish_cfg()
    repo_info = _inspect_workshop_repo(cfg["repoPath"], cfg["branch"])
    emit({"ok": True, "config": cfg, "repoStatus": repo_info})


def cmd_publish_config_save_line() -> None:
    try:
        raw = sys.stdin.readline()
        data = json.loads(raw) if raw.strip() else {}
        if not isinstance(data, dict):
            data = {}
        cur = _load_publish_cfg()
        cur.update(data)
        saved = _save_publish_cfg(cur)
        repo_info = _inspect_workshop_repo(saved["repoPath"], saved["branch"])
        emit({"ok": True, "config": saved, "repoStatus": repo_info})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_publish_pick_dir() -> None:
    cfg = _load_publish_cfg()
    start_dir = str(Path(cfg["repoPath"]).expanduser()) if cfg["repoPath"] and Path(cfg["repoPath"]).expanduser().is_dir() else str(HOME)
    picked = ""
    try:
        if shutil.which("zenity"):
            r = subprocess.run(
                ["zenity", "--file-selection", "--directory", "--title=Select Sonara Workshop Git Folder", f"--filename={start_dir}/"],
                text=True, capture_output=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
        elif shutil.which("kdialog"):
            r = subprocess.run(
                ["kdialog", "--getexistingdirectory", start_dir, "--title", "Select Sonara Workshop Git Folder"],
                text=True, capture_output=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
        elif shutil.which("yad"):
            r = subprocess.run(
                ["yad", "--file", "--directory", "--title=Select Sonara Workshop Git Folder", f"--filename={start_dir}/"],
                text=True, capture_output=True, timeout=180,
            )
            if r.returncode == 0:
                picked = r.stdout.strip()
        else:
            emit({"ok": False, "error": "No folder picker (zenity/kdialog/yad) found; enter path manually."})
            return
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return

    if not picked:
        emit({"ok": True, "cancelled": True, "config": cfg, "repoStatus": _inspect_workshop_repo(cfg["repoPath"], cfg["branch"])})
        return

    cfg["repoPath"] = picked
    saved = _save_publish_cfg(cfg)
    emit({"ok": True, "cancelled": False, "config": saved, "repoStatus": _inspect_workshop_repo(saved["repoPath"], saved["branch"])})


def _build_canvas_package_data(cid: str, payload: dict[str, Any]) -> dict[str, Any]:
    import hashlib
    import zipfile

    pkg_dir = CANVAS_DIR / cid
    pkg_dir.mkdir(parents=True, exist_ok=True)

    qml_path = pkg_dir / "main.qml"
    code = str(payload.get("code") or "")
    if code.strip():
        if qml_path.is_file():
            shutil.copy2(qml_path, qml_path.with_suffix(".qml.bak"))
        tmp_q = qml_path.with_suffix(".qml.tmp")
        tmp_q.write_text(code, encoding="utf-8")
        tmp_q.replace(qml_path)

    tmp_prev = str(payload.get("tmpPreview") or "").strip()
    if tmp_prev and Path(tmp_prev).is_file():
        shutil.move(tmp_prev, str(pkg_dir / "preview.png"))

    safe, issues = sandbox_check(qml_path, pkg_dir)
    if not safe:
        return {"ok": False, "error": "Sandbox blocked export: " + "; ".join(issues[:3]), "issues": issues}

    man_path = pkg_dir / "manifest.json"
    man = read_json_safe(man_path, {})
    if not isinstance(man, dict):
        man = {}

    title_str = str(payload.get("title") or cid).strip() or cid
    desc_str = str(payload.get("description") or "").strip()
    author_str = str(payload.get("author") or os.environ.get("USER", "Local")).strip() or "Local"
    version_str = str(payload.get("version") or "1.0.0").strip() or "1.0.0"

    raw_tags = payload.get("tags")
    if isinstance(raw_tags, str):
        tags = [t.strip().lower() for t in re.split(r"[,\s]+", raw_tags) if t.strip()]
    elif isinstance(raw_tags, list):
        tags = [str(t).strip().lower() for t in raw_tags if str(t).strip()]
    else:
        tags = []

    if "clickSeq" in code and "clicks" not in tags:
        tags.append("clicks")
    if "bars" in code and "audio" not in tags:
        tags.append("audio")
    if "cursorX" in code and "interactive" not in tags:
        tags.append("interactive")
    if not tags:
        tags = ["studio"]

    old_title = man.get("title") if isinstance(man.get("title"), dict) else {}
    old_desc = man.get("description") if isinstance(man.get("description"), dict) else {}
    title_i18n = dict(old_title)
    title_i18n.update({"en": title_str, "ru": title_str, "uk": title_str})
    desc_i18n = dict(old_desc)
    if desc_str:
        desc_i18n.update({"en": desc_str, "ru": desc_str, "uk": desc_str})

    man["schema"] = 1
    man["id"] = cid
    man["version"] = version_str
    man["author"] = author_str
    man["title"] = title_i18n
    man["description"] = desc_i18n
    man["tags"] = tags
    man["entry"] = "main.qml"
    man["preview"] = "preview.png" if (pkg_dir / "preview.png").is_file() else str(man.get("preview") or "preview.png")
    if "settings" not in man or not isinstance(man["settings"], list):
        man["settings"] = []

    man_path.write_text(json.dumps(man, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    include_studio = bool(payload.get("includeStudioJson", True))
    export_dir = (HOME / "Downloads") if (HOME / "Downloads").is_dir() else (HOME / ".cache" / "sonara" / "exports")
    export_dir.mkdir(parents=True, exist_ok=True)
    safe_ver = re.sub(r"[^0-9A-Za-z._-]", "_", version_str)
    zip_path = export_dir / f"{cid}-v{safe_ver}.sonara-canvas.zip"

    packed_files: list[str] = []
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for root_p, dirs, files in os.walk(pkg_dir):
            dirs[:] = [
                d for d in sorted(dirs)
                if not d.startswith(".") and d != "__pycache__" and ".bak" not in d.lower() and "_bak" not in d.lower()
            ]
            for fn in sorted(files):
                fl = fn.lower()
                if fn.startswith(".") or fn.endswith((".bak", ".tmp", ".pyc")) or ".bak" in fl or "_bak" in fl:
                    continue
                if fn == "studio.json" and not include_studio:
                    continue
                full_p = Path(root_p) / fn
                rel_p = full_p.relative_to(pkg_dir).as_posix()
                zf.write(full_p, arcname=f"{cid}/{rel_p}")
                packed_files.append(rel_p)

    sha256 = hashlib.sha256(zip_path.read_bytes()).hexdigest()
    size_kb = round(zip_path.stat().st_size / 1024.0, 1)

    if WORKSHOP_TOOL.is_file():
        try:
            subprocess.run(["python3", str(WORKSHOP_TOOL), "list-local"], capture_output=True, timeout=4)
        except Exception:
            pass

    return {
        "ok": True,
        "zipPath": str(zip_path),
        "sha256": sha256,
        "sizeKB": size_kb,
        "files": packed_files,
        "hasPreview": (pkg_dir / "preview.png").is_file(),
        "manifest": man,
        "catalogEntry": {
            "id": cid,
            "version": version_str,
            "author": author_str,
            "title": title_i18n,
            "description": desc_i18n,
            "tags": tags,
            "preview": f"previews/{cid}.png" if (pkg_dir / "preview.png").is_file() else "",
            "archive": f"packages/{zip_path.name}",
            "sha256": sha256,
            "sizeKB": size_kb,
            "files": {
                "archive": f"packages/{zip_path.name}",
                "preview": f"previews/{cid}.png" if (pkg_dir / "preview.png").is_file() else "",
                "sha256": sha256,
            },
        },
    }


def cmd_publish_workshop_line(cid: str) -> None:
    import zipfile

    try:
        payload = json.loads(sys.stdin.readline())
        cfg = _load_publish_cfg()
        repo_str = str(payload.get("repoPath") if payload.get("repoPath") is not None else cfg["repoPath"]).strip()
        branch = str(payload.get("branch") if payload.get("branch") is not None else cfg["branch"]).strip() or "workshop"
        remote = str(payload.get("remote") if payload.get("remote") is not None else cfg["remote"]).strip() or "origin"
        auto_push = bool(payload.get("autoPush") if payload.get("autoPush") is not None else cfg["autoPush"])

        _save_publish_cfg({
            "repoPath": repo_str,
            "branch": branch,
            "remote": remote,
            "autoPush": auto_push,
            "githubRepo": cfg["githubRepo"],
        })

        repo_info = _inspect_workshop_repo(repo_str, branch)
        if not repo_info["ready"]:
            emit({"ok": False, "error": repo_info["detail"], "repoStatus": repo_info})
            return

        built = _build_canvas_package_data(cid, payload)
        if not built.get("ok"):
            emit(built)
            return

        ws_dir = Path(repo_str).expanduser()
        pkg_dir = ws_dir / "packages"
        prev_dir = ws_dir / "previews"
        pkg_dir.mkdir(parents=True, exist_ok=True)
        prev_dir.mkdir(parents=True, exist_ok=True)

        zip_path = Path(built["zipPath"])
        zname = zip_path.name
        for old_z in pkg_dir.glob(f"{cid}-v*.sonara-canvas.zip"):
            if old_z.name != zname:
                old_z.unlink()
        shutil.copy2(zip_path, pkg_dir / zname)

        prev_rel = ""
        with zipfile.ZipFile(zip_path, "r") as zf:
            prev_in_zip = next((n for n in zf.namelist() if n.endswith("/preview.png") or n == "preview.png"), None)
            if prev_in_zip:
                (prev_dir / f"{cid}.png").write_bytes(zf.read(prev_in_zip))
                prev_rel = f"previews/{cid}.png"

        idx_path = ws_dir / "index.json"
        index_data = read_json_safe(idx_path, {"schema": 1, "items": []})
        if not isinstance(index_data, dict) or not isinstance(index_data.get("items"), list):
            index_data = {"schema": 1, "items": []}

        entry = dict(built["catalogEntry"])
        entry["preview"] = prev_rel
        if isinstance(entry.get("files"), dict):
            entry["files"]["preview"] = prev_rel

        items = [it for it in index_data["items"] if isinstance(it, dict) and it.get("id")]
        replaced = False
        for i, it in enumerate(items):
            if str(it.get("id")) == cid:
                items[i] = entry
                replaced = True
                break
        if not replaced:
            items.append(entry)

        index_data["schema"] = int(index_data.get("schema") or 1)
        index_data["items"] = items
        idx_path.write_text(json.dumps(index_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

        git_env = dict(os.environ)
        git_env["GIT_TERMINAL_PROMPT"] = "0"

        def run_git(args: list[str], timeout: int = 30) -> subprocess.CompletedProcess:
            return subprocess.run(["git", "-C", str(ws_dir)] + args, text=True, capture_output=True, timeout=timeout, env=git_env)

        add_r = run_git(["add", "-A", "--", "index.json", "packages", "previews"])
        if add_r.returncode != 0:
            emit({"ok": False, "error": "git add failed: " + (add_r.stderr or add_r.stdout).strip()})
            return

        diff_r = run_git(["diff", "--cached", "--quiet"])
        commit_hash = ""
        committed = False
        ver_str = str(entry.get("version") or "1.0.0")
        if diff_r.returncode != 0:
            cm_r = run_git(["commit", "-m", f"feat(workshop): publish {cid} v{ver_str}"])
            if cm_r.returncode != 0:
                emit({"ok": False, "error": "git commit failed: " + (cm_r.stderr or cm_r.stdout).strip()})
                return
            committed = True

        rev_r = run_git(["rev-parse", "--short", "HEAD"])
        if rev_r.returncode == 0:
            commit_hash = rev_r.stdout.strip()

        pushed = False
        push_msg = ""
        if auto_push:
            pu_r = run_git(["push", remote, branch], timeout=60)
            if pu_r.returncode != 0:
                emit({
                    "ok": False,
                    "error": f"Committed ({commit_hash}), but git push failed: " + (pu_r.stderr or pu_r.stdout).strip(),
                    "zipPath": built["zipPath"],
                    "sha256": built["sha256"],
                    "manifest": built["manifest"],
                    "catalogEntry": entry,
                    "commitHash": commit_hash,
                })
                return
            pushed = True
            push_msg = f"Pushed to {remote}/{branch}"
        else:
            push_msg = f"Committed locally ({branch})" if committed else "No changes to commit"

        emit({
            "ok": True,
            "published": True,
            "committed": committed,
            "pushed": pushed,
            "commitHash": commit_hash,
            "publishSummary": f"{push_msg} · {commit_hash}" if commit_hash else push_msg,
            "zipPath": built["zipPath"],
            "sha256": built["sha256"],
            "sizeKB": built["sizeKB"],
            "files": built["files"],
            "manifest": built["manifest"],
            "catalogEntry": entry,
            "repoStatus": _inspect_workshop_repo(repo_str, branch),
        })
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def _copy_to_clipboard(text: str) -> bool:
    for cmd in (["wl-copy"], ["xclip", "-selection", "clipboard"], ["xsel", "--clipboard", "--input"]):
        if shutil.which(cmd[0]):
            try:
                subprocess.run(cmd, input=text.encode("utf-8"), timeout=3, check=True)
                return True
            except Exception:
                pass
    return False


def cmd_copy_text_line() -> None:
    try:
        data = json.loads(sys.stdin.readline())
        txt = str(data.get("text") or "")
        ok = _copy_to_clipboard(txt)
        emit({"ok": ok, "error": "" if ok else "No clipboard tool (wl-copy/xclip/xsel)"})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_open_path(target: str) -> None:
    try:
        p = Path(target).expanduser()
        open_target = str(p.parent if p.is_file() else p)
        if not shutil.which("xdg-open"):
            emit({"ok": False, "error": "xdg-open not found"})
            return
        subprocess.Popen(["xdg-open", open_target], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        emit({"ok": True, "path": open_target})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_open_submit_issue_line() -> None:
    import urllib.parse

    try:
        data = json.loads(sys.stdin.readline())
        cfg = _load_publish_cfg()
        gh_repo = str(data.get("githubRepo") or cfg["githubRepo"] or "D1maS22/Sonara").strip()
        entry = data.get("catalogEntry") or {}
        cid = str(entry.get("id") or data.get("id") or "canvas")
        ver = str(entry.get("version") or "1.0.0")
        author = str(entry.get("author") or "Community")
        zip_path = str(data.get("zipPath") or "")
        entry_json = json.dumps(entry, ensure_ascii=False, indent=2)

        _copy_to_clipboard(entry_json)

        title = f"[Workshop] {cid} v{ver}"
        body = (
            f"### Canvas Submission: `{cid}` v{ver}\n\n"
            f"- **Author:** {author}\n"
            f"- **Archive:** `{Path(zip_path).name if zip_path else cid + '.sonara-canvas.zip'}`\n"
            f"- **SHA-256:** `{entry.get('sha256', '')}`\n\n"
            f"**Attach your `.sonara-canvas.zip` file by dragging it below:**\n\n"
            f"<!-- Drop .sonara-canvas.zip here -->\n\n"
            f"```json\n{entry_json}\n```\n"
        )
        qs = urllib.parse.urlencode({"title": title, "labels": "workshop", "body": body})
        url = f"https://github.com/{gh_repo}/issues/new?{qs}"

        if shutil.which("xdg-open"):
            subprocess.Popen(["xdg-open", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            if zip_path and Path(zip_path).exists():
                subprocess.Popen(["xdg-open", str(Path(zip_path).parent)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            emit({"ok": True, "url": url})
        else:
            emit({"ok": False, "error": "xdg-open not found", "url": url})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_export_package_line(cid: str) -> None:
    try:
        payload = json.loads(sys.stdin.readline())
        emit(_build_canvas_package_data(cid, payload))
    except Exception as e:
        emit({"ok": False, "error": str(e)})


# ==============================================================================
# SONARA STUDIO AI ASSISTANT API v1.0 (Guide + Editable Presets + Live IPC)
# ==============================================================================
import time as _studio_time

STUDIO_LIVE_STATE_FILE = HOME / ".cache" / "sonara-studio-live.json"
STUDIO_IPC_CMD_FILE = HOME / ".cache" / "sonara-studio-cmd.json"

STUDIO_GUIDE_SECTIONS: dict[str, dict[str, Any]] = {
    "ui": {
        "title": "Workspace & Viewport Layout (v1.1)",
        "summary": (
            "Top bar: canvas selector (scrollable picker + rename button), + New, mode switcher (Stage | Split Code | Underlayer, hotkey Shift+Tab), "
            "Reload (Ctrl+R), Save (Ctrl+S), Snap PNG, Export (.sonara-canvas.zip), Apply to desktop.\n"
            "Viewport header (in Underlayer): Scene timer 0.0s reset, active profile/clicks info, tool buttons "
            "Move (V) | Scale (S) | Test (T), Grid 10% toggle, and Keys (?) (F1/?).\n"
            "Left dock (Underlayer): tabs Layers | SFX | API (13 localized categories incl. Hitbox) | Presets, 14 layer buttons (+ Orb, + Ring, + Rect, + Tri, "
            "+ Hex, + Star, + Diam, + Line, + Arc, + CAVA, + Part., + Text, + Obj, + Hitbox), layer inspector (with Z-layer & direct numeric inputs on sliders), "
            "Full-RGB hexagon picker (white center -> full RGB -> black edge + Sat), and Sleeping Triggers editor with Tab autocomplete.\n"
            "Right dock: Signals (Audio CAVA Off/Sine/Beat/EDM/Live, Cursor/Clicks, 3x3 Workspace Grid, Fake Windows winRects, "
            "Profile & Perches, Matugen Palette, AI Daemon State), Scene Cfg, and AI (Guide | Preset | Raw QML)."
        ),
    },
    "tools": {
        "title": "Canvas Tools, %H Grid & Hitboxes",
        "summary": (
            "Three Underlayer scene modes (switch by top buttons or keys):\n"
            "- Move (V): drag objects, drag/insert/delete path nodes, RMB drag anywhere to draw a lasso path (follow_path).\n"
            "- Scale (S): 8 handles — cyan Left/Right (scale_x), green Top/Bottom (scale_y), 4 corners (proportional; Shift = free X+Y), "
            "drag body for center scale. Pivot P or Alt toggles Center <-> Edge; 0 resets 1:1.\n"
            "- Test (T): tests onClick, onCursor, onHitbox and proximity() directly inside Underlayer while keeping Signal Tracing wires live.\n"
            "Coordinates: DSL uses centered isotropic %H units (0,0 = screen center, Y in -50..+50, respects math Y↑ / screen Y↓ toggle).\n"
            "Hitboxes: round objects (orb, ring, arc, radial CAVA, ring particles) have elliptical hitboxes; onClick fires ONLY inside that layer's hitbox. "
            "Dedicated + Hitbox layers define invisible trigger zones (hbTag + hbSense: object | cursor | click | window) for on()/on_pass()/on_way()."
        ),
    },
    "hotkeys": {
        "title": "Hotkeys (Active outside text fields; press F1 or ? for Cheat-Sheet)",
        "summary": (
            "V: Move | S: Scale | T: Test | P/Alt: Pivot Center/Edge | 0: Reset Scale 1:1 | "
            "Ctrl+C / Ctrl+V: Copy/Paste layer | Ctrl+D: Duplicate | Del/Backspace: Delete | "
            "Ctrl+Z / Ctrl+Y (Ctrl+Shift+Z): Undo/Redo (30 steps) | Arrows / Shift+Arrows: Nudge 5px/20px | "
            "H: Hide/Show layer | [ / ]: Layer Z-order | Esc: Close modal / Clear selection | "
            "Shift+Tab: Stage <-> Underlayer | Ctrl+S: Save | Ctrl+R: Reload | F1/?: Hotkeys modal."
        ),
    },
    "layers": {
        "title": "14 Layer Types (1920x1080 Canvas + Z-Layers)",
        "summary": (
            "Shapes: orb (radial glow), ring (double neon ring), rect (rounded rect with cornerRadius 0..0.9), "
            "tri, hex, star, diamond, line, arc — support shapeStyle (fill | outline | glow), strokeWidth (1.5..28), baseRot (0..360).\n"
            "Special engines: cava_ring (CAVA EQ: bars|mirror|led|peaks|wave|radial), particles (Particle Engine: box|point|ring|screen x dot|glow|streak|star|ring), "
            "text (GPU Text with live print()/println()), asset (+ Obj GPU Image / AnimatedImage GIF from assets/), "
            "hitbox (invisible trigger zone with hbTag & hbSense: object|cursor|click|window).\n"
            "Every layer supports integer zLayer (negative below 0, positive above 0; interleaves cleanly with + Obj sprites) and lifeTime (-1 = infinite)."
        ),
    },
    "cava": {
        "title": "CAVA Audio Engine (type: cava_ring)",
        "summary": (
            "Modes (cavaMode): bars, mirror, led (segmented VU + peak-hold), peaks, wave (smooth spline), radial (cavaArc 60..360, cavaDir out|both|in, cavaSpin default 0).\n"
            "Controls: cavaCount (8..64), cavaGain (0.3..3.0), cavaSmooth (0..0.92), cavaGap (0.05..0.75), "
            "cavaBand (full|bass|mid|high), cavaSym (center|lr|rl), cavaColorMode (solid|grad|rainbow|reactive), cavaGlow (bool).\n"
            "Tip: Right panel AUDIO BARS (CAVA) has Live mode for real system audio."
        ),
    },
    "particles": {
        "title": "Particle Engine (type: particles)",
        "summary": (
            "Emitters (partEmitter): box (spawns inside layer WxH), point, ring, screen (full 1920x1080).\n"
            "Shapes (partShape): dot, glow, streak (velocity trail), star, ring.\n"
            "Physics: partCount (10..200), partSpeed (10..900), partDir (0..360, 90=down, 270=up), partSpread (0..360), "
            "partGravity (-300..800), partWind (-300..300), partLife (0.5..8.0s), partSize (1.5..22), "
            "partColorMode (solid|hue|rainbow|fade), partWinBounce (splash off open winRects roofs), partAudioReact (0..2), partCursorMode (off|repel|attract)."
        ),
    },
    "sfx": {
        "title": "SFX Sound Engine & Built-in WAV Synth",
        "summary": (
            "Underlayer -> SFX tab imports .wav/.ogg/.mp3/.flac into <canvas>/assets/ or synthesizes 6 built-in WAVs: "
            "Click, Pop, Chime, Laser, Kick, Sparkle.\n"
            "In triggers write clean syntax: play_sound(Click, 0.75); or play_sound(Sparkle, 0.8); (built-ins auto-synthesize even before opening SFX tab).\n"
            "Mute toggle (SFX 75% / SFX Off) is in the bottom-right status bar next to Pause."
        ),
    },
    "dsl": {
        "title": "Unified snake_case Trigger DSL, Proximity Sensors & Virtual Threads",
        "summary": (
            "Trigger slots: onTick, onTime (timeValue + timeUnit ms|s|m + timeMode after|every), onBeat, onCursor, onClick (object hitbox only), onWorld, onWindow, onHitbox.\n"
            "Virtual Thread & control blocks (without loop() runs ONCE and holds final state; add loop() { ... } or loop(N) { ... } to repeat):\n"
            "  - sleep_for(2, s); / wait(500, ms); / sleep_until(10, s); / sleep_until(\"12:00:00\");\n"
            "  - wait_until(anim_done | clicked | bass > 0.65 | cursor_active | has_windows | prox(cursor, 25) > 0.5);\n"
            "  - loop(5) { ... } / loop() { ... } / stop_loop; / if (cond) { ... } / stop_anim(); / despawn();\n"
            "  - spawn(shape|layer|asset) { start_pos[x=0, y=0, size=120, col=#38bdf8, layer=1, life_time=2.5]; ... }\n"
            "Hitbox triggers (onHitbox or onTick): on(zone[, sense]) { ... }, on_pass(zone[, sense]) { ... }, on_way(zone[, sense]) { ... } (sense: object|cursor|click|window).\n"
            "Universal Distance Sensor (radius in %H; target: cursor | window | LayerName/HitboxTag | (x, y); curve: smooth | linear | ease_in | ease_out | step):\n"
            "  - Block: proximity(target, radius[, curve]) { alpha = 0.1 + p * 0.9; scale = 1.0 + p * 0.3; }  (exposes `p` in 0.0..1.0 every frame)\n"
            "  - Inline: prox(target, radius[, curve])  (returns 0.0..1.0 for formulas & if(): e.g. alpha = max(prox(cursor, 25), prox(Orb_1, 20));)\n"
            "Math shorthands in expressions: max, min, abs, clamp(v, lo, hi), sin, cos, sqrt, pow, round, floor, ceil.\n"
            "Core functions (%H coords): print(val, font), println(val, font) (live vars: time, clock, date, day, timer, bass, win, profile, ws), "
            "play_sound(Name, vol), follow_path([[x,y],...], speed_u, \"loop\"|\"pingpong\"|\"once\"), "
            "move(dx, dy), move_to(x, y), orbit(r, spd), float_y(amp, spd), float_x(amp, spd), wobble(amp, spd), shake(amp), "
            "set_scale(sx, sy), set_size(px), set_layer(id), breathe(amp, spd), spin(spd), pulse(amp), flicker(amp), "
            "set_color(#hex), color_mix(#hex, amt), hue_shift(spd), attract(str), repel(r, str), parallax(str), "
            "orbit_window(pad, spd), avoid_window(pad), ripple(pwr) (onClick/onHitbox), burst(cnt) (onClick/onHitbox), "
            "cava_gain(m), cava_spin(s), cava_mode(m), part_speed(m), part_wind(f), part_gravity(f), set_asset(\"f.png\"), flip(x, y).\n"
            "Variables (= += -= *=): scale, scale_x, scale_y, alpha, rot, ox, oy, radius, layer, hue, life_time. "
            "Read-only: p (inside proximity), cursor_x, cursor_y, click_x, click_y, t, bass."
        ),
    },
}

STUDIO_PRESET_SCHEMA: dict[str, Any] = {
    "canvas_resolution": "1920x1080",
    "format": {
        "objects": [
            {
                "id": "unique_string",
                "name": "Layer display name",
                "type": "orb | ring | rect | tri | hex | star | diamond | line | arc | cava_ring | particles | text | asset | hitbox",
                "visible": True,
                "zLayer": "integer Z-order (default 0; negative behind, positive above)",
                "lifeTime": "-1 (infinite) or seconds",
                "x": "0..1920 (center X)",
                "y": "0..1080 (center Y)",
                "size": "40..900 (base px)",
                "scaleX": "0.15..6.0",
                "scaleY": "0.15..6.0",
                "baseRot": "0..360 degrees",
                "opacity": "0.05..1.0",
                "colorMode": "accent (Matugen) | custom",
                "color": "#RRGGBB (when colorMode == custom)",
                "shapeStyle": "fill | outline | glow (shapes)",
                "strokeWidth": "1.5..28 (shapes/ring/line/arc)",
                "cornerRadius": "0.0..0.9 (rect)",
                "text": "initial string (text)",
                "font": "JetBrainsMono Nerd Font | monospace | sans-serif | serif",
                "hbTag": "hitbox zone tag name (hitbox)",
                "hbSense": "object | cursor | click | window (hitbox)",
                "hbRound": "bool: true=ellipse, false=rect (hitbox)",
                "cavaMode": "bars | mirror | led | peaks | wave | radial (cava_ring)",
                "cavaCount": "8..64", "cavaGain": "0.3..3.0", "cavaSmooth": "0..0.92", "cavaGap": "0.05..0.75",
                "cavaBand": "full | bass | mid | high", "cavaSym": "center | lr | rl",
                "cavaColorMode": "solid | grad | rainbow | reactive", "cavaGlow": True,
                "cavaArc": "60..360", "cavaDir": "out | both | in", "cavaSpin": "-2.5..2.5",
                "partEmitter": "box | point | ring | screen (particles)",
                "partShape": "dot | glow | streak | star | ring",
                "partCount": "10..200", "partSpeed": "10..900", "partDir": "0..360", "partSpread": "0..360",
                "partGravity": "-300..800", "partWind": "-300..300", "partLife": "0.5..8.0", "partSize": "1.5..22",
                "partColorMode": "solid | hue | rainbow | fade", "partWinBounce": True,
                "partAudioReact": "0..2.0", "partCursorMode": "off | repel | attract",
                "assetFile": "assets/file.png (asset)", "assetFit": "fit | stretch | cover",
                "assetFlipX": False, "assetFlipY": False, "assetPixelArt": False, "assetGlow": False,
                "timeValue": 3, "timeUnit": "ms | s | m", "timeMode": "after | every",
                "triggers": {
                    "onTick": "snake_case DSL or thread/proximity script",
                    "onTime": "snake_case DSL",
                    "onBeat": "snake_case DSL",
                    "onCursor": "snake_case DSL",
                    "onClick": "snake_case DSL (fires on object hitbox click)",
                    "onWorld": "snake_case DSL",
                    "onWindow": "snake_case DSL",
                    "onHitbox": "on(zone) { ... } / on_pass(zone) { ... } / on_way(zone) { ... }",
                },
            }
        ]
    },
}

VALID_LAYER_TYPES = {
    "orb", "ring", "rect", "tri", "hex", "star", "diamond",
    "line", "arc", "cava_ring", "particles", "text", "asset", "hitbox",
}

def _normalize_studio_object(raw: dict[str, Any], idx: int = 0) -> dict[str, Any]:
    o = dict(raw) if isinstance(raw, dict) else {}
    tp = str(o.get("type") or "orb").strip().lower()
    if tp in ("cava", "eq", "visualizer"):
        tp = "cava_ring"
    elif tp in ("particle", "emitter"):
        tp = "particles"
    elif tp in ("image", "sprite", "obj", "gif"):
        tp = "asset"
    elif tp in ("zone", "trigger", "area", "collider"):
        tp = "hitbox"
    elif tp not in VALID_LAYER_TYPES:
        tp = "orb"

    def _flt(k: str, d: float, lo: float, hi: float) -> float:
        try:
            return max(lo, min(hi, float(o.get(k, d))))
        except Exception:
            return d

    def _int(k: str, d: int, lo: int, hi: int) -> int:
        try:
            return max(lo, min(hi, int(round(float(o.get(k, d))))))
        except Exception:
            return d

    tr_in = o.get("triggers") if isinstance(o.get("triggers"), dict) else {}
    tr_clean: dict[str, str] = {}
    aliases = globals().get("DSL_FN_ALIASES") or {}
    for tk in ("onTick", "onTime", "onBeat", "onCursor", "onClick", "onWorld", "onWindow", "onHitbox"):
        tv = str(tr_in.get(tk) or "").strip()
        if tv:
            for old_k, new_k in aliases.items():
                tv = re.sub(rf"\b{re.escape(old_k)}\b", new_k, tv)
            tr_clean[tk] = tv

    col_raw = str(o.get("color") or "#d8a6ff").strip()
    if not re.match(r"^#[0-9a-fA-F]{6}$", col_raw):
        col_raw = "#d8a6ff"
    cmode = str(o.get("colorMode") or ("custom" if "color" in o and o.get("colorMode") != "accent" else "accent"))
    if cmode not in ("accent", "custom"):
        cmode = "accent"

    _res = {
        "id": str(o.get("id") or f"{tp}_{idx}_{int(_studio_time.time() * 1000) % 100000}"),
        "name": str(o.get("name") or f"{tp.title()} {idx + 1}")[:48],
        "type": tp,
        "visible": bool(o.get("visible", True)),
        "x": _int("x", 960, 20, 1900),
        "y": _int("y", 540, 20, 1060),
        "size": _int("size", 190 if tp == "cava_ring" else 180, 40, 900),
        "scaleX": round(_flt("scaleX", 3.6 if tp == "cava_ring" else (2.8 if tp == "particles" else 1.0), 0.15, 6.0), 2),
        "scaleY": round(_flt("scaleY", 1.6 if tp == "particles" else 1.0, 0.15, 6.0), 2),
        "baseRot": _int("baseRot", 0, 0, 360),
        "opacity": round(_flt("opacity", 0.88, 0.05, 1.0), 2),
        "colorMode": cmode,
        "color": col_raw,
        "shapeStyle": str(o.get("shapeStyle") or ("glow" if tp in ("line", "arc") else "fill")),
        "strokeWidth": round(_flt("strokeWidth", 4.0, 1.5, 28.0), 1),
        "cornerRadius": round(_flt("cornerRadius", 0.18, 0.0, 0.90), 2),
        "text": str(o.get("text") or "SONARA"),
        "font": str(o.get("font") or "JetBrainsMono Nerd Font"),
        "timeValue": round(_flt("timeValue", 3.0, 0.0, 3600.0), 2),
        "timeUnit": str(o.get("timeUnit") or "s") if str(o.get("timeUnit") or "s") in ("ms", "s", "m") else "s",
        "timeMode": str(o.get("timeMode") or "after") if str(o.get("timeMode") or "after") in ("after", "every") else "after",
        "cavaMode": str(o.get("cavaMode") or "bars") if str(o.get("cavaMode") or "bars") in ("bars", "mirror", "led", "peaks", "wave", "radial") else "bars",
        "cavaCount": _int("cavaCount", 32, 8, 64),
        "cavaGain": round(_flt("cavaGain", 1.25, 0.3, 3.0), 2),
        "cavaSmooth": round(_flt("cavaSmooth", 0.68, 0.0, 0.92), 2),
        "cavaGap": round(_flt("cavaGap", 0.28, 0.05, 0.75), 2),
        "cavaBand": str(o.get("cavaBand") or "full") if str(o.get("cavaBand") or "full") in ("full", "bass", "mid", "high") else "full",
        "cavaSym": str(o.get("cavaSym") or "center") if str(o.get("cavaSym") or "center") in ("center", "lr", "rl") else "center",
        "cavaColorMode": str(o.get("cavaColorMode") or "grad") if str(o.get("cavaColorMode") or "grad") in ("solid", "grad", "rainbow", "reactive") else "grad",
        "cavaSpin": round(_flt("cavaSpin", 0.0, -2.5, 2.5), 2),
        "cavaArc": _int("cavaArc", 360, 60, 360),
        "cavaDir": str(o.get("cavaDir") or "out") if str(o.get("cavaDir") or "out") in ("out", "both", "in") else "out",
        "cavaGlow": bool(o.get("cavaGlow", True)),
        "cavaMinH": round(_flt("cavaMinH", 0.04, 0.0, 0.25), 2),
        "partEmitter": str(o.get("partEmitter") or "box") if str(o.get("partEmitter") or "box") in ("box", "point", "ring", "screen") else "box",
        "partShape": str(o.get("partShape") or "glow") if str(o.get("partShape") or "glow") in ("dot", "glow", "streak", "star", "ring") else "glow",
        "partCount": _int("partCount", 65, 10, 200),
        "partSpeed": _int("partSpeed", 70, 10, 900),
        "partDir": _int("partDir", 270, 0, 360),
        "partSpread": _int("partSpread", 360, 0, 360),
        "partGravity": _int("partGravity", -10, -300, 800),
        "partWind": _int("partWind", 0, -300, 300),
        "partLife": round(_flt("partLife", 4.2, 0.5, 8.0), 1),
        "partSize": round(_flt("partSize", 7.0, 1.5, 22.0), 1),
        "partColorMode": str(o.get("partColorMode") or "hue") if str(o.get("partColorMode") or "hue") in ("solid", "hue", "rainbow", "fade") else "hue",
        "partWinBounce": bool(o.get("partWinBounce", True)),
        "partAudioReact": round(_flt("partAudioReact", 0.55, 0.0, 2.0), 2),
        "partCursorMode": str(o.get("partCursorMode") or "repel") if str(o.get("partCursorMode") or "repel") in ("off", "repel", "attract") else "repel",
        "assetFile": _sanitize_asset_rel(str(o.get("assetFile") or "")),
        "assetFit": str(o.get("assetFit") or "fit") if str(o.get("assetFit") or "fit") in ("fit", "stretch", "cover") else "fit",
        "assetFlipX": bool(o.get("assetFlipX", False)),
        "assetFlipY": bool(o.get("assetFlipY", False)),
        "assetPixelArt": bool(o.get("assetPixelArt", False)),
        "assetGlow": bool(o.get("assetGlow", False)),
        "path": o.get("path") if isinstance(o.get("path"), list) else [],
        "pathSpeedPx": _int("pathSpeedPx", 260, 20, 1200),
        "pathMode": str(o.get("pathMode") or "loop") if str(o.get("pathMode") or "loop") in ("loop", "pingpong", "once") else "loop",
        "triggers": tr_clean,
    }
    if "zLayer" in o:
        try:
            _res["zLayer"] = int(round(float(o["zLayer"])))
        except Exception:
            _res["zLayer"] = 0
    if "lifeTime" in o:
        try:
            _res["lifeTime"] = float(o["lifeTime"])
        except Exception:
            _res["lifeTime"] = -1.0
    if tp == "hitbox":
        _res["hbTag"] = str(o.get("hbTag") or o.get("name") or f"zone_{idx + 1}").strip()
        _hs = str(o.get("hbSense") or "object").strip().lower()
        _res["hbSense"] = _hs if _hs in ("object", "cursor", "click", "window") else "object"
        if "hbRound" in o:
            _res["hbRound"] = bool(o.get("hbRound"))
    return _res


def _ensure_referenced_builtin_sfx(cid: str, objects: list[dict[str, Any]]) -> list[str]:
    created: list[str] = []
    if not cid:
        return created
    assets_dir = CANVAS_DIR / cid / "assets"
    sfx_map = globals().get("BUILTIN_SFX_ALIASES") or {}
    for obj in objects:
        tr = obj.get("triggers") or {}
        for code in tr.values():
            for m in re.finditer(r"play_sound\s*\(\s*([^,)\s]+)", str(code or "")):
                nm = m.group(1).strip().strip('"').strip("'").lower()
                if nm.startswith("sfx_"):
                    nm = nm[4:]
                nm = Path(nm).stem
                if nm in sfx_map:
                    assets_dir.mkdir(parents=True, exist_ok=True)
                    dest = assets_dir / sfx_map[nm]
                    if not dest.is_file():
                        _synthesize_wav(dest, nm)
                        created.append(dest.name)
    return created


def _push_ipc_cmd(payload: dict[str, Any]) -> None:
    STUDIO_IPC_CMD_FILE.parent.mkdir(parents=True, exist_ok=True)
    prev_seq = 0
    if STUDIO_IPC_CMD_FILE.is_file():
        try:
            prev_seq = int(json.loads(STUDIO_IPC_CMD_FILE.read_text(encoding="utf-8")).get("seq", 0))
        except Exception:
            prev_seq = 0
    payload["seq"] = prev_seq + 1
    payload["ts"] = _studio_time.time()
    tmp = STUDIO_IPC_CMD_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    tmp.replace(STUDIO_IPC_CMD_FILE)


def _api_load_env_keys() -> dict[str, str]:
    keys: dict[str, str] = {}
    for env_path in (HOME / ".local" / "share" / "nitra" / ".env", HOME / ".config" / "sonara" / ".env"):
        if not env_path.is_file():
            continue
        try:
            for ln in env_path.read_text(encoding="utf-8", errors="ignore").splitlines():
                s = ln.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, v = s.split("=", 1)
                k = k.strip()
                v = v.strip().strip('"').strip("'")
                if v:
                    keys[k] = v
        except Exception:
            pass
    for ek in ("NVIDIA_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY", "OPENROUTER_API_KEY", "GROQ_API_KEY", "MISTRAL_API_KEY"):
        if os.environ.get(ek):
            keys[ek] = os.environ[ek]
    return keys


def _api_http_json(url: str, body: dict[str, Any], headers: dict[str, str], timeout: int = 55) -> dict[str, Any]:
    import urllib.request
    hdrs = {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": "SonaraStudio/1.0 (Linux; Wayland)",
    }
    hdrs.update(headers or {})
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode("utf-8"),
        headers=hdrs,
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8", errors="replace"))


def _pick_cfg_model(pblock: Any, default_model: str) -> str:
    if not isinstance(pblock, dict):
        return default_model
    if pblock.get("model"):
        return str(pblock["model"])
    ms = pblock.get("models")
    if isinstance(ms, list) and ms:
        return str(ms[0])
    return default_model


def _api_call_llm(system_prompt: str, user_prompt: str, preferred: str = "auto") -> tuple[str, str, str]:
    import urllib.request

    keys = _api_load_env_keys()
    cfg: dict[str, Any] = {}
    cfg_p = HOME / ".local" / "share" / "nitra" / "config.json"
    if cfg_p.is_file():
        try:
            cfg = json.loads(cfg_p.read_text(encoding="utf-8"))
        except Exception:
            cfg = {}
    provs_cfg = cfg.get("providers") if isinstance(cfg.get("providers"), dict) else {}

    pref = str(preferred or "auto").strip().lower()
    if pref == "gemini":
        pref = "google"

    candidates: list[tuple[str, str]] = []
    if keys.get("GEMINI_API_KEY") or keys.get("GOOGLE_API_KEY"):
        m = _pick_cfg_model(provs_cfg.get("google") or provs_cfg.get("gemini"), "gemini-2.5-flash")
        candidates.append(("google", m))
    if keys.get("NVIDIA_API_KEY"):
        m = _pick_cfg_model(provs_cfg.get("nvidia"), "meta/llama-3.3-70b-instruct")
        candidates.append(("nvidia", m))
    if keys.get("OPENROUTER_API_KEY"):
        m = _pick_cfg_model(provs_cfg.get("openrouter"), "google/gemini-2.0-flash-exp:free")
        candidates.append(("openrouter", m))
    if keys.get("GROQ_API_KEY"):
        m = _pick_cfg_model(provs_cfg.get("groq"), "llama-3.3-70b-versatile")
        candidates.append(("groq", m))
    if keys.get("MISTRAL_API_KEY"):
        m = _pick_cfg_model(provs_cfg.get("mistral"), "mistral-small-latest")
        candidates.append(("mistral", m))

    try:
        with urllib.request.urlopen("http://127.0.0.1:11434/api/tags", timeout=1.2) as r:
            odata = json.loads(r.read().decode("utf-8", errors="ignore"))
            models = [m.get("name") for m in (odata.get("models") or []) if m.get("name")]
            if models:
                om = _pick_cfg_model(provs_cfg.get("ollama"), models[0])
                if om not in models:
                    om = models[0]
                candidates.append(("ollama", om))
    except Exception:
        pass

    if pref and pref != "auto":
        candidates = sorted(candidates, key=lambda x: 0 if x[0] == pref else 1)

    if not candidates:
        raise RuntimeError("No AI providers available (add API key in Sonara Settings -> AI & Memory or start Ollama)")

    errs: list[str] = []
    for pid, model in candidates:
        try:
            if pid == "google":
                gkey = keys.get("GEMINI_API_KEY") or keys.get("GOOGLE_API_KEY") or ""
                url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={gkey}"
                data = _api_http_json(
                    url,
                    {
                        "systemInstruction": {"parts": [{"text": system_prompt}]},
                        "contents": [{"role": "user", "parts": [{"text": user_prompt}]}],
                        "generationConfig": {"temperature": 0.45, "maxOutputTokens": 4096},
                    },
                    {},
                )
                cands = data.get("candidates") or []
                parts = ((cands[0].get("content") or {}).get("parts") or []) if cands else []
                txt = "".join(str(p.get("text") or "") for p in parts).strip()
                if txt:
                    return txt, "google", model
            elif pid == "ollama":
                data = _api_http_json(
                    "http://127.0.0.1:11434/api/chat",
                    {
                        "model": model,
                        "stream": False,
                        "messages": [
                            {"role": "system", "content": system_prompt},
                            {"role": "user", "content": user_prompt},
                        ],
                    },
                    {},
                    timeout=90,
                )
                txt = str(((data.get("message") or {}).get("content")) or "").strip()
                if txt:
                    return txt, "ollama", model
            else:
                ep_map = {
                    "nvidia": ("https://integrate.api.nvidia.com/v1/chat/completions", keys.get("NVIDIA_API_KEY", "")),
                    "openrouter": ("https://openrouter.ai/api/v1/chat/completions", keys.get("OPENROUTER_API_KEY", "")),
                    "groq": ("https://api.groq.com/openai/v1/chat/completions", keys.get("GROQ_API_KEY", "")),
                    "mistral": ("https://api.mistral.ai/v1/chat/completions", keys.get("MISTRAL_API_KEY", "")),
                }
                url, akey = ep_map[pid]
                extra_hdrs = {"Authorization": f"Bearer {akey}"}
                if pid == "openrouter":
                    extra_hdrs["HTTP-Referer"] = "https://github.com/D1maS22/Sonara"
                    extra_hdrs["X-Title"] = "Sonara Studio"
                data = _api_http_json(
                    url,
                    {
                        "model": model,
                        "temperature": 0.45,
                        "max_tokens": 4096,
                        "messages": [
                            {"role": "system", "content": system_prompt},
                            {"role": "user", "content": user_prompt},
                        ],
                    },
                    extra_hdrs,
                )
                choices = data.get("choices") or []
                txt = str(((choices[0].get("message") or {}).get("content")) or "").strip() if choices else ""
                if txt:
                    return txt, pid, model
        except Exception as e:
            errs.append(f"{pid}({model}): {e}")
            continue
    raise RuntimeError("; ".join(errs) if errs else "All AI providers failed")

def _extract_json_block(text: str) -> dict[str, Any] | None:
    s = str(text or "").strip()
    m = re.search(r"```(?:json)?\s*(\{[\s\S]*?\})\s*```", s)
    if m:
        s = m.group(1)
    else:
        i0 = s.find("{")
        i1 = s.rfind("}")
        if i0 >= 0 and i1 > i0:
            s = s[i0:i1 + 1]
    try:
        obj = json.loads(s)
        return obj if isinstance(obj, dict) else None
    except Exception:
        return None


def _offline_guide_reply(prompt: str, live_state: dict[str, Any]) -> tuple[str, list[dict[str, Any]]]:
    q = str(prompt or "").lower()
    actions: list[dict[str, Any]] = []
    parts: list[str] = []

    if any(k in q for k in ("scale", "скейл", "размер", "растяг", "центр", "pivot")):
        parts.append(STUDIO_GUIDE_SECTIONS["tools"]["summary"])
        actions.append({"label": "󰩨 Scale Mode (S)", "cmd": {"viewMode": "underlayer", "toolMode": "scale"}})
    if any(k in q for k in ("prox", "приближ", "наближ", "расстоян", "відстан", "distance")):
        parts.append("• Блок proximity(target, radius[, curve]) { ... } отдаёт `p` (0.0 далеко -> 1.0 вплотную) каждый кадр.\n• Инлайн prox(target, radius[, curve]) работает в формулах и if(): alpha = max(prox(cursor, 25), prox(Orb_1, 20));\n• Цели: cursor, window, ИмяСлоя/Хитбокс или (x, y) в %H.")
        actions.append({"label": "󰊕 Open API Tab", "cmd": {"viewMode": "underlayer", "dockTab": "api"}})
    if any(k in q for k in ("click", "клик", "тест", "test", "хитбокс", "хітбокс", "hitbox")):
        parts.append("• onClick срабатывает ТОЛЬКО при клике внутрь хитбокса конкретного слоя (круглый для Orb/Ring/Arc/Radial CAVA).\n• Зоны + Hitbox работают через on(zone) / on_pass(zone) / on_way(zone) в режимах object | cursor | click | window.\n• Чтобы тестить всё вживую в Underlayer, переключи режим на Test (T).")
        actions.append({"label": "󰐊 Test Mode (T)", "cmd": {"viewMode": "underlayer", "toolMode": "test"}})
    if any(k in q for k in ("звук", "sfx", "sound", "audio", "play_sound")):
        parts.append(STUDIO_GUIDE_SECTIONS["sfx"]["summary"])
        actions.append({"label": "󰕾 Open SFX Tab", "cmd": {"viewMode": "underlayer", "dockTab": "sfx"}})
    if any(k in q for k in ("cava", "кава", "эквалайз", "бар", "live")):
        parts.append(STUDIO_GUIDE_SECTIONS["cava"]["summary"])
        actions.append({"label": "󰝚 Signals (Live CAVA)", "cmd": {"rightTab": "sim", "setAudioMode": "live"}})
    if any(k in q for k in ("частиц", "part", "дожд", "снег", "rain", "warp", "splash")):
        parts.append(STUDIO_GUIDE_SECTIONS["particles"]["summary"])
    if any(k in q for k in ("sleep", "wait", "loop", "поток", "thread", "пауз", "тайм", "код", "dsl")):
        parts.append(STUDIO_GUIDE_SECTIONS["dsl"]["summary"])
        actions.append({"label": "󰊕 Open API Tab", "cmd": {"viewMode": "underlayer", "dockTab": "api"}})
    if any(k in q for k in ("хотке", "клавиш", "hotkey", "key", "копир", "undo")):
        parts.append(STUDIO_GUIDE_SECTIONS["hotkeys"]["summary"])
        actions.append({"label": "󰌌 Show Hotkeys (?)", "cmd": {"openHotkeys": True}})

    if not parts:
        cid = live_state.get("canvasId") or "(none)"
        cnt = live_state.get("layerCount", 0)
        parts.append(
            f"Открыт канвас '{cid}' (слоёв: {cnt}).\n\n"
            + STUDIO_GUIDE_SECTIONS["ui"]["summary"] + "\n\n"
            + STUDIO_GUIDE_SECTIONS["tools"]["summary"]
        )
        actions = [
            {"label": "󰆾 Move (V)", "cmd": {"viewMode": "underlayer", "toolMode": "move"}},
            {"label": "󰩨 Scale (S)", "cmd": {"viewMode": "underlayer", "toolMode": "scale"}},
            {"label": "󰐊 Test (T)", "cmd": {"viewMode": "underlayer", "toolMode": "test"}},
            {"label": "󰌌 Keys (?)", "cmd": {"openHotkeys": True}},
        ]
    return "\n\n".join(parts), actions


def _build_offline_preset(prompt: str) -> tuple[str, list[dict[str, Any]]]:
    q = str(prompt or "").lower()
    if any(k in q for k in ("rain", "дожд", "chill", "окн", "window")):
        return (
            "Rainy Window Chill: полноэкранный дождь с брызгами по крышам окон, мягкая волна CAVA, часы и клик-искра.",
            [
                {"name": "Neon Rain", "type": "particles", "x": 960, "y": 540, "size": 240, "colorMode": "custom", "color": "#7dd3fc", "partEmitter": "screen", "partShape": "streak", "partCount": 145, "partSpeed": 680, "partDir": 96, "partSpread": 6, "partGravity": 320, "partWind": 30, "partLife": 2.2, "partSize": 3.5, "partColorMode": "solid", "partWinBounce": True, "partAudioReact": 0.4, "partCursorMode": "repel"},
                {"name": "Liquid CAVA", "type": "cava_ring", "x": 960, "y": 930, "size": 170, "scaleX": 5.5, "scaleY": 0.85, "opacity": 0.72, "colorMode": "accent", "cavaMode": "wave", "cavaCount": 44, "cavaGain": 1.25, "cavaSmooth": 0.78, "cavaSym": "center", "cavaColorMode": "grad", "cavaGlow": True},
                {"name": "Ambient Glow", "type": "orb", "x": 960, "y": 480, "size": 340, "opacity": 0.42, "colorMode": "accent", "triggers": {"onTick": "breathe(0.15, 1.2);", "onClick": "play_sound(Chime, 0.7); ripple(1.5);"}},
                {"name": "Clock HUD", "type": "text", "x": 960, "y": 140, "size": 160, "opacity": 0.92, "colorMode": "custom", "color": "#f5f5fa", "text": "00:00:00", "triggers": {"onTick": 'print(time, "JetBrainsMono Nerd Font");'}},
            ],
        )
    if any(k in q for k in ("warp", "косм", "space", "звезд", "star")):
        return (
            "Warp Space + Radial CAVA: гиперпрыжок с притяжением к курсору, радиальный CAVA в центре и звуковой импульс по клику.",
            [
                {"name": "Warp Tunnel", "type": "particles", "x": 960, "y": 540, "size": 240, "colorMode": "accent", "partEmitter": "ring", "partShape": "streak", "partCount": 140, "partSpeed": 420, "partDir": 0, "partSpread": 360, "partGravity": 0, "partWind": 0, "partLife": 1.6, "partSize": 3.5, "partColorMode": "fade", "partWinBounce": False, "partAudioReact": 0.9, "partCursorMode": "attract"},
                {"name": "Core Ring", "type": "cava_ring", "x": 960, "y": 540, "size": 310, "opacity": 0.9, "colorMode": "accent", "cavaMode": "radial", "cavaCount": 48, "cavaGain": 1.3, "cavaSmooth": 0.68, "cavaGap": 0.3, "cavaSym": "center", "cavaColorMode": "reactive", "cavaGlow": True, "cavaArc": 360, "cavaDir": "both", "cavaSpin": 0.18, "triggers": {"onClick": "play_sound(Laser, 0.75); burst(20);"}},
            ],
        )
    if any(k in q for k in ("thread", "поток", "sleep", "orbit", "орбит")):
        return (
            "Thread Orbit Showcase: поток с sleep_for / loop + кликабельная звезда со звуком.",
            [
                {"name": "Thread Orb", "type": "orb", "x": 960, "y": 540, "size": 220, "opacity": 0.9, "colorMode": "accent", "triggers": {"onTick": "orbit(160, 1.5); set_color(#38bdf8); sleep_for(2, s); set_color(#f472b6); play_sound(Pop, 0.65); sleep_for(2, s); loop();", "onClick": "play_sound(Sparkle, 0.8); ripple(1.6);"}},
                {"name": "Neon Star", "type": "star", "x": 960, "y": 540, "size": 150, "shapeStyle": "glow", "strokeWidth": 4.5, "colorMode": "accent", "triggers": {"onTick": "spin(0.8); breathe(0.15, 2.2);", "onClick": "play_sound(Click, 0.85); burst(16);"}},
            ],
        )
    return (
        "Cyber Audio HUD: LED-эквалайзер + светлячки + неоновый ореол + живые часы с клик-реакцией.",
        [
            {"name": "Backdrop Glow", "type": "orb", "x": 960, "y": 540, "size": 420, "scaleX": 2.1, "scaleY": 1.1, "opacity": 0.38, "colorMode": "accent", "triggers": {"onBeat": "pulse(0.25);"}},
            {"name": "Fireflies", "type": "particles", "x": 960, "y": 540, "size": 320, "scaleX": 4.2, "scaleY": 2.2, "opacity": 0.85, "colorMode": "accent", "partEmitter": "box", "partShape": "glow", "partCount": 70, "partSpeed": 55, "partDir": 270, "partSpread": 360, "partGravity": -10, "partWind": 0, "partLife": 4.5, "partSize": 7.0, "partColorMode": "hue", "partWinBounce": False, "partAudioReact": 0.65, "partCursorMode": "attract"},
            {"name": "LED Spectrum", "type": "cava_ring", "x": 960, "y": 820, "size": 210, "scaleX": 4.2, "scaleY": 1.15, "opacity": 0.94, "colorMode": "accent", "cavaMode": "led", "cavaCount": 32, "cavaGain": 1.35, "cavaSmooth": 0.64, "cavaGap": 0.25, "cavaBand": "full", "cavaSym": "center", "cavaColorMode": "grad", "cavaGlow": True},
            {"name": "Studio Clock", "type": "text", "x": 960, "y": 240, "size": 210, "opacity": 0.95, "colorMode": "custom", "color": "#ffffff", "text": "00:00:00", "triggers": {"onTick": 'print(time, "JetBrainsMono Nerd Font");', "onClick": "play_sound(Sparkle, 0.75); ripple(1.5);"}},
        ],
    )


def _api_read_live_state() -> dict[str, Any]:
    st: dict[str, Any] = {"running": False}
    if STUDIO_LIVE_STATE_FILE.is_file():
        try:
            d = json.loads(STUDIO_LIVE_STATE_FILE.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                st = d
                st["running"] = (_studio_time.time() - float(d.get("ts", 0))) < 30.0
        except Exception:
            pass
    cid = str(st.get("canvasId") or "")
    if cid:
        st["assets"] = _list_canvas_assets(cid)
    return st


def _api_apply_objects_to_canvas(cid: str, raw_objects: list[dict[str, Any]], merge: bool = False, push_ipc: bool = True, summary: str = "") -> dict[str, Any]:
    pkg_dir = CANVAS_DIR / cid
    if not pkg_dir.is_dir():
        return {"ok": False, "error": f"Canvas not found: {cid}"}
    sj_path = pkg_dir / "studio.json"
    existing: dict[str, Any] = {}
    if sj_path.is_file():
        try:
            existing = json.loads(sj_path.read_text(encoding="utf-8"))
            if not isinstance(existing, dict):
                existing = {}
        except Exception:
            existing = {}

    base_objs = list(existing.get("objects") or []) if merge else []
    norm_new = [_normalize_studio_object(o, len(base_objs) + i) for i, o in enumerate(raw_objects)]
    final_objs = base_objs + norm_new

    sfx_created = _ensure_referenced_builtin_sfx(cid, final_objs)
    studio_doc = dict(existing)
    studio_doc["objects"] = final_objs
    sj_path.write_text(json.dumps(studio_doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    dsl_warnings: list[str] = []
    qml_code = compile_studio_to_qml(studio_doc, cid, dsl_warnings)
    (pkg_dir / "main.qml").write_text(qml_code, encoding="utf-8")

    val = validate_qml_file(str(pkg_dir / "main.qml"), pkg_root=str(pkg_dir)) if "validate_qml_file" in globals() else {"safe": True, "issues": []}
    if push_ipc:
        _push_ipc_cmd({
            "action": "reload_studio",
            "canvasId": cid,
            "objects": final_objs,
            "switchUnderlayer": True,
            "status": summary or f"AI API applied {len(final_objs)} layer(s)",
        })
    return {
        "ok": True,
        "canvasId": cid,
        "layerCount": len(final_objs),
        "objects": final_objs,
        "sfxCreated": sfx_created,
        "safe": bool(val.get("safe", True)),
        "issues": val.get("issues") or [],
        "dslWarnings": dsl_warnings,
    }


def cmd_api(argv: list[str]) -> None:
    sub = argv[0] if argv else "guide"
    if sub == "guide":
        topic = argv[1].lower() if len(argv) >= 2 else "all"
        if topic == "all" or topic not in STUDIO_GUIDE_SECTIONS:
            emit({"ok": True, "version": "1.1", "topics": list(STUDIO_GUIDE_SECTIONS.keys()), "guide": STUDIO_GUIDE_SECTIONS})
        else:
            emit({"ok": True, "version": "1.1", "topic": topic, "section": STUDIO_GUIDE_SECTIONS[topic]})
        return

    if sub == "schema":
        emit({"ok": True, "version": "1.1", "schema": STUDIO_PRESET_SCHEMA})
        return

    if sub == "state":
        emit({"ok": True, "state": _api_read_live_state()})
        return

    if sub == "ui":
        raw = argv[1] if len(argv) >= 2 else sys.stdin.read().strip()
        try:
            cmd_obj = json.loads(raw) if raw else {}
        except Exception as e:
            emit({"ok": False, "error": f"Invalid JSON for api ui: {e}"})
            return
        if not isinstance(cmd_obj, dict):
            emit({"ok": False, "error": "api ui expects a JSON object"})
            return
        _push_ipc_cmd({"action": "ui", "ui": cmd_obj})
        emit({"ok": True, "sent": cmd_obj})
        return

    if sub == "apply-preset":
        cid = ""
        merge = False
        file_path = ""
        i = 1
        while i < len(argv):
            a = argv[i]
            if a == "--merge":
                merge = True
            elif a == "--replace":
                merge = False
            elif a == "--file" and i + 1 < len(argv):
                file_path = argv[i + 1]
                i += 1
            elif not cid:
                cid = a
            i += 1
        if not cid:
            cid = str(_api_read_live_state().get("canvasId") or "")
        if not cid:
            emit({"ok": False, "error": "Specify <canvas_id> or open a canvas in Sonara Studio"})
            return
        raw_txt = Path(file_path).read_text(encoding="utf-8") if file_path else sys.stdin.read()
        try:
            parsed = json.loads(raw_txt)
        except Exception as e:
            emit({"ok": False, "error": f"Invalid preset JSON: {e}"})
            return
        objs = parsed.get("objects") if isinstance(parsed, dict) else (parsed if isinstance(parsed, list) else None)
        if not isinstance(objs, list):
            emit({"ok": False, "error": "JSON must be an array of layers or {\"objects\": [...]}"})
            return
        summary = str(parsed.get("summary") or "") if isinstance(parsed, dict) else ""
        emit(_api_apply_objects_to_canvas(cid, objs, merge=merge, push_ipc=True, summary=summary))
        return

    if sub == "add-layer":
        cid = argv[1] if len(argv) >= 2 else str(_api_read_live_state().get("canvasId") or "")
        if not cid:
            emit({"ok": False, "error": "Specify <canvas_id>"})
            return
        raw_txt = argv[2] if len(argv) >= 3 else sys.stdin.read()
        try:
            layer = json.loads(raw_txt)
        except Exception as e:
            emit({"ok": False, "error": f"Invalid layer JSON: {e}"})
            return
        if not isinstance(layer, dict):
            emit({"ok": False, "error": "Layer must be a JSON object"})
            return
        emit(_api_apply_objects_to_canvas(cid, [layer], merge=True, push_ipc=True, summary=f"AI added layer: {layer.get('name') or layer.get('type')}"))
        return

    if sub == "patch-layer":
        if len(argv) < 3:
            emit({"ok": False, "error": "Usage: api patch-layer <canvas_id> <layer_idx> [json]"})
            return
        cid = argv[1]
        idx = int(argv[2])
        raw_txt = argv[3] if len(argv) >= 4 else sys.stdin.read()
        try:
            patch = json.loads(raw_txt)
        except Exception as e:
            emit({"ok": False, "error": f"Invalid patch JSON: {e}"})
            return
        sj = CANVAS_DIR / cid / "studio.json"
        if not sj.is_file():
            emit({"ok": False, "error": f"studio.json not found for {cid}"})
            return
        st = json.loads(sj.read_text(encoding="utf-8"))
        objs = list(st.get("objects") or [])
        if idx < 0 or idx >= len(objs):
            emit({"ok": False, "error": f"Layer index {idx} out of range (0..{len(objs)-1})"})
            return
        merged = dict(objs[idx])
        if isinstance(patch.get("triggers"), dict):
            tr = dict(merged.get("triggers") or {})
            tr.update(patch["triggers"])
            patch = dict(patch)
            patch["triggers"] = tr
        merged.update(patch)
        objs[idx] = _normalize_studio_object(merged, idx)
        emit(_api_apply_objects_to_canvas(cid, objs, merge=False, push_ipc=True, summary=f"AI patched layer #{idx+1}"))
        return

    emit({"ok": False, "error": f"Unknown api subcommand: {sub}. Use: guide | schema | state | apply-preset | add-layer | patch-layer | ui"})


# ==============================================================================
# SONARA STUDIO <-> BRIDGEHUB WEBSOCKET CLIENT (ws://127.0.0.1:18420, pure stdlib)
# ==============================================================================
class _BridgeHubWsClient:
    def __init__(self, port: int = 18420) -> None:
        self.port = port
        self.sock = None
        self._lock = None

    def connect(self, timeout: float = 2.5) -> bool:
        import base64
        import hashlib
        import socket
        import threading

        self.close()
        if self._lock is None:
            self._lock = threading.Lock()
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.settimeout(timeout)
        try:
            s.connect(("127.0.0.1", self.port))
            key = base64.b64encode(os.urandom(16)).decode("ascii")
            req = (
                f"GET / HTTP/1.1\r\n"
                f"Host: 127.0.0.1:{self.port}\r\n"
                f"Upgrade: websocket\r\n"
                f"Connection: Upgrade\r\n"
                f"Sec-WebSocket-Key: {key}\r\n"
                f"Sec-WebSocket-Version: 13\r\n\r\n"
            )
            s.sendall(req.encode("ascii"))
            buf = b""
            while b"\r\n\r\n" not in buf and len(buf) < 8192:
                chunk = s.recv(1024)
                if not chunk:
                    raise ConnectionError("EOF during WS handshake")
                buf += chunk
            hdr = buf.split(b"\r\n\r\n", 1)[0].decode("latin1", errors="ignore")
            if "101" not in hdr.splitlines()[0]:
                raise ConnectionError(f"WS handshake failed: {hdr.splitlines()[0]}")
            exp = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()).decode("ascii")
            if exp.lower() not in hdr.lower():
                raise ConnectionError("WS accept key mismatch")
            s.settimeout(0.6)
            self.sock = s
            return True
        except Exception:
            try:
                s.close()
            except Exception:
                pass
            self.sock = None
            return False

    def close(self) -> None:
        s = self.sock
        self.sock = None
        if s is not None:
            try:
                s.close()
            except Exception:
                pass

    def _send_frame(self, opcode: int, payload: bytes) -> bool:
        import struct

        s = self.sock
        if s is None:
            return False
        mask = os.urandom(4)
        n = len(payload)
        hdr = bytearray([0x80 | (opcode & 0x0F)])
        if n < 126:
            hdr.append(0x80 | n)
        elif n < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", n))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", n))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        try:
            with self._lock:
                if self.sock is None:
                    return False
                self.sock.sendall(bytes(hdr) + masked)
            return True
        except Exception:
            self.close()
            return False

    def send_json(self, obj: dict[str, Any]) -> bool:
        return self._send_frame(0x1, json.dumps(obj, ensure_ascii=False).encode("utf-8"))

    def _recv_exact(self, n: int) -> bytes:
        s = self.sock
        if s is None:
            raise ConnectionError("Socket closed")
        out = bytearray()
        while len(out) < n:
            chunk = s.recv(n - len(out))
            if not chunk:
                raise ConnectionError("EOF")
            out.extend(chunk)
        return bytes(out)

    def recv_json(self) -> dict[str, Any] | None:
        import socket
        import struct

        s = self.sock
        if s is None:
            return None
        try:
            b12 = self._recv_exact(2)
        except socket.timeout:
            return None
        except Exception:
            self.close()
            return None
        opcode = b12[0] & 0x0F
        masked = bool(b12[1] & 0x80)
        ln = b12[1] & 0x7F
        try:
            if ln == 126:
                ln = struct.unpack("!H", self._recv_exact(2))[0]
            elif ln == 127:
                ln = struct.unpack("!Q", self._recv_exact(8))[0]
            mask = self._recv_exact(4) if masked else b""
            data = self._recv_exact(ln) if ln > 0 else b""
            if masked and data:
                data = bytes(b ^ mask[i & 3] for i, b in enumerate(data))
        except Exception:
            self.close()
            return None

        if opcode == 0x8:
            self.close()
            return None
        if opcode == 0x9:
            self._send_frame(0xA, data)
            return None
        if opcode == 0x1:
            try:
                j = json.loads(data.decode("utf-8", errors="replace"))
                return j if isinstance(j, dict) else None
            except Exception:
                return None
        return None


def _get_bridgehub_port() -> int:
    cfg_p = HOME / ".local" / "share" / "nitra" / "config.json"
    if cfg_p.is_file():
        try:
            d = json.loads(cfg_p.read_text(encoding="utf-8"))
            p = int(((d.get("daemon") or {}).get("bridge_ws_port")) or 18420)
            if 1024 <= p <= 65535:
                return p
        except Exception:
            pass
    return 18420


STUDIO_BRIDGE_HELLO_ACTIONS = [
    {"name": "guide", "description": "Return Sonara Studio UI/hotkeys/DSL reference", "params": '{"topic":"all|ui|tools|hotkeys|layers|cava|particles|sfx|dsl"}'},
    {"name": "schema", "description": "Return studio.json editable layer schema", "params": "{}"},
    {"name": "apply_preset", "description": "Build/replace or merge editable Underlayer layers into the open canvas", "params": '{"summary":"...","merge":false,"objects":[{"name":"...","type":"orb|ring|rect|tri|hex|star|diamond|line|arc|cava_ring|particles|text|asset","x":960,"y":540,"size":200,"triggers":{"onTick":"...","onClick":"..."}}]}'},
    {"name": "add_layer", "description": "Append one editable layer to the open canvas", "params": '{"layer":{"name":"...","type":"orb","x":960,"y":540,"size":200,"triggers":{}}}'},
    {"name": "patch_layer", "description": "Update properties or triggers of layer #idx", "params": '{"idx":0,"patch":{"size":240,"triggers":{"onClick":"play_sound(Sparkle, 0.8);"}}}'},
    {"name": "ui", "description": "Control Sonara Studio UI (switch modes/tools/tabs/hotkeys/toast)", "params": '{"viewMode":"underlayer|stage|code","toolMode":"move|scale|test","dockTab":"layers|sfx|api|presets","rightTab":"sim|cfg|ai","selectLayer":0,"openHotkeys":false,"setAudioMode":"off|sine|beat|edm|live","resetTime":false,"toast":"..."}'},
]


def _compact_state_for_bridge(raw_st: dict[str, Any]) -> dict[str, Any]:
    layers = []
    for l in (raw_st.get("layers") or [])[:16]:
        if isinstance(l, dict):
            layers.append({
                "idx": l.get("idx"),
                "name": l.get("name"),
                "type": l.get("type"),
                "x": l.get("x"),
                "y": l.get("y"),
                "triggers": l.get("triggers") or [],
            })
    sel = raw_st.get("selectedLayer") if isinstance(raw_st.get("selectedLayer"), dict) else None
    sel_brief = None
    if sel:
        sel_brief = {
            "name": sel.get("name"),
            "type": sel.get("type"),
            "x": sel.get("x"), "y": sel.get("y"),
            "size": sel.get("size"), "scaleX": sel.get("scaleX"), "scaleY": sel.get("scaleY"),
            "triggers": sel.get("triggers") or {},
        }
    return {
        "canvas": raw_st.get("canvasId") or "",
        "viewMode": raw_st.get("viewMode") or "stage",
        "tool": raw_st.get("underlayerTool") or "move",
        "pivot": raw_st.get("scalePivot") or "center",
        "selectedIdx": raw_st.get("selectedIdx", -1),
        "selected": sel_brief,
        "layerCount": raw_st.get("layerCount", len(layers)),
        "layers": layers,
        "loadError": str(raw_st.get("loadError") or "")[:200],
        "audioSim": raw_st.get("simAudioMode") or "beat",
        "sfxMuted": bool(raw_st.get("sfxMuted", False)),
    }


def _handle_bridgehub_action(action: str, params: dict[str, Any], latest_state: dict[str, Any]) -> tuple[bool, str, dict[str, Any] | None]:
    act = str(action or "").strip().lower()
    p = params if isinstance(params, dict) else {}
    cid = str(p.get("canvasId") or latest_state.get("canvasId") or "")

    if act == "guide":
        topic = str(p.get("topic") or "all").strip().lower()
        if topic in STUDIO_GUIDE_SECTIONS:
            sec = STUDIO_GUIDE_SECTIONS[topic]
            return True, f"[{topic}] {sec['title']}: {sec['summary']}", None
        brief = " | ".join(f"{k}: {v['title']}" for k, v in STUDIO_GUIDE_SECTIONS.items())
        return True, f"Topics: {brief}. Full DSL: {STUDIO_GUIDE_SECTIONS['dsl']['summary']}", None

    if act == "schema":
        return True, json.dumps(STUDIO_PRESET_SCHEMA, ensure_ascii=False)[:1800], None

    if act == "ui":
        ui_cmd = p.get("ui") if isinstance(p.get("ui"), dict) else p
        return True, f"UI command applied: {list(ui_cmd.keys())}", {"action": "ui", "ui": ui_cmd}

    if act == "apply_preset":
        if not cid:
            return False, "No active canvas open in Sonara Studio.", None
        objs = p.get("objects")
        if not isinstance(objs, list) or len(objs) == 0:
            prompt_hint = str(p.get("prompt") or p.get("preset") or "")
            if prompt_hint:
                summary, objs = _build_offline_preset(prompt_hint)
            else:
                return False, "apply_preset requires non-empty 'objects' array or 'prompt'.", None
        else:
            summary = str(p.get("summary") or f"Assistant built {len(objs)} layer(s)")
        merge = bool(p.get("merge", False))
        res = _api_apply_objects_to_canvas(cid, objs, merge=merge, push_ipc=False, summary=summary)
        if not res.get("ok"):
            return False, str(res.get("error") or "apply_preset failed"), None
        ipc = {
            "action": "reload_studio",
            "canvasId": cid,
            "objects": res["objects"],
            "switchUnderlayer": True,
            "status": summary,
        }
        return True, f"Applied {res['layerCount']} layer(s) to '{cid}' (safe={res['safe']}). {summary}", ipc

    if act == "add_layer":
        if not cid:
            return False, "No active canvas open in Sonara Studio.", None
        layer = p.get("layer") if isinstance(p.get("layer"), dict) else p
        if not isinstance(layer, dict) or not layer.get("type"):
            return False, "add_layer requires a layer object with 'type'.", None
        res = _api_apply_objects_to_canvas(cid, [layer], merge=True, push_ipc=False, summary=f"Assistant added {layer.get('name') or layer.get('type')}")
        if not res.get("ok"):
            return False, str(res.get("error") or "add_layer failed"), None
        ipc = {
            "action": "reload_studio",
            "canvasId": cid,
            "objects": res["objects"],
            "switchUnderlayer": True,
            "status": f"Assistant added layer: {layer.get('name') or layer.get('type')}",
        }
        return True, f"Added layer '{layer.get('name') or layer.get('type')}' (total {res['layerCount']}).", ipc

    if act == "patch_layer":
        if not cid:
            return False, "No active canvas open in Sonara Studio.", None
        idx = int(p.get("idx", latest_state.get("selectedIdx", 0)))
        patch = p.get("patch") if isinstance(p.get("patch"), dict) else {k: v for k, v in p.items() if k not in ("idx", "canvasId")}
        sj = CANVAS_DIR / cid / "studio.json"
        if not sj.is_file():
            return False, f"studio.json not found for '{cid}'.", None
        st = json.loads(sj.read_text(encoding="utf-8"))
        objs = list(st.get("objects") or [])
        if idx < 0 or idx >= len(objs):
            return False, f"Layer idx {idx} out of range (0..{len(objs)-1}).", None
        merged = dict(objs[idx])
        if isinstance(patch.get("triggers"), dict):
            tr = dict(merged.get("triggers") or {})
            tr.update(patch["triggers"])
            patch = dict(patch)
            patch["triggers"] = tr
        merged.update(patch)
        objs[idx] = _normalize_studio_object(merged, idx)
        res = _api_apply_objects_to_canvas(cid, objs, merge=False, push_ipc=False, summary=f"Assistant patched layer #{idx+1}")
        if not res.get("ok"):
            return False, str(res.get("error") or "patch_layer failed"), None
        ipc = {
            "action": "reload_studio",
            "canvasId": cid,
            "objects": res["objects"],
            "switchUnderlayer": True,
            "status": f"Assistant updated layer #{idx+1}",
        }
        return True, f"Patched layer #{idx+1} in '{cid}'.", ipc

    return False, f"Unknown studio action '{act}'. Use: guide | schema | apply_preset | add_layer | patch_layer | ui", None


def cmd_api_watch() -> None:
    import threading

    stop_ev = threading.Event()
    state_lock = threading.Lock()
    shared = {"state": {}, "dirty": False}
    ws_client = _BridgeHubWsClient(_get_bridgehub_port())

    def _poll_cmd() -> None:
        last_seq = 0
        if STUDIO_IPC_CMD_FILE.is_file():
            try:
                last_seq = int(json.loads(STUDIO_IPC_CMD_FILE.read_text(encoding="utf-8")).get("seq", 0))
            except Exception:
                last_seq = 0
        while not stop_ev.is_set():
            try:
                if STUDIO_IPC_CMD_FILE.is_file():
                    d = json.loads(STUDIO_IPC_CMD_FILE.read_text(encoding="utf-8"))
                    sq = int(d.get("seq", 0))
                    if sq > last_seq:
                        last_seq = sq
                        emit(d)
            except Exception:
                pass
            stop_ev.wait(0.30)

    def _bridgehub_loop() -> None:
        while not stop_ev.is_set():
            if not ws_client.connect(timeout=2.0):
                stop_ev.wait(5.0)
                continue
            hello_ok = ws_client.send_json({
                "type": "hello",
                "game_id": "sonara-studio",
                "version": "1.0.1",
                "actions": STUDIO_BRIDGE_HELLO_ACTIONS,
            })
            if not hello_ok:
                ws_client.close()
                stop_ev.wait(5.0)
                continue
            emit({"action": "bridge_status", "connected": True, "port": ws_client.port})
            with state_lock:
                if shared["state"]:
                    shared["dirty"] = True

            while not stop_ev.is_set() and ws_client.sock is not None:
                st_to_send = None
                with state_lock:
                    if shared["dirty"] and shared["state"]:
                        st_to_send = _compact_state_for_bridge(shared["state"])
                        shared["dirty"] = False
                if st_to_send is not None:
                    ws_client.send_json({"type": "state", "data": st_to_send})

                msg = ws_client.recv_json()
                if not msg:
                    continue
                mtype = str(msg.get("type") or "")
                if mtype == "action":
                    req_id = str(msg.get("req_id") or "")
                    act = str(msg.get("action") or "")
                    params = msg.get("params") if isinstance(msg.get("params"), dict) else {}
                    with state_lock:
                        cur_st = dict(shared["state"])
                    ok, detail, ipc_cmd = _handle_bridgehub_action(act, params, cur_st)
                    if ipc_cmd is not None:
                        emit(ipc_cmd)
                    ws_client.send_json({
                        "type": "action_result",
                        "req_id": req_id,
                        "ok": ok,
                        "detail": detail[:1800],
                    })
                    if ok and act in ("guide", "schema"):
                        ws_client.send_json({"type": "event", "urgent": False, "text": f"{act}: {detail[:900]}"})
                elif mtype == "say":
                    txt_say = str(msg.get("text") or "").strip()
                    if txt_say:
                        emit({"action": "bridge_say", "text": txt_say})

            ws_client.close()
            emit({"action": "bridge_status", "connected": False, "port": ws_client.port})
            stop_ev.wait(4.0)

    t_cmd = threading.Thread(target=_poll_cmd, daemon=True)
    t_ws = threading.Thread(target=_bridgehub_loop, daemon=True)
    t_cmd.start()
    t_ws.start()
    try:
        while True:
            line = sys.stdin.readline()
            if not line:
                break
            s = line.strip()
            if not s:
                continue
            try:
                d = json.loads(s)
                if isinstance(d, dict):
                    d["ts"] = _studio_time.time()
                    STUDIO_LIVE_STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
                    tmp = STUDIO_LIVE_STATE_FILE.with_suffix(".tmp")
                    tmp.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")
                    tmp.replace(STUDIO_LIVE_STATE_FILE)
                    with state_lock:
                        shared["state"] = d
                        shared["dirty"] = True
            except Exception:
                pass
    finally:
        stop_ev.set()
        ws_client.close()

def cmd_ai_assist_line(cid: str, rev: str) -> None:
    # Обработчик режимов guide и preset для встроенной вкладки AI
    line = sys.stdin.readline()
    if not line.strip():
        emit({"ok": False, "error": "Empty AI request payload"})
        return
    try:
        req = json.loads(line)
    except Exception as e:
        emit({"ok": False, "error": f"Bad request JSON: {e}"})
        return

    mode = str(req.get("mode") or "guide").strip().lower()
    prompt = str(req.get("prompt") or "").strip()
    provider = str(req.get("provider") or "auto").strip()
    live_state = req.get("liveState") if isinstance(req.get("liveState"), dict) else _api_read_live_state()
    cur_objs = req.get("objects") if isinstance(req.get("objects"), list) else []
    merge_preset = bool(req.get("presetMerge", False))

    if mode == "guide":
        guide_compact = "\n".join(f"[{k}] {v['summary']}" for k, v in STUDIO_GUIDE_SECTIONS.items())
        sys_p = (
            "You are the built-in AI Assistant inside Sonara Studio v1.1 (a 2D interactive Wayland wallpaper editor for Hyprland/Quickshell).\n"
            "Answer in the SAME language as the user (Russian/Ukrainian/English), clearly and concisely.\n"
            "Use ONLY real UI controls, hotkeys, layer types, and snake_case DSL from the reference below. Never invent buttons or functions.\n"
            "Return STRICT JSON:\n"
            '{"reply": "concise helpful answer with exact steps or snake_case snippet", '
            '"actions": [{"label": "Short UI button label", "cmd": {"viewMode":"underlayer","toolMode":"test","dockTab":"sfx","rightTab":"sim","openHotkeys":false,"setAudioMode":"live"}}]}\n'
            "Include 0..3 useful UI actions only when relevant.\n\n"
            f"STUDIO REFERENCE:\n{guide_compact}"
        )
        usr_p = (
            f"LIVE STUDIO STATE:\n{json.dumps(live_state, ensure_ascii=False)}\n\n"
            f"USER QUESTION:\n{prompt}"
        )
        try:
            raw, used_prov, used_model = _api_call_llm(sys_p, usr_p, provider)
            parsed = _extract_json_block(raw)
            if parsed and parsed.get("reply"):
                reply = str(parsed["reply"]).strip()
                acts = parsed.get("actions") if isinstance(parsed.get("actions"), list) else []
            else:
                reply = raw.strip()
                acts = []
            emit({"ok": True, "mode": "guide", "reply": reply, "actions": acts[:4], "provider": used_prov, "model": used_model})
        except Exception as e:
            reply, acts = _offline_guide_reply(prompt, live_state)
            emit({"ok": True, "mode": "guide", "reply": reply + f"\n\n(Built-in offline guide — LLM unavailable: {e})", "actions": acts, "provider": "built-in", "model": "guide-kb"})
        return

    if mode == "preset":
        sys_p = (
            "You are Sonara Studio Preset Architect. Build a rich, polished, visually stunning EDITABLE Underlayer preset (studio.json) for 1920x1080.\n"
            "STRICT RULES:\n"
            "1. Return ONLY valid JSON: {\"summary\": \"short description in user's language\", \"objects\": [ ... ]}\n"
            "2. Use 2..6 harmonious layers with well-placed 1920x1080 coordinates, good contrast, and clean snake_case DSL triggers.\n"
            "3. ONLY use valid layer types (incl. hitbox) & properties (incl. zLayer, lifeTime, onHitbox) from schema and valid snake_case DSL: "
            "blocks proximity(target, radius[, curve]) { ... } (uses `p` 0..1), on/on_pass/on_way(zone[, sense]) { ... }, spawn(target) { ... }, loop(N) { ... }, if (cond) { ... }; "
            "inline prox(target, radius[, curve]) + math max/min/abs/clamp; functions sleep_for, wait, sleep_until, wait_until, stop_loop, stop_anim, despawn, start_pos[...], "
            "print, println, play_sound, follow_path, move, move_to, orbit, float_y, float_x, wobble, shake, set_scale, set_size, set_layer, breathe, spin, pulse, flicker, "
            "set_color, color_mix, hue_shift, attract, repel, parallax, orbit_window, avoid_window, ripple, burst, cava_gain, cava_spin, cava_mode, part_speed, part_wind, part_gravity, set_asset, flip.\n"
            "4. For built-in SFX use ONLY: Click, Pop, Chime, Laser, Kick, Sparkle (e.g. play_sound(Sparkle, 0.75);).\n"
            "5. Coordinates inside DSL (ox, oy, move_to, follow_path, proximity radius & (x,y)) use centered isotropic %H units; layer JSON x/y use 1920x1080.\n\n"
            f"SCHEMA:\n{json.dumps(STUDIO_PRESET_SCHEMA, ensure_ascii=False)}\n\n"
            f"DSL & ENGINES:\n{STUDIO_GUIDE_SECTIONS['cava']['summary']}\n{STUDIO_GUIDE_SECTIONS['particles']['summary']}\n{STUDIO_GUIDE_SECTIONS['dsl']['summary']}"
        )
        usr_p = (
            f"MODE: {'ADD layers to existing scene' if merge_preset else 'CREATE full preset replacing current layers'}\n"
            f"CURRENT LAYERS ({len(cur_objs)}): {json.dumps(cur_objs[:6], ensure_ascii=False)}\n\n"
            f"USER REQUEST:\n{prompt}"
        )
        used_prov, used_model = "built-in", "preset-architect"
        try:
            raw, used_prov, used_model = _api_call_llm(sys_p, usr_p, provider)
            parsed = _extract_json_block(raw)
            if not parsed or not isinstance(parsed.get("objects"), list) or len(parsed["objects"]) == 0:
                raise RuntimeError("Model did not return valid objects[] JSON")
            summary = str(parsed.get("summary") or f"Generated {len(parsed['objects'])} layer(s)")
            raw_objs = parsed["objects"]
        except Exception as e:
            summary, raw_objs = _build_offline_preset(prompt)
            summary += f" (offline preset — {e})"

        base = list(cur_objs) if merge_preset else []
        norm_new = [_normalize_studio_object(o, len(base) + i) for i, o in enumerate(raw_objs)]
        final_objs = base + norm_new
        sfx_created = _ensure_referenced_builtin_sfx(cid, final_objs)
        dsl_warnings: list[str] = []
        qml_code = compile_studio_to_qml({"objects": final_objs}, cid, dsl_warnings)
        draft_path, rev_dir = _write_revision_draft(cid, rev, qml_code)
        val = validate_qml_file(str(draft_path), pkg_root=str(rev_dir)) if "validate_qml_file" in globals() else {"safe": True, "issues": []}
        emit({
            "ok": True,
            "mode": "preset",
            "summary": summary,
            "objects": final_objs,
            "code": qml_code,
            "path": str(draft_path),
            "safe": bool(val.get("safe", True)),
            "issues": val.get("issues") or [],
            "dslWarnings": dsl_warnings,
            "sfxCreated": sfx_created,
            "provider": used_prov,
            "model": used_model,
        })
        return

    emit({"ok": False, "error": f"Unknown assist mode: {mode}"})



def _build_cava_conf(method: str, source: str) -> str:
    lines = [
        "[general]",
        "bars = 32",
        "framerate = 60",
        "autosens = 1",
        "sleep_timer = 0",
    ]
    if method:
        lines.append("[input]")
        lines.append(f"method = {method}")
        if source:
            lines.append(f"source = {source}")
    lines.extend([
        "[output]",
        "method = raw",
        "raw_target = /dev/stdout",
        "data_format = ascii",
        "ascii_max_range = 100",
        "[smoothing]",
        "integral = 65",
        "monstercat = 1",
    ])
    return "\n".join(lines) + "\n"


def _detect_default_monitor() -> str:
    try:
        r = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True, timeout=1.5)
        sink = r.stdout.strip()
        if r.returncode == 0 and sink:
            return f"{sink}.monitor"
    except Exception:
        pass
    return ""


def _probe_cava_method(cfg_path: Path, method: str, source: str) -> tuple[bool, str]:
    cfg_path.write_text(_build_cava_conf(method, source), encoding="utf-8")
    try:
        p = subprocess.Popen(
            ["cava", "-p", str(cfg_path)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
    except FileNotFoundError:
        return False, "cava binary not found in PATH"
    except Exception as e:
        return False, str(e)
    try:
        import select
        rlist, _, _ = select.select([p.stdout], [], [], 0.7)
        if rlist and p.stdout:
            line = p.stdout.readline().strip()
            if line and line.count(";") >= 16:
                return True, line[:60]
        err = ""
        if p.poll() is not None and p.stderr:
            err = p.stderr.read().strip()
        return False, err or "no ascii bar output"
    finally:
        try:
            p.terminate()
            p.wait(timeout=0.4)
        except Exception:
            try:
                p.kill()
            except Exception:
                pass


def cmd_cava_live() -> None:
    cfg_path = Path("/tmp/sonara_studio_cava.conf")
    mon = _detect_default_monitor()
    candidates: list[tuple[str, str]] = [
        ("pipewire", "auto"),
        ("pulse", "auto"),
    ]
    if mon:
        candidates.append(("pulse", mon))
    candidates.append(("", ""))

    last_err = ""
    chosen: tuple[str, str] | None = None
    for method, source in candidates:
        ok, info = _probe_cava_method(cfg_path, method, source)
        if ok:
            chosen = (method, source)
            break
        last_err = f"{method or 'default'}({source or 'auto'}): {info}"

    if chosen is None:
        sys.stderr.write(f"CAVA Live failed: {last_err}\n")
        sys.stderr.flush()
        sys.exit(1)

    cfg_path.write_text(_build_cava_conf(chosen[0], chosen[1]), encoding="utf-8")
    os.execvp("cava", ["cava", "-p", str(cfg_path)])



def _read_latest_lang(default: str = "en") -> str:
    cands: list[tuple[int, str]] = []
    for lf in (HOME / ".config" / "sonara" / "lang", LANG_FILE):
        try:
            if lf.is_file():
                val = lf.read_text(encoding="utf-8").strip()
                if val:
                    cands.append((lf.stat().st_mtime_ns, val))
        except Exception:
            pass
    if not cands:
        return default
    cands.sort(key=lambda x: x[0], reverse=True)
    return cands[0][1]


def _file_sig(p: Path) -> tuple[int, int]:
    try:
        st = p.stat()
        return (st.st_mtime_ns, st.st_size)
    except Exception:
        return (0, 0)


def cmd_watch_env() -> None:
    import time

    lang_cfg = HOME / ".config" / "sonara" / "lang"
    colors_scss = HOME / ".cache" / "sonara" / "colors.scss"

    def snap_sigs() -> dict[str, tuple[int, int]]:
        return {
            "state": _file_sig(STATE_JSON),
            "theme": _file_sig(THEME_FILE),
            "lang_cfg": _file_sig(lang_cfg),
            "lang_cache": _file_sig(LANG_FILE),
            "colors_json": _file_sig(COLORS_JSON),
            "colors_scss": _file_sig(colors_scss),
        }

    prev_sigs = snap_sigs()
    init_meta = resolve_colors_and_profile()
    last_profile = str(init_meta.get("profile") or "")
    last_lang = _read_latest_lang(str(init_meta.get("langCode") or "en"))
    last_ai = bool(init_meta.get("aiEnabled", True))
    last_colors = dict(init_meta.get("colors") or {})

    while True:
        time.sleep(0.25)
        cur_sigs = snap_sigs()
        if cur_sigs == prev_sigs:
            continue

        lang_dirty = (cur_sigs["lang_cfg"] != prev_sigs["lang_cfg"]) or (cur_sigs["lang_cache"] != prev_sigs["lang_cache"])
        color_dirty = (cur_sigs["colors_json"] != prev_sigs["colors_json"]) or (cur_sigs["colors_scss"] != prev_sigs["colors_scss"])
        state_dirty = (cur_sigs["state"] != prev_sigs["state"]) or (cur_sigs["theme"] != prev_sigs["theme"])
        prev_sigs = cur_sigs

        patch: dict[str, Any] = {}

        if state_dirty:
            st = read_json_safe(STATE_JSON, {})
            prof = ""
            if isinstance(st, dict) and st.get("activeProfile"):
                prof = str(st["activeProfile"]).strip()
            elif THEME_FILE.is_file():
                prof = THEME_FILE.read_text(encoding="utf-8").strip()
            if prof and prof != last_profile:
                last_profile = prof
                patch["profile"] = prof
            if isinstance(st, dict) and "aiEnabled" in st:
                ai_en = bool(st.get("aiEnabled", True))
                if ai_en != last_ai:
                    last_ai = ai_en
                    patch["aiEnabled"] = ai_en

        if lang_dirty:
            new_lang = _read_latest_lang(last_lang)
            if new_lang and new_lang != last_lang:
                last_lang = new_lang
                patch["langCode"] = new_lang
                patch["i18n"] = load_locale_dict(new_lang)

        if color_dirty:
            meta = resolve_colors_and_profile()
            cols = dict(meta.get("colors") or {})
            if cols and cols != last_colors:
                last_colors = cols
                patch["colors"] = cols

        if patch:
            emit(patch)


def main() -> None:
    if len(sys.argv) < 2:
        emit({"ok": False, "error": "Missing command"})
        sys.exit(1)
    cmd = sys.argv[1]
    if cmd == "init":
        cmd_init()
    elif cmd == "load" and len(sys.argv) >= 3:
        cmd_load(sys.argv[2])
    elif cmd == "save-draft" and len(sys.argv) >= 3:
        cmd_save_draft(sys.argv[2], sys.argv[3] if len(sys.argv) >= 4 else "1", False)
    elif cmd == "save-draft-line" and len(sys.argv) >= 3:
        cmd_save_draft(sys.argv[2], sys.argv[3] if len(sys.argv) >= 4 else "1", True)
    elif cmd == "save-canvas" and len(sys.argv) >= 3:
        cmd_save_canvas(sys.argv[2], False)
    elif cmd == "save-canvas-line" and len(sys.argv) >= 3:
        cmd_save_canvas(sys.argv[2], True)
    elif cmd == "new-canvas" and len(sys.argv) >= 3:
        cmd_new_canvas(sys.argv[2], " ".join(sys.argv[3:]) if len(sys.argv) >= 4 else "")
    elif cmd == "rename-canvas" and len(sys.argv) >= 4:
        cmd_rename_canvas(sys.argv[2], sys.argv[3], " ".join(sys.argv[4:]) if len(sys.argv) >= 5 else "")
    elif cmd == "save-preview" and len(sys.argv) >= 4:
        cmd_save_preview(sys.argv[2], sys.argv[3])
    elif cmd == "apply" and len(sys.argv) >= 3:
        cmd_apply(sys.argv[2])
    elif cmd == "watch" and len(sys.argv) >= 3:
        cmd_watch(sys.argv[2])
    elif cmd == "open-nvim" and len(sys.argv) >= 3:
        cmd_open_nvim(sys.argv[2])
    elif cmd == "compile-studio-line" and len(sys.argv) >= 3:
        cmd_compile_studio_line(sys.argv[2], sys.argv[3] if len(sys.argv) >= 4 else "1")
    elif cmd == "ai-info":
        cmd_ai_info()
    elif cmd == "ai-build-line" and len(sys.argv) >= 3:
        cmd_ai_build_line(sys.argv[2], sys.argv[3] if len(sys.argv) >= 4 else "1")
    elif cmd == "export-package-line" and len(sys.argv) >= 3:
        cmd_export_package_line(sys.argv[2])
    elif cmd == "publish-config-get":
        cmd_publish_config_get()
    elif cmd == "publish-config-save-line":
        cmd_publish_config_save_line()
    elif cmd == "publish-pick-dir":
        cmd_publish_pick_dir()
    elif cmd == "publish-workshop-line" and len(sys.argv) >= 3:
        cmd_publish_workshop_line(sys.argv[2])
    elif cmd == "copy-text-line":
        cmd_copy_text_line()
    elif cmd == "open-path" and len(sys.argv) >= 3:
        cmd_open_path(sys.argv[2])
    elif cmd == "open-submit-issue-line":
        cmd_open_submit_issue_line()
    elif cmd == "assets-list" and len(sys.argv) >= 3:
        cmd_assets_list(sys.argv[2])
    elif cmd == "asset-pick" and len(sys.argv) >= 3:
        cmd_asset_pick(sys.argv[2])
    elif cmd == "asset-import-path" and len(sys.argv) >= 4:
        cmd_asset_import_path(sys.argv[2], sys.argv[3])
    elif cmd == "asset-delete" and len(sys.argv) >= 4:
        cmd_asset_delete(sys.argv[2], sys.argv[3])
    elif cmd == "sound-pick" and len(sys.argv) >= 3:
        cmd_sound_pick(sys.argv[2])
    elif cmd == "sound-gen" and len(sys.argv) >= 4:
        cmd_sound_gen(sys.argv[2], sys.argv[3])
    elif cmd == "sound-play" and len(sys.argv) >= 4:
        cmd_sound_play(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) >= 5 else "0.75")
    elif cmd == "sound-daemon":
        cmd_sound_daemon()
    elif cmd == "watch-env":
        cmd_watch_env()
    elif cmd == "cava-live":
        cmd_cava_live()
    elif cmd == "api":
        cmd_api(sys.argv[2:])
    elif cmd == "api-watch":
        cmd_api_watch()
    elif cmd == "ai-assist-line" and len(sys.argv) >= 4:
        cmd_ai_assist_line(sys.argv[2], sys.argv[3])
    else:
        emit({"ok": False, "error": f"Unknown command: {cmd}"})


if __name__ == "__main__":
    main()
