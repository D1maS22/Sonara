#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
from datetime import datetime, timezone
from typing import Any

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCENES_DIR = os.path.join(ROOT_DIR, "scenes")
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


def validate_qml(code: str) -> list[str]:
    issues: list[str] = []
    raw_bytes = code.encode("utf-8", errors="ignore")
    if len(raw_bytes) > MAX_QML_BYTES:
        return [f"file too large ({len(raw_bytes)} > {MAX_QML_BYTES})"]

    clean = strip_qml_comments(code)
    for lno, line in enumerate(clean.splitlines(), 1):
        s = line.strip()
        if not s.startswith("import "):
            continue
        rest = s[len("import "):].strip().rstrip(";")
        if rest.startswith(('"', "'")):
            issues.append(f"L{lno}: local import forbidden ({rest})")
            continue
        mod = rest.split()[0] if rest.split() else ""
        if mod not in ALLOWED_IMPORTS:
            issues.append(f"L{lno}: disallowed import '{mod}'")

    for code_name, pat in FORBIDDEN_PATTERNS:
        m = pat.search(clean)
        if m:
            issues.append(f"{code_name}: {m.group(0)}")

    for m in re.finditer(r'(["\'])(?:\\.|(?!\1).)*\1', clean):
        lit = m.group(0)[1:-1]
        if URL_SCHEME_RE.search(lit):
            issues.append(f"external URL forbidden: {lit[:64]}")
        elif "../" in lit or "..\\" in lit:
            issues.append(f"path traversal forbidden: {lit[:64]}")

    return issues


def main() -> int:
    check_only = "--check" in sys.argv
    if not os.path.isdir(SCENES_DIR):
        print("scenes/ directory not found", file=sys.stderr)
        return 1

    items: list[dict[str, Any]] = []
    errors: list[str] = []

    for cid in sorted(os.listdir(SCENES_DIR), key=lambda s: s.lower()):
        if cid.startswith("."):
            continue
        pkg_dir = os.path.join(SCENES_DIR, cid)
        if not os.path.isdir(pkg_dir):
            continue

        if not ID_RE.match(cid):
            errors.append(f"{cid}: invalid folder id")
            continue

        manifest_path = os.path.join(pkg_dir, "manifest.json")
        if not os.path.isfile(manifest_path):
            errors.append(f"{cid}: missing manifest.json")
            continue

        try:
            manifest = json.load(open(manifest_path, "r", encoding="utf-8"))
        except Exception as e:
            errors.append(f"{cid}: bad manifest.json ({e})")
            continue

        if not isinstance(manifest, dict):
            errors.append(f"{cid}: manifest must be a JSON object")
            continue

        if manifest.get("id") and manifest["id"] != cid:
            errors.append(f"{cid}: manifest.id '{manifest['id']}' != folder '{cid}'")
            continue

        entry_rel = os.path.basename(str(manifest.get("entry") or "main.qml"))
        entry_path = os.path.join(pkg_dir, entry_rel)
        if not os.path.isfile(entry_path):
            errors.append(f"{cid}: missing entry file '{entry_rel}'")
            continue

        real_pkg = os.path.realpath(pkg_dir)
        real_entry = os.path.realpath(entry_path)
        if not real_entry.startswith(real_pkg + os.sep):
            errors.append(f"{cid}: symlink escape detected")
            continue

        qml_bytes = open(entry_path, "rb").read()
        issues = validate_qml(qml_bytes.decode("utf-8", errors="ignore"))
        if issues:
            for iss in issues:
                errors.append(f"{cid}/{entry_rel}: {iss}")
            continue

        sha256 = hashlib.sha256(qml_bytes).hexdigest()
        prev_rel = os.path.basename(str(manifest.get("preview") or "preview.png"))
        prev_path = os.path.join(pkg_dir, prev_rel)
        has_prev = os.path.isfile(prev_path)

        files_obj: dict[str, str] = {
            "manifest": f"scenes/{cid}/manifest.json",
            "main": f"scenes/{cid}/{entry_rel}",
            "mainSha256": sha256,
        }
        if has_prev:
            files_obj["preview"] = f"scenes/{cid}/{prev_rel}"

        items.append({
            "id": cid,
            "version": str(manifest.get("version") or "1.0.0"),
            "author": str(manifest.get("author") or "Community"),
            "title": manifest.get("title") or {"en": cid},
            "description": manifest.get("description") or {"en": ""},
            "tags": [str(t) for t in manifest.get("tags", []) if isinstance(t, str)],
            "preview": files_obj.get("preview", ""),
            "files": files_obj,
        })
        print(f"[SAFE] {cid} v{items[-1]['version']} (sha256:{sha256[:12]})")

    if errors:
        print("\nValidation failed:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    if check_only:
        print(f"\nCheck passed: {len(items)} scene(s) valid.")
        return 0

    payload = {
        "schema": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "items": items,
    }
    with open(INDEX_FILE, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"\nGenerated {INDEX_FILE} ({len(items)} scenes).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
