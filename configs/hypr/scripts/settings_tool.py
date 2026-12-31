#!/usr/bin/env python3
import json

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

import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

HOME = Path.home()
CACHE_SONARA = HOME / ".cache" / "sonara"
CFG_SONARA = HOME / ".config" / "sonara"
COLORS_SCSS = CACHE_SONARA / "colors.scss"
STATE_JSON = CFG_SONARA / "state.json"
WS_MODE_FILE = HOME / ".cache" / "qs_ws_mode"
LANG_FILE = CFG_SONARA / "lang"
AI_MODE_FILE = CFG_SONARA / "ai_mode.json"
COLOR_SCHEME_FILE = CFG_SONARA / "color_scheme.json"
COLOR_PRESETS: list[dict[str, str]] = [
    {"id": "cyberpunk", "name": "Cyberpunk", "hex": "#ff007f", "scheme": "scheme-fidelity"},
    {"id": "catppuccin", "name": "Catppuccin", "hex": "#cba6f7", "scheme": "scheme-fidelity"},
    {"id": "tokyo", "name": "Tokyo Night", "hex": "#7aa2f7", "scheme": "scheme-fidelity"},
    {"id": "nord", "name": "Nord", "hex": "#88c0d0", "scheme": "scheme-fidelity"},
    {"id": "gruvbox", "name": "Gruvbox", "hex": "#fabd2f", "scheme": "scheme-fidelity"},
    {"id": "emerald", "name": "Emerald", "hex": "#2ee6a6", "scheme": "scheme-vibrant"},
    {"id": "crimson", "name": "Crimson", "hex": "#e11d48", "scheme": "scheme-fidelity"},
    {"id": "mono", "name": "Monochrome", "hex": "#9ca3af", "scheme": "scheme-monochrome"},
]
LOCALE_DIR = HOME / ".local" / "share" / "sonara" / "locales"
PROFILES_DIR = HOME / ".config" / "quickshell" / "profiles"
ACTIVE_LINK = PROFILES_DIR / "active"
THEMES_ICON_DIR = HOME / "Pictures" / "ThemesIcons"
IMG_WALL_DIR = HOME / "Pictures" / "Wallpapers"
VID_WALL_DIR = HOME / "Videos" / "WP_Videos"
CANVAS_DIR = HOME / ".config" / "quickshell-canvas"
SOURCE_CFG_FILE = CANVAS_DIR / ".workshop_source.json"
NITRA_ENV_FILE = HOME / ".local" / "share" / "nitra" / ".env"
NITRA_STATE_FILE = Path("/tmp/qs_nitra_state")
CMD_FILE = Path("/tmp/qs_bridge_cmd")
DEFAULT_WORKSHOP_URL = "https://raw.githubusercontent.com/D1maS22/Sonara/workshop/index.json"
DEFAULT_OLLAMA_URL = "http://127.0.0.1:11434"

IMG_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
VID_EXTS = {".mp4", ".mkv", ".webm", ".mov"}
ENV_NAME_RE = re.compile(r"^[A-Z_][A-Z0-9_]*$")
NON_SECRET_KEYS = {
    "ANTIGRAVITY_MODEL",
    "DEEP_MODEL",
    "OLLAMA_URL",
    "OLLAMA_HOST",
    "OLLAMA_TEXT_MODEL",
    "OLLAMA_VISION_MODEL",
}
SECRET_HINTS = ("KEY", "TOKEN", "SECRET", "PASS", "AUTH")


def emit(obj: Any) -> None:
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def run_cmd(args: list[str], timeout: float = 4.0) -> tuple[int, str, str]:
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    try:
        res = subprocess.run(
            args, capture_output=True, text=True, timeout=timeout, env=env, check=False
        )
        return res.returncode, res.stdout.strip(), res.stderr.strip()
    except subprocess.TimeoutExpired:
        return 124, "", "timeout"
    except FileNotFoundError:
        return 127, "", "not_found"
    except Exception as e:
        return 1, "", str(e)


