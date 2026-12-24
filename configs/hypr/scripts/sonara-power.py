#!/usr/bin/env python3
"""
Контроллер режимов питания Sonara (Lua-Hyprland + стандартный Hyprland):
  sonara-power.py <power-saver|balanced|performance> [--json]
  sonara-power.py status
"""
import glob
import json
import os
import re
import socket
import subprocess
import sys
from pathlib import Path
from typing import Any

HOME = Path.home()
HYPR_DIR = HOME / ".config" / "hypr"
HYPR_LUA = HYPR_DIR / "hyprland.lua"
POWER_LUA = HYPR_DIR / "power_override.lua"
STATE_JSON = HOME / ".config" / "sonara" / "state.json"
BRIDGE_CMD = Path("/tmp/qs_bridge_cmd")
STATUS_FILE = Path("/tmp/qs_power_status.json")
MPV_SOCK = Path("/tmp/mpvpaper.sock")
WP_MANUAL_PAUSE = Path("/tmp/qs_wp_paused")
WP_ECO_PAUSE = Path("/tmp/qs_wp_eco_paused")

MODE_RE = re.compile(r"^(\d+)x(\d+)@([0-9]+(?:\.[0-9]+)?)Hz$")


def run_cmd(cmd: list[str], timeout: float = 4.0) -> tuple[int, str, str]:
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)


