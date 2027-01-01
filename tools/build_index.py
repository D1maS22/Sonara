#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
import zipfile
from datetime import datetime, timezone
from typing import Any

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCENES_DIR = os.path.join(ROOT_DIR, "scenes")
PACKAGES_DIR = os.path.join(ROOT_DIR, "packages")
PREVIEWS_DIR = os.path.join(ROOT_DIR, "previews")
INDEX_FILE = os.path.join(ROOT_DIR, "index.json")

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
            i += 2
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


def validate_qml_source(code: str, raw_size: int) -> list[str]:
    issues: list[str] = []
    if raw_size > MAX_QML_BYTES:
        issues.append(f"err_qml_too_large ({raw_size} > {MAX_QML_BYTES})")
    clean = strip_qml_comments(code)
    for line in clean.splitlines():
        s = line.strip()
        if not s.startswith("import "):
            continue
        rest = s[7:].strip()
        if rest.startswith('"') or rest.startswith("'"):
            issues.append(f"err_import_local_path ({s})")
            continue
        mod = rest.split()[0]
        if mod not in ALLOWED_IMPORTS:
            issues.append(f"err_import_not_allowed ({mod})")
    for err_code, pat in FORBIDDEN_PATTERNS:
        if pat.search(clean):
            issues.append(err_code)
    if URL_SCHEME_RE.search(clean):
        issues.append("err_forbidden_url")
    return issues


def parse_semver(ver: str) -> tuple[int, ...]:
    nums = [int(x) for x in re.findall(r"\d+", str(ver or "0"))]
    return tuple(nums) if nums else (0,)


def find_zip_member(zf: zipfile.ZipFile, filename: str) -> str | None:
    names = [n for n in zf.namelist() if not n.endswith("/")]
    for n in names:
        if n == filename or n.endswith("/" + filename):
            # Предпочитаем верхний уровень (или <id>/<filename>)
            if n.count("/") <= 1:
                return n
    return None


def scan_scenes() -> tuple[list[dict[str, Any]], list[str]]:
    items: list[dict[str, Any]] = []
    errors: list[str] = []
    if not os.path.isdir(SCENES_DIR):
        return items, errors

    for cid in sorted(os.listdir(SCENES_DIR)):
        sdir = os.path.join(SCENES_DIR, cid)
        if not os.path.isdir(sdir) or cid.startswith("."):
            continue
        if not ID_RE.match(cid):
            errors.append(f"{cid}: invalid scene id")
            continue
        man_p = os.path.join(sdir, "manifest.json")
        if not os.path.isfile(man_p):
            errors.append(f"{cid}: missing manifest.json")
            continue
        try:
            with open(man_p, "r", encoding="utf-8") as f:
                man = json.load(f)
        except Exception as e:
            errors.append(f"{cid}: bad manifest.json ({e})")
            continue

        entry_rel = os.path.basename(str(man.get("entry") or "main.qml"))
        main_p = os.path.join(sdir, entry_rel)
        if not os.path.isfile(main_p):
            errors.append(f"{cid}: missing {entry_rel}")
            continue
        raw = open(main_p, "rb").read()
        issues = validate_qml_source(raw.decode("utf-8", errors="replace"), len(raw))
        if issues:
            errors.append(f"{cid}: sandbox failed ({', '.join(issues)})")
            continue

        sha = hashlib.sha256(raw).hexdigest()
        prev_name = os.path.basename(str(man.get("preview") or "preview.png"))
        prev_rel = f"scenes/{cid}/{prev_name}" if os.path.isfile(os.path.join(sdir, prev_name)) else ""
        ver = str(man.get("version") or "1.0.0")

        print(f"[SAFE] {cid} v{ver} (scene, sha256:{sha[:12]})")
        items.append({
            "id": cid,
            "version": ver,
            "author": str(man.get("author") or "Community"),
            "title": man.get("title") or {"en": cid},
            "description": man.get("description") or {"en": ""},
            "tags": [str(t) for t in (man.get("tags") or []) if isinstance(t, str)],
            "preview": prev_rel,
            "files": {
                "manifest": f"scenes/{cid}/manifest.json",
                "main": f"scenes/{cid}/{entry_rel}",
                "mainSha256": sha,
                "preview": prev_rel,
            },
        })
    return items, errors


