pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: root

    // Универсальные пути Sonara и данные личности (читаются из persona.json)
    readonly property string bridgeDir: Quickshell.env("SONARA_BRIDGE_DIR") || (Quickshell.env("HOME") + "/.local/share/sonara/bridge")
    readonly property string ambiBin: Quickshell.env("SONARA_AMBI_BIN") || (Quickshell.env("HOME") + "/.local/bin/sonara-ambi")
    property string assistantName: "Sonara"
    property string assistantBadge: "{S}"
    property string userName: Quickshell.env("USER") || "User"
    property string daemonSock: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/sonara.sock"
    property var kbLayouts: ["US"]

    readonly property int barH: 30
    readonly property int bd: 2
    readonly property int arcW: 14
    readonly property int leftOffset: 58
    readonly property int rightOffset: 58
    readonly property int drawerW: 340

    // Динамическое расположение интерфейса и режим рабочих столов
    property string barPos: "bottom"      // "bottom" | "top"
    property string drawerSide: "right"   // "right"  | "left"
    property string wsMode: "grid"        // "grid"   | "strip"

    property bool layoutSwitching: false
    property string pendingBarPos: ""
    property string pendingDrawerSide: ""
    signal closeAllPopups()

    readonly property color bg: "#000000"
    property color accent: "#b3c5ff"
    property color accentDim: "#40b3c5ff"
    property color dim: "#c5c6d0"

    property int activeRightMods: 0
    onActiveRightModsChanged: {
        sh(activeRightMods > 0 ? "makoctl mode -a qs-hide" : "makoctl mode -r qs-hide")
    }
    property int activeDrawerSideMods: 0

    property bool isDrawerActive: false
    property bool drawerOpen: false
    onDrawerOpenChanged: syncDrawerWidthFile()
    onDrawerSideChanged: syncDrawerWidthFile()
    property bool drawerMapped: false
    property string drawerTab: "apps"

    function syncDrawerWidthFile() {
        const w = (drawerOpen && drawerSide === "right") ? drawerW : 0
        sh("printf '%d' " + w + " > /tmp/qs_drawer_w")
    }

    // 12 модулей: 0..2 левые, 3 = центр (питание), 4..11 = 8 правых (11 = часы/календарь)
    property var modMapped: [false, false, false, false, false, false, false, false, false, false, false, false]
    property var modHeights: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    readonly property var leftModW: [216, 104, 164]
    readonly property var leftModX: [58, 274, 378]
    readonly property int centerModW: 184
    readonly property var rightModW: [80, 78, 78, 78, 86, 88, 84, 206]
    readonly property var rightModMargin: [756, 678, 600, 522, 436, 348, 264, 58]

    function setModMapped(idx, val) {
        let copy = modMapped.slice()
        copy[idx] = val
        modMapped = copy
    }

    function setModHeight(idx, h) {
        if (Math.abs((modHeights[idx] || 0) - h) < 0.25) return
        let copy = modHeights.slice()
        copy[idx] = h
        modHeights = copy
    }

    function resetAllModState() {
        modMapped = [false, false, false, false, false, false, false, false, false, false, false, false]
        modHeights = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        activeRightMods = 0
        activeDrawerSideMods = 0
    }

    function saveLayoutState() {
        const payload = JSON.stringify({
            barPos: barPos,
            drawerSide: drawerSide,
            wsMode: wsMode
        })
        const script = [
            "import pathlib, sys",
            "d = pathlib.Path.home() / '.cache'",
            "d.mkdir(parents=True, exist_ok=True)",
            "(d / 'qs_layout.json').write_text(sys.argv[1], encoding='utf-8')",
            "(d / 'qs_ws_mode').write_text(sys.argv[2] + '\\n', encoding='utf-8')"
        ].join("\n")
        Quickshell.execDetached(["python3", "-c", script, payload, wsMode])
    }

    Timer {
        id: layoutSwitchTimer
        interval: 40
        onTriggered: {
            if (root.pendingBarPos !== "") {
                root.barPos = root.pendingBarPos
                root.pendingBarPos = ""
            }
            if (root.pendingDrawerSide !== "") {
                root.drawerSide = root.pendingDrawerSide
                root.pendingDrawerSide = ""
            }
            root.saveLayoutState()
            root.layoutSwitching = false
        }
    }

    function toggleBarPos() {
        if (layoutSwitching) return
        closeAllPopups()
        resetAllModState()
        const nextPos = (barPos === "bottom") ? "top" : "bottom"
        pendingBarPos = nextPos
        layoutSwitching = true
        layoutSwitchTimer.restart()
        triggerToast(nextPos === "top" ? "\uf077" : "\uf078",
                     nextPos === "top" ? "Бар: Сверху" : "Бар: Снизу", false, false)
    }

    function toggleDrawerSide() {
        if (layoutSwitching) return
        closeAllPopups()
        resetAllModState()
        const nextSide = (drawerSide === "right") ? "left" : "right"
        pendingDrawerSide = nextSide
        layoutSwitching = true
        layoutSwitchTimer.restart()
        triggerToast(nextSide === "left" ? "\uf053" : "\uf054",
                     nextSide === "left" ? "Шторка: Слева" : "Шторка: Справа", false, false)
    }

    function setWsMode(mode) {
        if (mode !== "grid" && mode !== "strip") return
        if (wsMode === mode) return
        wsMode = mode
        saveLayoutState()
        triggerToast(mode === "grid" ? "\uf009" : "\uf0c9",
                     mode === "grid" ? "Столы: Сетка 3×3" : "Столы: Лента 1..9", false, false)
    }

    property int focusedId: 1
    property string activeWin: ""
    property string timeStr: ""
    property string langText: "\uf0ac EN"
    property string wallText: "\uf03e Обои"
    property string wifiText: "\uf1eb Off"
    property string btText: "\uf294 Off"
    property string briText: "\uf185 100%"
    property string volText: "\uf028 0%"
    property string micText: "\uf130 0%"
    property string notifText: "\uf0f3 0"
    property string batText: "🔋 ..."
    property string powerProfile: "balanced"

    function setPowerProfile(mode, label) {
        powerProfile = mode
        triggerToast("\uf0e7 Питание", label, false, false)
        sh("powerprofilesctl set " + mode + " && printf 'refresh_fast' > /tmp/qs_bridge_cmd")
    }

    property var wallpapers: []
    property string wallTab: "img"
    property var videoWallpapers: []
    property bool wpMuted: false
    property bool wpPaused: false
    property bool wpAuto: false
    property int wpImgIntervalSec: 300

    Component.onCompleted: sh("rm -f /tmp/qs_wp_auto; printf '%d' " + wpImgIntervalSec + " > /tmp/qs_wp_interval; printf '0' > /tmp/qs_drawer_w")

    function applyWallpaper(path) {
        wpPaused = false
        Quickshell.execDetached(["bash", "-c", 'if command -v sonara-wallpaper >/dev/null 2>&1; then exec sonara-wallpaper "$1"; else WP="$1" exec fish -c \'set_wallpaper "$WP"\'; fi', "_", path])
    }

    function refreshVideoWallpapers() {
        if (!videoScanProc.running) videoScanProc.running = true
    }

    function formatWpInterval(sec) {
        if (sec < 60) return sec + "с"
        return Math.round(sec / 60) + "м"
    }

    function stepWpInterval(dir) {
        let s = wpImgIntervalSec
        if (dir > 0) {
            if (s < 60) s += 10
            else if (s < 600) s += 60
            else if (s < 3600) s += 300
            else s += 900
        } else {
            if (s <= 10) s = 10
            else if (s <= 60) s -= 10
            else if (s <= 600) s -= 60
            else if (s <= 3600) s -= 300
            else s -= 900
        }
        wpImgIntervalSec = Math.max(10, Math.min(14400, s))
        sh("printf '%d' " + wpImgIntervalSec + " > /tmp/qs_wp_interval")
    }

    function toggleWpAuto() {
        wpAuto = !wpAuto
        const flagOp = wpAuto ? "p.touch()" : "p.unlink(missing_ok=True)"
        const props = wpAuto
            ? "[('loop-file', 'no'), ('keep-open', 'yes')]"
            : (wpPaused ? "[('loop-file', 'inf')]" : "[('loop-file', 'inf'), ('pause', False)]")
        const code = [
            "import json, pathlib, socket",
            "p = pathlib.Path('/tmp/qs_wp_auto')",
            flagOp,
            "pathlib.Path('/tmp/qs_wp_interval').write_text('" + wpImgIntervalSec + "')",
            "try:",
            "    s = socket.socket(socket.AF_UNIX)",
            "    s.settimeout(0.3)",
            "    s.connect('/tmp/mpvpaper.sock')",
            "    for k, v in " + props + ":",
            "        s.sendall((json.dumps({'command': ['set_property', k, v]}) + '\\n').encode())",
            "    s.close()",
            "except Exception:",
            "    pass"
        ].join("\n")
        Quickshell.execDetached(["python3", "-c", code])
    }

    function toggleWpMute() {
        wpMuted = !wpMuted
        const flagOp = wpMuted ? "p.touch()" : "p.unlink(missing_ok=True)"
        const payload = wpMuted
            ? '{"command":["set_property","mute",true]}\\n'
            : '{"command":["set_property","mute",false]}\\n'
        const code = [
            "import pathlib, socket",
            "p = pathlib.Path('/tmp/qs_wp_muted')",
            flagOp,
            "try:",
            "    s = socket.socket(socket.AF_UNIX)",
            "    s.settimeout(0.3)",
            "    s.connect('/tmp/mpvpaper.sock')",
            "    s.sendall('" + payload + "'.encode())",
            "    s.close()",
            "except Exception:",
            "    pass"
        ].join("\n")
        Quickshell.execDetached(["python3", "-c", code])
    }

    function toggleWpPause() {
        wpPaused = !wpPaused
        const payload = wpPaused
            ? '{"command":["set_property","pause",true]}\\n'
            : '{"command":["set_property","pause",false]}\\n'
        const code = [
            "import socket",
            "try:",
            "    s = socket.socket(socket.AF_UNIX)",
            "    s.settimeout(0.3)",
            "    s.connect('/tmp/mpvpaper.sock')",
            "    s.sendall('" + payload + "'.encode())",
            "    s.close()",
            "except Exception:",
            "    pass"
        ].join("\n")
        Quickshell.execDetached(["python3", "-c", code])
    }

    property var apps: []
    property var notifs: []
    property var chatMsgs: []
    property var cavaBars: []

    property bool frameAmbi: true
    property var ambiTop: []
    property var ambiBottom: []
    property var ambiLeft: []
    property var ambiRight: []
    readonly property bool ambiActive: frameAmbi && powerProfile !== "power-saver"
        && ambiTop.length > 0 && ambiBottom.length > 0
        && ambiLeft.length > 0 && ambiRight.length > 0

    readonly property var matrix: [
        [5, 4, 6],
        [2, 1, 3],
        [8, 7, 9]
    ]

    function coords(n) {
        const xs = [0, -1, 1]
        const ys = [0, 1, -1]
        return xs[(n - 1) % 3] + " " + ys[Math.floor((n - 1) / 3)]
    }

    readonly property var powerItems: [
        { key: "S", icon: "\uf186", title: "Сон", cmd: "systemctl suspend", label: "\uf186  Сон" },
        { key: "D", icon: "\uf011", title: "Выключение", cmd: "systemctl poweroff", label: "\uf011  Выключение" },
        { key: "L", icon: "\uf023", title: "Блокировка", cmd: "hyprlock", label: "\uf023  Блокировка" },
        { key: "R", icon: "\uf021", title: "Перезагрузка", cmd: "systemctl reboot", label: "\uf021  Перезагрузка" }
    ]

    readonly property var voiceItems: [
        { key: "T", label: "🎙  Живой разговор (Talking)" },
        { key: root.assistantBadge, label: "\uf130  Рация (Голосовое)" }
    ]

    property bool glowActive: false
    property bool glowMapped: false
    property bool toastOpen: false
    property bool toastMapped: false
    property string combo: ""
    property string desc: ""
    property string holdCombo: ""
    property string holdDesc: ""
    property string submapMode: ""
    property bool submapVisible: false
    property bool submapMapped: false
    property string pickedKey: ""

    property bool isIgniting: false
    property bool inSubmap: false
    property bool isHoldingToast: false

    function sh(script) {
        Quickshell.execDetached(["bash", "-c", script])
    }

    function sendBridgeCmd(cmdName) {
        sh("printf '%s' '" + cmdName + "' > /tmp/qs_bridge_cmd")
    }

    function gotoWs(n) {
        sh("hyprctl dispatch 'hl.dsp.focus({ workspace = \"" + n + "\" })'")
    }

    function appendLocalUserMsg(txt) {
        let copy = chatMsgs ? chatMsgs.slice() : []
        copy.push({
            id: Date.now(),
            role: "user",
            content: txt,
            time: Qt.formatTime(new Date(), "hh:mm")
        })
        if (copy.length > 30) copy = copy.slice(copy.length - 30)
        chatMsgs = copy
    }

    Timer { id: glowOpenTimer; interval: 20; onTriggered: root.glowActive = true }
    Timer { id: glowHideTimer; interval: 650; onTriggered: if (!root.inSubmap && !root.isIgniting && !root.isHoldingToast) root.hideGlow() }
    Timer { id: glowUnmapTimer; interval: 200; onTriggered: if (!root.inSubmap && !root.isIgniting && !root.isHoldingToast) root.glowMapped = false }

    Timer { id: toastOpenTimer; interval: 20; onTriggered: root.toastOpen = true }
    Timer {
        id: toastHideTimer; interval: 650
        onTriggered: {
            if (root.isHoldingToast) {
                root.combo = root.holdCombo
                root.desc = root.holdDesc
            } else {
                root.toastOpen = false
                toastUnmapTimer.restart()
            }
        }
    }
    Timer { id: toastUnmapTimer; interval: 200; onTriggered: if (!root.isHoldingToast) root.toastMapped = false }

    Timer { id: submapOpenTimer; interval: 20; onTriggered: root.submapVisible = true }
    Timer {
        id: submapFadeTimer; interval: 260
        onTriggered: {
            root.submapVisible = false
            root.isIgniting = false
            if (!root.isHoldingToast) root.hideGlow()
            submapCloseTimer.restart()
        }
    }
    Timer { id: submapCloseTimer; interval: 200; onTriggered: { root.submapMapped = false; root.pickedKey = "" } }

    function showGlow() {
        glowOpenTimer.stop(); glowHideTimer.stop(); glowUnmapTimer.stop()
        if (!glowMapped) { glowMapped = true; glowOpenTimer.restart() } else { glowActive = true }
    }

    function hideGlow() {
        glowOpenTimer.stop(); glowHideTimer.stop(); glowUnmapTimer.stop()
        glowActive = false
        glowUnmapTimer.restart()
    }

    function triggerToast(keyText, descText, hold, clearHold) {
        toastOpenTimer.stop(); toastHideTimer.stop(); toastUnmapTimer.stop()
        if (clearHold) {
            isHoldingToast = false
            holdCombo = ""
            holdDesc = ""
        } else if (hold) {
            isHoldingToast = true
            holdCombo = keyText
            holdDesc = descText || ""
        }
        combo = keyText
        desc = descText || ""
        showGlow()
        if (!toastMapped) { toastMapped = true; toastOpenTimer.restart() } else { toastOpen = true }
        if (!hold) {
            toastHideTimer.restart()
            if (!isHoldingToast) glowHideTimer.restart()
        }
    }

    function openSubmap(mode, keyText, descText) {
        submapOpenTimer.stop(); submapFadeTimer.stop(); submapCloseTimer.stop()
        isIgniting = false; inSubmap = true; pickedKey = ""; submapMode = mode
        if (!submapMapped) { submapVisible = false; submapMapped = true; submapOpenTimer.restart() } else { submapVisible = true }
        triggerToast(keyText, descText, false, false)
    }

    function closeSubmap() {
        if (isIgniting) return
        inSubmap = false
        submapOpenTimer.stop(); submapFadeTimer.stop(); submapCloseTimer.stop()
        submapVisible = false
        if (!isHoldingToast) hideGlow()
        submapCloseTimer.restart()
    }

    function pickSubmapKey(mode, key, actionLabel, holdToast) {
        submapOpenTimer.stop(); submapFadeTimer.stop(); submapCloseTimer.stop()
        isIgniting = true; inSubmap = false
        submapMode = mode; submapMapped = true; submapVisible = true; pickedKey = key
        triggerToast(key, actionLabel, holdToast, false)
        submapFadeTimer.restart()
    }

    // Загрузка сохранённого расположения бара/шторки и режима столов при старте
    Process {
        id: layoutLoadProc
        command: [
            "python3", "-c",
            "import pathlib; p = pathlib.Path.home() / '.cache' / 'qs_layout.json'; " +
            "print(p.read_text(encoding='utf-8').strip() if p.exists() else '{}')"
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const st = JSON.parse(line)
                    if (st.barPos === "top" || st.barPos === "bottom") root.barPos = st.barPos
                    if (st.drawerSide === "left" || st.drawerSide === "right") root.drawerSide = st.drawerSide
                    if (st.wsMode === "grid" || st.wsMode === "strip") root.wsMode = st.wsMode
                } catch (e) {}
            }
        }
    }

    Process {
        id: bridgeProc
        command: ["python3", root.bridgeDir + "/sonara-bridge.py"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.type === "init") {
                        if (msg.colors) {
                            root.accent = msg.colors.accent || root.accent
                            root.accentDim = msg.colors.accentDim || root.accentDim
                            root.dim = msg.colors.dim || root.dim
                        }
                        root.wallpapers = msg.wallpapers || []
                        root.apps = msg.apps || []
                        root.notifs = msg.notifs || []
                        root.chatMsgs = msg.chat || []
                        root.focusedId = msg.focusedId || 1
                        root.activeWin = msg.activeWin || ""
                        root.langText = msg.lang || "\uf0ac EN"
                        root.timeStr = msg.time || ""
                        root.wallText = msg.wall || "\uf03e Обои"
                        root.wifiText = msg.wifi || "\uf1eb Off"
                        root.btText = msg.bt || "\uf294 Off"
                        root.briText = msg.bri || "\uf185 100%"
                        root.volText = msg.vol || "\uf028 0%"
                        root.micText = msg.mic || "\uf130 0%"
                        root.notifText = msg.notif || "\uf0f3 0"
                        root.batText = msg.bat || "🔋 ..."
                        root.powerProfile = msg.powerProfile || "balanced"
                        if (msg.persona) {
                            if (msg.persona.name) root.assistantName = msg.persona.name
                            if (msg.persona.badge) root.assistantBadge = msg.persona.badge
                            if (msg.persona.userName) root.userName = msg.persona.userName
                        }
                        if (msg.daemonSock) root.daemonSock = msg.daemonSock
                        if (msg.kbLayouts && msg.kbLayouts.length > 0) root.kbLayouts = msg.kbLayouts
                    } else if (msg.type === "clock") {
                        root.timeStr = msg.time
                    } else if (msg.type === "hypr") {
                        root.focusedId = msg.focusedId || root.focusedId
                        root.activeWin = msg.activeWin !== undefined ? msg.activeWin : root.activeWin
                        root.langText = msg.lang || root.langText
                        if (msg.kbLayouts && msg.kbLayouts.length > 0) root.kbLayouts = msg.kbLayouts
                    } else if (msg.type === "polls") {
                        if (msg.time) root.timeStr = msg.time
                        if (msg.focusedId) root.focusedId = msg.focusedId
                        if (msg.activeWin !== undefined) root.activeWin = msg.activeWin
                        if (msg.lang) root.langText = msg.lang
                        if (msg.wall) root.wallText = msg.wall
                        if (msg.wifi) root.wifiText = msg.wifi
                        if (msg.bt) root.btText = msg.bt
                        if (msg.bri) root.briText = msg.bri
                        if (msg.vol) root.volText = msg.vol
                        if (msg.mic) root.micText = msg.mic
                        if (msg.notif) root.notifText = msg.notif
                        if (msg.bat) root.batText = msg.bat
                        if (msg.powerProfile) root.powerProfile = msg.powerProfile
                    } else if (msg.type === "colors" && msg.colors) {
                        root.accent = msg.colors.accent || root.accent
                        root.accentDim = msg.colors.accentDim || root.accentDim
                        root.dim = msg.colors.dim || root.dim
                    } else if (msg.type === "persona" && msg.persona) {
                        if (msg.persona.name) root.assistantName = msg.persona.name
                        if (msg.persona.badge) root.assistantBadge = msg.persona.badge
                        if (msg.persona.userName) root.userName = msg.persona.userName
                    } else if (msg.type === "chat") {
                        root.chatMsgs = msg.messages || []
                    } else if (msg.type === "notifs") {
                        root.notifs = msg.items || []
                    } else if (msg.type === "apps") {
                        root.apps = msg.items || []
                    } else if (msg.type === "hud") {
                        const kind = msg.kind
                        const a1 = msg.arg1 || ""
                        const a2 = msg.arg2 || ""
                        if (kind === "key") {
                            root.triggerToast(a1, a2, false, false)
                        } else if (kind === "key_hold_clear") {
                            root.triggerToast(a1, a2, false, true)
                        } else if (kind === "key_hold") {
                            root.closeSubmap()
                            root.triggerToast(a1, a2, true, false)
                        } else if (kind === "submap_enter") {
                            if (a1 === "sys_power" || a1 === "sonara_voice") {
                                const sp = a2.split(":")
                                root.openSubmap(a1, sp[0] || "SUPER", sp[1] || "Субмап")
                            }
                        } else if (kind === "submap_pick") {
                            if (a1 === "sys_power" || a1 === "sonara_voice") {
                                const sp = a2.split(":")
                                root.pickSubmapKey(a1, sp[0] || "", sp[1] || "", a1 === "sonara_voice")
                            }
                        } else if (kind === "submap_exit") {
                            root.closeSubmap()
                        }
                    } else if (msg.type === "hypr_submap") {
                        const name = msg.name || ""
                        if (!name || name === "reset") {
                            if (root.inSubmap && !root.isIgniting) root.closeSubmap()
                        } else if (name === "sys_power" && !root.inSubmap) {
                            root.openSubmap("sys_power", "SUPER + S", "Питание системы")
                        } else if (name === "sonara_voice" && !root.inSubmap) {
                            root.openSubmap("sonara_voice", root.assistantBadge, "Голосовая связь " + root.assistantName)
                        }
                    } else if (msg.type === "cava") {
                        root.cavaBars = msg.bars || []
                    }
                } catch (e) {
                    console.error("Bridge JSON parse error:", e)
                }
            }
        }
    }

    Process {
        id: ambiProc
        command: [root.ambiBin]
        running: root.frameAmbi && root.powerProfile !== "power-saver"
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.t && msg.b && msg.l && msg.r) {
                        root.ambiTop = msg.t
                        root.ambiBottom = msg.b
                        root.ambiLeft = msg.l
                        root.ambiRight = msg.r
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: videoScanProc
        command: ["python3", root.bridgeDir + "/scan_video_wallpapers.py"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const items = JSON.parse(line)
                    if (Array.isArray(items)) root.videoWallpapers = items
                } catch (e) {}
            }
        }
    }

    Process {
        id: wpAutoProc
        command: ["python3", root.bridgeDir + "/wp_auto.py"]
        running: root.wpAuto
    }
}
