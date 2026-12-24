#!/usr/bin/env python3
import atexit
import concurrent.futures
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request

LOCALE_DIR = os.path.expanduser("~/.local/share/sonara/locales")
LANG_FILE = os.path.expanduser("~/.config/sonara/lang")
_I18N: dict[str, str] | None = None

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
PKG_NAME_RE = re.compile(r"^[a-zA-Z0-9@._+-]+$")
GENERIC_TAIL_RE = re.compile(
    r"(errors occurred, no packages were upgraded|произошли ошибки, пакеты не были обновлены)",  # i18n-ignore
    re.IGNORECASE,
)
ERR_LINE_RE = re.compile(
    r"(error:|ошибка:|failed|conflict|404|could not|unable to|invalid|corrupted|unknown trust|exists in filesystem|не удалось|конфликт)",  # i18n-ignore
    re.IGNORECASE,
)
STALE_DB_RE = re.compile(
    r"(returned error:\s*404|failed retrieving file|не удалось получить файл)",  # i18n-ignore
    re.IGNORECASE,
)
PROGRESS_RE = re.compile(r"(\[[-#co\s]+\]|\d+%\s*$|\b[KMG]iB/s\b)")


def _load_i18n() -> dict[str, str]:
    global _I18N
    if _I18N is not None:
        return _I18N
    lang = os.environ.get("SONARA_LANG", "").strip()
    if not lang and os.path.isfile(LANG_FILE):
        try:
            lang = open(LANG_FILE, "r", encoding="utf-8").read().strip()
        except Exception:
            lang = ""
    lang = lang or "ru"
    merged: dict[str, str] = {}
    for code in ("en", lang):
        fp = os.path.join(LOCALE_DIR, f"{code}.json")
        if os.path.isfile(fp):
            try:
                data = json.load(open(fp, "r", encoding="utf-8"))
                if isinstance(data, dict):
                    merged.update({k: v for k, v in data.items() if isinstance(k, str) and isinstance(v, str)})
            except Exception:
                pass
    _I18N = merged
    return _I18N


def tr(key: str, fallback: str, **kwargs) -> str:
    s = _load_i18n().get(key) or fallback
    for k, v in kwargs.items():
        s = s.replace("{" + k + "}", str(v))
    return s


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def get_installed_set() -> set[str]:
    try:
        res = subprocess.run(
            ["pacman", "-Qq"],
            capture_output=True,
            text=True,
            timeout=4,
            check=False,
        )
        return set(res.stdout.splitlines())
    except Exception:
        return set()


def search_pacman(query: str, installed: set[str]) -> list[dict]:
    items = []
    try:
        env = os.environ.copy()
        env["LC_ALL"] = "C"
        res = subprocess.run(
            ["pacman", "-Ss", "--", re.escape(query)],
            capture_output=True,
            text=True,
            timeout=6,
            env=env,
            check=False,
        )
        lines = res.stdout.splitlines()
        i = 0
        while i < len(lines):
            header = lines[i]
            if "/" in header and not header.startswith(" "):
                parts = header.split()
                repo_pkg = parts[0]
                version = parts[1] if len(parts) > 1 else ""
                repo, name = repo_pkg.split("/", 1)
                desc = ""
                if i + 1 < len(lines) and lines[i + 1].startswith(" "):
                    desc = lines[i + 1].strip()
                    i += 1
                items.append({
                    "name": name,
                    "repo": repo,
                    "version": version,
                    "desc": desc,
                    "installed": name in installed,
                    "pop": 0.0,
                })
            i += 1
    except Exception:
        pass
    return items


def search_aur(query: str, installed: set[str]) -> list[dict]:
    items = []
    try:
        url = f"https://aur.archlinux.org/rpc/v5/search/{urllib.parse.quote(query)}"
        req = urllib.request.Request(url, headers={"User-Agent": "Quickshell-PkgTool/1.0"})
        with urllib.request.urlopen(req, timeout=5) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
        for r in data.get("results", [])[:80]:
            name = r.get("Name", "")
            if not name:
                continue
            items.append({
                "name": name,
                "repo": "aur",
                "version": r.get("Version", ""),
                "desc": r.get("Description") or "",
                "installed": name in installed,
                "pop": float(r.get("Popularity") or 0.0),
            })
    except Exception:
        pass
    return items


