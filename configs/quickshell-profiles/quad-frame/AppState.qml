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

    // Геометрия quad-frame (26px рама + 34px угловой выступ/канал = 60px)
    readonly property int frameT: 26
    readonly property int cornerSize: 60
    readonly property int cornerR: 14
    readonly property int filletR: 12
    readonly property int glueR: 14

    // Оптика жидкого стекла и матовой волны
    property real glassAlpha: 0.24
    property real hubGlassAlpha: 0.46
    property real waveAlpha: 0.48
    property bool cornerGlueEnabled: true

    // Динамические цвета Matugen
    property color bg: "#e0121318"
    property color accent: "#b3c5ff"
    property color accentDim: "#40b3c5ff"
    property color dim: "#c5c6d0"

    Behavior on accent { ColorAnimation { duration: 250 } }
    Behavior on accentDim { ColorAnimation { duration: 250 } }
    Behavior on bg { ColorAnimation { duration: 250 } }

    function glassTint(alpha) {
        const a = (alpha !== undefined) ? alpha : glassAlpha
        const r = Math.min(1.0, bg.r * 0.68 + accent.r * 0.20 + 0.12)
        const g = Math.min(1.0, bg.g * 0.68 + accent.g * 0.20 + 0.12)
        const b = Math.min(1.0, bg.b * 0.68 + accent.b * 0.20 + 0.12)
        return Qt.rgba(r, g, b, a)
    }

    // Режим столов ("grid" = матрица 3x3 | "strip" = лента 1..9)
    property string wsMode: "grid"

    // Состояние склейки углов с тайловыми окнами
    property bool glueTL: false
    property bool glueTR: false
    property bool glueBL: false
    property bool glueBR: false
    property bool inFullscreen: false

    // Состояние раскрытия 4 угловых хабов (для синхронизации с GlassFrame)
    property bool hubTLOpen: false
    property bool hubTROpen: false
    property bool hubBLOpen: false
    property bool hubBROpen: false

    // Телеметрия
    property int focusedId: 1
    property string activeWin: ""
    property string timeStr: ""
    property string langText: "󰗊 EN"
    property string wallText: "󰸉 Обои"
    property string wifiText: "󰤮 Off"
    property string btText: "󰂲 Off"
    property string briText: "󰃠 100%"
    property string volText: "󰕾 0%"
    property string micText: "󰍬 0%"
    property string notifText: "󰂚 0"
    property string batText: "🔋 ..."
    property string powerProfile: "balanced"

    // Списки данных
    property var wallpapers: []
    property string wallTab: "img"
    property var videoWallpapers: []
    property bool wpMuted: false
    property bool wpPaused: false
    property bool wpAuto: false
    property int wpImgIntervalSec: 300
    property var apps: []
    property var notifs: []
    property var chatMsgs: []

    // Аудиоволна и edge_ambi
    property var cavaBars: []
    property bool frameAmbi: true
    property var ambiTop: []
    property var ambiBottom: []
    property var ambiLeft: []
    property var ambiRight: []
    readonly property bool ambiActive: frameAmbi && powerProfile !== "power-saver"
        && ambiBottom.length > 0

    // Матрица рабочих столов 3x3 (идентична hyprland.lua)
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

    function gotoWs(n) {
        sh("hyprctl dispatch 'hl.dsp.focus({ workspace = \"" + n + "\" })'")
    }

    // Навигация стрелками по центрам граней (dx: -1/+1, dy: +1 вверх / -1 вниз)
    function navigateDirection(dx, dy) {
        if (wsMode === "strip") {
            if (dx === 0) return
            let target = focusedId + dx
            if (target < 1) target = 9
            if (target > 9) target = 1
            gotoWs(target)
            return
        }
        const rev = {
            1: [0, 0], 2: [-1, 0], 3: [1, 0],
            4: [0, 1], 5: [-1, 1], 6: [1, 1],
            7: [0, -1], 8: [-1, -1], 9: [1, -1]
        }
        const grid = {
            "0,0": 1, "-1,0": 2, "1,0": 3,
            "0,1": 4, "-1,1": 5, "1,1": 6,
            "0,-1": 7, "-1,-1": 8, "1,-1": 9
        }
        const cur = rev[focusedId] || [0, 0]
        let nx = cur[0] + dx
        let ny = cur[1] + dy
        if (nx < -1) nx = 1; else if (nx > 1) nx = -1
        if (ny < -1) ny = 1; else if (ny > 1) ny = -1
        const tid = grid[nx + "," + ny]
        if (tid) gotoWs(tid)
    }

    function toggleWsMode() {
        wsMode = (wsMode === "grid") ? "strip" : "grid"
        saveQuadPrefs()
    }

    function saveQuadPrefs() {
        const data = JSON.stringify({ wsMode: wsMode, frameAmbi: frameAmbi, cornerGlueEnabled: cornerGlueEnabled })
        Quickshell.execDetached([
            "python3", "-c",
            "import pathlib, sys; p = pathlib.Path.home() / '.cache' / 'qs_quad_state.json'; p.parent.mkdir(parents=True, exist_ok=True); p.write_text(sys.argv[1], encoding='utf-8')",
            data
        ])
    }

    // Списки субмапов KeyHud
    readonly property var powerItems: [
        { key: "S", label: "󰤄  Сон" },
        { key: "D", label: "󰐥  Выключение" },
        { key: "L", label: "󰌾  Блокировка" },
        { key: "R", label: "󰜉  Перезагрузка" }
    ]

    readonly property var voiceItems: [
        { key: "T", label: "🎙  Живой разговор (Talking)" },
        { key: root.assistantBadge, label: "\uf130  Рация (Голосовое)" }
    ]

    // Состояния HUD и субмапов
    property bool toastOpen: false
    property bool toastMapped: false
    property string combo: ""
    property string desc: ""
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

    function setPowerProfile(mode, label) {
        powerProfile = mode
        triggerToast("󰁹 Питание", label, false)
        sh("powerprofilesctl set " + mode + " && printf 'refresh_fast' > /tmp/qs_bridge_cmd")
    }

    function applyWallpaper(path) {
        wpPaused = false
        Quickshell.execDetached(["bash", "-c", 'if command -v sonara-wallpaper >/dev/null 2>&1; then exec sonara-wallpaper "$1"; else WP="$1" exec fish -c \'set_wallpaper "$WP"\'; fi', "_", path])
    }

    function refreshVideoWallpapers() {
        if (!videoScanProc.running) videoScanProc.running = true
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

    // Таймеры HUD
    Timer { id: toastOpenTimer; interval: 20; onTriggered: root.toastOpen = true }
    Timer {
        id: toastHideTimer; interval: 650
        onTriggered: { root.toastOpen = false; toastUnmapTimer.restart() }
    }
    Timer { id: toastUnmapTimer; interval: 200; onTriggered: root.toastMapped = false }

    Timer { id: submapOpenTimer; interval: 20; onTriggered: root.submapVisible = true }
    Timer {
        id: submapFadeTimer; interval: 260
        onTriggered: {
            root.submapVisible = false
            root.isIgniting = false
            submapCloseTimer.restart()
        }
    }
    Timer { id: submapCloseTimer; interval: 200; onTriggered: { root.submapMapped = false; root.pickedKey = "" } }

    function triggerToast(keyText, descText, hold) {
        toastOpenTimer.stop()
        toastHideTimer.stop()
        toastUnmapTimer.stop()
        isHoldingToast = !!hold
        combo = keyText
        desc = descText || ""
        if (!toastMapped) {
            toastMapped = true
            toastOpenTimer.restart()
        } else {
            toastOpen = true
        }
        if (!hold) toastHideTimer.restart()
    }

    function openSubmap(mode, keyText, descText) {
        submapOpenTimer.stop()
        submapFadeTimer.stop()
        submapCloseTimer.stop()
        isIgniting = false
        inSubmap = true
        pickedKey = ""
        submapMode = mode
        if (!submapMapped) {
            submapVisible = false
            submapMapped = true
            submapOpenTimer.restart()
        } else {
            submapVisible = true
        }
        triggerToast(keyText, descText, false)
    }

    function closeSubmap() {
        if (isIgniting) return
        inSubmap = false
        submapOpenTimer.stop()
        submapFadeTimer.stop()
        submapCloseTimer.stop()
        submapVisible = false
        submapCloseTimer.restart()
    }

    function pickSubmapKey(mode, key, actionLabel, holdToast) {
        submapOpenTimer.stop()
        submapFadeTimer.stop()
        submapCloseTimer.stop()
        isIgniting = true
        inSubmap = false
        submapMode = mode
        submapMapped = true
        submapVisible = true
        pickedKey = key
        triggerToast(key, actionLabel, holdToast)
        submapFadeTimer.restart()
    }

    Component.onCompleted: sh("rm -f /tmp/qs_wp_auto; printf '%d' " + wpImgIntervalSec + " > /tmp/qs_wp_interval")

    // Загрузка сохранённых настроек quad-frame
    Process {
        id: prefsLoadProc
        command: [
            "python3", "-c",
            "import pathlib; p = pathlib.Path.home() / '.cache' / 'qs_quad_state.json'; print(p.read_text(encoding='utf-8').strip() if p.exists() else '{}')"
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const obj = JSON.parse(line)
                    if (obj.wsMode === "grid" || obj.wsMode === "strip") root.wsMode = obj.wsMode
                    if (typeof obj.frameAmbi === "boolean") root.frameAmbi = obj.frameAmbi
                    if (typeof obj.cornerGlueEnabled === "boolean") root.cornerGlueEnabled = obj.cornerGlueEnabled
                } catch (e) {}
            }
        }
    }

    // Основной Python-мост
    Process {
        id: bridgeProc
        command: ["python3", root.bridgeDir + "/sonara-bridge.py", "--corner-glue"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.cornerGlue) {
                        root.glueTL = !!msg.cornerGlue.tl
                        root.glueTR = !!msg.cornerGlue.tr
                        root.glueBL = !!msg.cornerGlue.bl
                        root.glueBR = !!msg.cornerGlue.br
                        root.inFullscreen = !!msg.cornerGlue.fs
                    }
                    if (msg.type === "init") {
                        if (msg.colors) {
                            root.bg = msg.colors.bg
                            root.accent = msg.colors.accent
                            root.accentDim = msg.colors.accentDim
                            root.dim = msg.colors.dim
                        }
                        root.wallpapers = msg.wallpapers || []
                        root.apps = msg.apps || []
                        root.notifs = msg.notifs || []
                        root.chatMsgs = msg.chat || []
                        root.focusedId = msg.focusedId || 1
                        root.activeWin = msg.activeWin || ""
                        root.langText = msg.lang || "󰗊 EN"
                        root.timeStr = msg.time || ""
                        root.wallText = msg.wall || "󰸉 Обои"
                        root.wifiText = msg.wifi || "󰤮 Off"
                        root.btText = msg.bt || "󰂲 Off"
                        root.briText = msg.bri || "󰃠 100%"
                        root.volText = msg.vol || "󰕾 0%"
                        root.micText = msg.mic || "󰍬 0%"
                        root.notifText = msg.notif || "󰂚 0"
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
                        root.wallText = msg.wall || root.wallText
                        root.wifiText = msg.wifi || root.wifiText
                        root.btText = msg.bt || root.btText
                        root.briText = msg.bri || root.briText
                        root.volText = msg.vol || root.volText
                        root.micText = msg.mic || root.micText
                        root.notifText = msg.notif || root.notifText
                        root.batText = msg.bat || root.batText
                        if (msg.powerProfile) root.powerProfile = msg.powerProfile
                    } else if (msg.type === "colors" && msg.colors) {
                        root.bg = msg.colors.bg
                        root.accent = msg.colors.accent
                        root.accentDim = msg.colors.accentDim
                        root.dim = msg.colors.dim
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
                    } else if (msg.type === "cava") {
                        root.cavaBars = msg.bars || []
                    } else if (msg.type === "hud") {
                        const kind = msg.kind
                        const a1 = msg.arg1 || ""
                        const a2 = msg.arg2 || ""
                        if (kind === "key") {
                            root.triggerToast(a1, a2, false)
                        } else if (kind === "key_hold") {
                            root.closeSubmap()
                            root.triggerToast(a1, a2, true)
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
                    }
                } catch (e) {}
            }
        }
    }

    // Демон edge_ambi (даёт градиент для матовой волны)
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

    // Сканер видеообоев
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

    // Автосмена обоев
    Process {
        id: wpAutoProc
        command: ["python3", root.bridgeDir + "/wp_auto.py"]
        running: root.wpAuto
    }
}
