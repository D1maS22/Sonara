#!/usr/bin/env python3
import hashlib
import json
import os
import subprocess
from pathlib import Path


def resolve_video_dir() -> Path:
    return Path(os.environ.get("SONARA_VIDEO_WALL_DIR", Path.home() / "Videos" / "Wallpapers")).expanduser()

VIDEO_DIR = resolve_video_dir()
CACHE_DIR = Path.home() / ".cache" / "sonara" / "video_thumbs"
EXTS = {".mp4", ".mkv", ".webm", ".mov"}


def thumb_path_for(video: Path) -> Path:
    h = hashlib.md5(str(video).encode("utf-8")).hexdigest()[:16]
    return CACHE_DIR / f"{h}.jpg"


def make_thumb(video: Path, dst: Path) -> bool:
    for extra in (["-ss", "00:00:01"], []):
        cmd = [
            "ffmpeg", "-y", "-loglevel", "error",
            *extra, "-i", str(video),
            "-frames:v", "1", "-vf", "scale=160:-1", "-q:v", "4",
            str(dst),
        ]
        subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if dst.exists() and dst.stat().st_size > 0:
            return True
    return False


def main():
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    if not VIDEO_DIR.is_dir():
        print("[]", flush=True)
        return

    videos = sorted(
        [p for p in VIDEO_DIR.iterdir() if p.is_file() and p.suffix.lower() in EXTS],
        key=lambda p: p.name.lower(),
    )

    items = []
    missing = []
    for idx, v in enumerate(videos):
        tp = thumb_path_for(v)
        valid = (
            tp.exists()
            and tp.stat().st_size > 0
            and tp.stat().st_mtime >= v.stat().st_mtime
        )
        items.append({
            "name": v.name,
            "path": str(v),
            "thumb": str(tp) if valid else "",
        })
        if not valid:
            missing.append((idx, v, tp))

    print(json.dumps(items, ensure_ascii=False), flush=True)

    if missing:
        updated = False
        for idx, v, tp in missing:
            if make_thumb(v, tp):
                items[idx]["thumb"] = str(tp)
                updated = True
        if updated:
            print(json.dumps(items, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
