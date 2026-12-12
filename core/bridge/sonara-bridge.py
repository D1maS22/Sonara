#!/usr/bin/env python3
import asyncio
import ctypes
import glob
import json
import os
import re
import sqlite3
import struct
import subprocess
import sys
import time
from pathlib import Path

ENABLE_CORNER_GLUE = "--corner-glue" in sys.argv

HOME = Path.home()
WALL_DIR = Path(os.environ.get("SONARA_WALL_DIR", HOME / "Pictures" / "Wallpapers"))
DATA_DIR = HOME / ".local" / "share" / "sonara"
CACHE_DIR = HOME / ".cache" / "sonara"
DB_PATH = str(DATA_DIR / "memory.db")
PERSONA_JSON = str(DATA_DIR / "persona.json")
LOCALES_DIRS = (
    Path(os.environ["SONARA_LOCALE_DIR"]).expanduser() if os.environ.get("SONARA_LOCALE_DIR") else None,
    DATA_DIR / "locales",
    Path(__file__).resolve().parents[2] / "defaults" / "locales",
)
COLORS_CANDIDATES = (
    str(CACHE_DIR / "colors.scss"),
    str(HOME / ".config" / "quickshell" / "colors.scss"),
)
HUD_PATH = "/tmp/qs_hud"
UI_TRIGGER = "/tmp/sonara_ui_msg"
CMD_FILE = "/tmp/qs_bridge_cmd"
RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
DAEMON_SOCK = os.path.join(RUNTIME_DIR, "sonara.sock") if os.path.isdir(RUNTIME_DIR) else "/tmp/sonara.sock"

CORNER_NODE = 60
CORNER_TOL = 10

ICON_CACHE: dict[str, str] = {}
CURRENT_POWER_PROFILE = "balanced"
LAST_HUD_RAW = ""

IN_MODIFY = 0x00000002
IN_CLOSE_WRITE = 0x00000008
IN_MOVED_TO = 0x00000080
IN_CREATE = 0x00000100
IN_NONBLOCK = 0x00000800
IN_CLOEXEC = 0x00080000


def emit(payload: dict):
    try:
        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        sys.stdout.flush()
    except Exception:
        pass


def run_quick(cmd: list[str], timeout: float = 1.5) -> str:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return res.stdout.strip()
    except Exception:
        return ""


def detect_lang_code(persona: dict) -> str:
    raw = (
        os.environ.get("SONARA_LANG")
        or str(persona.get("lang") or "")
        or os.environ.get("LC_ALL")
        or os.environ.get("LANG")
        or "en"
    )
    code = raw.split(".")[0].split("_")[0].split("-")[0].strip().lower()
    return code or "en"


def load_locale(lang_code: str) -> dict:
    merged: dict = {}
    for base in LOCALES_DIRS:
        if not base or not base.is_dir():
            continue
        for cand in (base / "en.json", *( [base / f"{lang_code}.json"] if lang_code != "en" else [] )):
            if cand.is_file():
                try:
                    data = json.loads(cand.read_text(encoding="utf-8"))
                    if isinstance(data, dict):
                        merged.update(data)
                except Exception:
                    pass
        if merged:
            break
    return merged


def tr(i18n: dict, key: str, fallback: str, **kwargs) -> str:
    s = str(i18n.get(key) or fallback)
    for k, v in kwargs.items():
        s = s.replace("{" + k + "}", str(v))
    return s