def atomic_write_text(path: Path, text: str, mode: int | None = None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp_", suffix=".part")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        if mode is not None:
            os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def notify_bridge(cmd: str) -> None:
    try:
        CMD_FILE.write_text(cmd, encoding="utf-8")
    except Exception:
        pass


def scss_color_to_qml(raw: str, fallback: str) -> str:
    raw = raw.strip().rstrip(";")
    m = re.match(r"rgba\(\s*#([0-9a-fA-F]{6})\s*,\s*([0-9.]+)\s*\)", raw)
    if m:
        alpha = max(0, min(255, round(float(m.group(2)) * 255)))
        return f"#{alpha:02x}{m.group(1)}"
    m2 = re.search(r"#([0-9a-fA-F]{6,8})", raw)
    return f"#{m2.group(1)}" if m2 else fallback


def read_colors() -> dict[str, str]:
    cols = {
        "bg": "#e0121318",
        "accent": "#b3c5ff",
        "accentDim": "#40b3c5ff",
        "dim": "#c5c6d0",
    }
    if COLORS_SCSS.is_file():
        try:
            for ln in COLORS_SCSS.read_text(encoding="utf-8").splitlines():
                s = ln.strip()
                if s.startswith("$bg:"):
                    cols["bg"] = scss_color_to_qml(s.split(":", 1)[1], cols["bg"])
                elif s.startswith("$accent-dim:"):
                    cols["accentDim"] = scss_color_to_qml(s.split(":", 1)[1], cols["accentDim"])
                elif s.startswith("$accent:"):
                    cols["accent"] = scss_color_to_qml(s.split(":", 1)[1], cols["accent"])
                elif s.startswith("$dim:"):
                    cols["dim"] = scss_color_to_qml(s.split(":", 1)[1], cols["dim"])
        except Exception:
            pass
    return cols


def read_state() -> dict[str, Any]:
    st: dict[str, Any] = {
        "activeProfile": "quad-frame",
        "wsMode": "grid",
        "frameAmbi": True,
        "cornerGlueEnabled": True,
        "meterMode": "battery",
        "barPos": "bottom",
        "drawerSide": "right",
        "powerAdaptiveHz": True,
        "powerVrr": True,
        "powerEcoEffects": True,
        "powerEcoPauseMedia": True,
        "aiEnabled": True,
    }
    if STATE_JSON.is_file():
        try:
            raw = json.loads(STATE_JSON.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                st.update(raw)
        except Exception:
            pass
    return st


def detect_active_profile(state: dict[str, Any]) -> str:
    if ACTIVE_LINK.exists():
        name = ACTIVE_LINK.resolve().name
        if name and name not in ("active", "profiles"):
            return name
    return str(state.get("activeProfile") or "quad-frame")


def find_theme_thumb(name: str) -> str:
    if not THEMES_ICON_DIR.is_dir():
        return ""
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        c = THEMES_ICON_DIR / (name + ext)
        if c.is_file():
            return str(c)
    return ""


def load_profiles(active_name: str) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    if not PROFILES_DIR.is_dir():
        return items
    for entry in sorted(PROFILES_DIR.iterdir(), key=lambda p: p.name.lower()):
        if entry.name.startswith(".") or entry.name == "active" or not entry.is_dir():
            continue
        if not ((entry / "Profile.qml").is_file() or (entry / "shell.qml").is_file()):
            continue
        items.append({
            "name": entry.name,
            "active": entry.name == active_name,
            "thumb": find_theme_thumb(entry.name),
        })
    return items


def read_i18n() -> tuple[str, dict[str, str]]:
    lang = "ru"
    if LANG_FILE.is_file():
        try:
            cand = LANG_FILE.read_text(encoding="utf-8").strip()
            if cand:
                lang = cand
        except Exception:
            pass
    merged: dict[str, str] = {}
    for code in ("en", lang):
        fp = LOCALE_DIR / f"{code}.json"
        if fp.is_file():
            try:
                data = json.loads(fp.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    merged.update({k: v for k, v in data.items() if isinstance(k, str) and isinstance(v, str)})
            except Exception:
                pass
    return lang, merged


def read_ai_mode() -> dict[str, Any]:
    cfg: dict[str, Any] = {
        "mode": "normal",  # normal | cloud_only | private | offline
        "unloadOnBattery": True,
        "ollamaUrl": DEFAULT_OLLAMA_URL,
        "ollamaTextModel": "",
        "ollamaVisionModel": "",
    }
    if AI_MODE_FILE.is_file():
        try:
            raw = json.loads(AI_MODE_FILE.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                cfg.update(raw)
        except Exception:
            pass
    return cfg


def resolve_ai_identity() -> dict[str, str]:
    import socket
    persona_p = HOME / ".local" / "share" / "nitra" / "persona.json"
    raw = {}
    if persona_p.is_file():
        try:
            loaded = json.loads(persona_p.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                raw = loaded
        except Exception:
            pass
    name = str(raw.get("name") or "auto").strip()
    if not name or name.lower() == "auto":
        host = socket.gethostname().split(".")[0]
        clean = re.sub(r"[^a-zA-Z0-9_-]", "", host)
        if not clean or clean.lower() in ("localhost", "archlinux", "archiso", "arch", "linux", "unknown"):
            name = "Sonara"
        else:
            name = clean[0].upper() + clean[1:]
    badge = str(raw.get("badge") or "auto").strip()
    if not badge or badge.lower() == "auto":
        alnum = re.sub(r"[^a-zA-Z0-9]", "", name)
        badge = "{" + (alnum[0].upper() if alnum else "S") + "}"
    daemon = str(raw.get("daemon_name") or "auto").strip()
    if not daemon or daemon.lower() == "auto":
        low = re.sub(r"[^a-zA-Z0-9_-]", "", name).lower() or "sonara"
        daemon = low if low.endswith("d") else (low + "d")
    return {"name": name, "badge": badge, "daemon": daemon}


def read_nitra_state() -> dict[str, Any]:
    if NITRA_STATE_FILE.is_file():
        try:
            d = json.loads(NITRA_STATE_FILE.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                return d
        except Exception:
            pass
    return {"state": "offline", "model": "", "paused": False, "live": False}


def read_workshop_url() -> str:
    if SOURCE_CFG_FILE.is_file():
        try:
            d = json.loads(SOURCE_CFG_FILE.read_text(encoding="utf-8"))
            if isinstance(d, dict) and isinstance(d.get("indexUrl"), str) and d["indexUrl"].strip():
                return d["indexUrl"].strip()
        except Exception:
            pass
    return DEFAULT_WORKSHOP_URL


def read_current_wp() -> tuple[str, str]:
    p = Path("/tmp/qs_wp_current")
    if p.is_file():
        lines = p.read_text(encoding="utf-8", errors="ignore").splitlines()
        if len(lines) >= 2:
            return lines[0].strip(), lines[1].strip()
    return "", ""


def cmd_bootstrap() -> None:
    st = read_state()
    active_prof = detect_active_profile(st)
    st["activeProfile"] = active_prof
    lang, i18n = read_i18n()
    wp_kind, wp_path = read_current_wp()
    emit({
        "ok": True,
        "colors": read_colors(),
        "state": st,
        "activeProfile": active_prof,
        "profiles": load_profiles(active_prof),
        "lang": lang,
        "i18n": i18n,
        "aiMode": read_ai_mode(),
        "colorScheme": read_color_scheme(),
        "colorPresets": COLOR_PRESETS,
        "nitraState": read_nitra_state(),
        "aiIdentity": resolve_ai_identity(),
        "workshopUrl": read_workshop_url(),
        "currentWpKind": wp_kind,
        "currentWpPath": wp_path,
        "imgWallDir": str(IMG_WALL_DIR),
        "vidWallDir": str(VID_WALL_DIR),
        "bridgedRunning": run_cmd(["pgrep", "-x", "sonara-bridged"])[0] == 0,
        "wpMuted": Path("/tmp/qs_wp_muted").exists(),
        "wpAuto": Path("/tmp/qs_wp_auto").exists(),
    })


def cmd_set_state(raw_patch: str) -> None:
    try:
        patch = json.loads(raw_patch)
        if not isinstance(patch, dict):
            raise ValueError("patch must be object")
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return
    st = read_state()
    st.update(patch)
    atomic_write_text(STATE_JSON, json.dumps(st, ensure_ascii=False, indent=2) + "\n")
    mode = st.get("wsMode")
    if mode in ("grid", "strip"):
        atomic_write_text(WS_MODE_FILE, f"{mode}\n")
    if any(k in patch for k in ("powerAdaptiveHz", "powerVrr", "powerEcoEffects", "powerEcoPauseMedia")):
        ps = HOME / ".config" / "hypr" / "scripts" / "sonara-power.py"
        if ps.is_file():
            run_cmd(["python3", str(ps), read_power_profile()], timeout=6)
    if "aiEnabled" in patch:
        if bool(st.get("aiEnabled", True)):
            daemon_fallback = HOME / ".config" / "hypr" / "scripts" / "sonarad"
            ident = resolve_ai_identity()
            cand_bins = [HOME / ".local/bin" / ident["daemon"], HOME / ".config/hypr/scripts" / ident["daemon"], daemon_fallback]
            bin_p = next((b for b in cand_bins if b.is_file()), daemon_fallback)
            alive = any(run_cmd(["pgrep", "-x", pn], timeout=2)[0] == 0 for pn in {ident["daemon"][:15], "sonarad"})
            if bin_p.is_file() and not alive:
                subprocess.Popen(["setsid", "-f", str(bin_p)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            ident = resolve_ai_identity()
            for pname in {ident["daemon"][:15], "sonarad"}:
                run_cmd(["pkill", "-x", pname], timeout=2)
            for tmpf in ("/tmp/nitra_live_active", "/tmp/nitra_voice.pid"):
                try:
                    Path(tmpf).unlink(missing_ok=True)
                except Exception:
                    pass
            try:
                atomic_write_text(
                    NITRA_STATE_FILE,
                    json.dumps({"seq": 0, "state": "offline", "detail": "", "model": "", "live": False, "paused": False, "delegating": 0, "bridges": []}) + "\n",
                )
            except Exception:
                pass
    notify_bridge("refresh_state")
    emit({"ok": True, "state": st})


def natural_key(name: str) -> list[Any]:
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", name)]


def cmd_walls() -> None:
    items: list[dict[str, str]] = []
    if IMG_WALL_DIR.is_dir():
        files = [p for p in IMG_WALL_DIR.iterdir() if p.is_file() and p.suffix.lower() in IMG_EXTS]
        files.sort(key=lambda p: natural_key(p.name))
        for p in files:
            items.append({"name": p.name, "shortName": p.stem, "path": str(p)})
    wp_kind, wp_path = read_current_wp()
    emit({"ok": True, "items": items, "currentKind": wp_kind, "currentPath": wp_path})


def copy_media_to_dir(src: Path, kind: str) -> tuple[bool, str, str]:
    exts = VID_EXTS if kind == "vid" else IMG_EXTS
    dst_dir = VID_WALL_DIR if kind == "vid" else IMG_WALL_DIR
    if not src.is_file():
        return False, "", _i18n_tr("set_err_file_not_found", "File not found")
    if src.suffix.lower() not in exts:
        allowed = ", ".join(sorted(exts))
        return False, "", f"Неподдерживаемый формат (ожидается: {allowed})"
    dst_dir.mkdir(parents=True, exist_ok=True)
    dst = dst_dir / src.name
    if dst.resolve() == src.resolve():
        return True, str(dst), ""
    if dst.exists():
        i = 1
        while (dst_dir / f"{src.stem}_{i}{src.suffix}").exists():
            i += 1
        dst = dst_dir / f"{src.stem}_{i}{src.suffix}"
    shutil.copy2(src, dst)
    if kind == "img":
        notify_bridge("refresh_wallpapers")
    return True, str(dst), ""


def cmd_import_wall_dialog(kind: str) -> None:
    if kind not in ("img", "vid"):
        emit({"ok": False, "error": "invalid kind"})
        return
    start_dir = str(HOME)
    paths: list[str] = []
    if shutil.which("kdialog"):
        filt = "Видео (*.mp4 *.mkv *.webm *.mov)" if kind == "vid" else "Изображения (*.jpg *.jpeg *.png *.webp)"
        rc, out, _ = run_cmd(["kdialog", "--multiple", "--separate-output", "--getopenfilename", start_dir, filt], timeout=120)
        if rc == 0 and out:
            paths = [ln.strip() for ln in out.splitlines() if ln.strip()]
        elif rc != 0:
            emit({"ok": False, "cancelled": True})
            return
    elif shutil.which("zenity"):
        filt = "--file-filter=Видео | *.mp4 *.mkv *.webm *.mov" if kind == "vid" else "--file-filter=Изображения | *.jpg *.jpeg *.png *.webp"
        rc, out, _ = run_cmd(["zenity", "--file-selection", "--multiple", "--separator=\n", filt], timeout=120)
        if rc == 0 and out:
            paths = [ln.strip() for ln in out.splitlines() if ln.strip()]
        elif rc != 0:
            emit({"ok": False, "cancelled": True})
            return
    else:
        emit({"ok": False, "code": "no_picker", "error": _i18n_tr("set_err_no_picker", "kdialog or zenity not found — enter the path manually")})
        return

    imported: list[str] = []
    errors: list[str] = []
    for raw_p in paths:
        ok, dst_p, err = copy_media_to_dir(Path(raw_p).expanduser(), kind)
        if ok:
            imported.append(dst_p)
        else:
            errors.append(err)
    emit({"ok": len(imported) > 0, "imported": imported, "errors": errors, "kind": kind})


def cmd_import_wall_path(kind: str, raw_path: str) -> None:
    if kind not in ("img", "vid"):
        emit({"ok": False, "error": "invalid kind"})
        return
    ok, dst_p, err = copy_media_to_dir(Path(raw_path).expanduser(), kind)
    if ok:
        emit({"ok": True, "imported": [dst_p], "kind": kind})
    else:
        emit({"ok": False, "error": err})


def cmd_apply_wall(raw_path: str) -> None:
    p = Path(raw_path).expanduser()
    if not p.is_file():
        emit({"ok": False, "error": _i18n_tr("set_err_file_not_found", "File not found")})
        return
    canvas_wp = HOME / ".cache" / "qs_canvas_wp"
    canvas_wp.unlink(missing_ok=True)
    env = os.environ.copy()
    env["WP"] = str(p)
    res = subprocess.run(
        [str(Path.home() / ".local/bin/sonara-wallpaper"), str(p)],
        env=env, capture_output=True, text=True, timeout=15, check=False,
    )
    emit({"ok": res.returncode == 0, "path": str(p), "colors": read_colors(), "error": res.stderr.strip()})


def parse_wpctl_vol(target: str) -> tuple[int, bool]:
    rc, out, _ = run_cmd(["wpctl", "get-volume", target], timeout=2)
    if rc != 0 or not out:
        return 0, False
    muted = "[MUTED]" in out
    m = re.search(r"([0-9]+(?:\.[0-9]+)?)", out)
    pct = round(float(m.group(1)) * 100) if m else 0
    return max(0, min(150, pct)), muted


def read_audio_devices() -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    sinks: list[dict[str, Any]] = []
    sources: list[dict[str, Any]] = []
    if not shutil.which("pactl"):
        return sinks, sources
    _, def_sink, _ = run_cmd(["pactl", "get-default-sink"], timeout=2)
    _, def_src, _ = run_cmd(["pactl", "get-default-source"], timeout=2)

    rc1, out1, _ = run_cmd(["pactl", "-f", "json", "list", "sinks"], timeout=2.5)
    if rc1 == 0 and out1:
        try:
            for s in json.loads(out1):
                name = s.get("name", "")
                desc = s.get("description") or name
                sinks.append({"name": name, "desc": desc, "default": name == def_sink})
        except Exception:
            pass

    rc2, out2, _ = run_cmd(["pactl", "-f", "json", "list", "sources"], timeout=2.5)
    if rc2 == 0 and out2:
        try:
            for s in json.loads(out2):
                name = s.get("name", "")
                if name.endswith(".monitor"):
                    continue
                desc = s.get("description") or name
                sources.append({"name": name, "desc": desc, "default": name == def_src})
        except Exception:
            pass
    return sinks, sources


def read_backlight() -> dict[str, Any]:
    rc, out, _ = run_cmd(["brightnessctl", "-m"], timeout=2)
    if rc == 0 and out:
        first = out.splitlines()[0].split(",")
        if len(first) >= 5:
            pct_s = first[3].rstrip("%")
            try:
                return {"hasBacklight": True, "pct": int(pct_s), "device": first[0]}
            except ValueError:
                pass
    return {"hasBacklight": False, "pct": 100, "device": ""}


def read_battery() -> dict[str, Any]:
    ps = Path("/sys/class/power_supply")
    if ps.is_dir():
        for entry in sorted(ps.iterdir()):
            if entry.name.startswith("BAT"):
                try:
                    pct = int((entry / "capacity").read_text(encoding="utf-8").strip())
                    st = (entry / "status").read_text(encoding="utf-8").strip()
                    return {"hasBattery": True, "pct": pct, "status": st}
                except Exception:
                    pass
    return {"hasBattery": False, "pct": 100, "status": "AC"}


def read_power_profile() -> str:
    rc, out, _ = run_cmd(["powerprofilesctl", "get"], timeout=2)
    if rc == 0 and out in ("power-saver", "balanced", "performance"):
        return out
    return "balanced"


def read_monitors() -> list[dict[str, Any]]:
    rc, out, _ = run_cmd(["hyprctl", "monitors", "-j"], timeout=2)
    res: list[dict[str, Any]] = []
    if rc == 0 and out:
        try:
            for m in json.loads(out):
                res.append({
                    "name": m.get("name", ""),
                    "desc": m.get("description", ""),
                    "width": m.get("width", 0),
                    "height": m.get("height", 0),
                    "refreshRate": round(float(m.get("refreshRate", 0)), 1),
                    "scale": m.get("scale", 1.0),
                    "focused": bool(m.get("focused", False)),
                })
        except Exception:
            pass
    return res


def cmd_devices() -> None:
    vol_pct, vol_muted = parse_wpctl_vol("@DEFAULT_AUDIO_SINK@")
    mic_pct, mic_muted = parse_wpctl_vol("@DEFAULT_AUDIO_SOURCE@")
    sinks, sources = read_audio_devices()
    emit({
        "ok": True,
        "volPct": vol_pct,
        "volMuted": vol_muted,
        "micPct": mic_pct,
        "micMuted": mic_muted,
        "sinks": sinks,
        "sources": sources,
        "backlight": read_backlight(),
        "battery": read_battery(),
        "powerProfile": read_power_profile(),
        "powerPrefs": {
            k: bool(read_state().get(k, True))
            for k in ("powerAdaptiveHz", "powerVrr", "powerEcoEffects", "powerEcoPauseMedia")
        },
        "monitors": read_monitors(),
        "input": read_input_cfg(),
    })


def cmd_set_vol(kind: str, val_s: str) -> None:
    target = "@DEFAULT_AUDIO_SOURCE@" if kind == "source" else "@DEFAULT_AUDIO_SINK@"
    try:
        pct = max(0, min(100, int(round(float(val_s)))))
    except ValueError:
        emit({"ok": False, "error": "bad value"})
        return
    rc, _, err = run_cmd(["wpctl", "set-volume", "-l", "1.0", target, f"{pct}%"], timeout=2)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "pct": pct, "error": err})


def cmd_toggle_mute(kind: str) -> None:
    target = "@DEFAULT_AUDIO_SOURCE@" if kind == "source" else "@DEFAULT_AUDIO_SINK@"
    rc, _, err = run_cmd(["wpctl", "set-mute", target, "toggle"], timeout=2)
    pct, muted = parse_wpctl_vol(target)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "pct": pct, "muted": muted, "error": err})


def cmd_set_default_audio(kind: str, name: str) -> None:
    sub = "set-default-source" if kind == "source" else "set-default-sink"
    rc, _, err = run_cmd(["pactl", sub, name], timeout=2)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "error": err})


def cmd_set_brightness(val_s: str) -> None:
    try:
        pct = max(5, min(100, int(round(float(val_s)))))
    except ValueError:
        emit({"ok": False, "error": "bad value"})
        return
    rc, _, err = run_cmd(["brightnessctl", "-q", "s", f"{pct}%"], timeout=2)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "pct": pct, "error": err})


