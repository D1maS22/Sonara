#!/usr/bin/env python3
import concurrent.futures
import glob
import json
import os
import re
import subprocess
import sys

CMD_FILE = "/tmp/qs_bridge_cmd"


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def notify_bridge():
    try:
        with open(CMD_FILE, "w", encoding="utf-8") as f:
            f.write("refresh_fast")
    except Exception:
        pass


def run_cmd(cmd: list[str], timeout: float = 10.0) -> tuple[int, str, str]:
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    try:
        res = subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout, env=env, check=False
        )
        return res.returncode, res.stdout.strip(), res.stderr.strip()
    except subprocess.TimeoutExpired:
        return 124, "", "__TIMEOUT__"
    except Exception as e:
        return 1, "", str(e)


def split_nmcli(line: str) -> list[str]:
    parts: list[str] = []
    buf: list[str] = []
    esc = False
    for ch in line:
        if esc:
            buf.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            parts.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
    parts.append("".join(buf))
    return parts


def get_saved_wifi_ssids() -> set[str]:
    rc, out, _ = run_cmd(["nmcli", "-t", "-e", "yes", "-f", "NAME,TYPE", "connection", "show"], timeout=4)
    saved: set[str] = set()
    if rc != 0:
        return saved
    for ln in out.splitlines():
        p = split_nmcli(ln)
        if len(p) >= 2 and p[1] == "802-11-wireless":
            saved.add(p[0])
    return saved


def wifi_list(rescan: bool = False):
    _, radio, _ = run_cmd(["nmcli", "radio", "wifi"], timeout=3)
    enabled = (radio.strip().lower() == "enabled")
    if not enabled:
        emit({"ok": True, "enabled": False, "networks": []})
        return

    saved = get_saved_wifi_ssids()
    flag = "yes" if rescan else "no"
    rc, out, err = run_cmd(
        ["nmcli", "-t", "-e", "yes", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "dev", "wifi", "list", "--rescan", flag],
        timeout=15 if rescan else 5,
    )
    if rc != 0 and rescan:
        rc, out, err = run_cmd(
            ["nmcli", "-t", "-e", "yes", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "dev", "wifi", "list", "--rescan", "no"],
            timeout=5,
        )

    by_ssid: dict[str, dict] = {}
    for ln in out.splitlines():
        p = split_nmcli(ln)
        if len(p) < 5:
            continue
        in_use = (p[0].strip() == "*")
        ssid = p[1].strip()
        if not ssid:
            continue
        try:
            sig = int(p[2].strip())
        except ValueError:
            sig = 0
        sec = p[3].strip()
        secured = bool(sec and sec != "--")
        freq_raw = p[4].strip()
        m_freq = re.search(r"(\d+)", freq_raw)
        mhz = int(m_freq.group(1)) if m_freq else 0
        band = "6G" if mhz >= 5900 else ("5G" if mhz >= 4900 else ("2.4G" if mhz > 0 else ""))

        entry = {
            "ssid": ssid,
            "signal": sig,
            "security": sec if secured else "",
            "secured": secured,
            "connected": in_use,
            "saved": ssid in saved,
            "band": band,
        }
        prev = by_ssid.get(ssid)
        if prev is None or (in_use and not prev["connected"]) or (in_use == prev["connected"] and sig > prev["signal"]):
            by_ssid[ssid] = entry

    nets = sorted(
        by_ssid.values(),
        key=lambda x: (0 if x["connected"] else 1, 0 if x["saved"] else 1, -x["signal"], x["ssid"].lower()),
    )
    emit({"ok": True, "enabled": True, "networks": nets, "error": "" if rc == 0 else err})


def wifi_toggle(state: str):
    target = "on" if state == "on" else "off"
    run_cmd(["nmcli", "radio", "wifi", target], timeout=5)
    notify_bridge()
    wifi_list(rescan=False)


def err_payload(rc: int, out: str, err: str, fallback_code: str, extra: dict | None = None) -> dict:
    payload: dict = {"ok": False}
    if extra:
        payload.update(extra)
    if rc == 124 or err == "__TIMEOUT__":
        payload["err_code"] = "net_err_timeout"
        payload["error"] = "Command timed out"
    elif err or out:
        payload["error"] = err or out
    else:
        payload["err_code"] = fallback_code
        payload["error"] = fallback_code
    return payload


