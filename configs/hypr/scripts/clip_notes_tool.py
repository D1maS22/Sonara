#!/usr/bin/env python3
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

HOME = Path.home()
NOTES_FILE = HOME / ".local" / "share" / "sonara" / "notes.json"
PNG_SIG = bytes.fromhex("89504e470d0a1a0a")
JPG_SIG = bytes.fromhex("ffd8ff")


def emit(obj: Any) -> None:
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp_", suffix=".part")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def cmd_clip_list() -> None:
    if not shutil.which("cliphist"):
        emit({"ok": True, "hasCliphist": False, "items": []})
        return
    try:
        res = subprocess.run(["cliphist", "list"], capture_output=True, text=True, timeout=3, check=False)
    except Exception as e:
        emit({"ok": False, "hasCliphist": True, "items": [], "error": str(e)})
        return
    items: list[dict[str, Any]] = []
    for raw in (res.stdout or "").splitlines():
        if "\t" not in raw:
            continue
        cid, prev = raw.split("\t", 1)
        cid = cid.strip()
        if not cid:
            continue
        is_img = prev.startswith("[[ binary data")
        clean = prev.strip()
        if len(clean) > 160:
            clean = clean[:159] + "…"
        items.append({"id": cid, "preview": clean, "isImage": is_img})
        if len(items) >= 60:
            break
    emit({"ok": True, "hasCliphist": True, "items": items})


def cmd_clip_copy(cid: str) -> None:
    if not cid.isdigit() or not shutil.which("cliphist") or not shutil.which("wl-copy"):
        emit({"ok": False, "error": "cliphist/wl-copy unavailable"})
        return
    try:
        dec = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=4, check=False)
        if dec.returncode != 0:
            emit({"ok": False, "error": "decode failed"})
            return
        data = dec.stdout or b""
        wl_cmd = ["wl-copy"]
        if data.startswith(PNG_SIG):
            wl_cmd += ["-t", "image/png"]
        elif data.startswith(JPG_SIG):
            wl_cmd += ["-t", "image/jpeg"]
        elif data.startswith(b"RIFF") and data[8:12] == b"WEBP":
            wl_cmd += ["-t", "image/webp"]
        p = subprocess.Popen(wl_cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if p.stdin:
            p.stdin.write(data)
            p.stdin.close()
        emit({"ok": True, "id": cid})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_clip_del(cid: str) -> None:
    if not cid.isdigit() or not shutil.which("cliphist"):
        emit({"ok": False, "error": "invalid id"})
        return
    try:
        lst = subprocess.run(["cliphist", "list"], capture_output=True, text=True, timeout=3, check=False)
        target = ""
        for raw in (lst.stdout or "").splitlines():
            if raw.startswith(cid + "\t"):
                target = raw
                break
        if target:
            subprocess.run(["cliphist", "delete"], input=target + "\n", text=True, capture_output=True, timeout=3, check=False)
        emit({"ok": True, "id": cid})
    except Exception as e:
        emit({"ok": False, "error": str(e)})


def cmd_clip_wipe() -> None:
    if not shutil.which("cliphist"):
        emit({"ok": False, "error": "cliphist unavailable"})
        return
    res = subprocess.run(["cliphist", "wipe"], capture_output=True, text=True, timeout=3, check=False)
    emit({"ok": res.returncode == 0})


def load_notes() -> list[dict[str, Any]]:
    if not NOTES_FILE.is_file():
        return []
    try:
        raw = json.loads(NOTES_FILE.read_text(encoding="utf-8"))
        if isinstance(raw, list):
            return [n for n in raw if isinstance(n, dict) and isinstance(n.get("id"), str)]
    except Exception:
        pass
    return []


def save_notes(items: list[dict[str, Any]]) -> None:
    atomic_write_text(NOTES_FILE, json.dumps(items, ensure_ascii=False, indent=2) + "\n")


def sorted_notes(items: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return sorted(items, key=lambda x: (0 if x.get("pinned") else 1, 1 if x.get("done") else 0, -int(x.get("created", 0))))


def cmd_notes_list() -> None:
    emit({"ok": True, "items": sorted_notes(load_notes())})


def cmd_notes_add(raw_arg: str = "") -> None:
    txt = raw_arg.strip()
    if not txt:
        line = sys.stdin.readline().strip()
        if line:
            try:
                obj = json.loads(line)
                if isinstance(obj, dict):
                    txt = str(obj.get("text") or "").strip()
                else:
                    txt = str(obj).strip()
            except Exception:
                txt = line
    if not txt:
        emit({"ok": False, "error": "empty note"})
        return
    items = load_notes()
    now = int(time.time() * 1000)
    note = {
        "id": str(now),
        "text": txt[:2000],
        "done": False,
        "pinned": False,
        "created": now,
        "ts": time.strftime("%H:%M %d.%m"),
    }
    items.insert(0, note)
    if len(items) > 200:
        items = items[:200]
    save_notes(items)
    emit({"ok": True, "items": sorted_notes(items)})


def cmd_notes_mutate(action: str, nid: str = "") -> None:
    items = load_notes()
    if action == "toggle":
        for n in items:
            if n["id"] == nid:
                n["done"] = not bool(n.get("done"))
    elif action == "pin":
        for n in items:
            if n["id"] == nid:
                n["pinned"] = not bool(n.get("pinned"))
    elif action == "del":
        items = [n for n in items if n["id"] != nid]
    elif action == "clear-done":
        items = [n for n in items if not n.get("done")]
    save_notes(items)
    emit({"ok": True, "items": sorted_notes(items)})


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) >= 2 else "clip-list"
    if cmd == "clip-list":
        cmd_clip_list()
    elif cmd == "clip-copy" and len(sys.argv) >= 3:
        cmd_clip_copy(sys.argv[2])
    elif cmd == "clip-del" and len(sys.argv) >= 3:
        cmd_clip_del(sys.argv[2])
    elif cmd == "clip-wipe":
        cmd_clip_wipe()
    elif cmd == "notes-list":
        cmd_notes_list()
    elif cmd == "notes-add":
        cmd_notes_add(" ".join(sys.argv[2:]) if len(sys.argv) >= 3 else "")
    elif cmd == "notes-toggle" and len(sys.argv) >= 3:
        cmd_notes_mutate("toggle", sys.argv[2])
    elif cmd == "notes-pin" and len(sys.argv) >= 3:
        cmd_notes_mutate("pin", sys.argv[2])
    elif cmd == "notes-del" and len(sys.argv) >= 3:
        cmd_notes_mutate("del", sys.argv[2])
    elif cmd == "notes-clear-done":
        cmd_notes_mutate("clear-done")
    else:
        emit({"ok": False, "error": f"unknown command: {cmd}"})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