def cmd_set_power(mode: str) -> None:
    if mode not in ("power-saver", "balanced", "performance"):
        emit({"ok": False, "error": "invalid mode"})
        return
    power_script = HOME / ".config" / "hypr" / "scripts" / "sonara-power.py"
    if power_script.is_file():
        rc, out, err = run_cmd(["python3", str(power_script), mode, "--json"], timeout=6)
        notify_bridge("refresh_fast")
        emit({"ok": rc == 0, "mode": mode, "error": err})
        return
    rc, _, err = run_cmd(["sudo", "-n", "/usr/local/bin/set-power-mode", mode], timeout=4)
    if rc != 0:
        rc, _, err = run_cmd(["powerprofilesctl", "set", mode], timeout=4)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "mode": mode, "error": err})


def is_secret_env_name(name: str) -> bool:
    if name in NON_SECRET_KEYS:
        return False
    return any(h in name for h in SECRET_HINTS)


def parse_env_lines() -> list[str]:
    if not NITRA_ENV_FILE.is_file():
        return []
    return NITRA_ENV_FILE.read_text(encoding="utf-8", errors="ignore").splitlines()


def strip_quotes(val: str) -> str:
    val = val.strip()
    if len(val) >= 2 and val[0] == val[-1] and val[0] in ('"', "'"):
        return val[1:-1]
    return val


