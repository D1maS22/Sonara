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

ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
PKG_NAME_RE = re.compile(r"^[a-zA-Z0-9@._+-]+$")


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


def cmd_install(repo: str, pkg: str):
    if not PKG_NAME_RE.match(pkg):
        emit({"stage": "error", "pkg": pkg, "msg": "Недопустимое имя пакета"})
        sys.exit(1)

    password = sys.stdin.readline().rstrip("\r\n")
    if not password:
        emit({"stage": "auth_error", "pkg": pkg, "msg": "Введите пароль"})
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

    emit({"stage": "auth", "pkg": pkg, "msg": "Проверка пароля..."})
    auth_res = subprocess.run(
        ["sudo", "-k", "-A", "-v"],
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    if auth_res.returncode != 0:
        emit({"stage": "auth_error", "pkg": pkg, "msg": "Неверный пароль"})
        sys.exit(2)

    if repo == "aur":
        if shutil.which("yay"):
            cmd = [
                "yay", "-S", "--noconfirm", "--needed",
                "--answerdiff", "None", "--answerclean", "None",
                "--sudoloop", "--sudoflags", "-A", pkg,
            ]
        elif shutil.which("paru"):
            cmd = [
                "paru", "-S", "--noconfirm", "--needed",
                "--skipreview", "--sudoloop", "--sudoflags", "-A", pkg,
            ]
        else:
            emit({"stage": "error", "pkg": pkg, "msg": "Не найден AUR-хелпер (yay или paru)"})
            sys.exit(1)
    else:
        cmd = ["sudo", "-A", "pacman", "-S", "--noconfirm", "--needed", pkg]

    emit({"stage": "authed", "pkg": pkg, "msg": f"Установка {pkg}..."})

    proc = subprocess.Popen(
        cmd,
        env=env,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
    )

    last_line = ""
    if proc.stdout is not None:
        for raw in proc.stdout:
            clean = ANSI_RE.sub("", raw).strip()
            if clean:
                last_line = clean
                emit({"stage": "log", "pkg": pkg, "msg": clean[:90]})

    rc = proc.wait()
    if rc == 0:
        emit({"stage": "done", "pkg": pkg, "msg": f"Установлено: {pkg}"})
        sys.exit(0)
    else:
        detail = f": {last_line[:60]}" if last_line else ""
        emit({"stage": "error", "pkg": pkg, "msg": f"Ошибка (код {rc}){detail}"})
        sys.exit(rc or 1)


def main():
    if len(sys.argv) < 2:
        sys.exit(1)
    mode = sys.argv[1]
    if mode == "search":
        cmd_search(" ".join(sys.argv[2:]))
    elif mode == "install" and len(sys.argv) >= 4:
        cmd_install(sys.argv[2], sys.argv[3])
    else:
        sys.exit(1)


if __name__ == "__main__":
    main()
