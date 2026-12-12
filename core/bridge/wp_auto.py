#!/usr/bin/env python3
import json
import os
import random
import shutil
import socket
import subprocess
import time
from pathlib import Path


def resolve_video_dir() -> Path:
    return Path(os.environ.get("SONARA_VIDEO_WALL_DIR", Path.home() / "Videos" / "Wallpapers")).expanduser()

IMG_DIR = Path(os.environ.get("SONARA_WALL_DIR", Path.home() / "Pictures" / "Wallpapers")).expanduser()
VID_DIR = resolve_video_dir()
IMG_EXTS = {".jpg", ".jpeg", ".png", ".webp"}
VID_EXTS = {".mp4", ".mkv", ".webm", ".mov"}

CUR_FILE = Path("/tmp/qs_wp_current")
INT_FILE = Path("/tmp/qs_wp_interval")
SOCK_PATH = "/tmp/mpvpaper.sock"


def read_current():
    if CUR_FILE.exists():
        try:
            lines = CUR_FILE.read_text(encoding="utf-8").splitlines()
            if len(lines) >= 2 and lines[0] in ("img", "vid"):
                return lines[0], lines[1], CUR_FILE.stat().st_mtime
        except Exception:
            pass
    if Path(SOCK_PATH).exists():
        return "vid", "", 0.0
    return "img", "", 0.0


def read_interval() -> int:
    try:
        return max(10, int(INT_FILE.read_text(encoding="utf-8").strip()))
    except Exception:
        return 300


def mpv_cmd(cmd_list, want_reply=False):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(0.4)
    try:
        s.connect(SOCK_PATH)
        req = {"command": cmd_list}
        if want_reply:
            req["request_id"] = 42
        s.sendall((json.dumps(req) + "\n").encode("utf-8"))
        if not want_reply:
            return True
        buf = b""
        deadline = time.monotonic() + 0.4
        while time.monotonic() < deadline:
            chunk = s.recv(4096)
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    msg = json.loads(line.decode("utf-8", errors="ignore"))
                    if msg.get("request_id") == 42:
                        return msg.get("data")
                except Exception:
                    pass
    except Exception:
        return None
    finally:
        s.close()
    return None


def pick_next(kind: str, current_path: str):
    folder = VID_DIR if kind == "vid" else IMG_DIR
    exts = VID_EXTS if kind == "vid" else IMG_EXTS
    if not folder.is_dir():
        return None
    files = [str(p) for p in folder.iterdir() if p.is_file() and p.suffix.lower() in exts]
    if not files:
        return None
    if len(files) > 1 and current_path in files:
        files = [f for f in files if f != current_path]
    return random.choice(files)


def apply_wallpaper(path: str):
    if shutil.which("sonara-wallpaper"):
        cmd = ["sonara-wallpaper", path]
    else:
        cmd = ["env", f"WP={path}", "fish", "-c", 'set_wallpaper "$WP"']
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    kind, cur_path, last_mtime = read_current()
    img_start = time.monotonic()
    configured_sock = False

    while True:
        new_kind, new_path, new_mtime = read_current()
        if new_kind != kind or new_path != cur_path or new_mtime != last_mtime:
            kind, cur_path, last_mtime = new_kind, new_path, new_mtime
            img_start = time.monotonic()
            configured_sock = False

        if kind == "vid":
            if not configured_sock and Path(SOCK_PATH).exists():
                if mpv_cmd(["set_property", "loop-file", "no"]) is not None:
                    mpv_cmd(["set_property", "keep-open", "yes"])
                    configured_sock = True

            eof = mpv_cmd(["get_property", "eof-reached"], want_reply=True)
            if eof is True:
                nxt = pick_next("vid", cur_path)
                if nxt and nxt != cur_path:
                    apply_wallpaper(nxt)
                    configured_sock = False
                    time.sleep(1.0)
                elif nxt:
                    mpv_cmd(["seek", 0, "absolute"])
                    mpv_cmd(["set_property", "pause", False])
                    time.sleep(0.5)
        else:
            interval = read_interval()
            if time.monotonic() - img_start >= interval:
                nxt = pick_next("img", cur_path)
                if nxt and nxt != cur_path:
                    apply_wallpaper(nxt)
                    _, cur_path, last_mtime = read_current()
                img_start = time.monotonic()

        time.sleep(0.5)


if __name__ == "__main__":
    main()