def cmd_env_list() -> None:
    entries: list[dict[str, Any]] = []
    for raw in parse_env_lines():
        s = raw.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        k = k.strip()
        if not ENV_NAME_RE.match(k):
            continue
        val = strip_quotes(v)
        secret = is_secret_env_name(k)
        item: dict[str, Any] = {
            "name": k,
            "isSecret": secret,
            "length": len(val),
        }
        if not secret:
            item["value"] = val
        entries.append(item)
    emit({"ok": True, "path": str(NITRA_ENV_FILE), "exists": NITRA_ENV_FILE.is_file(), "items": entries})


def format_env_value(val: str) -> str:
    if any(ch in val for ch in (" ", "\t", "#", '"', "'")):
        escaped = val.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'
    return val


def cmd_env_set_stdin() -> None:
    try:
        payload = json.loads(sys.stdin.readline())
        name = str(payload.get("name") or "").strip().upper()
        value = str(payload.get("value") if payload.get("value") is not None else "")
    except Exception as e:
        emit({"ok": False, "error": _i18n_tr("set_err_bad_input", "Invalid input: {err}", err=e)})
        return
    if not ENV_NAME_RE.match(name):
        emit({"ok": False, "error": _i18n_tr("set_err_env_name", "Name must use A-Z, 0-9, _ (e.g. GROQ_API_KEY)")})
        return
    if "\n" in value or "\r" in value:
        emit({"ok": False, "error": _i18n_tr("set_err_env_newline", "Value must not contain line breaks")})
        return

    lines = parse_env_lines()
    new_line = f"{name}={format_env_value(value)}"
    updated = False
    out_lines: list[str] = []
    for ln in lines:
        s = ln.strip()
        if s and not s.startswith("#") and "=" in s:
            k = s.split("=", 1)[0].strip()
            if k == name:
                out_lines.append(new_line)
                updated = True
                continue
        out_lines.append(ln)
    if not updated:
        out_lines.append(new_line)

    atomic_write_text(NITRA_ENV_FILE, "\n".join(out_lines).rstrip() + "\n", mode=0o600)
    emit({"ok": True, "name": name, "updated": updated})


def cmd_env_del(raw_name: str) -> None:
    name = raw_name.strip().upper()
    if not ENV_NAME_RE.match(name):
        emit({"ok": False, "error": _i18n_tr("set_err_env_bad_var", "Invalid variable name")})
        return
    if not NITRA_ENV_FILE.is_file():
        emit({"ok": False, "error": _i18n_tr("set_err_env_missing", ".env has not been created yet")})
        return
    lines = parse_env_lines()
    out_lines: list[str] = []
    removed = False
    for ln in lines:
        s = ln.strip()
        if s and not s.startswith("#") and "=" in s:
            k = s.split("=", 1)[0].strip()
            if k == name:
                removed = True
                continue
        out_lines.append(ln)
    atomic_write_text(NITRA_ENV_FILE, ("\n".join(out_lines).rstrip() + "\n") if out_lines else "", mode=0o600)
    emit({"ok": True, "removed": removed, "name": name})


def cmd_ai_mode_set() -> None:
    try:
        patch = json.loads(sys.stdin.readline())
        if not isinstance(patch, dict):
            raise ValueError("must be dict")
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return
    cur = read_ai_mode()
    cur.update(patch)
    if cur.get("mode") not in ("normal", "cloud_only", "private", "offline"):
        cur["mode"] = "normal"
    atomic_write_text(AI_MODE_FILE, json.dumps(cur, ensure_ascii=False, indent=2) + "\n")
    emit({"ok": True, "aiMode": cur})


