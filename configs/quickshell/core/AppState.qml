pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: root

    // Общая папка скриптов и демонов
    readonly property string scriptsDir: Quickshell.env("HOME") + "/.config/hypr/scripts"

    // Метаданные активного профиля (задаются в profiles/<name>/Profile.qml)
    property string profileName: "quad-frame"
    property string hudStyle: "glass"       // "neon" | "glass" | "chroma-stack"
    property string makoProfileMode: "quad-frame"
    property bool _profileMetaReady: false
    property bool _applyingState: false
    property var shellPerches: []           // [{ id, xStart, xEnd, y, barH, isGlass }]

    readonly property bool isNeonHud: hudStyle === "neon"
    readonly property bool isGlassProfile: profileName === "quad-frame" || profileName === "flux-dial"

    function configureProfile(name, style, makoMode) {
        profileName = name || "quad-frame"
        hudStyle = style || "glass"
        makoProfileMode = makoMode || ""
        shellPerches = []
        _profileMetaReady = true
        if (makoProfileMode !== "") {
            sh("(makoctl mode -a " + makoProfileMode + " || (sleep 0.6 && makoctl mode -a " + makoProfileMode + ")) >/dev/null 2>&1")
        } else {
            sh("makoctl mode -r quad-frame >/dev/null 2>&1")
        }
    }

    // Локализация (живое переключение без перезапуска)
    property string langCode: "ru"
    property var i18n: ({})
    property int i18nRev: 0

    function tr(key, fallback, vars) {
        void root.i18nRev
        let s = (root.i18n && root.i18n[key] !== undefined && root.i18n[key] !== "")
            ? root.i18n[key]
            : (fallback !== undefined ? fallback : key)
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }

    function setLang(code) {
        if (!code || code === langCode) return
        langCode = code
        sh("mkdir -p ~/.config/sonara && printf '%s\\n' '" + code + "' > ~/.config/sonara/lang && printf 'refresh_lang' > /tmp/qs_bridge_cmd && (~/.config/hypr/scripts/sonara-lock-info sync-i18n >/dev/null 2>&1 || true)")
    }

    function openSettings(tab) {
        Quickshell.execDetached([scriptsDir + "/sonara-settings", tab || "canvas"])
    }

    // =========================================================================
    // ДИНАМИЧЕСКАЯ ПАЛИТРА MATUGEN
    // themeBg хранит реальный цвет поверхности для glassTint(),
    // а bg в cyber-hud остаётся #000000 для точной совместимости с EdgeBar/NeonFrame
    // =========================================================================
    property color themeBg: "#e0121318"
    readonly property color bg: isNeonHud ? "#000000" : themeBg
    property color accent: "#b3c5ff"
    property color accentDim: "#40b3c5ff"
    property color dim: "#c5c6d0"

    Behavior on accent { ColorAnimation { duration: 250 } }
    Behavior on accentDim { ColorAnimation { duration: 250 } }
    Behavior on themeBg { ColorAnimation { duration: 250 } }

    function glassTint(alpha) {
        const a = (alpha !== undefined) ? alpha : glassAlpha
        const r = Math.min(1.0, themeBg.r * 0.68 + accent.r * 0.20 + 0.12)
        const g = Math.min(1.0, themeBg.g * 0.68 + accent.g * 0.20 + 0.12)
        const b = Math.min(1.0, themeBg.b * 0.68 + accent.b * 0.20 + 0.12)
        return Qt.rgba(r, g, b, a)
    }

    // =========================================================================
    // ОБЩЕЕ СОСТОЯНИЕ (~/.config/sonara/state.json)
    // =========================================================================
    property string barPos: "bottom"      // "bottom" | "top"
    property string drawerSide: "right"   // "right"  | "left"
    property string wsMode: "grid"        // "grid"   | "strip"
    property bool frameAmbi: true
    property bool cornerGlueEnabled: true
    property string meterMode: "battery"  // "battery" | "sysload"
    property bool aiEnabled: true
    readonly property bool showSysLoad: !hasBattery || meterMode === "sysload"

    function applySonaraState(st) {
        if (!st || typeof st !== "object") return
        _applyingState = true
        if (st.barPos === "top" || st.barPos === "bottom") barPos = st.barPos
        if (st.drawerSide === "left" || st.drawerSide === "right") drawerSide = st.drawerSide
        if (st.wsMode === "grid" || st.wsMode === "strip") wsMode = st.wsMode
        if (typeof st.frameAmbi === "boolean") frameAmbi = st.frameAmbi
        if (typeof st.cornerGlueEnabled === "boolean") cornerGlueEnabled = st.cornerGlueEnabled
        if (st.meterMode === "battery" || st.meterMode === "sysload") meterMode = st.meterMode
        if (typeof st.aiEnabled === "boolean") aiEnabled = st.aiEnabled
        _applyingState = false
    }

    function saveSharedState() {
        const patch = {
            wsMode: wsMode,
            frameAmbi: frameAmbi,
            barPos: barPos,
            drawerSide: drawerSide,
            cornerGlueEnabled: cornerGlueEnabled,
            meterMode: meterMode,
            aiEnabled: aiEnabled
        }
        if (bridgeProc.running) {
            bridgeProc.write("set_state " + JSON.stringify(patch) + "\n")
        } else {
            const code = [
                "import json, pathlib, sys",
                "p = pathlib.Path.home() / '.config/sonara/state.json'",
                "p.parent.mkdir(parents=True, exist_ok=True)",
                "try:",
                "    d = json.loads(p.read_text(encoding='utf-8'))",
                "    if not isinstance(d, dict): d = {}",
                "except Exception:",
                "    d = {}",
                "d.update(json.loads(sys.argv[1]))",
                "tmp = p.with_suffix('.tmp')",
                "tmp.write_text(json.dumps(d, ensure_ascii=False, indent=2) + '\\n', encoding='utf-8')",
                "tmp.replace(p)",
                "w = pathlib.Path.home() / '.cache/qs_ws_mode'",
                "w.parent.mkdir(parents=True, exist_ok=True)",
                "w.write_text(str(d.get('wsMode', 'grid')) + '\\n', encoding='utf-8')"
            ].join("\n")
            Quickshell.execDetached(["python3", "-c", code, JSON.stringify(patch)])
        }
    }

    function saveLayoutState() { saveSharedState() }
    function saveQuadPrefs() { saveSharedState() }

    // =========================================================================
    // ПРОФИЛЬНАЯ ГЕОМЕТРИЯ: CYBER-HUD
    // =========================================================================
    readonly property int barH: 30
    readonly property int bd: 2
    readonly property int arcW: 14
    readonly property int leftOffset: 46
    readonly property int rightOffset: 46
    readonly property int drawerW: 340

    property bool layoutSwitching: false
    property string pendingBarPos: ""
    property string pendingDrawerSide: ""
    signal closeAllPopups()

    property int activeRightMods: 0
    onActiveRightModsChanged: {
        if (root.profileName === "cyber-hud") {
            sh(activeRightMods > 0 ? "makoctl mode -a qs-hide" : "makoctl mode -r qs-hide")
        }
    }
    property int activeDrawerSideMods: 0

    property bool isDrawerActive: false
    property bool drawerOpen: false
    onDrawerOpenChanged: syncDrawerWidthFile()
    onDrawerSideChanged: syncDrawerWidthFile()
    property bool drawerMapped: false
    property string drawerTab: "apps"

    function syncDrawerWidthFile() {
        const w = (profileName === "cyber-hud" && drawerOpen && drawerSide === "right") ? drawerW : 0
        sh("printf '%d' " + w + " > /tmp/qs_drawer_w")
    }

    property var modMapped: [false, false, false, false, false, false, false, false, false, false, false, false, false]
    property var modHeights: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property int barScreenW: 1920
    property bool hasKbRgb: false
    property bool hasBacklight: false
    readonly property bool barCompact: barScreenW > 0 && barScreenW < 1660

    Process {
        id: hwCapsProc
        running: true
        command: ["sh", "-c", "kb=0; [ -e /dev/acer-gkbbl-0 -o -e /dev/acer-gkbbl-static-0 ] && kb=1; bl=0; for d in /sys/class/backlight/*; do [ -e \"$d\" ] && bl=1 && break; done; echo \"$kb $bl\""]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim().split(" ")
                if (p.length >= 2) {
                    root.hasKbRgb = (p[0] === "1")
                    root.hasBacklight = (p[1] === "1")
                }
            }
        }
    }

    readonly property var leftBarW: barCompact
        ? [216, hasKbRgb ? 78 : 0, 62, 110]
        : [216, hasKbRgb ? 104 : 0, 96, 164]
    readonly property var leftModW: [216, hasKbRgb ? 104 : 0, 96, 164]
    readonly property var leftModX: {
        let out = []
        let x = leftOffset
        const maxR = Math.max(leftOffset, barScreenW - rightOffset)
        for (let i = 0; i < 4; i++) {
            const bw = leftBarW[i]
            const pw = leftModW[i]
            let px = Math.round(x + (bw - pw) / 2)
            if (px < leftOffset) px = leftOffset
            if (px + pw > maxR) px = Math.max(leftOffset, maxR - pw)
            out.push(px)
            x += bw
        }
        return out
    }
    readonly property int centerModW: 184
    readonly property int centerBarW: barCompact ? 68 : centerModW
    readonly property var rightBarW: barCompact
        ? [62, 54, hasBacklight ? 60 : 0, 64, 64, 44, 64, 116]
        : [88, 76, hasBacklight ? 76 : 0, 84, 82, 76, 84, 206]
    readonly property var rightModW: [88, 76, hasBacklight ? 76 : 0, 84, 82, 76, 84, 206]
    readonly property var rightModMargin: {
        let out = new Array(8)
        let m = rightOffset
        const maxL = Math.max(rightOffset, barScreenW - leftOffset)
        for (let j = 7; j >= 0; j--) {
            const bw = rightBarW[j]
            const pw = rightModW[j]
            let pm = Math.round(m - (pw - bw) / 2)
            if (pm < rightOffset) pm = rightOffset
            if (pm + pw > maxL) pm = Math.max(rightOffset, maxL - pw)
            out[j] = pm
            m += bw
        }
        return out
    }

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
        modMapped = [false, false, false, false, false, false, false, false, false, false, false, false, false]
        modHeights = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        activeRightMods = 0
        activeDrawerSideMods = 0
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
            root.saveSharedState()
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
                     nextPos === "top" ? tr("layout_bar_top", "Бар: Сверху") : tr("layout_bar_bottom", "Бар: Снизу"),
                     false, false)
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
                     nextSide === "left" ? tr("layout_drawer_left", "Шторка: Слева") : tr("layout_drawer_right", "Шторка: Справа"),
                     false, false)
    }

    // =========================================================================
    // ПРОФИЛЬНАЯ ГЕОМЕТРИЯ: QUAD-FRAME
    // =========================================================================
    readonly property int frameT: 26
    readonly property int cornerSize: 60
    readonly property int cornerR: 14
    readonly property int filletR: 12
    readonly property int glueR: 12

    property real glassAlpha: 0.24
    property real hubGlassAlpha: 0.36
    property real waveAlpha: 0.48

    readonly property int hubTLTargetW: 360
    readonly property int hubTLTargetH: 480
    readonly property int hubTRTargetW: 350
    readonly property int hubTRTargetH: 480
    readonly property int hubBLTargetW: 350
    readonly property int hubBLTargetH: 470
    readonly property int hubBRTargetW: 370
    readonly property int hubBRTargetH: 490

    property bool glueTL: false
    property bool glueTR: false
    property bool glueBL: false
    property bool glueBR: false
    property bool inFullscreen: false

    property bool hubTLOpen: false
    property bool hubTROpen: false
    property bool hubBLOpen: false
    property bool hubBROpen: false
    onHubTROpenChanged: {
        if (root.profileName === "quad-frame") {
            sh(hubTROpen ? "makoctl mode -a qs-hide" : "makoctl mode -r qs-hide")
        }
    }

    readonly property bool anyHubOpen: hubTLOpen || hubTROpen || hubBLOpen || hubBROpen
    property real effectiveGlassAlpha: anyHubOpen ? hubGlassAlpha : glassAlpha
    Behavior on effectiveGlassAlpha { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

    property real hubTLW: hubTLOpen ? hubTLTargetW : cornerSize
    property real hubTLH: hubTLOpen ? hubTLTargetH : cornerSize
    property real hubTRW: hubTROpen ? hubTRTargetW : cornerSize
    property real hubTRH: hubTROpen ? hubTRTargetH : cornerSize
    property real hubBLW: hubBLOpen ? hubBLTargetW : cornerSize
    property real hubBLH: hubBLOpen ? hubBLTargetH : cornerSize
    property real hubBRW: hubBROpen ? hubBRTargetW : cornerSize
    property real hubBRH: hubBROpen ? hubBRTargetH : cornerSize

    Behavior on hubTLW { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubTLH { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubTRW { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubTRH { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubBLW { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubBLH { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubBRW { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
    Behavior on hubBRH { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

    // Общее сетевое окно
    property string netModalTab: ""
    function openNetModal(tab) { netModalTab = (netModalTab === tab) ? "" : tab }

    // =========================================================================
    // ТЕЛЕМЕТРИЯ, NITRA STATE И РАБОЧИЕ СТОЛЫ
    // =========================================================================
    property int focusedId: 1
    property bool _wsInitialized: false
    property real worldX: 0
    property real worldY: 0
    property bool wsTransitioning: false
    signal wsTransition(int fromId, int toId, int dx, int dy)

    function _computeWsDelta(fromId, toId) {
        if (fromId === toId) return [0, 0]
        if (wsMode === "strip") {
            if (fromId === 1 && toId === 9) return [-1, 0]
            if (fromId === 9 && toId === 1) return [1, 0]
            const diff = toId - fromId
            const dir = diff > 0 ? 1 : -1
            return [dir * Math.min(2, Math.abs(diff)), 0]
        }
        const rev = {
            1: [0, 0], 2: [-1, 0], 3: [1, 0],
            4: [0, 1], 5: [-1, 1], 6: [1, 1],
            7: [0, -1], 8: [-1, -1], 9: [1, -1]
        }
        const a = rev[fromId] || [0, 0]
        const b = rev[toId] || [0, 0]
        let dx = b[0] - a[0]
        let dy = b[1] - a[1]
        if (dx > 1) dx -= 3; else if (dx < -1) dx += 3
        if (dy > 1) dy -= 3; else if (dy < -1) dy += 3
        return [dx, dy]
    }

    function applyFocusedWorkspace(newId, isInit) {
        const nid = Number(newId)
        if (!nid || nid < 1) return
        if (isInit || !_wsInitialized) {
            focusedId = nid
            _wsInitialized = true
            return
        }
        if (nid === focusedId) return
        const prev = focusedId
        const d = _computeWsDelta(prev, nid)
        focusedId = nid
        if (d[0] !== 0 || d[1] !== 0) {
            worldX += d[0]
            worldY += d[1]
            wsTransition(prev, nid, d[0], d[1])
        }
    }
    property string activeWin: ""
    property var winRects: []
    property var allWinRects: ({})
    property string timeStr: ""
    property string kbText: isNeonHud ? "\uf11c ambi" : "󰌌 ambi"
    property string langText: isNeonHud ? "\uf0ac EN" : "󰗊 EN"
    property string wallText: (isNeonHud ? "\uf03e " : "󰸉 ") + tr("wall_title", "Обои")
    property string wifiText: isNeonHud ? "\uf1eb Off" : "󰤮 Off"
    property string btText: isNeonHud ? "\uf294 Off" : "󰂲 Off"
    property string briText: isNeonHud ? "\uf185 100%" : "󰃠 100%"
    property string volText: isNeonHud ? "\uf028 0%" : "󰕾 0%"
    property int volPct: 0
    property bool _volOverArmed: false
    property bool volMuted: false
    property string micText: isNeonHud ? "\uf130 0%" : "󰍬 0%"
    property int micPct: 0
    property bool micMuted: false
    property string notifText: isNeonHud ? "\uf0f3 0" : "󰂚 0"
    property string batText: "🔋 ..."
    property bool hasBattery: true
    property int batPct: 100
    property bool batCharging: false
    property int cpuPct: 0
    property int ramPct: 0
    property string powerProfile: "balanced"

    // Состояние и события демона Nitra
    property var nitraState: ({
        seq: 0, state: "offline", detail: "", model: "",
        proactive: false, live: false, paused: false,
        delegating: 0, bridges: [], event: "", event_seq: 0, event_detail: ""
    })
    readonly property string nitraStatus: (nitraState && nitraState.state) ? nitraState.state : "offline"
    property string _bootAiName: "Sonara"
    property string _bootAiBadge: "{S}"
    property string _bootAiDaemon: "sonarad"
    readonly property string aiName: (nitraState && nitraState.name) ? String(nitraState.name) : _bootAiName
    readonly property string aiBadge: (nitraState && nitraState.badge) ? String(nitraState.badge) : _bootAiBadge
    readonly property string aiDaemon: (nitraState && nitraState.daemon) ? String(nitraState.daemon) : _bootAiDaemon

    Process {
        id: aiIdentProc
        running: true
        command: ["python3", root.scriptsDir + "/settings_tool.py", "ai-identity"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.name) root._bootAiName = String(d.name)
                    if (d.badge) root._bootAiBadge = String(d.badge)
                    if (d.daemon) root._bootAiDaemon = String(d.daemon)
                } catch (e) {}
            }
        }
    }
    property int _lastNitraEventSeq: 0
    signal nitraEvent(string eventName, string detail, int seq)

    function setWsMode(mode) {
        if (mode !== "grid" && mode !== "strip") return
        if (wsMode === mode) return
        wsMode = mode
        saveSharedState()
        triggerToast(mode === "grid" ? (isNeonHud ? "\uf009" : "󰕰") : (isNeonHud ? "\uf0c9" : "󰍜"),
                     mode === "grid" ? tr("ws_mode_grid", "Столы: Сетка 3×3") : tr("ws_mode_strip", "Столы: Лента 1..9"),
                     false, false)
    }

    function toggleWsMode() {
        wsMode = (wsMode === "grid") ? "strip" : "grid"
        saveSharedState()
    }

    function setMeterMode(mode) {
        if (!hasBattery) return
        if (mode !== "battery" && mode !== "sysload") return
        if (meterMode === mode) return
        meterMode = mode
        saveSharedState()
        triggerToast(
            mode === "sysload" ? (isNeonHud ? "\uf2db" : "󰍛") : (isNeonHud ? "\uf240" : "󰁹"),
            mode === "sysload" ? tr("meter_sysload", "Индикатор: CPU / RAM") : tr("meter_battery", "Индикатор: Батарея"),
            false, false
        )
    }

    function toggleMeterMode() {
        if (!hasBattery) return
        setMeterMode(meterMode === "battery" ? "sysload" : "battery")
    }

    function setPowerProfile(mode, label) {
        powerProfile = mode
        triggerToast((isNeonHud ? "\uf0e7 " : "󰁹 ") + tr("power_title", "Питание"), label, false, false)
        sh("python3 ~/.config/hypr/scripts/sonara-power.py " + mode)
    }

    // =========================================================================
    // СПИСКИ ДАННЫХ, ОБОИ, КАНВАСЫ И ТЕМЫ
    // =========================================================================
    property var wallpapers: []
    property var themes: []
    property string currentTheme: ""
    property var canvases: []
    property string activeCanvas: ""
    property var canvasCfg: ({})
    readonly property string activeCanvasPath: {
        if (!activeCanvas) return ""
        for (let i = 0; i < canvases.length; i++) {
            if (canvases[i].id === activeCanvas) {
                if (canvases[i].safe === false) return ""
                return canvases[i].path || ""
            }
        }
        return ""
    }
    readonly property var activeCanvasCfg: {
        if (!activeCanvas) return ({})
        return (canvasCfg && canvasCfg[activeCanvas]) ? canvasCfg[activeCanvas] : ({})
    }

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

    function gotoWs(n) {
        sh("hyprctl dispatch 'hl.dsp.focus({ workspace = \"" + n + "\" })'")
    }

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

    readonly property var powerItems: isNeonHud ? [
        { key: "S", icon: "\uf186", title: tr("power_sleep", "Сон"),          cmd: "systemctl suspend",  label: "\uf186  " + tr("power_sleep", "Сон") },
        { key: "D", icon: "\uf011", title: tr("power_shutdown", "Выключение"), cmd: "systemctl poweroff", label: "\uf011  " + tr("power_shutdown", "Выключение") },
        { key: "L", icon: "\uf023", title: tr("power_lock", "Блокировка"),     cmd: "~/.config/hypr/scripts/sonara-lock-info lock",           label: "\uf023  " + tr("power_lock", "Блокировка") },
        { key: "R", icon: "\uf021", title: tr("power_reboot", "Перезагрузка"), cmd: "systemctl reboot",   label: "\uf021  " + tr("power_reboot", "Перезагрузка") }
    ] : [
        { key: "S", icon: "󰤄", title: tr("power_sleep", "Сон"),          cmd: "systemctl suspend",  label: "󰤄  " + tr("power_sleep", "Сон") },
        { key: "D", icon: "󰐥", title: tr("power_shutdown", "Выключение"), cmd: "systemctl poweroff", label: "󰐥  " + tr("power_shutdown", "Выключение") },
        { key: "L", icon: "󰌾", title: tr("power_lock", "Блокировка"),     cmd: "~/.config/hypr/scripts/sonara-lock-info lock",           label: "󰌾  " + tr("power_lock", "Блокировка") },
        { key: "R", icon: "󰜉", title: tr("power_reboot", "Перезагрузка"), cmd: "systemctl reboot",   label: "󰜉  " + tr("power_reboot", "Перезагрузка") }
    ]

    readonly property var nitraVoiceItems: isNeonHud ? [
        { key: "T", label: "🎙  " + tr("nitra_talking", "Живой разговор (Talking)") },
        { key: root.aiBadge, label: "\uf130  " + tr("nitra_ptt", "Рация (Голосовое)") }
    ] : [
        { key: "T", label: "🎙  " + tr("nitra_talking", "Живой разговор (Talking)") },
        { key: root.aiBadge, label: "󰔊  " + tr("nitra_ptt", "Рация (Голосовое)") }
    ]

    readonly property var kbItems: [
        { key: "S", label: "Acid Spark" },
        { key: "C", label: "Crimson Velvet" },
        { key: "Y", label: "Cyberpunk Sunset" },
        { key: "D", label: "Deep Ocean" },
        { key: "E", label: "Emerald Abyss" },
        { key: "P", label: "Matrix Pulse" },
        { key: "M", label: "Miami Voice" },
        { key: "N", label: "Neon Matrix" },
        { key: "B", label: "Poisonous Berry" },
        { key: "R", label: "Radioactive Toxic" },
        { key: "L", label: "Synth Lotus" },
        { key: "T", label: "Toxic Amber" },
        { key: "U", label: "Ultramarine Storm" },
        { key: "V", label: "Violet Abyss" },
        { key: "W", label: (isNeonHud ? "\uf108  " : "󰍹  ") + "Ambilight" },
        { key: "Space", label: (isNeonHud ? "\uf002  " : "󰏘  ") + tr("kb_rofi_pick", "Выбор (Rofi)") },
        { key: "A", label: (isNeonHud ? "\uf021  " : "󰑓  ") + tr("kb_auto_rotate", "Авто-ротация") },
        { key: "0", label: (isNeonHud ? "\uf011  " : "󰌶  ") + tr("kb_off", "Выключить") }
    ]

    function sh(script) {
        Quickshell.execDetached(["bash", "-c", script])
    }

    function sendBridgeCmd(cmdName) {
        if (bridgeProc.running) bridgeProc.write(cmdName + "\n")
        else sh("printf '%s' '" + cmdName + "' > /tmp/qs_bridge_cmd")
    }

    signal openNitraChatRequested()

    function openNitraChat() {
        if (!aiEnabled) return
        sendBridgeCmd("refresh_drawer")
        if (profileName === "flux-dial") {
            dialSummoned = false
            if (activeHub !== "right") openHub("right")
            return
        }
        openNitraChatRequested()
    }

    function toggleNitraPause() {
        sendNitra("[PAUSE_TOGGLE]")
    }

    function toggleNitraLive() {
        sendNitra("[DIALOG_TOGGLE]")
    }

    function sendNitra(payload) {
        const clean = String(payload || "").replace(/\r?\n/g, " ")
        if (!clean) return
        if (bridgeProc.running) bridgeProc.write("nitra_send " + clean + "\n")
        else Quickshell.execDetached(["python3", "-c", "import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect('/tmp/nitra.sock'); s.sendall(sys.argv[1].encode()); s.close()", clean])
    }

    function applyWallpaper(path) {
        wpPaused = false
        if (activeCanvas !== "") {
            activeCanvas = ""
            sh("rm -f ~/.cache/qs_canvas_wp")
        }
        Quickshell.execDetached(["env", "WP=" + path, "sh", "-c", '$HOME/.local/bin/sonara-wallpaper "$WP"'])
    }

    function applyCanvas(cid) {
        if (!cid) return
        if (wpAuto) toggleWpAuto()
        wpPaused = false
        activeCanvas = cid
        sh("pkill -x mpvpaper 2>/dev/null; mkdir -p ~/.cache; printf '%s' '" + cid + "' > ~/.cache/qs_canvas_wp; printf 'canvas\\n%s\\n' '" + cid + "' > /tmp/qs_wp_current; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
    }

    function clearCanvas() {
        activeCanvas = ""
        sh("rm -f ~/.cache/qs_canvas_wp /tmp/qs_wp_current; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
    }

    function setCanvasCfg(cid, key, val) {
        if (!cid || !key) return
        const nextAll = Object.assign({}, canvasCfg || {})
        const nextScene = Object.assign({}, nextAll[cid] || {})
        nextScene[key] = val
        nextAll[cid] = nextScene
        canvasCfg = nextAll
        if (bridgeProc.running) bridgeProc.write("set_cfg " + cid + " " + key + " " + JSON.stringify(val) + "\n")
        else Quickshell.execDetached(["python3", scriptsDir + "/workshop_tool.py", "set-cfg", cid, key, JSON.stringify(val)])
    }

    function resetCanvasCfg(cid) {
        if (!cid) return
        Quickshell.execDetached(["python3", scriptsDir + "/workshop_tool.py", "reset-cfg", cid])
    }

    function applyTheme(name) {
        if (!name || name === currentTheme) return
        Quickshell.execDetached([
            "setsid", "-f", "env", "QS_NEXT_THEME=" + name,
            "sh", "-c", 'sleep 0.08; $HOME/.local/bin/sonara-theme "$QS_NEXT_THEME"'
        ])
    }

    function refreshVideoWallpapers() {
        if (!videoScanProc.running) videoScanProc.running = true
    }

    function formatWpInterval(sec) {
        if (sec < 60) return sec + tr("wall_sec_short", "с")
        return Math.round(sec / 60) + tr("wall_min_short", "м")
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

    // =========================================================================
    // ТОСТЫ, СУБМАПЫ И НЕОНОВОЕ СВЕЧЕНИЕ
    // =========================================================================
    property bool glowActive: false
    property bool glowMapped: false
    property bool superHeld: false
    property bool toastGlowActive: false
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

    readonly property bool shouldGlow: isNeonHud && (superHeld || toastGlowActive || inSubmap || isIgniting || isHoldingToast)
    onShouldGlowChanged: syncGlow()

    Timer { id: glowOpenTimer; interval: 16; onTriggered: if (root.shouldGlow) root.glowActive = true }
    Timer { id: glowUnmapTimer; interval: 200; onTriggered: if (!root.shouldGlow) root.glowMapped = false }

    Timer { id: toastOpenTimer; interval: 20; onTriggered: root.toastOpen = true }
    Timer {
        id: toastHideTimer; interval: 650
        onTriggered: {
            root.toastGlowActive = false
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
            submapCloseTimer.restart()
        }
    }
    Timer { id: submapCloseTimer; interval: 200; onTriggered: { root.submapMapped = false; root.pickedKey = "" } }

    function syncGlow() {
        if (shouldGlow) showGlow()
        else hideGlow()
    }

    function showGlow() {
        if (!isNeonHud) return
        glowOpenTimer.stop(); glowUnmapTimer.stop()
        if (!glowMapped) { glowMapped = true; glowOpenTimer.restart() } else { glowActive = true }
    }

    function hideGlow() {
        glowOpenTimer.stop(); glowUnmapTimer.stop()
        glowActive = false
        glowUnmapTimer.restart()
    }

    function triggerToast(keyText, descText, hold, clearHold, durationMs) {
        toastOpenTimer.stop(); toastHideTimer.stop(); toastUnmapTimer.stop()
        toastHideTimer.interval = (durationMs && durationMs > 0) ? durationMs : 650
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
        toastGlowActive = !hold
        if (!toastMapped) { toastMapped = true; toastOpenTimer.restart() } else { toastOpen = true }
        if (!hold) {
            toastHideTimer.restart()
        }
    }

    function openSubmap(mode, keyText, descText) {
    // sonara-interactive-toggle
    if (submapMapped && submapVisible && submapMode === mode && mode !== "nitra_voice") {
        closeSubmap()
        return
    }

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
        submapCloseTimer.restart()
    }

    function pickSubmapKey(mode, key, actionLabel, holdToast) {
        submapOpenTimer.stop(); submapFadeTimer.stop(); submapCloseTimer.stop()
        isIgniting = true; inSubmap = false
        submapMode = mode; submapMapped = true; submapVisible = true; pickedKey = key
        triggerToast(key, actionLabel, holdToast, false)
        submapFadeTimer.restart()
    }

    Component.onCompleted: sh("rm -f /tmp/qs_wp_auto; printf '%d' " + wpImgIntervalSec + " > /tmp/qs_wp_interval; printf '0' > /tmp/qs_drawer_w")

    onFrameAmbiChanged: {
        if (!_applyingState && bridgeProc.running) {
            bridgeProc.write("ambi " + (root.frameAmbi ? "1" : "0") + "\n")
        }
    }

    Process {
        id: bridgeProc
        command: [root.scriptsDir + "/sonara-bridged"]
        stdinEnabled: true
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.type === "ambi") {
                        if (msg.t && msg.b && msg.l && msg.r) {
                            root.ambiTop = msg.t
                            root.ambiBottom = msg.b
                            root.ambiLeft = msg.l
                            root.ambiRight = msg.r
                        }
                        return
                    }
                    if (msg.inFullscreen !== undefined) root.inFullscreen = !!msg.inFullscreen
                    if (msg.cornerGlue) {
                        root.glueTL = !!msg.cornerGlue.tl
                        root.glueTR = !!msg.cornerGlue.tr
                        root.glueBL = !!msg.cornerGlue.bl
                        root.glueBR = !!msg.cornerGlue.br
                        root.inFullscreen = !!msg.cornerGlue.fs
                    }
                    if (msg.type === "init") {
                        if (!root._profileMetaReady && msg.currentTheme) {
                            const prof = String(msg.currentTheme)
                            root.profileName = prof
                            root.hudStyle = (prof === "cyber-hud") ? "neon" : "glass"
                            root.makoProfileMode = (prof === "quad-frame" || prof === "flux-dial") ? "quad-frame" : ""
                        }
                        if (msg.sonaraState) root.applySonaraState(msg.sonaraState)
                        if (msg.nitraState) {
                            root.nitraState = msg.nitraState
                            root._lastNitraEventSeq = msg.nitraState.event_seq || 0
                        }
                        if (msg.langCode) root.langCode = msg.langCode
                        if (msg.i18n) {
                            root.i18n = msg.i18n
                            root.i18nRev++
                        }
                        if (msg.colors) {
                            root.themeBg = msg.colors.bg || root.themeBg
                            root.accent = msg.colors.accent || root.accent
                            root.accentDim = msg.colors.accentDim || root.accentDim
                            root.dim = msg.colors.dim || root.dim
                        }
                        root.wallpapers = msg.wallpapers || []
                        root.themes = msg.themes || []
                        root.currentTheme = msg.currentTheme || ""
                        root.canvases = msg.canvases || []
                        root.activeCanvas = msg.activeCanvas || ""
                        if (msg.canvasCfg) root.canvasCfg = msg.canvasCfg
                        root.apps = msg.apps || []
                        root.notifs = msg.notifs || []
                        root.chatMsgs = msg.chat || []
                        root.applyFocusedWorkspace(msg.focusedId || 1, true)
                        root.activeWin = msg.activeWin || ""
                        root.winRects = msg.winRects || []
                        root.allWinRects = msg.allWinRects || ({})
                        root.langText = msg.lang || root.langText
                        root.timeStr = msg.time || ""
                        root.kbText = msg.kb || root.kbText
                        root.wallText = msg.wall || root.wallText
                        root.wifiText = msg.wifi || root.wifiText
                        root.btText = msg.bt || root.btText
                        root.briText = msg.bri || root.briText
                        root.volText = msg.vol || root.volText
                        if (msg.volPct !== undefined) {
                            const prevV = root.volPct
                            const nextV = msg.volPct
                            const nextMuted = (msg.volMuted !== undefined) ? !!msg.volMuted : root.volMuted
                            root.volPct = nextV
                            if (root._volOverArmed && prevV <= 100 && nextV > 100 && !nextMuted) {
                                root.triggerToast("⚠ " + nextV + "%", root.tr("vol_overboost_warn", "Поосторожнее — громкость >100%"), false, false, 1900)
                            }
                        }
                        if (msg.volMuted !== undefined) root.volMuted = !!msg.volMuted
                        root._volOverArmed = true
                        root.micText = msg.mic || root.micText
                        if (msg.micPct !== undefined) root.micPct = msg.micPct
                        if (msg.micMuted !== undefined) root.micMuted = !!msg.micMuted
                        root.notifText = msg.notif || root.notifText
                        root.batText = msg.bat || "🔋 ..."
                        if (msg.hasBattery !== undefined) root.hasBattery = !!msg.hasBattery
                        if (msg.batPct !== undefined) root.batPct = msg.batPct
                        if (msg.batCharging !== undefined) root.batCharging = !!msg.batCharging
                        if (msg.cpuPct !== undefined) root.cpuPct = msg.cpuPct
                        if (msg.ramPct !== undefined) root.ramPct = msg.ramPct
                        root.powerProfile = msg.powerProfile || "balanced"
                    } else if (msg.type === "sonara_state" && msg.state) {
                        root.applySonaraState(msg.state)
                    } else if (msg.type === "nitra_state") {
                        root.nitraState = msg
                        const eseq = msg.event_seq || 0
                        if (eseq > root._lastNitraEventSeq) {
                            root._lastNitraEventSeq = eseq
                            root.nitraEvent(msg.event || "", msg.event_detail || "", eseq)
                        }
                    } else if (msg.type === "wallpapers") {
                        root.wallpapers = msg.items || []
                    } else if (msg.type === "locale") {
                        if (msg.langCode) root.langCode = msg.langCode
                        if (msg.i18n) {
                            root.i18n = msg.i18n
                            root.i18nRev++
                        }
                        if (msg.wall) root.wallText = msg.wall
                    } else if (msg.type === "clock") {
                        root.timeStr = msg.time
                    } else if (msg.type === "hypr") {
                        if (msg.winRects !== undefined) root.winRects = msg.winRects
                        if (msg.allWinRects !== undefined) root.allWinRects = msg.allWinRects
                        if (msg.focusedId) root.applyFocusedWorkspace(msg.focusedId, false)
                        root.activeWin = msg.activeWin !== undefined ? msg.activeWin : root.activeWin
                        root.langText = msg.lang || root.langText
                    } else if (msg.type === "polls") {
                        if (msg.time) root.timeStr = msg.time
                        if (msg.winRects !== undefined) root.winRects = msg.winRects
                        if (msg.allWinRects !== undefined) root.allWinRects = msg.allWinRects
                        if (msg.focusedId) root.applyFocusedWorkspace(msg.focusedId, false)
                        if (msg.activeWin !== undefined) root.activeWin = msg.activeWin
                        if (msg.lang) root.langText = msg.lang
                        if (msg.kb) root.kbText = msg.kb
                        if (msg.wall) root.wallText = msg.wall
                        if (msg.wifi) root.wifiText = msg.wifi
                        if (msg.bt) root.btText = msg.bt
                        if (msg.bri) root.briText = msg.bri
                        if (msg.vol) root.volText = msg.vol
                        if (msg.volPct !== undefined) root.volPct = msg.volPct
                        if (msg.volMuted !== undefined) root.volMuted = !!msg.volMuted
                        if (msg.mic) root.micText = msg.mic
                        if (msg.micPct !== undefined) root.micPct = msg.micPct
                        if (msg.micMuted !== undefined) root.micMuted = !!msg.micMuted
                        if (msg.notif) root.notifText = msg.notif
                        if (msg.bat) root.batText = msg.bat
                        if (msg.hasBattery !== undefined) root.hasBattery = !!msg.hasBattery
                        if (msg.batPct !== undefined) root.batPct = msg.batPct
                        if (msg.batCharging !== undefined) root.batCharging = !!msg.batCharging
                        if (msg.cpuPct !== undefined) root.cpuPct = msg.cpuPct
                        if (msg.ramPct !== undefined) root.ramPct = msg.ramPct
                        if (msg.powerProfile) root.powerProfile = msg.powerProfile
                    } else if (msg.type === "colors" && msg.colors) {
                        root.themeBg = msg.colors.bg || root.themeBg
                        root.accent = msg.colors.accent || root.accent
                        root.accentDim = msg.colors.accentDim || root.accentDim
                        root.dim = msg.colors.dim || root.dim
                        if (root.makoProfileMode !== "") {
                            root.sh("sleep 0.15; makoctl mode -a " + root.makoProfileMode + " >/dev/null 2>&1")
                        }
                    } else if (msg.type === "chat") {
                        root.chatMsgs = msg.messages || []
                    } else if (msg.type === "notifs") {
                        root.notifs = msg.items || []
                    } else if (msg.type === "apps") {
                        root.apps = msg.items || []
                    } else if (msg.type === "themes") {
                        root.themes = msg.items || []
                        if (msg.currentTheme !== undefined) root.currentTheme = msg.currentTheme
                    } else if (msg.type === "canvases") {
                        root.canvases = msg.items || []
                        if (msg.activeCanvas !== undefined) {
                            root.activeCanvas = msg.activeCanvas
                            if (root.activeCanvas !== "" && root.wpAuto) root.toggleWpAuto()
                        }
                        if (msg.canvasCfg !== undefined) root.canvasCfg = msg.canvasCfg
                    } else if (msg.type === "canvas_cfg") {
                        if (msg.items) root.canvases = msg.items
                        if (msg.canvasCfg !== undefined) root.canvasCfg = msg.canvasCfg
                    } else if (msg.type === "cava") {
                        root.cavaBars = msg.bars || []
                    } else if (msg.type === "hud") {
                        const kind = msg.kind
                        const a1 = msg.arg1 || ""
                        const a2 = msg.arg2 || ""
                        if (kind === "super_down") {
                            root.superHeld = true
                        } else if (kind === "super_up") {
                            root.superHeld = false
                        } else if (kind === "key") {
                            root.triggerToast(a1, a2, false, false)
                        } else if (kind === "key_hold_clear") {
                            root.triggerToast(a1, a2, false, true)
                        } else if (kind === "key_hold") {
                            root.closeSubmap()
                            root.triggerToast(a1, a2, true, false)
                        } else if (kind === "submap_enter") {
                            if (a1 === "sys_power" || a1 === "nitra_voice" || a1 === "themes") {
                                const sp = a2.split(":")
                                root.openSubmap(a1, sp[0] || "SUPER", sp[1] || root.tr("submap_default", "Субмап"))
                            }
                        } else if (kind === "submap_pick") {
                            if (a1 === "sys_power" || a1 === "nitra_voice" || a1 === "themes") {
                                const sp = a2.split(":")
                                root.pickSubmapKey(a1, sp[0] || "", sp[1] || "", a1 === "nitra_voice")
                            }
                        } else if (kind === "submap_exit") {
                            root.closeSubmap()
                        }
                    } else if (msg.type === "hypr_submap") {
                        const name = msg.name || ""
                        if (!name || name === "reset") {
                            if (root.inSubmap && !root.isIgniting) root.closeSubmap()
                        } else if (name === "sys_power" && !root.inSubmap) {
                            root.openSubmap("sys_power", "SUPER + S", root.tr("power_system", "Питание системы"))
                        } else if (name === "nitra_voice" && !root.inSubmap) {
                            root.openSubmap("nitra_voice", root.aiBadge, root.tr("nitra_voice_title", "Голосовая связь · {name}", { name: root.aiName }))
                        }
                    }
                } catch (e) {
                    console.error("Bridge JSON parse error:", e)
                }
            }
        }
    }

    Process {
        id: videoScanProc
        command: ["python3", root.scriptsDir + "/scan_video_wallpapers.py"]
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
        command: ["python3", root.scriptsDir + "/wp_auto.py"]
        running: root.wpAuto
    }

    // =========================================================================
    // СОСТОЯНИЕ ПРОФИЛЯ FLUX-DIAL
    // =========================================================================
    property bool dialSummoned: false
    property string activeHub: "" // "" | "top" | "bottom" | "left" | "right"
    onActiveHubChanged: {
        if (root.profileName === "flux-dial") {
            sh(activeHub !== "" ? "makoctl mode -a qs-hide" : "makoctl mode -r qs-hide")
        }
    }
    readonly property bool fluxHasWindows: (winRects && winRects.length > 0) || String(activeWin || "").trim().length > 0

    onFluxHasWindowsChanged: {
        if (!fluxHasWindows) dialSummoned = false
    }

    readonly property int fluxBatPct: batPct
    readonly property bool fluxBatCharging: batCharging

    property bool fluxAudioActive: false
    property bool fluxAudioHold: false
    property real fluxAudioEnergy: 0.0

    Timer {
        id: fluxAudioHoldTimer
        interval: 900
        onTriggered: fluxAudioHold = false
    }

    onCavaBarsChanged: {
        if (profileName !== "flux-dial") return
        const bars = cavaBars || []
        let peak = 0
        let bassSum = 0
        for (let i = 0; i < bars.length; i++) {
            if (bars[i] > peak) peak = bars[i]
            if (i < 12) bassSum += bars[i]
        }
        const hasSig = peak > 1
        fluxAudioActive = hasSig
        fluxAudioEnergy = hasSig ? Math.min(1.0, (bassSum / 1200.0) * 1.4) : 0.0
        if (hasSig) {
            fluxAudioHold = true
            fluxAudioHoldTimer.restart()
        }
    }

    function fluxNavigateGrid(dx, dy) {
        if (wsMode === "strip") {
            if (dx === 0) return
            const nextId = ((focusedId - 1 + dx + 9) % 9) + 1
            gotoWs(nextId)
            return
        }
        const mat = [
            [5, 4, 6],
            [2, 1, 3],
            [8, 7, 9]
        ]
        let r = 1, c = 1
        for (let i = 0; i < 3; i++) {
            for (let j = 0; j < 3; j++) {
                if (mat[i][j] === focusedId) { r = i; c = j }
            }
        }
        const nr = (r - dy + 3) % 3
        const nc = (c + dx + 3) % 3
        gotoWs(mat[nr][nc])
    }

    function openHub(axis) {
        dialSummoned = false
        activeHub = (activeHub === axis) ? "" : axis
        if (activeHub === "top") sendBridgeCmd("refresh_fast")
        else if (activeHub === "left") sendBridgeCmd("refresh_notifs")
        else if (activeHub === "right") sendBridgeCmd("refresh_drawer")
        else if (activeHub === "bottom") {
            if (wallTab === "vid") refreshVideoWallpapers()
            else if (wallTab === "canvas") sendBridgeCmd("refresh_canvases")
            else if (wallTab === "themes") sendBridgeCmd("refresh_themes")
        }
    }

    function closeHub() {
        activeHub = ""
    }

    function summonDial() {
        activeHub = ""
        dialSummoned = true
    }

    function dismissDial() {
        dialSummoned = false
        activeHub = ""
    }
}