def wifi_connect(ssid: str, read_pass: bool):
    password = sys.stdin.readline().rstrip("\r\n") if read_pass else ""
    saved = get_saved_wifi_ssids()

    if password:
        if ssid in saved:
            run_cmd(["nmcli", "connection", "delete", "id", ssid], timeout=5)
        rc, out, err = run_cmd(["nmcli", "dev", "wifi", "connect", ssid, "password", password], timeout=25)
    elif ssid in saved:
        rc, out, err = run_cmd(["nmcli", "connection", "up", "id", ssid], timeout=20)
    else:
        rc, out, err = run_cmd(["nmcli", "dev", "wifi", "connect", ssid], timeout=20)

    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_wifi_connected", "target": ssid, "msg": f"Connected to {ssid}"})
        return

    low = (err + " " + out).lower()
    need_pw = any(k in low for k in ("secrets were required", "no secrets", "password", "802-11-wireless-security"))
    emit(err_payload(rc, out, err, "net_err_connect_failed", {"need_password": need_pw, "target": ssid}))


def wifi_disconnect(ssid: str):
    rc, out, err = run_cmd(["nmcli", "connection", "down", "id", ssid], timeout=8)
    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_wifi_disconnected", "target": ssid, "msg": f"Disconnected: {ssid}"})
    else:
        emit(err_payload(rc, out, err, "net_err_connect_failed", {"target": ssid}))


def wifi_forget(ssid: str):
    rc, out, err = run_cmd(["nmcli", "connection", "delete", "id", ssid], timeout=8)
    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_wifi_forgot", "target": ssid, "msg": f"Forgot network: {ssid}"})
    else:
        emit(err_payload(rc, out, err, "common_error", {"target": ssid}))


def bt_rfkill_blocked() -> bool | None:
    found = False
    for rdir in glob.glob("/sys/class/rfkill/rfkill*"):
        try:
            with open(os.path.join(rdir, "type")) as ft:
                if ft.read().strip() != "bluetooth":
                    continue
            found = True
            with open(os.path.join(rdir, "soft")) as fs, open(os.path.join(rdir, "hard")) as fh:
                if fs.read().strip() == "0" and fh.read().strip() == "0":
                    return False
        except Exception:
            continue
    return True if found else None


def fetch_bt_device_info(mac: str, fallback_name: str) -> dict | None:
    rc, out, _ = run_cmd(["bluetoothctl", "info", mac], timeout=2.5)
    if rc != 0:
        return None
    name = fallback_name
    icon = ""
    connected = paired = trusted = False
    battery = -1
    for ln in out.splitlines():
        s = ln.strip()
        if s.startswith("Alias:"):
            name = s.split(":", 1)[1].strip() or name
        elif s.startswith("Icon:"):
            icon = s.split(":", 1)[1].strip()
        elif s.startswith("Connected:"):
            connected = ("yes" in s)
        elif s.startswith("Paired:"):
            paired = ("yes" in s)
        elif s.startswith("Trusted:"):
            trusted = ("yes" in s)
        elif s.startswith("Battery Percentage:"):
            m = re.search(r"\((\d+)\)", s)
            if m:
                battery = int(m.group(1))
    if not paired and not connected and name.replace("-", ":").upper() == mac.upper():
        return None
    return {
        "mac": mac,
        "name": name,
        "icon": icon,
        "connected": connected,
        "paired": paired,
        "trusted": trusted,
        "battery": battery,
    }