def read_state() -> dict[str, Any]:
    st: dict[str, Any] = {
        "powerAdaptiveHz": True,
        "powerVrr": True,
        "powerEcoEffects": True,
        "powerEcoPauseMedia": True,
    }
    if STATE_JSON.is_file():
        try:
            raw = json.loads(STATE_JSON.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                st.update(raw)
        except Exception:
            pass
    return st


def is_on_battery() -> bool:
    for p in glob.glob("/sys/class/power_supply/BAT*/status"):
        try:
            if Path(p).read_text(encoding="utf-8").strip().startswith("Discharging"):
                return True
        except Exception:
            pass
    return False


def read_current_profile() -> str:
    rc, out, _ = run_cmd(["powerprofilesctl", "get"], timeout=2.0)
    if rc == 0 and out in ("power-saver", "balanced", "performance"):
        return out
    try:
        epp = Path("/sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference").read_text().strip()
        if epp == "power":
            return "power-saver"
        if epp == "performance":
            return "performance"
    except Exception:
        pass
    return "balanced"


def read_nvidia_runtime_status() -> str:
    for dev in glob.glob("/sys/bus/pci/devices/*"):
        try:
            v = Path(dev, "vendor").read_text().strip()
            c = Path(dev, "class").read_text().strip()
            if v == "0x10de" and c.startswith("0x03"):
                rs = Path(dev, "power", "runtime_status")
                return rs.read_text().strip() if rs.is_file() else "active"
        except Exception:
            continue
    return "none"


def read_cpu_turbo() -> str:
    p_intel = Path("/sys/devices/system/cpu/intel_pstate/no_turbo")
    if p_intel.is_file():
        try:
            return "off" if p_intel.read_text().strip() == "1" else "on"
        except Exception:
            pass
    p_amd = Path("/sys/devices/system/cpu/cpufreq/boost")
    if p_amd.is_file():
        try:
            return "on" if p_amd.read_text().strip() == "1" else "off"
        except Exception:
            pass
    return "unknown"


def read_rapl_pl1_w() -> float | None:
    p = Path("/sys/class/powercap/intel-rapl:0/constraint_0_power_limit_uw")
    if p.is_file():
        try:
            return round(int(p.read_text().strip()) / 1_000_000.0, 1)
        except Exception:
            pass
    return None


def parse_vrr_capable_text() -> dict[str, bool]:
    """Читает vrrCapable из текстового hyprctl monitors (на случай если его нет в -j)."""
    rc, out, _ = run_cmd(["hyprctl", "monitors"], timeout=2.5)
    res: dict[str, bool] = {}
    if rc != 0 or not out:
        return res
    cur_name = ""
    for line in out.splitlines():
        m_mon = re.match(r"^Monitor\s+(\S+)\s+\(", line)
        if m_mon:
            cur_name = m_mon.group(1)
            continue
        if cur_name and "vrrCapable:" in line:
            val = line.split("vrrCapable:", 1)[1].strip().lower()
            res[cur_name] = val in ("yes", "true", "1")
    return res


def read_monitors_enriched() -> list[dict[str, Any]]:
    rc, out, _ = run_cmd(["hyprctl", "monitors", "-j"], timeout=2.5)
    mons: list[dict[str, Any]] = []
    if rc == 0 and out:
        try:
            mons = json.loads(out)
        except Exception:
            mons = []
    vrr_map = parse_vrr_capable_text()
    for m in mons:
        name = m.get("name", "")
        hw = m.get("hardwareDetails")
        vc = m.get("vrrCapable")
        if vc is None and isinstance(hw, dict):
            vc = hw.get("vrrCapable")
        if vc is None and name in vrr_map:
            vc = vrr_map[name]
        m["_vrrCapable"] = bool(vc)
    return mons


def mpv_set_pause(paused: bool) -> bool:
    if not MPV_SOCK.exists():
        return False
    payload = json.dumps({"command": ["set_property", "pause", paused]}) + "\n"
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(0.35)
        s.connect(str(MPV_SOCK))
        s.sendall(payload.encode("utf-8"))
        s.close()
        return True
    except Exception:
        return False


def pick_target_hz(rates: list[float], mode: str, on_bat: bool) -> float:
    if not rates:
        return 60.0
    if len(rates) == 1:
        return rates[0]
    lo = rates[0]
    hi = rates[-1]
    if mode == "power-saver":
        return lo
    if mode == "performance":
        return hi
    mids = [r for r in rates if (lo + 2.0) < r <= 122.0]
    if mids:
        return mids[-1]
    return lo if on_bat else hi


def lua_str(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_power_lua(mode: str, blur_on: bool, shadow_on: bool, borderangle_on: bool, vrr_val: int, mon_specs: list[dict[str, Any]]) -> None:
    lines = [
        f"-- Auto-generated by sonara-power.py (mode: {mode})",
        "return {",
        f"  mode = {lua_str(mode)},",
        f"  blur = {'true' if blur_on else 'false'},",
        f"  shadow = {'true' if shadow_on else 'false'},",
        f"  borderangle = {'true' if borderangle_on else 'false'},",
        f"  vrr = {int(vrr_val)},",
        "  monitors = {",
    ]
    for ms in mon_specs:
        sc = ms["scale"]
        sc_s = str(int(sc)) if float(sc).is_integer() else f"{float(sc):.2f}"
        parts = [
            f"output = {lua_str(ms['name'])}",
            f"mode = {lua_str(ms['mode'])}",
            f"position = {lua_str(ms['position'])}",
            f"scale = {sc_s}",
        ]
        if ms.get("transform"):
            parts.append(f"transform = {int(ms['transform'])}")
        lines.append("    { " + ", ".join(parts) + " },")
    lines.append("  },")
    lines.append("}")
    tmp = POWER_LUA.with_suffix(".lua.tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.replace(tmp, POWER_LUA)


def apply_hypr_profile(mode: str, st: dict[str, Any], on_bat: bool) -> dict[str, Any]:
    eco_fx = bool(st.get("powerEcoEffects", True))
    blur_on = not (eco_fx and mode == "power-saver")
    shadow_on = not (eco_fx and mode == "power-saver")
    borderangle_on = not (eco_fx and mode == "power-saver")

    monitors = read_monitors_enriched()
    any_vrr = any(m.get("_vrrCapable") for m in monitors if not m.get("disabled"))

    if st.get("powerVrr", True) and any_vrr:
        vrr_val = 0 if mode == "power-saver" else (1 if mode == "balanced" else 2)
    else:
        vrr_val = 0

    mon_report: list[dict[str, Any]] = []
    mon_specs: list[dict[str, Any]] = []

    if st.get("powerAdaptiveHz", True):
        for m in monitors:
            if m.get("disabled"):
                continue
            name = m.get("name", "")
            w = int(m.get("width", 0) or 0)
            h = int(m.get("height", 0) or 0)
            cur_rr = float(m.get("refreshRate", 0.0) or 0.0)
            x = int(m.get("x", 0) or 0)
            y = int(m.get("y", 0) or 0)
            scale = float(m.get("scale", 1.0) or 1.0)
            transform = int(m.get("transform", 0) or 0)
            if not name or w <= 0 or h <= 0:
                continue

            rates: list[float] = []
            for ms in (m.get("availableModes") or []):
                mm = MODE_RE.match(str(ms).strip())
                if not mm:
                    continue
                if int(mm.group(1)) == w and int(mm.group(2)) == h:
                    rr = float(mm.group(3))
                    if all(abs(rr - prev) > 0.5 for prev in rates):
                        rates.append(rr)
            rates.sort()
            if not rates:
                continue

            target_rr = pick_target_hz(rates, mode, on_bat)
            changed = abs(cur_rr - target_rr) > 1.5
            mon_specs.append({
                "name": name,
                "mode": f"{w}x{h}@{target_rr:.2f}",
                "position": f"{x}x{y}",
                "scale": scale,
                "transform": transform,
                "changed": changed,
            })
            mon_report.append({
                "name": name,
                "fromHz": round(cur_rr, 2),
                "toHz": round(target_rr, 2),
                "changed": changed,
                "vrrCapable": bool(m.get("_vrrCapable")),
            })

    method = "none"
    if HYPR_LUA.is_file():
        write_power_lua(mode, blur_on, shadow_on, borderangle_on, vrr_val, mon_specs)
        rc, out, err = run_cmd(["hyprctl", "reload"], timeout=4.0)
        method = "lua-reload" if rc == 0 else f"lua-reload-err:{err or out}"
    else:
        batch = [
            f"keyword decoration:blur:enabled {'true' if blur_on else 'false'}",
            f"keyword decoration:shadow:enabled {'true' if shadow_on else 'false'}",
            f"keyword misc:vrr {vrr_val}",
        ]
        if borderangle_on:
            batch.append("keyword animation borderangle,1,100,linear,loop")
        else:
            batch.append("keyword animation borderangle,0")
        for ms in mon_specs:
            if ms["changed"]:
                spec = f"{ms['name']},{ms['mode']},{ms['position']},{ms['scale']}"
                if ms["transform"]:
                    spec += f",transform,{ms['transform']}"
                batch.append(f"keyword monitor {spec}")
        rc, _, _ = run_cmd(["hyprctl", "--batch", "; ".join(batch)], timeout=3.0)
        method = "batch" if rc == 0 else "batch-err"

    return {
        "method": method,
        "effects": "eco-minimal" if not blur_on else "full",
        "vrr": vrr_val,
        "monitors": mon_report,
    }


def apply_mode(mode: str) -> dict[str, Any]:
    st = read_state()
    on_bat = is_on_battery()

    hw_rc, _, hw_err = run_cmd(["sudo", "-n", "/usr/local/bin/set-power-mode", mode], timeout=5.0)
    hw_method = "set-power-mode"
    if hw_rc != 0:
        hw_rc, _, hw_err = run_cmd(["powerprofilesctl", "set", mode], timeout=3.0)
        hw_method = "powerprofilesctl"

    hypr_rep = apply_hypr_profile(mode, st, on_bat)

    mpv_state = "unchanged"
    if st.get("powerEcoPauseMedia", True):
        if mode == "power-saver":
            if MPV_SOCK.exists() and not WP_MANUAL_PAUSE.exists():
                if mpv_set_pause(True):
                    WP_ECO_PAUSE.touch()
                    mpv_state = "paused"
        else:
            if WP_ECO_PAUSE.exists():
                WP_ECO_PAUSE.unlink(missing_ok=True)
                if not WP_MANUAL_PAUSE.exists() and mpv_set_pause(False):
                    mpv_state = "resumed"

    try:
        BRIDGE_CMD.write_text("refresh_fast", encoding="utf-8")
    except Exception:
        pass

    result = {
        "ok": hw_rc == 0,
        "mode": mode,
        "onBattery": on_bat,
        "hwMethod": hw_method,
        "hwError": hw_err if hw_rc != 0 else "",
        "cpuTurbo": read_cpu_turbo(),
        "cpuPl1W": read_rapl_pl1_w(),
        "nvidiaStatus": read_nvidia_runtime_status(),
        "hypr": hypr_rep,
        "mpvpaper": mpv_state,
    }
    try:
        STATUS_FILE.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    except Exception:
        pass
    return result


def cmd_status() -> dict[str, Any]:
    mons_raw = read_monitors_enriched()
    mons = [
        {
            "name": m.get("name"),
            "hz": round(float(m.get("refreshRate", 0)), 2),
            "vrr": m.get("vrr"),
            "vrrCapable": bool(m.get("_vrrCapable")),
        }
        for m in mons_raw
    ]
    def read_hypr_bool(opt: str):
        rc_o, out_o, _ = run_cmd(["hyprctl", "getoption", opt, "-j"], timeout=2.0)
        if rc_o != 0 or not out_o:
            return None
        try:
            j = json.loads(out_o)
            if "bool" in j:
                return bool(j["bool"])
            if "int" in j:
                return bool(j["int"])
        except Exception:
            pass
        return None
    blur_on = read_hypr_bool("decoration:blur:enabled")
    shadow_on = read_hypr_bool("decoration:shadow:enabled")
    _, vrr_out, _ = run_cmd(["hyprctl", "getoption", "misc:vrr", "-j"], timeout=2.0)
    vrr_opt = None
    try:
        vrr_opt = int(json.loads(vrr_out).get("int", 0))
    except Exception:
        pass
    return {
        "mode": read_current_profile(),
        "onBattery": is_on_battery(),
        "cpuTurbo": read_cpu_turbo(),
        "cpuPl1W": read_rapl_pl1_w(),
        "nvidiaStatus": read_nvidia_runtime_status(),
        "blurEnabled": blur_on,
        "shadowEnabled": shadow_on,
        "miscVrr": vrr_opt,
        "monitors": mons,
    }


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "status":
        print(json.dumps(cmd_status(), ensure_ascii=False, indent=2))
        return 0

    mode = args[0]
    if mode not in ("power-saver", "balanced", "performance"):
        print(json.dumps({"ok": False, "error": f"invalid mode: {mode}"}, ensure_ascii=False))
        return 1

    res = apply_mode(mode)
    if "--json" in args:
        print(json.dumps(res, ensure_ascii=False))
    return 0 if res.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