def cmd_search(query: str):
    q = query.strip()
    if len(q) < 2:
        emit([])
        return

    installed = get_installed_set()
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        f_pac = pool.submit(search_pacman, q, installed)
        f_aur = pool.submit(search_aur, q, installed)
        merged = f_pac.result() + f_aur.result()

    seen = set()
    unique = []
    for item in merged:
        key = (item["repo"], item["name"])
        if key not in seen:
            seen.add(key)
            unique.append(item)

    q_low = q.lower()

    def rank(it):
        n = it["name"].lower()
        exact = 0 if n == q_low else 1
        prefix = 0 if n.startswith(q_low) else 1
        is_aur = 1 if it["repo"] == "aur" else 0
        return (exact, prefix, is_aur, -it["pop"], n)

    unique.sort(key=rank)
    for it in unique:
        it.pop("pop", None)

    emit(unique[:60])


def build_install_cmd(repo: str, pkg: str, upgrade: bool) -> list[str] | None:
    sync_flag = "-Syu" if upgrade else "-S"
    if repo == "aur":
        if shutil.which("yay"):
            return [
                "yay", sync_flag, "--noconfirm", "--needed",
                "--answerdiff", "None", "--answerclean", "None",
                "--sudoloop", "--sudoflags", "-A", pkg,
            ]
        if shutil.which("paru"):
            return [
                "paru", sync_flag, "--noconfirm", "--needed",
                "--skipreview", "--sudoloop", "--sudoflags", "-A", pkg,
            ]
        return None
    return ["sudo", "-A", "pacman", sync_flag, "--noconfirm", "--needed", pkg]


def run_install_stream(cmd: list[str], env: dict[str, str], pkg: str) -> tuple[int, list[str]]:
    proc = subprocess.Popen(
        cmd,
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
    )
    lines: list[str] = []
    if proc.stdout is not None:
        for raw in proc.stdout:
            for chunk in raw.replace("\r", "\n").splitlines():
                clean = ANSI_RE.sub("", chunk).strip()
                if not clean:
                    continue
                emit({"stage": "log", "pkg": pkg, "msg": clean[:110]})
                if not PROGRESS_RE.search(clean):
                    lines.append(clean)
                    if len(lines) > 200:
                        lines = lines[-200:]
    rc = proc.wait()
    return rc, lines


def pick_best_error(lines: list[str]) -> tuple[str, list[str]]:
    err_lines = [ln for ln in lines if ERR_LINE_RE.search(ln) and not GENERIC_TAIL_RE.search(ln)]
    if err_lines:
        return err_lines[0], err_lines
    meaningful = [ln for ln in lines if not GENERIC_TAIL_RE.search(ln)]
    if meaningful:
        return meaningful[-1], meaningful[-12:]
    return (lines[-1] if lines else ""), lines[-12:]


def send_error_notification(pkg: str, rc: int, err_lines: list[str], all_lines: list[str]):
    if not shutil.which("notify-send"):
        return
    body_lines = err_lines[-14:] if err_lines else all_lines[-14:]
    body = "\n".join(body_lines).strip() or tr("pkg_proc_exit_code", "Process exited with code {rc}", rc=rc)
    title = tr("pkg_notify_err_title", "Failed to install {pkg} (code {rc})", pkg=pkg, rc=rc)
    try:
        subprocess.run(
            ["notify-send", "-u", "critical", "-a", "Pacman/AUR", title, body[:1800]],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=2,
            check=False,
        )
    except Exception:
        pass