def bt_list():
    if bt_rfkill_blocked() is True:
        emit({"ok": True, "powered": False, "devices": []})
        return
    _, show_out, _ = run_cmd(["bluetoothctl", "show"], timeout=2.5)
    powered = ("Powered: yes" in show_out)
    if not powered:
        emit({"ok": True, "powered": False, "devices": []})
        return

    _, dev_out, _ = run_cmd(["bluetoothctl", "devices"], timeout=3.0)
    raw_devs: list[tuple[str, str]] = []
    for ln in dev_out.splitlines():
        m = re.match(r"^Device\s+([0-9A-Fa-f:]{17})\s+(.*)$", ln.strip())
        if m:
            raw_devs.append((m.group(1), m.group(2).strip()))

    devices: list[dict] = []
    if raw_devs:
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            futs = [pool.submit(fetch_bt_device_info, mac, nm) for mac, nm in raw_devs]
            for f in futs:
                info = f.result()
                if info is not None:
                    devices.append(info)

    devices.sort(key=lambda d: (0 if d["connected"] else 1, 0 if d["paired"] else 1, d["name"].lower()))
    emit({"ok": True, "powered": True, "devices": devices})


def bt_scan():
    run_cmd(["bluetoothctl", "--timeout", "5", "scan", "on"], timeout=7.0)
    bt_list()


def bt_toggle(state: str):
    if state == "on":
        run_cmd(["rfkill", "unblock", "bluetooth"], timeout=3)
        run_cmd(["bluetoothctl", "power", "on"], timeout=5)
    else:
        run_cmd(["bluetoothctl", "power", "off"], timeout=5)
    notify_bridge()
    bt_list()


def bt_connect(mac: str):
    _, info_out, _ = run_cmd(["bluetoothctl", "info", mac], timeout=3)
    if "Paired: yes" not in info_out:
        rc_p, out_p, err_p = run_cmd(["bluetoothctl", "pair", mac], timeout=18)
        if rc_p != 0 and "AlreadyExists" not in (out_p + err_p):
            notify_bridge()
            emit(err_payload(rc_p, out_p, err_p, "net_err_bt_pair_failed"))
            return
        run_cmd(["bluetoothctl", "trust", mac], timeout=5)

    rc, out, err = run_cmd(["bluetoothctl", "connect", mac], timeout=15)
    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_bt_connected", "msg": "Device connected"})
    else:
        emit(err_payload(rc, out, err, "net_err_connect_failed"))


def bt_disconnect(mac: str):
    rc, out, err = run_cmd(["bluetoothctl", "disconnect", mac], timeout=8)
    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_bt_disconnected", "msg": "Device disconnected"})
    else:
        emit(err_payload(rc, out, err, "common_error"))


def bt_remove(mac: str):
    rc, out, err = run_cmd(["bluetoothctl", "remove", mac], timeout=8)
    notify_bridge()
    if rc == 0:
        emit({"ok": True, "msg_code": "net_msg_bt_removed", "msg": "Device removed"})
    else:
        emit(err_payload(rc, out, err, "common_error"))


def main():
    if len(sys.argv) < 2:
        sys.exit(1)
    cmd = sys.argv[1]
    if cmd == "wifi_list":
        wifi_list(rescan=False)
    elif cmd == "wifi_scan":
        wifi_list(rescan=True)
    elif cmd == "wifi_toggle" and len(sys.argv) >= 3:
        wifi_toggle(sys.argv[2])
    elif cmd == "wifi_connect" and len(sys.argv) >= 3:
        wifi_connect(sys.argv[2], "--stdin-pass" in sys.argv[3:])
    elif cmd == "wifi_disconnect" and len(sys.argv) >= 3:
        wifi_disconnect(sys.argv[2])
    elif cmd == "wifi_forget" and len(sys.argv) >= 3:
        wifi_forget(sys.argv[2])
    elif cmd == "bt_list":
        bt_list()
    elif cmd == "bt_scan":
        bt_scan()
    elif cmd == "bt_toggle" and len(sys.argv) >= 3:
        bt_toggle(sys.argv[2])
    elif cmd == "bt_connect" and len(sys.argv) >= 3:
        bt_connect(sys.argv[2])
    elif cmd == "bt_disconnect" and len(sys.argv) >= 3:
        bt_disconnect(sys.argv[2])
    elif cmd == "bt_remove" and len(sys.argv) >= 3:
        bt_remove(sys.argv[2])
    else:
        sys.exit(1)


if __name__ == "__main__":
    main()