def scan_packages() -> tuple[list[dict[str, Any]], list[str]]:
    by_id: dict[str, tuple[tuple[int, ...], dict[str, Any]]] = {}
    errors: list[str] = []
    if not os.path.isdir(PACKAGES_DIR):
        return [], errors

    for fname in sorted(os.listdir(PACKAGES_DIR)):
        if not fname.endswith(".zip"):
            continue
        zpath = os.path.join(PACKAGES_DIR, fname)
        if not os.path.isfile(zpath):
            continue
        try:
            raw_zip = open(zpath, "rb").read()
            zf = zipfile.ZipFile(zpath, "r")
        except Exception as e:
            errors.append(f"{fname}: corrupt zip ({e})")
            continue

        with zf:
            man_member = find_zip_member(zf, "manifest.json")
            if not man_member:
                errors.append(f"{fname}: missing manifest.json in archive")
                continue
            try:
                man = json.loads(zf.read(man_member).decode("utf-8"))
            except Exception as e:
                errors.append(f"{fname}: bad manifest.json ({e})")
                continue

            cid = str(man.get("id") or "").strip()
            if not ID_RE.match(cid):
                errors.append(f"{fname}: invalid id '{cid}'")
                continue

            entry_name = os.path.basename(str(man.get("entry") or "main.qml"))
            main_member = find_zip_member(zf, entry_name)
            if not main_member:
                errors.append(f"{fname}: missing {entry_name} in archive")
                continue

            qml_bytes = zf.read(main_member)
            issues = validate_qml_source(qml_bytes.decode("utf-8", errors="replace"), len(qml_bytes))
            if issues:
                errors.append(f"{cid} ({fname}): sandbox failed ({', '.join(issues)})")
                continue

            zip_sha = hashlib.sha256(raw_zip).hexdigest()
            size_kb = max(1, round(len(raw_zip) / 1024))
            ver = str(man.get("version") or "1.0.0")

            # Превью: ищем previews/<id>.png, если нет — извлекаем из архива
            prev_rel = ""
            for ext in (".png", ".jpg", ".jpeg", ".webp"):
                cand = os.path.join(PREVIEWS_DIR, cid + ext)
                if os.path.isfile(cand):
                    prev_rel = f"previews/{cid}{ext}"
                    break
            if not prev_rel:
                prev_name = os.path.basename(str(man.get("preview") or "preview.png"))
                pm = find_zip_member(zf, prev_name)
                if pm:
                    os.makedirs(PREVIEWS_DIR, exist_ok=True)
                    ext = os.path.splitext(prev_name)[1] or ".png"
                    out_p = os.path.join(PREVIEWS_DIR, cid + ext)
                    with open(out_p, "wb") as pf:
                        pf.write(zf.read(pm))
                    prev_rel = f"previews/{cid}{ext}"

            entry_obj = {
                "id": cid,
                "version": ver,
                "author": str(man.get("author") or "Community"),
                "title": man.get("title") or {"en": cid},
                "description": man.get("description") or {"en": ""},
                "tags": [str(t) for t in (man.get("tags") or []) if isinstance(t, str)],
                "preview": prev_rel,
                "archive": f"packages/{fname}",
                "sha256": zip_sha,
                "sizeKB": size_kb,
                "files": {
                    "archive": f"packages/{fname}",
                    "sha256": zip_sha,
                    "preview": prev_rel,
                },
            }

            sv = parse_semver(ver)
            if cid not in by_id or sv >= by_id[cid][0]:
                by_id[cid] = (sv, entry_obj)

    items = [v[1] for _, v in sorted(by_id.items())]
    for it in items:
        print(f"[SAFE] {it['id']} v{it['version']} (zip {it['sizeKB']}KB, sha256:{it['sha256'][:12]})")
    return items, errors


def main() -> int:
    check_only = "--check" in sys.argv[1:]
    scene_items, scene_errs = scan_scenes()
    pkg_items, pkg_errs = scan_packages()
    errors = scene_errs + pkg_errs

    if errors:
        for e in errors:
            print(f"[FAIL] {e}", file=sys.stderr)
        return 1

    # Если ID есть и в scenes/, и в packages/, побеждает packages/ (как более свежий .zip)
    merged: dict[str, dict[str, Any]] = {}
    for it in scene_items:
        merged[it["id"]] = it
    for it in pkg_items:
        merged[it["id"]] = it

    items = [merged[k] for k in sorted(merged.keys())]

    if check_only:
        print(f"Check passed: {len(items)} scene(s) valid.")
        return 0

    if os.path.isfile(INDEX_FILE):
        try:
            prev = json.load(open(INDEX_FILE, "r", encoding="utf-8"))
            if isinstance(prev, dict) and prev.get("items") == items:
                print(f"Index up to date ({len(items)} scenes) — skipping write.")
                return 0
        except Exception:
            pass
    index_obj = {
        "schema": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "items": items,
    }
    with open(INDEX_FILE, "w", encoding="utf-8") as f:
        json.dump(index_obj, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"Generated {INDEX_FILE} ({len(items)} scenes).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