def cmd_install(repo: str, pkg: str, upgrade: bool = False):
    if not PKG_NAME_RE.match(pkg):
        emit({"stage": "error", "pkg": pkg, "msg": tr("pkg_err_invalid_name", "Invalid package name"), "details": ""})
        sys.exit(1)

    password = sys.stdin.readline().rstrip("\r\n")
    if not password:
        emit({"stage": "auth_error", "pkg": pkg, "msg": tr("pkg_err_enter_pwd", "Enter password")})
        sys.exit(2)

    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime_dir or not os.path.isdir(runtime_dir):
        runtime_dir = "/tmp"

    tmp_dir = tempfile.mkdtemp(prefix="qs_askpass_", dir=runtime_dir)
    os.chmod(tmp_dir, 0o700)

    def cleanup():
        shutil.rmtree(tmp_dir, ignore_errors=True)

    atexit.register(cleanup)
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *_: (cleanup(), sys.exit(143)))

    pw_file = os.path.join(tmp_dir, "pw")
    askpass_file = os.path.join(tmp_dir, "askpass.sh")

    fd = os.open(pw_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(password + "\n")

    fd_sh = os.open(askpass_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o700)
    with os.fdopen(fd_sh, "w", encoding="utf-8") as f:
        f.write(f"#!/bin/sh\nexec cat '{pw_file}'\n")
    os.chmod(askpass_file, stat.S_IRWXU)

    env = os.environ.copy()
    env["SUDO_ASKPASS"] = askpass_file
    env["PACMAN_AUTH"] = "sudo -A"

    emit({"stage": "auth", "pkg": pkg, "msg": tr("pkg_checking_pwd", "Checking password...")})
    auth_res = subprocess.run(
        ["sudo", "-k", "-A", "-v"],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    if auth_res.returncode != 0:
        emit({"stage": "auth_error", "pkg": pkg, "msg": tr("pkg_err_wrong_pwd", "Wrong password")})
        sys.exit(2)

    cmd = build_install_cmd(repo, pkg, upgrade)
    if cmd is None:
        msg = tr("pkg_err_no_aur_helper", "No AUR helper found (yay or paru)")
        emit({"stage": "error", "pkg": pkg, "msg": msg, "details": msg})
        sys.exit(1)

    emit({"stage": "authed", "pkg": pkg, "msg": tr("pkg_installing", "Installing {name}...", name=pkg)})
    rc, all_lines = run_install_stream(cmd, env, pkg)

    if rc != 0 and not upgrade and any(STALE_DB_RE.search(ln) for ln in all_lines):
        emit({"stage": "log", "pkg": pkg, "msg": tr("pkg_stale_db_retry", "Database stale (404), syncing (-Syu)...")})
        retry_cmd = build_install_cmd(repo, pkg, True)
        if retry_cmd is not None:
            rc2, retry_lines = run_install_stream(retry_cmd, env, pkg)
            rc = rc2
            all_lines = all_lines[-20:] + [tr("pkg_retry_syu_header", "--- Retry with -Syu ---")] + retry_lines

    if rc == 0:
        emit({"stage": "done", "pkg": pkg, "msg": tr("pkg_installed_msg", "Installed: {name}", name=pkg)})
        sys.exit(0)

    best, err_lines = pick_best_error(all_lines)
    detail = f": {best[:100]}" if best else ""
    short_msg = tr("pkg_err_code", "Error (code {rc}){detail}", rc=rc, detail=detail)
    full_log = "\n".join(all_lines[-100:]) if all_lines else short_msg

    send_error_notification(pkg, rc, err_lines, all_lines)
    emit({"stage": "error", "pkg": pkg, "msg": short_msg, "details": full_log})
    sys.exit(rc or 1)


def main():
    if len(sys.argv) < 2:
        sys.exit(1)
    mode = sys.argv[1]
    if mode == "search":
        cmd_search(" ".join(sys.argv[2:]))
    elif mode == "install" and len(sys.argv) >= 4:
        upgrade = "--upgrade" in sys.argv[4:]
        cmd_install(sys.argv[2], sys.argv[3], upgrade=upgrade)
    else:
        sys.exit(1)


if __name__ == "__main__":
    main()