def cmd_ollama_status() -> None:
    url = str(read_ai_mode().get("ollamaUrl") or DEFAULT_OLLAMA_URL).rstrip("/")
    installed = shutil.which("ollama") is not None
    running = False
    models: list[dict[str, Any]] = []
    err = ""
    try:
        req = urllib.request.Request(f"{url}/api/tags")
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
            running = True
            for m in data.get("models", []):
                size_gb = round(float(m.get("size", 0)) / (1024 ** 3), 2)
                fam = (m.get("details") or {}).get("family", "")
                quant = (m.get("details") or {}).get("quantization_level", "")
                models.append({
                    "name": m.get("name", ""),
                    "sizeGb": size_gb,
                    "family": fam,
                    "quant": quant,
                })
    except Exception as e:
        err = str(e)
    emit({
        "ok": True,
        "installed": installed,
        "running": running,
        "url": url,
        "models": models,
        "error": err,
        "nitraState": read_nitra_state(),
    })


def cmd_ollama_pull(model: str) -> None:
    model = model.strip()
    if not model or not re.match(r"^[a-zA-Z0-9._:/-]+$", model):
        emit({"ok": False, "done": True, "error": _i18n_tr("set_err_bad_model", "Invalid model name")})
        return
    url = str(read_ai_mode().get("ollamaUrl") or DEFAULT_OLLAMA_URL).rstrip("/")
    body = json.dumps({"name": model, "stream": True}).encode("utf-8")
    req = urllib.request.Request(f"{url}/api/pull", data=body, headers={"Content-Type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            for raw in resp:
                if not raw.strip():
                    continue
                try:
                    d = json.loads(raw.decode("utf-8", errors="ignore"))
                    total = float(d.get("total") or 0)
                    completed = float(d.get("completed") or 0)
                    pct = round(completed / total * 100) if total > 0 else -1
                    status = str(d.get("status") or "")
                    if "error" in d:
                        emit({"ok": False, "done": True, "error": str(d["error"])})
                        return
                    emit({"ok": True, "done": status == "success", "status": status, "pct": pct})
                except Exception:
                    pass
        emit({"ok": True, "done": True, "status": "success", "pct": 100})
    except Exception as e:
        emit({"ok": False, "done": True, "error": str(e)})


def cmd_ollama_rm(model: str) -> None:
    model = model.strip()
    url = str(read_ai_mode().get("ollamaUrl") or DEFAULT_OLLAMA_URL).rstrip("/")
    body = json.dumps({"name": model}).encode("utf-8")
    req = urllib.request.Request(f"{url}/api/delete", data=body, headers={"Content-Type": "application/json"}, method="DELETE")
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            emit({"ok": resp.status < 300, "model": model})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_set_workshop_url(raw_url: str) -> None:
    u = raw_url.strip()
    if not u:
        if SOURCE_CFG_FILE.is_file():
            SOURCE_CFG_FILE.unlink()
        emit({"ok": True, "indexUrl": DEFAULT_WORKSHOP_URL})
        return
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme not in ("https", "file"):
        emit({"ok": False, "error": _i18n_tr("set_err_bad_url_scheme", "Only https:// and file:// URLs are supported")})
        return
    atomic_write_text(SOURCE_CFG_FILE, json.dumps({"indexUrl": u}, ensure_ascii=False, indent=2) + "\n")
    emit({"ok": True, "indexUrl": u})



def cmd_memory_stats() -> None:
    import sqlite3
    db_path = HOME / ".local" / "share" / "nitra" / "memory.db"
    stats = {
        "local": {"facts": 0, "messages": 0, "events": 0, "game": 0},
        "shared": {"facts": 0, "messages": 0, "events": 0, "game": 0},
    }
    size_kb = 0
    if db_path.is_file():
        size_kb = round(db_path.stat().st_size / 1024.0, 1)
        try:
            conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=1.5)
            cur = conn.cursor()
            for key, tbl in (("facts", "facts"), ("messages", "messages"), ("events", "events"), ("game", "game_memory")):
                try:
                    cur.execute(f"SELECT COALESCE(scope, 'shared'), COUNT(*) FROM {tbl} GROUP BY COALESCE(scope, 'shared')")
                    for sc, cnt in cur.fetchall():
                        bucket = "local" if sc == "local" else "shared"
                        stats[bucket][key] += int(cnt)
                except Exception:
                    try:
                        cur.execute(f"SELECT COUNT(*) FROM {tbl}")
                        row = cur.fetchone()
                        if row:
                            stats["shared"][key] += int(row[0])
                    except Exception:
                        pass
            conn.close()
        except Exception as e:
            emit({"ok": False, "error": str(e), "stats": stats, "sizeKb": size_kb})
            return
    emit({"ok": True, "exists": db_path.is_file(), "sizeKb": size_kb, "stats": stats})


def cmd_memory_clear(scope: str, target: str = "all") -> None:
    import socket
    import sqlite3
    if scope not in ("local", "shared"):
        emit({"ok": False, "error": "invalid scope"})
        return
    if target not in ("facts", "messages", "events", "game", "all"):
        emit({"ok": False, "error": "invalid target"})
        return

    sock_path = Path("/tmp/nitra.sock")
    if sock_path.exists():
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(2.0)
            s.connect(str(sock_path))
            s.sendall(f"/clear_memory {scope} {target}".encode("utf-8"))
            s.shutdown(socket.SHUT_WR)
            s.recv(64)
            s.close()
            notify_bridge("refresh_drawer")
            emit({"ok": True, "via": "daemon", "scope": scope, "target": target})
            return
        except Exception:
            pass

    db_path = HOME / ".local" / "share" / "nitra" / "memory.db"
    removed = 0
    if db_path.is_file():
        try:
            conn = sqlite3.connect(str(db_path), timeout=2.0)
            cur = conn.cursor()
            tables = {
                "facts": ["facts"],
                "messages": ["messages"],
                "events": ["events"],
                "game": ["game_memory"],
                "all": ["facts", "messages", "events", "game_memory"],
            }[target]
            for tbl in tables:
                cur.execute(f"DELETE FROM {tbl} WHERE COALESCE(scope, 'shared') = ?", (scope,))
                removed += max(0, cur.rowcount)
            conn.commit()
            conn.close()
        except Exception as e:
            emit({"ok": False, "error": str(e)})
            return
    notify_bridge("refresh_drawer")
    emit({"ok": True, "via": "sqlite", "scope": scope, "target": target, "removed": removed})


INPUT_CFG_FILE = CFG_SONARA / "input.json"
INPUT_LUA_FILE = HOME / ".config" / "hypr" / "input_override.lua"
BUILTIN_PROFILES = {"cyber-hud", "quad-frame", "flux-dial", "chroma-stack"}


def read_input_cfg() -> dict[str, Any]:
    cfg: dict[str, Any] = {
        "kbLayout": "us,ua,ru",
        "kbOptions": "grp:alt_shift_toggle",
        "sensitivity": 0.0,
        "naturalScroll": True,
        "followMouse": 1,
    }
    if INPUT_CFG_FILE.is_file():
        try:
            raw = json.loads(INPUT_CFG_FILE.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                cfg.update(raw)
        except Exception:
            pass
    return cfg


def write_input_lua(cfg: dict[str, Any]) -> None:
    def lstr(v: str) -> str:
        return '"' + str(v).replace("\\", "\\\\").replace('"', '\\"') + '"'
    sens = max(-1.0, min(1.0, float(cfg.get("sensitivity", 0.0) or 0.0)))
    nat = bool(cfg.get("naturalScroll", True))
    fm = 1 if int(cfg.get("followMouse", 1) or 0) else 0
    body = (
        "-- Auto-generated by settings_tool.py\n"
        "return {\n"
        f"  kb_layout = {lstr(cfg.get('kbLayout', 'us,ua,ru'))},\n"
        f"  kb_options = {lstr(cfg.get('kbOptions', 'grp:alt_shift_toggle'))},\n"
        f"  sensitivity = {sens:.2f},\n"
        f"  natural_scroll = {'true' if nat else 'false'},\n"
        f"  follow_mouse = {fm},\n"
        "}\n"
    )
    atomic_write_text(INPUT_LUA_FILE, body)


def cmd_input_set(raw_patch: str = "") -> None:
    try:
        src = raw_patch.strip() if raw_patch.strip() else sys.stdin.readline()
        patch = json.loads(src)
        if not isinstance(patch, dict):
            raise ValueError("patch must be object")
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return
    cfg = read_input_cfg()
    if "kbLayout" in patch:
        lay = re.sub(r"[^a-zA-Z0-9,_-]", "", str(patch["kbLayout"])).strip(",")
        if lay:
            cfg["kbLayout"] = lay
    if "kbOptions" in patch:
        opt = re.sub(r"[^a-zA-Z0-9,:_-]", "", str(patch["kbOptions"])).strip(",")
        cfg["kbOptions"] = opt
    if "sensitivity" in patch:
        try:
            cfg["sensitivity"] = round(max(-1.0, min(1.0, float(patch["sensitivity"]))), 2)
        except Exception:
            pass
    if "naturalScroll" in patch:
        cfg["naturalScroll"] = bool(patch["naturalScroll"])
    if "followMouse" in patch:
        cfg["followMouse"] = 1 if int(patch["followMouse"]) else 0

    atomic_write_text(INPUT_CFG_FILE, json.dumps(cfg, ensure_ascii=False, indent=2) + "\n")
    write_input_lua(cfg)
    rc, _, err = run_cmd(["hyprctl", "reload"], timeout=4)
    notify_bridge("refresh_fast")
    emit({"ok": rc == 0, "input": cfg, "error": err})


def cmd_profiles_list() -> None:
    st = read_state()
    active_name = detect_active_profile(st)
    items: list[dict[str, Any]] = []
    if PROFILES_DIR.is_dir():
        for entry in sorted(PROFILES_DIR.iterdir(), key=lambda p: p.name.lower()):
            if entry.name.startswith(".") or entry.name == "active" or not entry.is_dir():
                continue
            if not ((entry / "Profile.qml").is_file() or (entry / "shell.qml").is_file()):
                continue
            qml_cnt = sum(1 for f in entry.rglob("*.qml") if f.is_file())
            items.append({
                "name": entry.name,
                "active": entry.name == active_name,
                "builtin": entry.name in BUILTIN_PROFILES,
                "thumb": find_theme_thumb(entry.name),
                "qmlCount": qml_cnt,
            })
    emit({"ok": True, "activeProfile": active_name, "items": items})


def cmd_profile_apply(name: str) -> None:
    clean = name.strip()
    if not clean or "/" in clean or clean in (".", "..", "active"):
        emit({"ok": False, "error": _i18n_tr("set_err_bad_profile", "Invalid profile name")})
        return
    if not (PROFILES_DIR / clean / "Profile.qml").is_file():
        emit({"ok": False, "error": _i18n_tr("set_err_profile_not_found", "Profile '{name}' not found", name=clean)})
        return
    env = os.environ.copy()
    env["QS_NEXT_THEME"] = clean
    subprocess.Popen(
        ["setsid", "-f", str(Path.home() / ".local/bin/sonara-theme"), clean],
        env=env,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    emit({"ok": True, "name": clean})


def cmd_profile_capture(name: str = "") -> None:
    import time
    st = read_state()
    target = name.strip() or detect_active_profile(st)
    if not target or "/" in target or target in (".", "..", "active"):
        emit({"ok": False, "error": _i18n_tr("set_err_bad_profile", "Invalid profile name")})
        return
    if not shutil.which("grim"):
        emit({"ok": False, "error": _i18n_tr("set_err_no_grim", "grim not found for capturing preview")})
        return
    THEMES_ICON_DIR.mkdir(parents=True, exist_ok=True)
    out_png = THEMES_ICON_DIR / f"{target}.png"
    raw_tmp = Path(tempfile.gettempdir()) / f"sonara_prof_cap_{os.getpid()}.png"
    time.sleep(0.28)
    rc, _, err = run_cmd(["grim", str(raw_tmp)], timeout=5)
    if rc != 0 or not raw_tmp.is_file():
        raw_tmp.unlink(missing_ok=True)
        emit({"ok": False, "error": err or _i18n_tr("set_err_screenshot_fail", "Failed to capture screenshot")})
        return
    # Сжимаем миниатюру для быстрого рендера в UI, если есть ffmpeg или magick
    resized = False
    if shutil.which("ffmpeg"):
        r2, _, _ = run_cmd(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", str(raw_tmp), "-vf", "scale=640:-1", str(out_png)],
            timeout=6,
        )
        resized = (r2 == 0 and out_png.is_file())
    elif shutil.which("magick"):
        r2, _, _ = run_cmd(["magick", str(raw_tmp), "-resize", "640x", str(out_png)], timeout=6)
        resized = (r2 == 0 and out_png.is_file())
    if not resized:
        shutil.copy2(raw_tmp, out_png)
    raw_tmp.unlink(missing_ok=True)
    notify_bridge("refresh_themes")
    emit({"ok": True, "name": target, "thumb": str(out_png)})


def _install_profile_from_dir(src_dir: Path, forced_name: str = "") -> tuple[bool, str]:
    # Ищем Profile.qml (в корне или на 1 уровень глубже, как часто бывает в zip)
    root_dir = src_dir
    if not (root_dir / "Profile.qml").is_file():
        cands = [d for d in src_dir.iterdir() if d.is_dir() and (d / "Profile.qml").is_file()]
        if len(cands) == 1:
            root_dir = cands[0]
        else:
            return False, "Внутри не найден Profile.qml"
    raw_name = forced_name or root_dir.name
    safe_name = re.sub(r"[^a-zA-Z0-9_-]", "-", raw_name.strip().lower()).strip("-")
    if not safe_name or safe_name in ("active", "core"):
        return False, f"Недопустимое имя профиля: {raw_name}"
    if safe_name in BUILTIN_PROFILES:
        return False, f"Нельзя перезаписать встроенный профиль '{safe_name}'"
    dst = PROFILES_DIR / safe_name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(root_dir, dst)
    # Если внутри лежит preview.png/jpg/webp — сразу кладём в ThemesIcons
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        pv = dst / f"preview{ext}"
        if pv.is_file():
            THEMES_ICON_DIR.mkdir(parents=True, exist_ok=True)
            shutil.copy2(pv, THEMES_ICON_DIR / f"{safe_name}{ext}")
            break
    notify_bridge("refresh_themes")
    return True, safe_name


def cmd_profile_import(raw_path: str) -> None:
    import tarfile
    import zipfile
    p = Path(raw_path).expanduser().resolve()
    if not p.exists():
        emit({"ok": False, "error": _i18n_tr("set_err_path_not_found", "Path not found: {path}", path=p)})
        return
    if p.is_dir():
        ok, res = _install_profile_from_dir(p)
        emit({"ok": ok, "name": res if ok else "", "error": "" if ok else res})
        return
    with tempfile.TemporaryDirectory(prefix="sonara_prof_") as td:
        td_path = Path(td)
        try:
            if zipfile.is_zipfile(p):
                with zipfile.ZipFile(p, "r") as zf:
                    for zi in zf.infolist():
                        target = (td_path / zi.filename).resolve()
                        if not str(target).startswith(str(td_path.resolve())):
                            raise ValueError("Небезопасный путь в архиве")
                    zf.extractall(td_path)
            elif tarfile.is_tarfile(p):
                with tarfile.open(p, "r:*") as tf:
                    for mi in tf.getmembers():
                        target = (td_path / mi.name).resolve()
                        if not str(target).startswith(str(td_path.resolve())):
                            raise ValueError("Небезопасный путь в архиве")
                    tf.extractall(td_path)
            else:
                emit({"ok": False, "error": _i18n_tr("set_err_archive_fmt", "Only folders, .zip and .tar.gz are supported")})
                return
        except Exception as e:
            emit({"ok": False, "error": str(e)})
            return
        stem = p.name
        for suf in (".tar.gz", ".tgz", ".tar.xz", ".tar.zst", ".zip"):
            if stem.lower().endswith(suf):
                stem = stem[: -len(suf)]
                break
        ok, res = _install_profile_from_dir(td_path, stem)
        emit({"ok": ok, "name": res if ok else "", "error": "" if ok else res})


def cmd_profile_import_dialog() -> None:
    picked = ""
    if shutil.which("kdialog"):
        rc, out, _ = run_cmd(
            ["kdialog", "--getopenfilename", str(HOME), "Профиль Sonara (*.zip *.tar.gz *.tgz)"],
            timeout=120,
        )
        if rc == 0 and out:
            picked = out.splitlines()[0].strip()
        else:
            emit({"ok": False, "cancelled": True})
            return
    elif shutil.which("zenity"):
        rc, out, _ = run_cmd(
            ["zenity", "--file-selection", "--file-filter=Профиль Sonara | *.zip *.tar.gz *.tgz"],
            timeout=120,
        )
        if rc == 0 and out:
            picked = out.splitlines()[0].strip()
        else:
            emit({"ok": False, "cancelled": True})
            return
    else:
        emit({"ok": False, "error": _i18n_tr("set_err_no_dialog", "kdialog or zenity not found")})
        return
    cmd_profile_import(picked)


def cmd_profile_remove(name: str) -> None:
    clean = name.strip()
    if not clean or "/" in clean or clean in (".", "..", "active"):
        emit({"ok": False, "error": _i18n_tr("set_err_bad_profile", "Invalid profile name")})
        return
    if clean in BUILTIN_PROFILES:
        emit({"ok": False, "error": "Встроенный профиль удалить нельзя"})
        return
    active = detect_active_profile(read_state())
    if clean == active:
        emit({"ok": False, "error": "Сначала переключись на другой профиль"})
        return
    target = PROFILES_DIR / clean
    if not target.is_dir():
        emit({"ok": False, "error": "Профиль не найден"})
        return
    shutil.rmtree(target)
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        (THEMES_ICON_DIR / f"{clean}{ext}").unlink(missing_ok=True)
    notify_bridge("refresh_themes")
    emit({"ok": True, "name": clean})

def read_color_scheme() -> dict[str, Any]:
    cfg: dict[str, Any] = {
        "source": "wallpaper",
        "hex": "#d0bcfe",
        "preset": "",
        "scheme": "scheme-tonal-spot",
        "mode": "dark",
    }
    if COLOR_SCHEME_FILE.is_file():
        try:
            raw = json.loads(COLOR_SCHEME_FILE.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                cfg.update(raw)
        except Exception:
            pass
    return cfg


def reload_theme_apps() -> None:
    for fp in (
        HOME / ".config/qt6ct/qt6ct.conf",
        HOME / ".config/kdeglobals",
        HOME / ".local/share/color-schemes/MatugenCyberpunk.colors",
    ):
        try:
            if fp.exists():
                fp.touch()
        except Exception:
            pass
    run_cmd(["gdbus", "emit", "--session", "--object-path", "/KGlobalSettings", "--signal", "org.kde.KGlobalSettings.notifyChange", "0", "0"], timeout=2)
    run_cmd(["gdbus", "emit", "--session", "--object-path", "/KIconLoader", "--signal", "org.kde.KIconLoader.iconChanged", "0", "0"], timeout=2)
    run_cmd(["hyprctl", "reload"], timeout=3)
    run_cmd(["makoctl", "reload"], timeout=2)
    prof = detect_active_profile(read_state())
    for p in ("quad-frame", "flux-dial", "chroma-stack"):
        run_cmd(["makoctl", "mode", "-r", p], timeout=1)
    if prof in ("quad-frame", "flux-dial", "chroma-stack"):
        run_cmd(["makoctl", "mode", "-a", prof], timeout=1)
    notify_bridge("refresh_fast")


def run_matugen(base_args: list[str], mode_val: str, scheme_val: str) -> tuple[int, str]:
    if not shutil.which("matugen"):
        return 127, "matugen не установлен"
    args = ["matugen", *base_args, "-m", mode_val]
    if scheme_val:
        rc, _, err = run_cmd([*args, "-t", scheme_val], timeout=14)
        if rc == 0:
            return 0, ""
    rc, _, err = run_cmd(args, timeout=14)
    return rc, err


def find_canvas_color_source(cid: str) -> tuple[str, str]:
    pkg_dir = CANVAS_DIR / cid
    manifest_p = pkg_dir / "manifest.json"
    prev_rel = ""
    if manifest_p.is_file():
        try:
            m = json.loads(manifest_p.read_text(encoding="utf-8"))
            if isinstance(m, dict):
                acc = str(m.get("accent") or "").strip()
                if re.match(r"^#?[0-9a-fA-F]{6}$", acc):
                    return "hex", (acc if acc.startswith("#") else "#" + acc).lower()
                if isinstance(m.get("preview"), str):
                    prev_rel = m["preview"]
        except Exception:
            pass
    cands = []
    if prev_rel:
        cands.append(pkg_dir / prev_rel)
    for ext in (".png", ".jpg", ".jpeg", ".webp"):
        cands.append(pkg_dir / ("preview" + ext))
        cands.append(HOME / "Pictures/CanvasPreviews" / (cid + ext))
    for c in cands:
        if c.is_file():
            return "image", str(c)
    return "", ""


def cmd_color_apply(raw_arg: str = "") -> None:
    try:
        src_txt = raw_arg.strip() if raw_arg.strip() else sys.stdin.readline()
        payload = json.loads(src_txt) if src_txt.strip() else {}
        if not isinstance(payload, dict):
            raise ValueError("payload must be object")
    except Exception as e:
        emit({"ok": False, "error": str(e)})
        return

    cur = read_color_scheme()
    source = str(payload.get("source") or cur.get("source") or "custom").strip()
    mode_val = str(payload.get("mode") or cur.get("mode") or "dark").strip()
    if mode_val not in ("dark", "light"):
        mode_val = "dark"
    scheme_val = str(payload.get("scheme") or cur.get("scheme") or "scheme-tonal-spot").strip()
    valid_schemes = {
        "scheme-tonal-spot", "scheme-vibrant", "scheme-expressive",
        "scheme-fidelity", "scheme-monochrome", "scheme-rainbow",
    }
    if scheme_val not in valid_schemes:
        scheme_val = "scheme-tonal-spot"

    rc = 1
    err = ""
    chosen_hex = str(cur.get("hex") or "#d0bcfe")
    chosen_preset = ""

    if source == "preset":
        pid = str(payload.get("preset") or "").strip()
        pr = next((p for p in COLOR_PRESETS if p["id"] == pid), None)
        if not pr:
            emit({"ok": False, "error": "Пресет не найден"})
            return
        chosen_preset = pr["id"]
        chosen_hex = pr["hex"]
        scheme_val = str(payload.get("scheme") or pr["scheme"])
        rc, err = run_matugen(["color", "hex", chosen_hex], mode_val, scheme_val)

    elif source == "custom":
        raw_h = str(payload.get("hex") or chosen_hex).strip()
        if not re.match(r"^#?[0-9a-fA-F]{6}$", raw_h):
            emit({"ok": False, "error": "Неверный HEX (формат #RRGGBB)"})
            return
        chosen_hex = (raw_h if raw_h.startswith("#") else "#" + raw_h).lower()
        rc, err = run_matugen(["color", "hex", chosen_hex], mode_val, scheme_val)

    elif source == "canvas":
        cid = str(payload.get("canvasId") or "").strip()
        if not cid:
            st_f = HOME / ".cache/qs_canvas_wp"
            if st_f.is_file():
                cid = st_f.read_text(encoding="utf-8", errors="ignore").strip()
        if not cid:
            emit({"ok": False, "error": "Нет активного канваса"})
            return
        kind, val = find_canvas_color_source(cid)
        if kind == "hex":
            chosen_hex = val
            rc, err = run_matugen(["color", "hex", val], mode_val, scheme_val)
        elif kind == "image":
            rc, err = run_matugen(["image", val], mode_val, scheme_val)
        else:
            emit({"ok": False, "error": f"У канваса {cid} нет превью или accent"})
            return

    elif source == "wallpaper":
        wp_kind, wp_path = read_current_wp()
        img_src = ""
        if wp_kind == "vid" and wp_path and Path(wp_path).is_file():
            frame = Path("/tmp/qs_wall_frames") / (Path(wp_path).stem + ".jpg")
            if not frame.is_file() and shutil.which("ffmpeg"):
                frame.parent.mkdir(parents=True, exist_ok=True)
                run_cmd(["ffmpeg", "-y", "-loglevel", "error", "-ss", "00:00:01", "-i", wp_path, "-frames:v", "1", "-q:v", "2", str(frame)], timeout=6)
            if frame.is_file():
                img_src = str(frame)
        elif wp_path and Path(wp_path).is_file():
            img_src = wp_path
        if not img_src:
            emit({"ok": False, "error": "Сначала выбери статичные или видео-обои"})
            return
        rc, err = run_matugen(["image", img_src], mode_val, scheme_val)
    else:
        emit({"ok": False, "error": f"Неизвестный источник: {source}"})
        return

    if rc != 0:
        emit({"ok": False, "error": err or "matugen завершился с ошибкой"})
        return

    reload_theme_apps()
    cols = read_colors()
    if source in ("wallpaper", "canvas") and cols.get("accent"):
        chosen_hex = cols["accent"]
    new_cfg = {
        "source": source,
        "hex": chosen_hex,
        "preset": chosen_preset,
        "scheme": scheme_val,
        "mode": mode_val,
    }
    atomic_write_text(COLOR_SCHEME_FILE, json.dumps(new_cfg, ensure_ascii=False, indent=2) + chr(10))
    emit({"ok": True, "colors": cols, "colorScheme": new_cfg})


def main() -> int:
    if len(sys.argv) < 2:
        cmd_bootstrap()
        return 0
    cmd = sys.argv[1]
    if cmd == "bootstrap":
        cmd_bootstrap()
    elif cmd == "ai-identity":
        emit(resolve_ai_identity())
    elif cmd == "set-state" and len(sys.argv) >= 3:
        cmd_set_state(sys.argv[2])
    elif cmd == "walls":
        cmd_walls()
    elif cmd == "import-wall" and len(sys.argv) >= 3:
        cmd_import_wall_dialog(sys.argv[2])
    elif cmd == "import-wall-path" and len(sys.argv) >= 4:
        cmd_import_wall_path(sys.argv[2], " ".join(sys.argv[3:]))
    elif cmd == "apply-wall" and len(sys.argv) >= 3:
        cmd_apply_wall(" ".join(sys.argv[2:]))
    elif cmd == "devices":
        cmd_devices()
    elif cmd == "set-vol" and len(sys.argv) >= 4:
        cmd_set_vol(sys.argv[2], sys.argv[3])
    elif cmd == "toggle-mute" and len(sys.argv) >= 3:
        cmd_toggle_mute(sys.argv[2])
    elif cmd == "set-default-audio" and len(sys.argv) >= 4:
        cmd_set_default_audio(sys.argv[2], sys.argv[3])
    elif cmd == "set-brightness" and len(sys.argv) >= 3:
        cmd_set_brightness(sys.argv[2])
    elif cmd == "set-power" and len(sys.argv) >= 3:
        cmd_set_power(sys.argv[2])
    elif cmd == "env-list":
        cmd_env_list()
    elif cmd == "env-set":
        cmd_env_set_stdin()
    elif cmd == "env-del" and len(sys.argv) >= 3:
        cmd_env_del(sys.argv[2])
    elif cmd == "ai-mode-set":
        cmd_ai_mode_set()
    elif cmd == "ollama-status":
        cmd_ollama_status()
    elif cmd == "ollama-pull" and len(sys.argv) >= 3:
        cmd_ollama_pull(sys.argv[2])
    elif cmd == "ollama-rm" and len(sys.argv) >= 3:
        cmd_ollama_rm(sys.argv[2])
    elif cmd == "memory-stats":
        cmd_memory_stats()
    elif cmd == "memory-clear" and len(sys.argv) >= 3:
        cmd_memory_clear(sys.argv[2], sys.argv[3] if len(sys.argv) >= 4 else "all")
    elif cmd == "input-set":
        cmd_input_set(sys.argv[2] if len(sys.argv) >= 3 else "")
    elif cmd == "profiles-list":
        cmd_profiles_list()
    elif cmd == "profile-apply" and len(sys.argv) >= 3:
        cmd_profile_apply(sys.argv[2])
    elif cmd == "profile-capture":
        cmd_profile_capture(sys.argv[2] if len(sys.argv) >= 3 else "")
    elif cmd == "profile-import" and len(sys.argv) >= 3:
        cmd_profile_import(" ".join(sys.argv[2:]))
    elif cmd == "profile-import-dialog":
        cmd_profile_import_dialog()
    elif cmd == "profile-remove" and len(sys.argv) >= 3:
        cmd_profile_remove(sys.argv[2])
    elif cmd == "color-apply":
        cmd_color_apply(sys.argv[2] if len(sys.argv) >= 3 else "")
    elif cmd == "set-workshop-url":
        cmd_set_workshop_url(sys.argv[2] if len(sys.argv) >= 3 else "")
    else:
        emit({"ok": False, "error": f"unknown command: {cmd}"})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