def load_persona() -> dict:
    res = {
        "name": "Sonara",
        "badge": "{S}",
        "userName": os.environ.get("USER") or "User",
    }
    if os.path.isfile(PERSONA_JSON):
        try:
            with open(PERSONA_JSON, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                if data.get("name"):
                    res["name"] = str(data["name"])
                if data.get("badge"):
                    res["badge"] = str(data["badge"])
                if data.get("userName"):
                    res["userName"] = str(data["userName"])
        except Exception:
            pass
    return res


def scss_color_to_qml(raw: str, fallback: str) -> str:
    raw = raw.strip().rstrip(";")
    m_rgba = re.match(r"rgba\(\s*#([0-9a-fA-F]{6})\s*,\s*([0-9.]+)\s*\)", raw)
    if m_rgba:
        hex6 = m_rgba.group(1)
        alpha = max(0, min(255, round(float(m_rgba.group(2)) * 255)))
        return f"#{alpha:02x}{hex6}"
    m_hex = re.search(r"#([0-9a-fA-F]{6,8})", raw)
    if m_hex:
        return f"#{m_hex.group(1)}"
    return fallback


def parse_colors() -> dict:
    res = {
        "bg": "#e0121318",
        "accent": "#b3c5ff",
        "accentDim": "#40b3c5ff",
        "dim": "#c5c6d0",
    }
    target = next((p for p in COLORS_CANDIDATES if os.path.exists(p)), "")
    if not target:
        return res
    try:
        with open(target, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("$bg:"):
                    res["bg"] = scss_color_to_qml(line.split(":", 1)[1], res["bg"])
                elif line.startswith("$accent-dim:"):
                    res["accentDim"] = scss_color_to_qml(line.split(":", 1)[1], res["accentDim"])
                elif line.startswith("$accent:"):
                    res["accent"] = scss_color_to_qml(line.split(":", 1)[1], res["accent"])
                elif line.startswith("$dim:"):
                    res["dim"] = scss_color_to_qml(line.split(":", 1)[1], res["dim"])
    except Exception:
        pass
    return res


def load_wallpapers() -> list[dict]:
    items = []
    if not WALL_DIR.is_dir():
        return items
    try:
        for name in os.listdir(WALL_DIR):
            if not re.search(r"\.(jpe?g|png|webp)$", name, re.IGNORECASE):
                continue
            path = os.path.join(WALL_DIR, name)
            if os.path.isfile(path):
                items.append({
                    "name": name,
                    "shortName": os.path.splitext(name)[0],
                    "path": path,
                })
        items.sort(key=lambda x: [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", x["name"])])
    except Exception:
        pass
    return items


def resolve_icon_path(icon_name: str) -> str:
    if not icon_name:
        return ""
    if icon_name in ICON_CACHE:
        return ICON_CACHE[icon_name]
    if os.path.isabs(icon_name) and os.path.exists(icon_name):
        res = f"file://{icon_name}"
        ICON_CACHE[icon_name] = res
        return res

    extensions = (".svg", ".png", ".xpm", "")
    for ext in extensions:
        cand = os.path.join("/usr/share/pixmaps", icon_name + ext)
        if os.path.isfile(cand):
            res = f"file://{cand}"
            ICON_CACHE[icon_name] = res
            return res

    for size in ("scalable/apps", "48x48/apps", "32x32/apps", "64x64/apps", "128x128/apps", "256x256/apps"):
        for ext in extensions:
            cand = os.path.join("/usr/share/icons/hicolor", size, icon_name + ext)
            if os.path.isfile(cand):
                res = f"file://{cand}"
                ICON_CACHE[icon_name] = res
                return res

    for sdir in (os.path.expanduser("~/.local/share/icons"), "/usr/share/icons"):
        if not os.path.isdir(sdir):
            continue
        for ext in (".svg", ".png"):
            matches = glob.glob(f"{sdir}/**/apps/{icon_name}{ext}", recursive=True)
            if matches:
                res = f"file://{matches[0]}"
                ICON_CACHE[icon_name] = res
                return res

    ICON_CACHE[icon_name] = ""
    return ""


def load_apps() -> list[dict]:
    apps = []
    seen_files = set()
    app_dirs = [
        os.path.expanduser("~/.local/share/applications"),
        "/usr/local/share/applications",
        "/usr/share/applications",
    ]
    for d in app_dirs:
        if not os.path.isdir(d):
            continue
        for root, _, files in os.walk(d):
            for f in files:
                if not f.endswith(".desktop") or f in seen_files:
                    continue
                seen_files.add(f)
                filepath = os.path.join(root, f)
                try:
                    name, exec_cmd, icon, nodisplay, hidden, etype = "", "", "", False, False, ""
                    with open(filepath, "r", encoding="utf-8", errors="ignore") as df:
                        in_entry = False
                        for line in df:
                            line = line.strip()
                            if line == "[Desktop Entry]":
                                in_entry = True
                            elif line.startswith("[") and in_entry:
                                break
                            elif in_entry and "=" in line:
                                k, v = line.split("=", 1)
                                k, v = k.strip(), v.strip()
                                if k == "Type":
                                    etype = v
                                elif k == "Name" and not name:
                                    name = v
                                elif k == "Exec" and not exec_cmd:
                                    exec_cmd = v
                                elif k == "Icon" and not icon:
                                    icon = v
                                elif k == "NoDisplay" and v.lower() == "true":
                                    nodisplay = True
                                elif k == "Hidden" and v.lower() == "true":
                                    hidden = True
                    if (etype in ("", "Application")) and name and exec_cmd and not nodisplay and not hidden:
                        clean_cmd = re.sub(r"%[fFuUdDnNickvm]", "", exec_cmd).strip()
                        if clean_cmd:
                            apps.append({
                                "name": name,
                                "icon": icon or "application-x-executable",
                                "iconPath": resolve_icon_path(icon),
                                "cmd": clean_cmd,
                            })
                except Exception:
                    pass
    apps.sort(key=lambda x: x["name"].lower())
    return apps


def parse_mako_section(raw: str, state_label: str, seen: set[str]) -> list[dict]:
    res = []
    cur = None
    for line in raw.splitlines():
        if line.startswith("Notification "):
            if cur and cur["id"] not in seen:
                seen.add(cur["id"])
                res.append(cur)
            rest = line[len("Notification "):]
            idx = rest.find(":")
            nid = rest[:idx].strip() if idx != -1 else rest.strip()
            summary = rest[idx + 1:].strip() if idx != -1 else tr(CURRENT_I18N, "notif.default_summary", "Уведомление")
            cur = {"id": nid, "summary": summary, "app": tr(CURRENT_I18N, "common.system", "Система"), "urgency": "normal", "state": state_label}
        elif cur:
            t = line.strip()
            if t.startswith("App name:"):
                a = t[len("App name:"):].strip()
                if a:
                    cur["app"] = a
            elif t.startswith("Urgency:"):
                cur["urgency"] = t[len("Urgency:"):].strip()
    if cur and cur["id"] not in seen:
        seen.add(cur["id"])
        res.append(cur)
    return res


def load_notifs() -> list[dict]:
    active_raw = run_quick(["makoctl", "list"])
    hist_raw = run_quick(["makoctl", "history"])
    seen: set[str] = set()
    return parse_mako_section(active_raw, tr(CURRENT_I18N, "notif.state_active", "Активно"), seen) + parse_mako_section(hist_raw, tr(CURRENT_I18N, "notif.state_history", "История"), seen)


def load_chat() -> list[dict]:
    if not os.path.exists(DB_PATH):
        return []
    try:
        conn = sqlite3.connect(DB_PATH, timeout=2.0)
        conn.text_factory = lambda b: b.decode("utf-8", errors="replace")
        try:
            cur = conn.cursor()
            cur.execute(
                "SELECT id, role, content, strftime('%H:%M', datetime(time, 'unixepoch', 'localtime')) "
                "FROM (SELECT * FROM messages ORDER BY id DESC LIMIT 30) ORDER BY id ASC;"
            )
            return [{"id": r[0], "role": r[1], "content": r[2], "time": r[3]} for r in cur.fetchall()]
        finally:
            conn.close()
    except Exception:
        return []


def is_usb_net_device(dev: str) -> bool:
    if dev.startswith(("usb", "rndis")) or re.search(r"u\d+", dev):
        return True
    try:
        return "/usb" in os.path.realpath(f"/sys/class/net/{dev}/device")
    except Exception:
        return False


def get_net_status() -> str:
    nm_out = run_quick(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "dev", "status"])
    wifi_label = ""
    wired_label = ""
    for line in nm_out.splitlines():
        parts = line.split(":", 3)
        if len(parts) < 4:
            continue
        dev, ntype, state, conn = parts
        if state != "connected":
            continue
        if ntype in ("ethernet", "gsm", "bluetooth") or dev.startswith(("usb", "rndis", "en", "eth")):
            if ntype != "wifi":
                wired_label = "\uf287 USB" if is_usb_net_device(dev) else "\uf0e8 LAN"
        elif ntype == "wifi" and conn:
            wifi_label = f"\uf1eb {conn[:7]}"

    if wired_label:
        return wired_label
    if wifi_label:
        return wifi_label

    for oper_file in glob.glob("/sys/class/net/*/operstate"):
        dev = os.path.basename(os.path.dirname(oper_file))
        if dev == "lo" or dev.startswith(("docker", "br-", "veth", "virbr", "tun", "tap", "wg")):
            continue
        try:
            with open(oper_file) as f:
                if f.read().strip() == "up":
                    if dev.startswith(("wl", "wlan")):
                        return "\uf1eb Wi-Fi"
                    if is_usb_net_device(dev):
                        return "\uf287 USB"
                    if dev.startswith(("en", "eth")):
                        return "\uf0e8 LAN"
        except Exception:
            pass
    return "\uf1eb Off"


def compute_corner_glue(ws_id: int) -> dict:
    glue = {"tl": False, "tr": False, "bl": False, "br": False, "fs": False}
    try:
        mons_raw = run_quick(["hyprctl", "monitors", "-j"])
        clients_raw = run_quick(["hyprctl", "clients", "-j"])
        if not mons_raw or not clients_raw:
            return glue
        mons = json.loads(mons_raw)
        mon = next((m for m in mons if m.get("focused")), mons[0] if mons else None)
        if not mon:
            return glue
        scale = float(mon.get("scale", 1.0) or 1.0)
        mx = float(mon.get("x", 0))
        my = float(mon.get("y", 0))
        mw = float(mon.get("width", 1920)) / scale
        mh = float(mon.get("height", 1080)) / scale

        for c in json.loads(clients_raw):
            if not c.get("mapped", True) or c.get("hidden", False):
                continue
            if int(c.get("workspace", {}).get("id", -1)) != ws_id:
                continue
            if c.get("floating", False) or c.get("pseudo", False):
                continue
            fs = c.get("fullscreen", 0)
            if fs and fs != 0:
                return {"tl": False, "tr": False, "bl": False, "br": False, "fs": True}

            at = c.get("at", [0, 0])
            sz = c.get("size", [0, 0])
            x1 = float(at[0]) - mx
            y1 = float(at[1]) - my
            x2 = x1 + float(sz[0])
            y2 = y1 + float(sz[1])

            near_l = abs(x1 - CORNER_NODE) <= CORNER_TOL
            near_t = abs(y1 - CORNER_NODE) <= CORNER_TOL
            near_r = abs((mw - x2) - CORNER_NODE) <= CORNER_TOL
            near_b = abs((mh - y2) - CORNER_NODE) <= CORNER_TOL

            if near_l and near_t:
                glue["tl"] = True
            if near_r and near_t:
                glue["tr"] = True
            if near_l and near_b:
                glue["bl"] = True
            if near_r and near_b:
                glue["br"] = True
    except Exception:
        pass
    return glue


def get_hypr_fast() -> dict:
    ws_id = 1
    win_class = ""
    lang = "\uf0ac US"
    kb_layouts = ["US"]
    try:
        aw = run_quick(["hyprctl", "activeworkspace", "-j"])
        if aw:
            ws_id = int(json.loads(aw).get("id", 1))
    except Exception:
        pass
    try:
        ac = run_quick(["hyprctl", "activewindow", "-j"])
        if ac:
            d = json.loads(ac)
            win_class = d.get("class") or d.get("initialClass") or d.get("title") or ""
    except Exception:
        pass
    try:
        devs = run_quick(["hyprctl", "devices", "-j"])
        if devs:
            kbs = json.loads(devs).get("keyboards", [])
            kb = next((k for k in kbs if k.get("main")), kbs[0] if kbs else None)
            if kb:
                raw_layouts = [x.strip().upper() for x in kb.get("layout", "").split(",") if x.strip()]
                if raw_layouts:
                    kb_layouts = raw_layouts
                    idx = int(kb.get("active_layout_index", 0) or 0)
                    code = raw_layouts[idx] if 0 <= idx < len(raw_layouts) else raw_layouts[0]
                    lang = f"\uf0ac {code[:3]}"
                else:
                    km = kb.get("active_keymap", "")
                    if km:
                        lang = f"\uf0ac {km[:2].upper()}"
    except Exception:
        pass

    res = {
        "focusedId": ws_id,
        "activeWin": win_class,
        "lang": lang,
        "kbLayouts": kb_layouts,
    }
    if ENABLE_CORNER_GLUE:
        res["cornerGlue"] = compute_corner_glue(ws_id)
    return res


def read_backlight_pct() -> str:
    for bdir in glob.glob("/sys/class/backlight/*"):
        try:
            with open(os.path.join(bdir, "brightness")) as fb, open(os.path.join(bdir, "max_brightness")) as fm:
                b = float(fb.read().strip())
                m = float(fm.read().strip())
                if m > 0:
                    return f"\uf185 {round(b / m * 100)}%"
        except Exception:
            pass
    return "\uf185 100%"


def read_power_profile() -> str:
    pp = run_quick(["powerprofilesctl", "get"])
    if pp in ("power-saver", "balanced", "performance"):
        return pp
    try:
        with open("/sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference") as f:
            epp = f.read().strip()
        if epp == "power":
            return "power-saver"
        if epp == "performance":
            return "performance"
    except Exception:
        pass
    return "balanced"


def read_wpctl_vol(target: str, icon_on: str, icon_mute: str) -> str:
    out = run_quick(["wpctl", "get-volume", target])
    parts = out.split()
    if len(parts) >= 2:
        if len(parts) >= 3 and parts[2] == "[MUTED]":
            return f"{icon_mute} Mute"
        try:
            return f"{icon_on} {int(float(parts[1]) * 100)}%"
        except ValueError:
            pass
    return f"{icon_on} 0%"


def read_wall_name() -> str:
    try:
        with open("/tmp/qs_wp_current", "r", encoding="utf-8") as f:
            lines = f.read().splitlines()
        if len(lines) >= 2 and lines[1]:
            return "\uf03e " + os.path.splitext(os.path.basename(lines[1]))[0]
    except Exception:
        pass
    out = run_quick(["awww", "query"])
    m = re.search(r"image:\s*.*/([^/\n]+)", out)
    if m:
        return "\uf03e " + os.path.splitext(m.group(1))[0]
    return "\uf03e " + tr(CURRENT_I18N, "common.wallpapers", "Обои")


def read_battery() -> str:
    for bdir in glob.glob("/sys/class/power_supply/BAT*"):
        try:
            with open(os.path.join(bdir, "capacity")) as fc, open(os.path.join(bdir, "status")) as fs:
                cap = fc.read().strip()
                st = fs.read().strip()
                return f"⚡ {cap}%" if st == "Charging" else f"🔋 {cap}%"
        except Exception:
            pass
    return "⚡ AC"


def get_slow_polls(include_heavy: bool = True) -> dict:
    global CURRENT_POWER_PROFILE
    pp = read_power_profile()
    CURRENT_POWER_PROFILE = pp

    res = {
        "wall": read_wall_name(),
        "bri": read_backlight_pct(),
        "vol": read_wpctl_vol("@DEFAULT_AUDIO_SINK@", "\uf028", "\uf026"),
        "mic": read_wpctl_vol("@DEFAULT_AUDIO_SOURCE@", "\uf130", "\uf131"),
        "bat": read_battery(),
        "powerProfile": pp,
    }

    if include_heavy:
        res["wifi"] = get_net_status()
        bt_out = run_quick(["bluetoothctl", "show"])
        res["bt"] = "\uf294 On" if "Powered: yes" in bt_out else "\uf294 Off"
        m_list = run_quick(["makoctl", "list"])
        m_hist = run_quick(["makoctl", "history"])
        cnt = sum(1 for ln in (m_list + "\n" + m_hist).splitlines() if ln.startswith("Notification "))
        res["notif"] = f"\uf0f3 {cnt}"

    return res


def flush_hud():
    global LAST_HUD_RAW
    try:
        if not os.path.exists(HUD_PATH):
            return
        with open(HUD_PATH, "r", encoding="utf-8", errors="ignore") as f:
            raw = f.read().strip()
        if not raw or raw == LAST_HUD_RAW:
            return
        LAST_HUD_RAW = raw
        parts = raw.split("|")
        if len(parts) >= 2:
            emit({
                "type": "hud",
                "seq": parts[0],
                "kind": parts[1],
                "arg1": parts[2] if len(parts) > 2 else "",
                "arg2": parts[3] if len(parts) > 3 else "",
            })
    except Exception:
        pass


async def handle_bridge_cmd():
    try:
        if not os.path.exists(CMD_FILE):
            return
        with open(CMD_FILE, "r", encoding="utf-8", errors="ignore") as f:
            cmd = f.read().strip()
        if not cmd:
            return
        if cmd == "refresh_drawer":
            notifs, chat = await asyncio.gather(
                asyncio.to_thread(load_notifs),
                asyncio.to_thread(load_chat),
            )
            emit({"type": "notifs", "items": notifs})
            emit({"type": "chat", "messages": chat})
        elif cmd == "refresh_apps":
            apps = await asyncio.to_thread(load_apps)
            emit({"type": "apps", "items": apps})
        elif cmd == "refresh_notifs":
            notifs = await asyncio.to_thread(load_notifs)
            emit({"type": "notifs", "items": notifs})
        elif cmd == "refresh_fast":
            slow, fast = await asyncio.gather(
                asyncio.to_thread(get_slow_polls, True),
                asyncio.to_thread(get_hypr_fast),
            )
            emit({"type": "polls", **slow, **fast})
    except Exception:
        pass


async def watch_files_inotify():
    global LAST_HUD_RAW
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    DATA_DIR.mkdir(parents=True, exist_ok=True)

    for p in (HUD_PATH, UI_TRIGGER, CMD_FILE):
        if not os.path.exists(p):
            try:
                open(p, "a").close()
            except Exception:
                pass
    try:
        with open(HUD_PATH, "r", encoding="utf-8", errors="ignore") as f:
            LAST_HUD_RAW = f.read().strip()
    except Exception:
        pass

    libc = ctypes.CDLL("libc.so.6", use_errno=True)
    libc.inotify_init1.argtypes = [ctypes.c_int]
    libc.inotify_init1.restype = ctypes.c_int
    libc.inotify_add_watch.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32]
    libc.inotify_add_watch.restype = ctypes.c_int

    fd = libc.inotify_init1(IN_NONBLOCK | IN_CLOEXEC)
    if fd < 0:
        while True:
            await asyncio.sleep(0.025)
            flush_hud()
        return

    mask = IN_MODIFY | IN_CLOSE_WRITE | IN_MOVED_TO | IN_CREATE
    wd_map: dict[int, str] = {}
    watch_dirs = {"/tmp", str(DATA_DIR), str(CACHE_DIR), str(HOME / ".config" / "quickshell")}
    for d in watch_dirs:
        if os.path.isdir(d):
            wd = libc.inotify_add_watch(fd, d.encode("utf-8"), mask)
            if wd >= 0:
                wd_map[wd] = d

    loop = asyncio.get_running_loop()
    event_q: asyncio.Queue[set[str]] = asyncio.Queue()
    chat_set = {UI_TRIGGER, DB_PATH, DB_PATH + "-wal"}
    color_set = set(COLORS_CANDIDATES)
    watch_other = {CMD_FILE, PERSONA_JSON, *color_set, *chat_set}

    def on_readable():
        changed_other: set[str] = set()
        hud_touched = False
        while True:
            try:
                data = os.read(fd, 16384)
            except (BlockingIOError, OSError):
                break
            if not data:
                break
            offset = 0
            while offset + 16 <= len(data):
                wd, _mask, _cookie, name_len = struct.unpack_from("=iIII", data, offset)
                offset += 16
                raw_name = data[offset:offset + name_len].rstrip(b"\x00").decode("utf-8", errors="ignore")
                offset += name_len
                base_dir = wd_map.get(wd)
                if base_dir and raw_name:
                    full_p = os.path.join(base_dir, raw_name)
                    if full_p == HUD_PATH:
                        hud_touched = True
                    elif full_p in watch_other:
                        changed_other.add(full_p)
        if hud_touched:
            flush_hud()
        if changed_other:
            event_q.put_nowait(changed_other)

    async def reload_chat():
        msgs = await asyncio.to_thread(load_chat)
        emit({"type": "chat", "messages": msgs})

    async def reload_colors():
        await asyncio.sleep(0.02)
        emit({"type": "colors", "colors": parse_colors()})

    async def reload_persona():
        global CURRENT_I18N
        await asyncio.sleep(0.02)
        p_obj = load_persona()
        l_code = detect_lang_code(p_obj)
        CURRENT_I18N = load_locale(l_code)
        emit({"type": "persona", "persona": p_obj, "langCode": l_code, "i18n": CURRENT_I18N})

    loop.add_reader(fd, on_readable)
    try:
        while True:
            paths = await event_q.get()
            if CMD_FILE in paths:
                asyncio.create_task(handle_bridge_cmd())
            if paths & chat_set:
                asyncio.create_task(reload_chat())
            if paths & color_set:
                asyncio.create_task(reload_colors())
            if PERSONA_JSON in paths:
                asyncio.create_task(reload_persona())
    finally:
        loop.remove_reader(fd)
        os.close(fd)


async def watch_cava():
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cava_conf = str(CACHE_DIR / "cava.conf")
    try:
        with open(cava_conf, "w", encoding="utf-8") as f:
            f.write(
                "[general]\n"
                "framerate = 60\n"
                "bars = 64\n"
                "autosens = 1\n"
                "[output]\n"
                "method = raw\n"
                "raw_target = /dev/stdout\n"
                "data_format = ascii\n"
                "ascii_max_range = 100\n"
                "bar_delimiter = 59\n"
                "[smoothing]\n"
                "integral = 70\n"
                "monstercat = 1\n"
                "waves = 0\n"
                "gravity = 120\n"
            )
    except Exception:
        pass

    while True:
        if CURRENT_POWER_PROFILE == "power-saver":
            await asyncio.sleep(1.5)
            continue
        try:
            proc = await asyncio.create_subprocess_exec(
                "cava", "-p", cava_conf,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            if proc.stdout is None:
                break
            was_silent = False
            while True:
                if CURRENT_POWER_PROFILE == "power-saver":
                    proc.terminate()
                    emit({"type": "cava", "bars": [0] * 64})
                    break
                line_bytes = await proc.stdout.readline()
                if not line_bytes:
                    break
                line = line_bytes.decode("utf-8", errors="ignore").strip().rstrip(";")
                if not line:
                    continue
                bars = [int(x) for x in line.split(";") if x.isdigit()]
                if not bars:
                    continue
                if max(bars) == 0:
                    if not was_silent:
                        was_silent = True
                        emit({"type": "cava", "bars": [0] * len(bars)})
                    continue
                was_silent = False
                emit({"type": "cava", "bars": bars})
            await proc.wait()
        except Exception:
            await asyncio.sleep(2.0)


async def watch_hypr_socket():
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    sock_path = os.path.join(RUNTIME_DIR, "hypr", sig, ".socket2.sock")
    if not sig or not os.path.exists(sock_path):
        return

    hypr_events = (
        "workspace>>", "focusedmon>>", "activewindow>>", "activelayout>>",
    )
    if ENABLE_CORNER_GLUE:
        hypr_events = hypr_events + (
            "openwindow>>", "closewindow>>", "movewindow>>",
            "changefloatingmode>>", "fullscreen>>",
        )

    pending_hypr: asyncio.Task | None = None

    async def push_hypr_fast():
        await asyncio.sleep(0.03)
        fast = await asyncio.to_thread(get_hypr_fast)
        emit({"type": "hypr", **fast})

    while True:
        try:
            reader, _ = await asyncio.open_unix_connection(sock_path)
            while True:
                line_bytes = await reader.readline()
                if not line_bytes:
                    break
                line = line_bytes.decode("utf-8", errors="ignore").strip()
                if line.startswith(hypr_events):
                    flush_hud()
                    if pending_hypr is None or pending_hypr.done():
                        pending_hypr = asyncio.create_task(push_hypr_fast())
                elif line.startswith("submap>>"):
                    sub_name = line.split(">>", 1)[1].strip()
                    flush_hud()
                    emit({"type": "hypr_submap", "name": sub_name})
        except Exception:
            await asyncio.sleep(1.0)


async def poll_loop():
    tick = 0
    while True:
        now_str = time.strftime("%H:%M:%S  |  %d.%m.%Y")
        if tick % 2 == 0:
            heavy = (tick % 6 == 0)
            slow = await asyncio.to_thread(get_slow_polls, heavy)
            emit({"type": "polls", "time": now_str, **slow})
        else:
            emit({"type": "clock", "time": now_str})
        tick += 1
        await asyncio.sleep(1.0)


async def main():
    global CURRENT_I18N
    _init_persona = load_persona()
    _init_lang = detect_lang_code(_init_persona)
    CURRENT_I18N = load_locale(_init_lang)
    emit({
        "type": "init",
        "persona": _init_persona,
        "langCode": _init_lang,
        "i18n": CURRENT_I18N,
        "daemonSock": DAEMON_SOCK,
        "colors": parse_colors(),
        "wallpapers": load_wallpapers(),
        "apps": load_apps(),
        "notifs": load_notifs(),
        "chat": load_chat(),
        **get_hypr_fast(),
        **get_slow_polls(True),
        "time": time.strftime("%H:%M:%S  |  %d.%m.%Y"),
    })

    await asyncio.gather(
        watch_files_inotify(),
        watch_hypr_socket(),
        poll_loop(),
        watch_cava(),
    )


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
