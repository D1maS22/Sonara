import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

FloatingWindow {
    id: win

    title: "Sonara Studio"
    implicitWidth: 1520
    implicitHeight: 900
    minimumSize: Qt.size(960, 600)
    color: "transparent"
    visible: true

    property bool _wasShown: false
    onVisibleChanged: {
        if (visible) _wasShown = true
        else if (_wasShown) Qt.quit()
    }

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string scriptsDir: homeDir + "/.config/hypr/scripts"
    readonly property string studioTool: scriptsDir + "/studio_tool.py"

    // =========================================================================
    // АДАПТИВНАЯ ТЕМА ПОД АКТИВНЫЙ ПРОФИЛЬ SONARA (ПАРИТЕТ С SONARA-SETTINGS)
    // =========================================================================
    property color themeBg: "#e0121318"
    property color accent: "#d8a6ff"
    property color accentDim: "#40d8a6ff"
    property color dim: "#c5c6d0"
    property string activeProfile: "chroma-stack"
    property string langCode: "en"
    property var i18n: ({})
    property int i18nRev: 0
    property bool aiEnabled: true
    property bool syncSkinWithPreview: true

    function tr(key, fallback, vars) {
        void win.i18nRev
        let s = (win.i18n && win.i18n[key] !== undefined && win.i18n[key] !== "")
            ? win.i18n[key]
            : (fallback !== undefined ? fallback : key)
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }

    readonly property bool isCyber: activeProfile === "cyber-hud"
    readonly property bool isFlux: activeProfile === "flux-dial"
    readonly property bool isMaterial: activeProfile === "chroma-stack"
    readonly property bool isGlass: !isCyber && !isFlux && !isMaterial

    readonly property int winRadius: isCyber ? 6 : (isFlux ? 30 : (isMaterial ? 24 : 16))
    readonly property int cardRadius: isCyber ? 5 : (isFlux ? 20 : (isMaterial ? 18 : 12))
    readonly property int ctrlRadius: isCyber ? 3 : (isFlux ? 14 : (isMaterial ? 13 : 8))
    readonly property int pillRadius: isCyber ? 3 : (isGlass ? 8 : 999)
    readonly property real winBorderW: isCyber ? 2.0 : (isFlux ? 2.0 : (isMaterial ? 0.0 : 1.2))

    function mixGlass(alpha, extraLight) {
        const l = extraLight !== undefined ? extraLight : 0.10
        const r = Math.min(1.0, themeBg.r * 0.68 + accent.r * 0.20 + l)
        const g = Math.min(1.0, themeBg.g * 0.68 + accent.g * 0.20 + l)
        const b = Math.min(1.0, themeBg.b * 0.68 + accent.b * 0.20 + l)
        return Qt.rgba(r, g, b, alpha)
    }

    function mixOpaque(scaleBase, accMix) {
        const r = Math.min(1.0, Math.max(0.0, themeBg.r * scaleBase * (1.0 - accMix) + accent.r * accMix))
        const g = Math.min(1.0, Math.max(0.0, themeBg.g * scaleBase * (1.0 - accMix) + accent.g * accMix))
        const b = Math.min(1.0, Math.max(0.0, themeBg.b * scaleBase * (1.0 - accMix) + accent.b * accMix))
        return Qt.rgba(r, g, b, 1.0)
    }

    readonly property color winBgColor: isCyber
        ? "#f9000000"
        : (isFlux
            ? Qt.rgba(0.024, 0.030, 0.058, 0.90)
            : (isMaterial
                ? mixOpaque(0.42, 0.07)
                : mixGlass(0.54, 0.11)))
    readonly property color panelBgColor: isCyber
        ? "#f206080e"
        : (isFlux
            ? Qt.rgba(0.016, 0.022, 0.048, 0.80)
            : (isMaterial
                ? mixOpaque(0.76, 0.14)
                : mixGlass(0.36, 0.15)))
    readonly property color cardBgColor: isCyber
        ? "#f00d1018"
        : (isFlux
            ? Qt.rgba(0.068, 0.082, 0.145, 0.82)
            : (isMaterial
                ? mixOpaque(1.08, 0.24)
                : "#42090c16"))
    readonly property color cardBorderColor: isCyber
        ? Qt.rgba(accent.r, accent.g, accent.b, 0.56)
        : (isFlux
            ? Qt.rgba(accent.r, accent.g, accent.b, 0.28)
            : (isMaterial
                ? Qt.rgba(accent.r, accent.g, accent.b, 0.24)
                : "#3affffff"))
    readonly property color winBorderColor: isCyber
        ? accent
        : (isFlux
            ? Qt.rgba(accent.r, accent.g, accent.b, 0.84)
            : (isMaterial
                ? "transparent"
                : "#5affffff"))
    readonly property color textMain: "#f5f5fa"
    readonly property color textOnAccent: "#0d0f16"

    Behavior on accent { ColorAnimation { duration: 200 } }
    Behavior on accentDim { ColorAnimation { duration: 200 } }
    Behavior on themeBg { ColorAnimation { duration: 200 } }

    // =========================================================================
    // СОСТОЯНИЕ СТУДИИ
    // =========================================================================
    property string viewMode: "stage"          // "stage" | "code" | "underlayer"
    property string rightTab: "sim"            // "sim" | "cfg"
    property var canvases: []
    property string currentCanvasId: ""
    property string currentCanvasPath: ""
    property var currentManifest: ({})
    property var currentSettings: []
    property var currentAssets: []
    property string loadedDraftPath: ""
    property int draftRev: 0
    property bool isDirty: false
    property bool sandboxSafe: true
    property var sandboxIssues: []
    property string loadErrorText: ""
    property string statusMsg: "Sonara Studio v0.1.0"
    property bool statusIsErr: false
    property bool newModalOpen: false
    property bool pickerOpen: false
    property bool renameModalOpen: false
    property string renameTargetId: ""
    property bool renameAutoId: true
    property bool newAutoId: true

    function slugifyCanvasId(rawTitle, fallback) {
        const tr = {
            "а":"a","б":"b","в":"v","г":"g","ґ":"g","д":"d","е":"e","є":"ye","ё":"yo","ж":"zh","з":"z",
            "и":"i","і":"i","ї":"yi","й":"y","к":"k","л":"l","м":"m","н":"n","о":"o","п":"p","р":"r",
            "с":"s","т":"t","у":"u","ф":"f","х":"kh","ц":"ts","ч":"ch","ш":"sh","щ":"shch","ъ":"","ы":"y",
            "ь":"","э":"e","ю":"yu","я":"ya"
        }
        const src = String(rawTitle || "").trim().toLowerCase()
        let out = ""
        for (let i = 0; i < src.length; i++) {
            const ch = src[i]
            out += (tr[ch] !== undefined) ? tr[ch] : ch
        }
        out = out.replace(/[^a-z0-9_-]+/g, "-").replace(/-+/g, "-").replace(/^[-_]+|[-_]+$/g, "")
        if (out.length > 40) out = out.slice(0, 40).replace(/[-_]+$/g, "")
        if (out.length < 2) {
            const fb = String(fallback || "scene").toLowerCase().replace(/[^a-z0-9_-]+/g, "-").replace(/^[-_]+|[-_]+$/g, "")
            out = fb.length >= 2 ? fb : "scene"
        }
        return out
    }

    function canvasIdExists(cid, ignoreId) {
        const c = String(cid || "").trim().toLowerCase()
        const ign = String(ignoreId || "").trim().toLowerCase()
        if (!c || c === ign) return false
        const arr = canvases || []
        for (let i = 0; i < arr.length; i++) {
            if (arr[i] && String(arr[i].id || "").toLowerCase() === c) return true
        }
        return false
    }

    function resolveCanvasTitle(cid) {
        if (cid === currentCanvasId && currentManifest && currentManifest.title) {
            const t = currentManifest.title
            if (typeof t === "object") return String(t.en || t.ru || t.uk || cid)
            return String(t)
        }
        const arr = canvases || []
        for (let i = 0; i < arr.length; i++) {
            if (arr[i] && arr[i].id === cid) return String(arr[i].name || cid)
        }
        return String(cid || "")
    }

    function openRenameModal(cid, explicitTitle) {
        const target = String(cid || currentCanvasId || "").trim()
        if (!target) return
        renameTargetId = target
        renameAutoId = true
        const curTitle = String(explicitTitle || resolveCanvasTitle(target) || target)
        renameTitleField.text = curTitle
        renameIdField.text = target
        pickerOpen = false
        renameModalOpen = true
        renameTitleField.forceActiveFocus()
        renameTitleField.selectAll()
    }

    function submitRenameProject() {
        const oldId = String(renameTargetId || "").trim()
        const newTitle = renameTitleField.text.trim()
        const newId = renameIdField.text.trim().toLowerCase()
        if (!oldId || !/^[a-z0-9][a-z0-9_-]{1,40}$/.test(newId) || canvasIdExists(newId, oldId)) return
        if (actionProc.running) actionProc.running = false
        actionProc.kind = "rename"
        actionProc.command = ["python3", studioTool, "rename-canvas", oldId, newId, newTitle]
        actionProc.running = true
    }


    property var sceneItem: null
    property var sceneCaps: ({})
    property var simCfg: ({})

    // =========================================================================
    // СИМУЛЯТОР СИГНАЛОВ (CANVAS_API v1.1)
    // =========================================================================
    property string simAudioMode: "beat"       // "off" | "sine" | "beat" | "edm"
    onSimAudioModeChanged: if (simAudioMode === "live") { const z = []; for (let i = 0; i < 32; i++) z.push(0); simBars = z; traceBarsPulse = 0 }
    property real simAudioGain: 0.85
    property var simBars: []
    property real simTime: 0.0

    property string simInputMode: "clicks"     // "off" | "hover" | "clicks"
    property real simCursorX: 960
    property real simCursorY: 540
    property bool simCursorActive: false
    property real simClickX: 960
    property real simClickY: 540
    property int simClickButton: 0
    property int simClickSeq: 0

    property int simWinCount: 0                // 0 | 1 | 2
    property string simActiveWin: ""
    property bool simFullscreen: false
    property bool simPaused: false
    property bool simOnBattery: false

    property real simWin1X: 240
    property real simWin1Y: 160
    property real simWin1W: 720
    property real simWin1H: 520
    property real simWin2X: 1020
    property real simWin2Y: 220
    property real simWin2W: 660
    property real simWin2H: 480

    readonly property var simWinRects: {
        const list = []
        if (simWinCount >= 1) list.push({ x: Math.round(simWin1X), y: Math.round(simWin1Y), w: Math.round(simWin1W), h: Math.round(simWin1H), title: simActiveWin || "kitty", focused: true })
        if (simWinCount >= 2) list.push({ x: Math.round(simWin2X), y: Math.round(simWin2Y), w: Math.round(simWin2W), h: Math.round(simWin2H), title: "Zen Browser", focused: false })
        return list
    }

    property int simGridCol: 0                 // -1 | 0 | 1
    property int simGridRow: 0                 // -1 | 0 | 1
    property real simWorldX: simGridCol
    property real simWorldY: simGridRow
    Behavior on simWorldX { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Behavior on simWorldY { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

    property string simProfile: "chroma-stack"
    property bool showPerchesOverlay: false
    property color simAccent: accent
    property color simBg: "#0e1018"
    property bool simPaletteOverride: false
    property string simPaletteHex: ""

    property string simAiStatus: "idle"        // "idle" | "thinking" | "speaking" | "listening"
    property int simAiSeq: 0
    readonly property var simAiState: ({
        state: simAiStatus,
        status: simAiStatus,
        live: simAiStatus === "listening" || simAiStatus === "speaking",
        event: simAiStatus === "idle" ? "" : simAiStatus,
        event_seq: simAiSeq
    })

    // Таймеры вспышек для Signal Tracing («Изнанка»)
    property real traceBarsPulse: 0
    property real traceCursorPulse: 0
    property real traceClickPulse: 0
    property real traceWinPulse: 0
    property real traceWorldPulse: 0
    property real traceAiPulse: 0

    readonly property var simFrameInsets: simProfile === "cyber-hud"
        ? ({ l: 4, r: 34, t: 4, b: 34 })
        : (simProfile === "flux-dial"
            ? ({ l: 32, r: 32, t: 32, b: 32 })
            : ({ l: 16, r: 16, t: 16, b: 16 }))

    readonly property var simPerches: {
        if (simProfile === "cyber-hud") {
            return [{ id: "cyber-bottom", xStart: 40, xEnd: 1860, y: 1046, kind: "frame" }]
        }
        if (simProfile === "flux-dial") {
            return [
                { id: "flux-core", xStart: 860, xEnd: 1060, y: 500, kind: "hub" },
                { id: "flux-bottom", xStart: 120, xEnd: 1800, y: 1048, kind: "frame" }
            ]
        }
        if (simProfile === "quad-frame") {
            return [
                { id: "quad-bottom", xStart: 32, xEnd: 1888, y: 1062, kind: "frame" },
                { id: "quad-top", xStart: 32, xEnd: 1888, y: 20, kind: "frame" }
            ]
        }
        return [
            { id: "chroma-bl", xStart: 18, xEnd: 340, y: 1034, kind: "deck" },
            { id: "chroma-br", xStart: 1580, xEnd: 1902, y: 1034, kind: "deck" },
            { id: "chroma-bottom", xStart: 350, xEnd: 1570, y: 1064, kind: "frame" }
        ]
    }

    function setStatus(msg, isErr) {
        statusMsg = msg || ""
        statusIsErr = !!isErr
    }

    function cycleViewMode() {
        if (viewMode === "stage") viewMode = "underlayer"
        else if (viewMode === "underlayer") viewMode = "code"
        else viewMode = "stage"
    }

    function syncSceneCaps() {
        if (bgLoader.status === Loader.Ready && bgLoader.item) {
            const it = bgLoader.item
            const props = [
                "bars", "accent", "bg", "cursorX", "cursorY", "cursorActive",
                "clickX", "clickY", "clickButton", "clickSeq", "inputMode",
                "paused", "onBattery", "powerProfile", "cfg", "winRects",
                "ambiTop", "ambiBottom", "ambiLeft", "ambiRight", "ambiActive",
                "frameInsets", "worldX", "worldY",
                "perches", "profileName", "activeWin", "inFullscreen",
                "aiState", "aiEnabled",
                "foregroundOverlay", "foregroundHitRect"
            ]
            const caps = {}
            for (let i = 0; i < props.length; i++) {
                caps[props[i]] = (props[i] in it)
            }
            sceneItem = null
            sceneCaps = caps
            sceneItem = it
            win._lastSoundSeq = (it && it.soundSeq !== undefined) ? Number(it.soundSeq) : 0
            loadErrorText = ""
        } else {
            sceneItem = null
            sceneCaps = ({})
            if (bgLoader.status === Loader.Error) {
                let errMsg = "QML compile/load error"
                if (win.loadedDraftPath !== "") {
                    try {
                        const c = Qt.createComponent("file://" + win.loadedDraftPath)
                        if (c && c.errorString && c.errorString().length > 0) {
                            errMsg = c.errorString().trim()
                        }
                        if (c && c.destroy) c.destroy()
                    } catch (e) {
                        errMsg = String(e)
                    }
                }
                loadErrorText = errMsg
                win.setStatus(errMsg.split("\n")[0], true)
            }
        }
    }

    function rebuildSimCfgFromManifest(man) {
        const next = {}
        const list = (man && Array.isArray(man.settings)) ? man.settings : []
        currentSettings = list
        for (let i = 0; i < list.length; i++) {
            const s = list[i]
            if (!s || s.type === "section" || !s.key) continue
            next[s.key] = s["default"]
        }
        simCfg = next
    }

    function updateSimCfg(key, val) {
        const next = Object.assign({}, simCfg || {})
        next[key] = val
        simCfg = next
        if (key === "inputMode" && (val === "off" || val === "hover" || val === "clicks")) {
            simInputMode = val
        }
    }

    // =========================================================================
    // ПРОЦЕССЫ ВЗАИМОДЕЙСТВИЯ С studio_tool.py
    // =========================================================================

    Process {
        id: extProfileWatchProc
        running: true
        command: ["python3", "-u", win.studioTool, "watch-env"]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.profile) {
                        win.activeProfile = String(d.profile)
                        win.simProfileName = String(d.profile)
                    }
                    if (d.aiEnabled !== undefined) {
                        win.aiEnabled = !!d.aiEnabled
                        if (!win.aiEnabled && win.rightTab === "ai") win.rightTab = "sim"
                    }
                    if (d.langCode) win.langCode = String(d.langCode)
                    if (d.i18n && typeof d.i18n === "object") {
                        win.i18n = d.i18n
                        win.i18nRev += 1
                    }
                    if (d.colors && typeof d.colors === "object") {
                        if (d.colors.bg) win.themeBg = d.colors.bg
                        if (d.colors.accent) win.accent = d.colors.accent
                        if (d.colors.accentDim) win.accentDim = d.colors.accentDim
                        if (d.colors.dim) win.dim = d.colors.dim
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: initProc
        command: ["python3", win.studioTool, "init"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.activeProfile) {
                        win.activeProfile = d.activeProfile
                        win.simProfile = d.activeProfile
                    }
                    if (d.langCode) win.langCode = d.langCode
                    if (d.i18n && typeof d.i18n === "object") { win.i18n = d.i18n; win.i18nRev += 1 }
                    if (d.aiEnabled !== undefined) win.aiEnabled = !!d.aiEnabled
                    if (d.colors) {
                        if (d.colors.bg) win.themeBg = d.colors.bg
                        if (d.colors.accent) {
                            win.accent = d.colors.accent
                            if (!win.simPaletteOverride) win.simAccent = d.colors.accent
                        }
                        if (d.colors.accentDim) win.accentDim = d.colors.accentDim
                        if (d.colors.dim) win.dim = d.colors.dim
                    }
                    if (Array.isArray(d.canvases)) {
                        win.canvases = d.canvases
                        const envCid = String(Quickshell.env("SONARA_STUDIO_CANVAS") || "").trim()
                        const pick = envCid || d.activeCanvas || (d.canvases.length > 0 ? d.canvases[0].id : "")
                        if (pick && !win.currentCanvasId) {
                            win.openCanvas(pick)
                        }
                    }
                } catch (e) {
                    win.setStatus("Init parse error: " + e, true)
                }
            }
        }
    }

    Connections {
        id: sfxConn
        target: win.sceneItem
        ignoreUnknownSignals: true
        function onSoundSeqChanged() {
            if (!win.sceneItem || !win.sceneItem.soundFile) return
            const sq = Number(win.sceneItem.soundSeq || 0)
            if (sq > win._lastSoundSeq) {
                win._lastSoundSeq = sq
                win.playCanvasSfx(win.sceneItem.soundFile, win.sceneItem.soundVol)
            }
        }
    }

    Process {
        id: loadProc
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (!d.ok) {
                        win.setStatus(d.error || win.tr("studio_st_load_failed", "Load failed"), true)
                        return
                    }
                    win.currentCanvasId = d.id || ""
                    win.currentCanvasPath = d.path || ""
                    win.currentManifest = d.manifest || ({})
                    win.currentAssets = d.assets || []
                    win.coordYMode = (d.studio && d.studio.coordYMode === "screen") ? "screen" : "math"
                    const _isPctH = !!(d.studio && d.studio.coordUnit === "pct_h")
                    const _rawObjs = (d.studio && Array.isArray(d.studio.objects)) ? d.studio.objects : []
                    const _refW = (d.studio && Number(d.studio.refW) > 0) ? Number(d.studio.refW) : 1920
                    const _refH = (d.studio && Number(d.studio.refH) > 0) ? Number(d.studio.refH) : 1080
                    const _scaleH = win.canvasH / _refH
                    const _uRef = _refH / 100.0
                    win.studioObjects = _rawObjs.map(o => {
                        const c = Object.assign({}, o)
                        if (c.x !== undefined) c.x = Math.round(win.canvasW * 0.5 + (Number(c.x) - _refW * 0.5) * _scaleH)
                        if (c.y !== undefined) c.y = Math.round(win.canvasH * 0.5 + (Number(c.y) - _refH * 0.5) * _scaleH)
                        if (Array.isArray(c.path)) c.path = c.path.map(pt => [Math.round(win.canvasW * 0.5 + (Number(pt[0]) - _refW * 0.5) * _scaleH), Math.round(win.canvasH * 0.5 + (Number(pt[1]) - _refH * 0.5) * _scaleH)])
                        if (!_isPctH && c.pathSpeedPx !== undefined && Number(c.pathSpeedPx) > 120) c.pathSpeedPx = Number((Number(c.pathSpeedPx) / _uRef).toFixed(1))
                        return c
                    })
                    win.hasStudioJson = !!(d.studio && typeof d.studio === "object")
                    win.selectedObjIdx = win.studioObjects.length > 0 ? 0 : -1
                    win.sandboxSafe = !!d.safe
                    win.sandboxIssues = d.issues || []
                    win.rebuildSimCfgFromManifest(win.currentManifest)
                    codeEditor.setCode(d.code || "")
                    win.isDirty = false
                    win.loadErrorText = ""
                    win.resetStageView()
                    if (d.studio && Array.isArray(d.studio.objects) && d.studio.objects.length > 0) {
                        win.compileUnderlayer()
                    } else {
                        win.loadedDraftPath = d.path || ""
                    }
                    win.undoStack = []; win.redoStack = []
                    win.reloadCanvasAssets()
                    win.setStatus(win.tr("studio_st_loaded", "Loaded: ") + win.currentCanvasId, false)
                } catch (e) {
                    win.setStatus("Load JSON error: " + e, true)
                }
            }
        }
    }

    property string _pendingDraftPayload: ""
    Process {
        id: draftProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingDraftPayload !== "") {
                draftProc.write(win._pendingDraftPayload)
                win._pendingDraftPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.ok && d.path) {
                        win.sandboxSafe = !!d.safe
                        win.sandboxIssues = d.issues || []
                        win.loadErrorText = ""
                        win.loadedDraftPath = d.path
                        if (!d.safe && d.issues && d.issues.length > 0) {
                            const it0 = d.issues[0]
                            const msg0 = (typeof it0 === "object" && it0 !== null) ? (it0.msg || it0.detail || JSON.stringify(it0)) : String(it0)
                            win.setStatus(win.tr("studio_st_sandbox_warn", "Sandbox warning: {msg}", { msg: msg0 }), true)
                        } else {
                            win.setStatus(win.tr("studio_st_hot_reloaded", "Hot reloaded rev #") + win.draftRev, false)
                        }
                    } else {
                        win.setStatus(d.error || win.tr("studio_st_draft_failed", "Draft save failed"), true)
                    }
                } catch (e) {
                    win.setStatus("Draft parse error: " + e, true)
                }
            }
        }
    }

    property string _pendingSavePayload: ""
    property bool _applyAfterSave: false
    Process {
        id: saveProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingSavePayload !== "") {
                saveProc.write(win._pendingSavePayload)
                win._pendingSavePayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.ok) {
                        win.isDirty = false
                        win.sandboxSafe = !!d.safe
                        win.sandboxIssues = d.issues || []
                        win.setStatus(win.tr("studio_st_saved", "Saved ") + win.currentCanvasId + "/main.qml (+ .bak)", false)
                        if (win._applyAfterSave) {
                            win._applyAfterSave = false
                            win._runApplyNow()
                        }
                    } else {
                        win._applyAfterSave = false
                        win.setStatus(d.error || win.tr("studio_st_save_failed", "Save failed"), true)
                    }
                } catch (e) {
                    win.setStatus("Save parse error: " + e, true)
                }
            }
        }
    }

    Process {
        id: actionProc
        property string kind: ""
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (actionProc.kind === "new" && d.ok && d.id) {
                        win.newModalOpen = false
                        initProc.running = true
                        win.openCanvas(d.id)
                        win.setStatus(win.tr("studio_st_created", "Created canvas: ") + d.id, false)
                    } else if (actionProc.kind === "rename" && d.ok && d.id) {
                        win.renameModalOpen = false
                        win.pickerOpen = false
                        initProc.running = true
                        if (d.oldId === win.currentCanvasId) {
                            if (win.isDirty) {
                                win.currentCanvasId = d.id
                                if (d.path) win.currentCanvasPath = d.path
                                if (d.manifest) win.currentManifest = d.manifest
                                win.reloadCanvasAssets()
                                win.triggerHotReload(false)
                            } else {
                                win.openCanvas(d.id)
                            }
                        }
                        win.setStatus(win.tr("studio_st_renamed", "Renamed -> ") + (d.title || d.id) + " (" + d.id + ")", false)
                    } else if (actionProc.kind === "preview" && d.ok) {
                        win.setStatus(win.tr("studio_st_preview_saved", "Saved preview.png ({id})", { id: win.currentCanvasId }), false)
                    } else if (actionProc.kind === "nvim" && d.ok) {
                        win.setStatus(win.tr("studio_st_nvim_attached", "Neovim attached ({editor}) — save with :w to live-reload", { editor: d.editor || "nvim" }), false)
                    } else if (actionProc.kind === "apply" && d.ok) {
                        win.setStatus(win.tr("studio_st_applied", "Applied '{id}' to desktop!", { id: win.currentCanvasId }), false)
                    } else {
                        win.setStatus(d.error || d.stderr || win.tr("studio_st_action_failed", "Action failed"), true)
                    }
                } catch (e) {}
            }
        }
    }

    property bool externalWatch: false

    Process {
        id: watchProc
        running: win.externalWatch && win.currentCanvasId !== ""
        command: ["python3", win.studioTool, "watch", win.currentCanvasId]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.changed && d.code !== undefined) {
                        win.sandboxSafe = !!d.safe
                        win.sandboxIssues = d.issues || []
                        codeEditor.setCode(d.code)
                        win.isDirty = false
                        win.triggerHotReload(false)
                        win.setStatus(win.tr("studio_st_nvim_synced", "Synced from Neovim (:w) -> rev #{rev}", { rev: win.draftRev }), false)
                    }
                } catch (e) {}
            }
        }
    }

    function launchExternalNvim() {
        if (!currentCanvasId) return
        externalWatch = true
        viewMode = "stage"
        if (actionProc.running) actionProc.running = false
        actionProc.kind = "nvim"
        actionProc.command = ["python3", studioTool, "open-nvim", currentCanvasId]
        actionProc.running = true
        setStatus(win.tr("studio_st_nvim_opened", "Opened Neovim for {id} (live sync on :w)", { id: currentCanvasId }), false)
    }

    // === СОСТОЯНИЕ ВИЗУАЛЬНОЙ «ИЗНАНКИ» (ЭТАП 3) ===
    property var studioObjects: []
    property bool hasStudioJson: false
    property int selectedObjIdx: -1
    property var selectedIndices: []
    onSelectedObjIdxChanged: {
        if (selectedObjIdx < 0) {
            if (selectedIndices && selectedIndices.length > 0) selectedIndices = []
        } else if (!selectedIndices || selectedIndices.indexOf(selectedObjIdx) < 0) {
            selectedIndices = [selectedObjIdx]
        }
    }

    function activeSelectionList() {
        const out = []
        const seen = {}
        const src = (selectedIndices && selectedIndices.length > 0) ? selectedIndices : (selectedObjIdx >= 0 ? [selectedObjIdx] : [])
        for (let i = 0; i < src.length; i++) {
            const k = Number(src[i])
            if (k >= 0 && k < studioObjects.length && !seen[k]) {
                seen[k] = true
                out.push(k)
            }
        }
        out.sort(function(a, b) { return a - b })
        return out
    }

    function setSelection(indices, primaryIdx) {
        const out = []
        const seen = {}
        const arr = Array.isArray(indices) ? indices : []
        for (let i = 0; i < arr.length; i++) {
            const k = Number(arr[i])
            if (k >= 0 && k < studioObjects.length && !seen[k]) {
                seen[k] = true
                out.push(k)
            }
        }
        out.sort(function(a, b) { return a - b })
        selectedIndices = out
        if (out.length === 0) {
            selectedObjIdx = -1
        } else if (primaryIdx !== undefined && primaryIdx >= 0 && out.indexOf(primaryIdx) >= 0) {
            selectedObjIdx = primaryIdx
        } else {
            selectedObjIdx = out[out.length - 1]
        }
    }

    function selectSingleObject(idx) {
        if (idx < 0 || idx >= studioObjects.length) {
            setSelection([], -1)
            return
        }
        setSelection([idx], idx)
    }

    function toggleObjectSelection(idx) {
        if (idx < 0 || idx >= studioObjects.length) return
        const cur = activeSelectionList()
        const pos = cur.indexOf(idx)
        if (pos >= 0) {
            cur.splice(pos, 1)
            setSelection(cur, cur.length > 0 ? cur[cur.length - 1] : -1)
        } else {
            cur.push(idx)
            setSelection(cur, idx)
        }
    }

    function selectAllVisibleLayers() {
        const all = []
        for (let i = 0; i < studioObjects.length; i++) {
            if (studioObjects[i] && studioObjects[i].visible !== false) all.push(i)
        }
        setSelection(all, all.length > 0 ? all[all.length - 1] : -1)
        setStatus(win.tr("studio_st_selected_n", "Selected {n} layer(s)", { n: all.length }), false)
    }
    property string studioScalePivot: "center"
    property string underlayerTool: "move"   // "move" | "scale" | "test"
    property real stageZoom: 1.0
    property real stagePanX: 0.0
    property real stagePanY: 0.0
    property bool spacePanHeld: false

    onIsTextInputFocusedChanged: if (isTextInputFocused) spacePanHeld = false

    function resetStageView() {
        stageZoom = 1.0
        stagePanX = 0.0
        stagePanY = 0.0
    }

    function clampStagePan(px, py, wrapW, wrapH, effS) {
        const bw = 1920 * effS
        const bh = 1080 * effS
        const maxX = Math.max(180, bw * 0.65 + wrapW * 0.35)
        const maxY = Math.max(120, bh * 0.65 + wrapH * 0.35)
        return [
            Math.max(-maxX, Math.min(maxX, px)),
            Math.max(-maxY, Math.min(maxY, py))
        ]
    }

    function panStageBy(dx, dy, wrapW, wrapH, effS) {
        const cl = clampStagePan(stagePanX + dx, stagePanY + dy, wrapW, wrapH, effS)
        stagePanX = cl[0]
        stagePanY = cl[1]
    }

    function zoomStageAt(factor, mx, my, wrapW, wrapH, fitS) {
        const fs = Math.max(0.1, Number(fitS || 0.5))
        const oldEff = Math.max(0.18, Math.min(4.0, fs * stageZoom))
        const minZ = 0.18 / fs
        const maxZ = 4.0 / fs
        const nextZ = Math.max(minZ, Math.min(maxZ, stageZoom * factor))
        const newEff = Math.max(0.18, Math.min(4.0, fs * nextZ))
        if (Math.abs(newEff - oldEff) < 0.0001) return

        const oldW = 1920 * oldEff
        const oldH = 1080 * oldEff
        const oldBoxX = (wrapW - oldW) * 0.5 + stagePanX
        const oldBoxY = (wrapH - oldH) * 0.5 + stagePanY
        const sx = (mx - oldBoxX) / oldEff
        const sy = (my - oldBoxY) / oldEff

        const newW = 1920 * newEff
        const newH = 1080 * newEff
        const rawPanX = (mx - sx * newEff) - (wrapW - newW) * 0.5
        const rawPanY = (my - sy * newEff) - (wrapH - newH) * 0.5
        const cl = clampStagePan(rawPanX, rawPanY, wrapW, wrapH, newEff)

        stageZoom = nextZ
        stagePanX = cl[0]
        stagePanY = cl[1]
    }

    function setStageReal100(wrapW, wrapH, fitS) {
        const fs = Math.max(0.1, Number(fitS || 0.5))
        stageZoom = Math.max(0.18 / fs, Math.min(4.0 / fs, 1.0 / fs))
        stagePanX = 0.0
        stagePanY = 0.0
    }
    property bool hotkeysModalOpen: false
    property bool leftDockVisible: true
    property bool rightDockVisible: true
    property string _pendingCompilePayload: ""

    property real liveSceneTime: 0.0

    function resetSceneTime() {
        simTime = 0
        liveSceneTime = 0
        if (sceneItem) {
            if (typeof sceneItem.resetState === "function") {
                sceneItem.resetState()
            } else if (sceneItem.t !== undefined) {
                sceneItem.t = 0
            }
            win._lastSoundSeq = (sceneItem.soundSeq !== undefined) ? Number(sceneItem.soundSeq) : 0
        } else {
            win._lastSoundSeq = 0
        }
    }

    function patchStudioTimeObj(idx, cfg) {
        if (idx < 0 || idx >= studioObjects.length || !cfg) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        copy.timeValue = Math.max(0, Number(cfg.timeValue !== undefined ? cfg.timeValue : 3))
        copy.timeUnit = (cfg.timeUnit === "ms" || cfg.timeUnit === "m") ? cfg.timeUnit : "s"
        copy.timeMode = (cfg.timeMode === "every") ? "every" : "after"
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    function patchStudioTime(idx, val, unit, mode) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        copy.timeValue = Math.max(0, Number(val || 0))
        copy.timeUnit = (unit === "ms" || unit === "m") ? unit : "s"
        copy.timeMode = (mode === "every") ? "every" : "after"
        const pPrint = parsePrintFromText(code)
        if (pPrint) {
            copy.printExpr = pPrint.expr
            copy.text = pPrint.expr.replace(_stripQuoteRe, "")
            if (pPrint.font) copy.font = pPrint.font
        }
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    // === ЖИВОЙ ПОТОК СИСТЕМНОГО CAVA (кнопка Live в пульте Signals) ===
    property var liveCavaBars: []

    Process {
        id: liveCavaProc
        running: win.simAudioMode === "live" && !win.simPaused
        command: ["python3", "-u", win.studioTool, "cava-live"]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                const parts = s.split(";")
                if (parts.length < 16) return
                const arr = new Array(32)
                const amp = Math.max(0.2, (win.simAudioGain !== undefined ? win.simAudioGain : 1.0))
                let sum = 0
                for (let i = 0; i < 32; i++) {
                    const v = Math.max(0, Math.min(1, (parseFloat(parts[i] || "0") / 100.0) * amp))
                    arr[i] = isNaN(v) ? 0 : v
                    if (i < 6) sum += arr[i]
                }
                win.liveCavaBars = arr
                if (win.simAudioMode === "live") {
                    win.simBars = arr
                    win.traceBarsPulse = Math.min(1, sum / 6.0)
                }
            }
        }
        stderr: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (s && win.simAudioMode === "live") win.setStatus(s, true)
            }
        }
    }

    // === МЕНЕДЖЕР АССЕТОВ (+ Obj: PNG / WebP / SVG / GIF) ===
    property var canvasAssets: []
    property int _pendingAssetLayerIdx: -1

    Process {
        id: assetListProc
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.ok && Array.isArray(d.assets)) win.canvasAssets = d.assets
                } catch (e) {}
            }
        }
    }

    Process {
        id: assetOpProc
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (Array.isArray(d.assets)) win.canvasAssets = d.assets
                    if (d.ok && d.imported && win._pendingAssetLayerIdx >= 0 && win._pendingAssetLayerIdx < win.studioObjects.length) {
                        win.assignAssetToLayer(win._pendingAssetLayerIdx, d.imported.rel, d.imported.name)
                        win.setStatus(win.tr("studio_st_imported_asset", "Imported asset: {name}", { name: d.imported.name }), false)
                    } else if (d.ok && d.generated) {
                        win.setStatus(win.tr("studio_st_generated_wav", "Generated WAV: {name}", { name: d.generated.name }), false)
                    } else if (!d.ok && !d.canceled && d.error) {
                        win.setStatus(win.tr("studio_st_asset_err", "Asset error: {err}", { err: d.error }), true)
                    }
                    win._pendingAssetLayerIdx = -1
                } catch (e) {
                    win._pendingAssetLayerIdx = -1
                }
            }
        }
    }

    // === ЗВУКОВОЙ ХОСТ (SFX + MUTE/VOLUME) И ГОРЯЧИЕ КЛАВИШИ ОБЪЕКТОВ (UNDO/REDO + COPY/PASTE) ===
    property real sfxVolume: 0.75
    property bool sfxMuted: false
    property var studioClipboard: null
    property var undoStack: []
    property var redoStack: []
    property bool _skipUndoRecord: false

    readonly property bool isTextInputFocused: {
        const fi = win.activeFocusItem
        if (!fi) return false
        return (fi.cursorPosition !== undefined) || (fi.echoMode !== undefined) || (fi.selectByMouse === true)
    }

    readonly property bool objectHotkeysEnabled: win.viewMode === "underlayer" && !win.newModalOpen && !win.exportModalOpen && !win.hotkeysModalOpen && !win.isTextInputFocused && !codeEditor.editorFocused

    function deepCloneObjects(arr) {
        try { return JSON.parse(JSON.stringify(arr || [])) } catch (e) { return [] }
    }

    function pushUndoSnapshot() {
        if (_skipUndoRecord) return
        const snap = deepCloneObjects(studioObjects)
        const next = undoStack.slice(-29)
        next.push(snap)
        undoStack = next
        redoStack = []
    }

    function studioUndo() {
        if (undoStack.length === 0) { setStatus(win.tr("studio_st_nothing_undo", "Nothing to undo"), false); return }
        const curSnap = deepCloneObjects(studioObjects)
        const rNext = redoStack.slice(-29)
        rNext.push(curSnap)
        redoStack = rNext

        const uNext = undoStack.slice(0)
        const prev = uNext.pop()
        undoStack = uNext
        _skipUndoRecord = true
        studioObjects = prev
        if (selectedObjIdx >= studioObjects.length) selectedObjIdx = studioObjects.length - 1
        _skipUndoRecord = false
        compileDebounce.restart()
        setStatus(win.tr("studio_st_undo_left", "Undo ({n} left)", { n: undoStack.length }), false)
    }

    function studioRedo() {
        if (redoStack.length === 0) { setStatus(win.tr("studio_st_nothing_redo", "Nothing to redo"), false); return }
        const curSnap = deepCloneObjects(studioObjects)
        const uNext = undoStack.slice(-29)
        uNext.push(curSnap)
        undoStack = uNext

        const rNext = redoStack.slice(0)
        const nextState = rNext.pop()
        redoStack = rNext
        _skipUndoRecord = true
        studioObjects = nextState
        if (selectedObjIdx >= studioObjects.length) selectedObjIdx = studioObjects.length - 1
        _skipUndoRecord = false
        compileDebounce.restart()
        setStatus(win.tr("studio_st_redo_left", "Redo ({n} left)", { n: redoStack.length }), false)
    }

    function copySelectedLayer() {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        if (sel.length === 1) {
            studioClipboard = deepCloneObjects(studioObjects[sel[0]])
            setStatus(win.tr("studio_st_copied_one", "Copied: {name}", { name: studioClipboard.name || studioClipboard.type }), false)
        } else {
            studioClipboard = { _multi: true, items: sel.map(i => deepCloneObjects(studioObjects[i])) }
            setStatus(win.tr("studio_st_copied_n", "Copied {n} layers", { n: sel.length }), false)
        }
    }

    function pasteLayerFromClipboard() {
        if (!studioClipboard) { setStatus(win.tr("studio_st_clipboard_empty", "Clipboard is empty (Ctrl+C first)"), false); return }
        pushUndoSnapshot()
        const next = studioObjects.slice(0)
        const now = Date.now()
        if (studioClipboard._multi && Array.isArray(studioClipboard.items)) {
            const newIdxs = []
            for (let k = 0; k < studioClipboard.items.length; k++) {
                const clone = deepCloneObjects(studioClipboard.items[k])
                clone.id = (clone.type || "obj") + "_" + now + "_" + k
                clone.name = String(clone.name || clone.type || "Layer").replace(/\s+Copy(\s+\d+)?$/, "") + " Copy"
                clone.x = Math.min(canvasW - 40, Math.round(Number(clone.x || canvasW * 0.5) + 28))
                clone.y = Math.min(canvasH - 40, Math.round(Number(clone.y || canvasH * 0.5) + 28))
                next.push(clone)
                newIdxs.push(next.length - 1)
            }
            studioObjects = next
            setSelection(newIdxs, newIdxs.length > 0 ? newIdxs[newIdxs.length - 1] : -1)
            compileDebounce.restart()
            setStatus(win.tr("studio_st_pasted_n", "Pasted {n} layers", { n: newIdxs.length }), false)
            return
        }
        const clone = deepCloneObjects(studioClipboard)
        clone.id = (clone.type || "obj") + "_" + now
        clone.name = String(clone.name || clone.type || "Layer").replace(/\s+Copy(\s+\d+)?$/, "") + " Copy"
        clone.x = Math.min(canvasW - 40, Math.round(Number(clone.x || canvasW * 0.5) + 28))
        clone.y = Math.min(canvasH - 40, Math.round(Number(clone.y || canvasH * 0.5) + 28))
        next.push(clone)
        studioObjects = next
        selectSingleObject(next.length - 1)
        compileDebounce.restart()
        setStatus(win.tr("studio_st_pasted_one", "Pasted: {name}", { name: clone.name }), false)
    }

    function duplicateSelectedLayer() {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        if (sel.length === 1) studioClipboard = deepCloneObjects(studioObjects[sel[0]])
        else studioClipboard = { _multi: true, items: sel.map(i => deepCloneObjects(studioObjects[i])) }
        pasteLayerFromClipboard()
    }

    function deleteSelectedLayer() {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        pushUndoSnapshot()
        if (sel.length === 1) {
            const nm = studioObjects[sel[0]].name || studioObjects[sel[0]].type
            removeStudioObject(sel[0])
            setStatus(win.tr("studio_st_deleted_one", "Deleted: {name} (Ctrl+Z to undo)", { name: nm }), false)
            return
        }
        const next = studioObjects.slice(0)
        for (let k = sel.length - 1; k >= 0; k--) next.splice(sel[k], 1)
        studioObjects = next
        const fallback = next.length > 0 ? Math.min(sel[0], next.length - 1) : -1
        setSelection(fallback >= 0 ? [fallback] : [], fallback)
        compileUnderlayer()
        setStatus(win.tr("studio_st_deleted_n", "Deleted {n} layers (Ctrl+Z to undo)", { n: sel.length }), false)
    }

    function nudgeSelectedLayer(dx, dy) {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        const updates = []
        for (let k = 0; k < sel.length; k++) {
            const i = sel[k]
            const o = studioObjects[i]
            if (!o) continue
            updates.push({
                idx: i,
                x: Math.max(20, Math.min(canvasW - 20, Math.round(Number(o.x || canvasW * 0.5) + dx))),
                y: Math.max(20, Math.min(canvasH - 20, Math.round(Number(o.y || canvasH * 0.5) + dy)))
            })
        }
        patchStudioBatchTransform(updates)
    }

    function toggleSelectedVisibility() {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        pushUndoSnapshot()
        let anyVis = false
        for (let k = 0; k < sel.length; k++) {
            if (studioObjects[sel[k]] && studioObjects[sel[k]].visible !== false) { anyVis = true; break }
        }
        const next = studioObjects.slice(0)
        for (let k = 0; k < sel.length; k++) {
            const copy = Object.assign({}, next[sel[k]])
            copy.visible = !anyVis
            next[sel[k]] = copy
        }
        studioObjects = next
        compileDebounce.restart()
        setStatus(win.tr(anyVis ? "studio_st_hidden" : "studio_st_shown", (anyVis ? "Hidden: {target}" : "Shown: {target}"), { target: sel.length === 1 ? (studioObjects[sel[0]].name || "Layer") : win.tr("studio_st_n_layers", "{n} layers", { n: sel.length }) }), false)
    }

    function reorderSelectedLayer(delta) {
        const sel = activeSelectionList()
        if (sel.length === 0) return
        if (delta < 0 && sel[0] <= 0) return
        if (delta > 0 && sel[sel.length - 1] >= studioObjects.length - 1) return
        pushUndoSnapshot()
        const next = studioObjects.slice(0)
        const newSel = []
        if (delta < 0) {
            for (let k = 0; k < sel.length; k++) {
                const i = sel[k]
                const tmp = next[i - 1]; next[i - 1] = next[i]; next[i] = tmp
                newSel.push(i - 1)
            }
        } else {
            for (let k = sel.length - 1; k >= 0; k--) {
                const i = sel[k]
                const tmp = next[i + 1]; next[i + 1] = next[i]; next[i] = tmp
                newSel.push(i + 1)
            }
        }
        studioObjects = next
        setSelection(newSel, selectedObjIdx + delta)
        compileDebounce.restart()
        setStatus(win.tr("studio_st_order_shifted", "Layer order shifted ({n})", { n: sel.length }), false)
    }

    property int _lastSoundSeq: 0

    Process {
        id: sfxDaemonProc
        command: ["python3", "-u", win.studioTool, "sound-daemon"]
        stdinEnabled: true
        running: true
    }

    function playCanvasSfx(relPath, vol) {
        if (!currentCanvasId || !relPath || sfxMuted) return
        const finalVol = Math.max(0.0, Math.min(1.0, Number(vol !== undefined ? vol : 0.75) * sfxVolume))
        if (finalVol <= 0.005) return
        if (!sfxDaemonProc.running) sfxDaemonProc.running = true
        sfxDaemonProc.write(JSON.stringify({
            cid: currentCanvasId,
            file: String(relPath),
            vol: finalVol
        }) + "\n")
    }


    // Горячие клавиши объектов в Underlayer (активны только вне текстовых полей)
    function setUnderlayerTool(mode) {
        if (mode !== "move" && mode !== "scale" && mode !== "test") return
        underlayerTool = mode
        const names = { move: "Move & Path (V)", scale: "Scale X/Y/Center (S)", test: "Interact Test — onClick/onCursor (T)" }
        setStatus(win.tr("studio_st_tool", "Tool: {name}", { name: names[mode] }), false)
    }

    function handleUnderlayerTestHover(sx, sy, active) {
        win.simCursorX = sx
        win.simCursorY = sy
        win.simCursorActive = active
        if (active) win.pulseCursor = 1.0
    }

    function handleUnderlayerTestClick(sx, sy, btn) {
        win.simClickX = sx
        win.simClickY = sy
        win.simClickButton = btn
        win.simClickSeq += 1
        win.pulseClick = 1.0
        if (win.sceneItem) {
            if ("clickX" in win.sceneItem) win.sceneItem.clickX = sx
            if ("clickY" in win.sceneItem) win.sceneItem.clickY = sy
            if ("clickButton" in win.sceneItem) win.sceneItem.clickButton = btn
            if ("clickSeq" in win.sceneItem && win.simClickSeq !== win.sceneItem.clickSeq) win.sceneItem.clickSeq = win.simClickSeq
        }
    }

    Shortcut { sequence: "V"; enabled: win.objectHotkeysEnabled; onActivated: win.setUnderlayerTool("move") }
    Shortcut { sequence: "S"; enabled: win.objectHotkeysEnabled; onActivated: win.setUnderlayerTool("scale") }
    Shortcut { sequence: "T"; enabled: win.objectHotkeysEnabled; onActivated: win.setUnderlayerTool("test") }
    Shortcut { sequence: "Ctrl+="; enabled: !win.isTextInputFocused && (win.viewMode === "underlayer" || win.viewMode === "stage"); onActivated: win.zoomStageAt(1.2, stageViewportWrap.width * 0.5, stageViewportWrap.height * 0.5, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
    Shortcut { sequence: "Ctrl++"; enabled: !win.isTextInputFocused && (win.viewMode === "underlayer" || win.viewMode === "stage"); onActivated: win.zoomStageAt(1.2, stageViewportWrap.width * 0.5, stageViewportWrap.height * 0.5, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
    Shortcut { sequence: "Ctrl+-"; enabled: !win.isTextInputFocused && (win.viewMode === "underlayer" || win.viewMode === "stage"); onActivated: win.zoomStageAt(1.0 / 1.2, stageViewportWrap.width * 0.5, stageViewportWrap.height * 0.5, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
    Shortcut { sequence: "Ctrl+0"; enabled: !win.isTextInputFocused && (win.viewMode === "underlayer" || win.viewMode === "stage"); onActivated: win.resetStageView() }
    Shortcut { sequence: "Ctrl+1"; enabled: !win.isTextInputFocused && (win.viewMode === "underlayer" || win.viewMode === "stage"); onActivated: win.setStageReal100(stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
    Shortcut {
        sequence: "P"
        enabled: win.objectHotkeysEnabled
        onActivated: {
            win.studioScalePivot = (win.studioScalePivot === "center" ? "edge" : "center")
            win.setStatus(win.tr("studio_st_pivot", "Scale Pivot: {mode}", { mode: win.studioScalePivot === "center" ? ("⊕ " + win.tr("studio_ul_pivot_center", "Center")) : ("◰ " + win.tr("studio_ul_pivot_edge", "Edge")) }), false)
        }
    }
    Shortcut {
        sequence: "0"
        enabled: win.objectHotkeysEnabled && win.selectedObjIdx >= 0
        onActivated: {
            const sel = win.activeSelectionList()
            if (sel.length === 0) return
            win.pushUndoSnapshot()
            win.patchStudioBatchTransform(sel.map(i => ({ idx: i, scaleX: 1.0, scaleY: 1.0 })))
            win.setStatus(win.tr("studio_st_scale_reset", "Scale reset to 1:1"), false)
        }
    }
    Shortcut { sequence: "F1"; enabled: !win.isTextInputFocused; onActivated: win.hotkeysModalOpen = !win.hotkeysModalOpen }
    Shortcut { sequence: "?"; enabled: !win.isTextInputFocused; onActivated: win.hotkeysModalOpen = !win.hotkeysModalOpen }

    Shortcut { sequence: "Ctrl+A"; enabled: win.objectHotkeysEnabled; onActivated: win.selectAllVisibleLayers() }
    Shortcut { sequence: "Ctrl+C"; enabled: win.objectHotkeysEnabled; onActivated: win.copySelectedLayer() }
    Shortcut { sequence: "Ctrl+V"; enabled: win.objectHotkeysEnabled; onActivated: win.pasteLayerFromClipboard() }
    Shortcut { sequence: "Ctrl+D"; enabled: win.objectHotkeysEnabled; onActivated: win.duplicateSelectedLayer() }
    Shortcut { sequence: "Delete"; enabled: win.objectHotkeysEnabled; onActivated: win.deleteSelectedLayer() }
    Shortcut { sequence: "Backspace"; enabled: win.objectHotkeysEnabled; onActivated: win.deleteSelectedLayer() }
    Shortcut { sequence: "Ctrl+Z"; enabled: win.objectHotkeysEnabled; onActivated: win.studioUndo() }
    Shortcut { sequence: "Ctrl+Shift+Z"; enabled: win.objectHotkeysEnabled; onActivated: win.studioRedo() }
    Shortcut { sequence: "Ctrl+Y"; enabled: win.objectHotkeysEnabled; onActivated: win.studioRedo() }
    Shortcut { sequence: "Left"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(-5, 0) }
    Shortcut { sequence: "Right"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(5, 0) }
    Shortcut { sequence: "Up"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(0, -5) }
    Shortcut { sequence: "Down"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(0, 5) }
    Shortcut { sequence: "Shift+Left"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(-20, 0) }
    Shortcut { sequence: "Shift+Right"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(20, 0) }
    Shortcut { sequence: "Shift+Up"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(0, -20) }
    Shortcut { sequence: "Shift+Down"; enabled: win.objectHotkeysEnabled; onActivated: win.nudgeSelectedLayer(0, 20) }
    Shortcut { sequence: "H"; enabled: win.objectHotkeysEnabled; onActivated: win.toggleSelectedVisibility() }
    Shortcut { sequence: "["; enabled: win.objectHotkeysEnabled; onActivated: win.reorderSelectedLayer(-1) }
    Shortcut { sequence: "]"; enabled: win.objectHotkeysEnabled; onActivated: win.reorderSelectedLayer(1) }

    function pickSoundAsset() {
        if (!currentCanvasId) return
        _pendingAssetLayerIdx = -1
        if (assetOpProc.running) assetOpProc.running = false
        assetOpProc.command = ["python3", studioTool, "sound-pick", currentCanvasId]
        assetOpProc.running = true
    }

    function genBuiltinSound(preset) {
        if (!currentCanvasId) return
        _pendingAssetLayerIdx = -1
        if (assetOpProc.running) assetOpProc.running = false
        assetOpProc.command = ["python3", studioTool, "sound-gen", currentCanvasId, String(preset || "click")]
        assetOpProc.running = true
    }

    function reloadCanvasAssets() {
        if (!currentCanvasId) { canvasAssets = []; return }
        if (assetListProc.running) assetListProc.running = false
        assetListProc.command = ["python3", studioTool, "assets-list", currentCanvasId]
        assetListProc.running = true
    }

    function pickAssetForLayer(idx) {
        if (!currentCanvasId) return
        _pendingAssetLayerIdx = idx
        if (assetOpProc.running) assetOpProc.running = false
        assetOpProc.command = ["python3", studioTool, "asset-pick", currentCanvasId]
        assetOpProc.running = true
    }

    function importAssetPathForLayer(idx, srcPath) {
        if (!currentCanvasId || !srcPath) return
        _pendingAssetLayerIdx = idx
        if (assetOpProc.running) assetOpProc.running = false
        assetOpProc.command = ["python3", studioTool, "asset-import-path", currentCanvasId, srcPath]
        assetOpProc.running = true
    }

    function deleteCanvasAsset(fileName) {
        if (!currentCanvasId || !fileName) return
        _pendingAssetLayerIdx = -1
        if (assetOpProc.running) assetOpProc.running = false
        assetOpProc.command = ["python3", studioTool, "asset-delete", currentCanvasId, fileName]
        assetOpProc.running = true
    }

    function assignAssetToLayer(idx, relPath, fileName) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        copy.assetFile = relPath || ""
        if (fileName && (!copy.name || /^Object\s+\d+$/.test(String(copy.name)))) {
            copy.name = String(fileName).replace(/\.[^.]+$/, "")
        }
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    function applyPartPreset(idx, presetId) {
        if (idx < 0 || idx >= studioObjects.length) return
        const presets = {
            rain:      { partEmitter: "screen", partShape: "streak", partCount: 140, partSpeed: 680, partDir: 95,  partSpread: 6,   partGravity: 320, partWind: 35,  partLife: 2.2, partSize: 3.5, partColorMode: "solid",   partWinBounce: true,  partAudioReact: 0.45, partCursorMode: "repel",   size: 240, scaleX: 1.0, scaleY: 1.0 },
            snow:      { partEmitter: "screen", partShape: "glow",   partCount: 110, partSpeed: 70,  partDir: 90,  partSpread: 28,  partGravity: 20,  partWind: 25,  partLife: 6.5, partSize: 6.0, partColorMode: "solid",   partWinBounce: false, partAudioReact: 0.25, partCursorMode: "repel",   size: 240, scaleX: 1.0, scaleY: 1.0 },
            fireflies: { partEmitter: "box",    partShape: "glow",   partCount: 60,  partSpeed: 48,  partDir: 270, partSpread: 360, partGravity: -8,  partWind: 0,   partLife: 4.5, partSize: 7.5, partColorMode: "hue",     partWinBounce: false, partAudioReact: 0.65, partCursorMode: "attract", size: 300, scaleX: 2.8, scaleY: 1.6 },
            embers:    { partEmitter: "box",    partShape: "glow",   partCount: 95,  partSpeed: 145, partDir: 270, partSpread: 45,  partGravity: -90, partWind: 40,  partLife: 2.8, partSize: 5.5, partColorMode: "fade",    partWinBounce: false, partAudioReact: 0.85, partCursorMode: "repel",   size: 200, scaleX: 3.4, scaleY: 0.6 },
            fountain:  { partEmitter: "point",  partShape: "dot",    partCount: 105, partSpeed: 430, partDir: 270, partSpread: 38,  partGravity: 560, partWind: 0,   partLife: 2.4, partSize: 5.0, partColorMode: "rainbow", partWinBounce: true,  partAudioReact: 0.70, partCursorMode: "repel",   size: 180, scaleX: 1.0, scaleY: 1.0 },
            warp:      { partEmitter: "ring",   partShape: "streak", partCount: 130, partSpeed: 380, partDir: 0,   partSpread: 360, partGravity: 0,   partWind: 0,   partLife: 1.7, partSize: 3.5, partColorMode: "fade",    partWinBounce: false, partAudioReact: 0.80, partCursorMode: "attract", size: 240, scaleX: 1.0, scaleY: 1.0 }
        }
        const pr = presets[presetId]
        if (!pr) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx], pr)
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    function applyCavaPreset(idx, presetId) {
        if (idx < 0 || idx >= studioObjects.length) return
        const presets = {
            club:  { cavaMode: "bars",   cavaCount: 32, cavaGain: 1.25, cavaSmooth: 0.68, cavaGap: 0.28, cavaBand: "full", cavaSym: "center", cavaColorMode: "grad",     cavaGlow: true,  size: 190, scaleX: 3.6, scaleY: 1.0 },
            led:   { cavaMode: "led",    cavaCount: 24, cavaGain: 1.35, cavaSmooth: 0.62, cavaGap: 0.24, cavaBand: "full", cavaSym: "lr",     cavaColorMode: "reactive", cavaGlow: false, size: 200, scaleX: 3.4, scaleY: 1.1 },
            wave:  { cavaMode: "wave",   cavaCount: 40, cavaGain: 1.20, cavaSmooth: 0.78, cavaGap: 0.20, cavaBand: "full", cavaSym: "center", cavaColorMode: "grad",     cavaGlow: true,  size: 190, scaleX: 4.0, scaleY: 1.0 },
            sound: { cavaMode: "mirror", cavaCount: 48, cavaGain: 1.25, cavaSmooth: 0.70, cavaGap: 0.30, cavaBand: "full", cavaSym: "center", cavaColorMode: "solid",    cavaGlow: true,  size: 200, scaleX: 3.8, scaleY: 0.9 },
            arc:   { cavaMode: "radial", cavaCount: 36, cavaGain: 1.25, cavaSmooth: 0.70, cavaGap: 0.32, cavaBand: "full", cavaSym: "center", cavaColorMode: "grad",     cavaGlow: true,  cavaArc: 180, cavaDir: "out",  cavaSpin: 0.0,  size: 320, scaleX: 1.0, scaleY: 1.0 },
            ring:  { cavaMode: "radial", cavaCount: 48, cavaGain: 1.20, cavaSmooth: 0.66, cavaGap: 0.30, cavaBand: "full", cavaSym: "center", cavaColorMode: "rainbow",  cavaGlow: true,  cavaArc: 360, cavaDir: "both", cavaSpin: 0.25, size: 320, scaleX: 1.0, scaleY: 1.0 }
        }
        const pr = presets[presetId]
        if (!pr) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx], pr)
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    // === ЕДИНАЯ ИЗОТРОПНАЯ СЕТКА %H (0, 0 = центр экрана; 1 ед. = 1% высоты) ===
    readonly property int screenMaxW: {
        if (Quickshell.screens && Quickshell.screens.length > 0) {
            let mw = 0
            for (let i = 0; i < Quickshell.screens.length; i++) mw = Math.max(mw, Number(Quickshell.screens[i].width || 0))
            if (mw > 0) return Math.round(mw)
        }
        return 1920
    }
    readonly property int screenMaxH: {
        if (Quickshell.screens && Quickshell.screens.length > 0) {
            let mh = 0
            for (let i = 0; i < Quickshell.screens.length; i++) mh = Math.max(mh, Number(Quickshell.screens[i].height || 0))
            if (mh > 0) return Math.round(mh)
        }
        return 1080
    }
    readonly property int canvasW: screenMaxW
    readonly property int canvasH: screenMaxH
    readonly property real unitPx: Math.max(0.01, canvasH / 100.0)
    property string coordYMode: "math" // "math" (+Y вверх) | "screen" (+Y вниз)
    property int underlayerGridMode: 2

    function toUnitX(px) { return Number(((Number(px) - canvasW * 0.5) / unitPx).toFixed(1)) }
    function toUnitY(py) { return Number((((Number(py) - canvasH * 0.5) * (coordYMode === "math" ? -1 : 1)) / unitPx).toFixed(1)) }
    function fromUnitX(ux) { return Math.round(canvasW * 0.5 + Number(ux) * unitPx) }
    function fromUnitY(uy) { return Math.round(canvasH * 0.5 + Number(uy) * unitPx * (coordYMode === "math" ? -1 : 1)) }

    function _flipNumStr(s) {
        const n = Number(s)
        if (isNaN(n) || n === 0) return "0"
        return String(Number((-n).toFixed(2)))
    }

    function _flipDslYAxis(codeStr) {
        if (!codeStr) return ""
        const lines = String(codeStr).split("\n")
        for (let i = 0; i < lines.length; i++) {
            if (/^\s*\/\//.test(lines[i])) continue
            let ln = lines[i]
            ln = ln.replace(/(follow_path|followPath)\(\s*(\[\[[\s\S]*?\]\])/, function(full, fn, arrStr) {
                try {
                    const pts = JSON.parse(arrStr)
                    if (Array.isArray(pts)) {
                        const flipped = pts.map(p => [Number(Number(p[0] || 0).toFixed(1)), Number((-Number(p[1] || 0)).toFixed(1))])
                        return fn + "(" + JSON.stringify(flipped)
                    }
                } catch (e) {}
                return full
            })
            ln = ln.replace(/\b(move_to|moveTo|move)\(\s*([^,\)]+)\s*,\s*(-?\d+(?:\.\d+)?)\s*\)/g, function(full, fn, xArg, yNum) {
                return fn + "(" + xArg.trim() + ", " + _flipNumStr(yNum) + ")"
            })
            ln = ln.replace(/\b(oy\s*(?:=|\+=|-=)\s*)(-?\d+(?:\.\d+)?)\b/g, function(full, lhs, yNum) {
                return lhs + _flipNumStr(yNum)
            })
            lines[i] = ln
        }
        return lines.join("\n")
    }

    function setCoordYMode(newMode) {
        const m = (newMode === "screen") ? "screen" : "math"
        if (m === coordYMode) return
        coordYMode = m
        if (studioObjects && studioObjects.length > 0) {
            const next = []
            for (let i = 0; i < studioObjects.length; i++) {
                const copy = Object.assign({}, studioObjects[i])
                if (copy.triggers && typeof copy.triggers === "object") {
                    const tr = Object.assign({}, copy.triggers)
                    const tkeys = Object.keys(tr)
                    for (let k = 0; k < tkeys.length; k++) {
                        const tk = tkeys[k]
                        if (tr[tk]) tr[tk] = _flipDslYAxis(tr[tk])
                    }
                    copy.triggers = tr
                }
                next.push(copy)
            }
            studioObjects = next
        }
        setStatus(win.tr("studio_st_grid", "Grid: (0, 0) center · %H · {mode}", { mode: m === "math" ? win.tr("studio_ul_ymode_math", "Y↑ Math") : win.tr("studio_ul_ymode_screen", "Y↓ Screen") }), false)
        compileUnderlayer()
    }

    function addStudioObject(kind) {
        const next = studioObjects.slice(0)
        const n = next.length + 1
        const names = { orb: "Glow Orb", ring: "Neon Ring", rect: "Rect", tri: "Triangle", hex: "Hexagon", star: "Star", diamond: "Diamond", line: "Laser Line", arc: "Neon Arc", cava_ring: "CAVA EQ", particles: "Particles", text: "Label", asset: "Object", hitbox: "Hitbox" }
        let hbTagDef = "center"
        if (kind === "hitbox") {
            const usedTags = {}
            for (let i = 0; i < next.length; i++) if (next[i] && next[i].hbTag) usedTags[String(next[i].hbTag)] = true
            if (usedTags["center"]) {
                let k = 2
                while (usedTags["zone_" + k]) k++
                hbTagDef = "zone_" + k
            }
        }
        const defTrig = (kind === "cava_ring" || kind === "hitbox") ? ({})
            : (kind === "orb" ? ({ onCursor: "attract(0.18);" })
            : (kind === "text" ? ({ onTick: 'print("SONARA", "JetBrainsMono Nerd Font");' }) : ({ onWorld: "parallax(6);" })))
        next.push({
            id: kind + "_" + n,
            name: kind === "hitbox" ? ("Hitbox (" + hbTagDef + ")") : ((names[kind] || kind) + " " + n),
            type: kind,
            x: Math.round(canvasW * 0.5),
            y: Math.round(canvasH * 0.5),
            size: kind === "cava_ring" ? 300 : 180,
            scaleX: 1.0,
            scaleY: 1.0,
            baseRot: 0,
            shapeStyle: (kind === "line" || kind === "arc") ? "glow" : "fill",
            strokeWidth: 4,
            cornerRadius: 0.18,
            opacity: 0.85,
            lifeTime: -1,
            colorMode: "accent",
            color: kind === "hitbox" ? "#22d3ee" : "#d8a6ff",
            hbTag: kind === "hitbox" ? hbTagDef : "",
            hbShape: "rect",
            hbSense: "object",
            visible: true,
            zLayer: 0,
            path: [],
            pathSpeedPx: 24,
            pathMode: "loop",
            timeValue: 3,
            timeUnit: "s",
            timeMode: "after",
            text: "SONARA",
            printExpr: "\"SONARA\"",
            font: "JetBrainsMono Nerd Font",
            triggers: defTrig
        })
        studioObjects = next
        selectedObjIdx = next.length - 1
        compileUnderlayer()
    }

    function removeStudioObject(idx) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        next.splice(idx, 1)
        studioObjects = next
        selectedObjIdx = Math.min(selectedObjIdx, next.length - 1)
        compileUnderlayer()
    }

    function moveStudioObject(idx, delta) {
        const dst = idx + delta
        if (idx < 0 || idx >= studioObjects.length || dst < 0 || dst >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const tmp = next[idx]
        next[idx] = next[dst]
        next[dst] = tmp
        studioObjects = next
        if (selectedObjIdx === idx) selectedObjIdx = dst
        else if (selectedObjIdx === dst) selectedObjIdx = idx
        compileUnderlayer()
    }

    function patchStudioTransform(idx, nx, ny, nsize, nsx, nsy) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        if (nx >= 0) copy.x = Math.round(nx)
        if (ny >= 0) copy.y = Math.round(ny)
        if (nsize > 0) copy.size = Math.round(nsize)
        if (nsx > 0) copy.scaleX = Number(nsx.toFixed(2))
        if (nsy > 0) copy.scaleY = Number(nsy.toFixed(2))
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    function patchStudioBatchTransform(updates) {
        if (!Array.isArray(updates) || updates.length === 0) return
        const next = studioObjects.slice(0)
        let changed = false
        for (let k = 0; k < updates.length; k++) {
            const u = updates[k]
            if (!u || u.idx === undefined || u.idx < 0 || u.idx >= next.length) continue
            const copy = Object.assign({}, next[u.idx])
            if (u.x !== undefined && u.x >= 0) copy.x = Math.round(u.x)
            if (u.y !== undefined && u.y >= 0) copy.y = Math.round(u.y)
            if (u.size !== undefined && u.size > 0) copy.size = Math.round(u.size)
            if (u.scaleX !== undefined && u.scaleX > 0) copy.scaleX = Number(Number(u.scaleX).toFixed(2))
            if (u.scaleY !== undefined && u.scaleY > 0) copy.scaleY = Number(Number(u.scaleY).toFixed(2))
            next[u.idx] = copy
            changed = true
        }
        if (changed) {
            studioObjects = next
            compileDebounce.restart()
        }
    }

    function patchStudioObject(idx, prop, val, autoCompile) {
        if (idx < 0 || idx >= studioObjects.length) return
        const propAlias = { cava_mode: "cavaMode", cava_gain: "cavaGain", cava_spin: "cavaSpin", part_speed: "partSpeed", part_gravity: "partGravity", part_wind: "partWind" }
        const realProp = propAlias[prop] || prop
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        if (realProp !== prop) delete copy[prop]
        copy[realProp] = val
        if (realProp === "hbTag" && copy.type === "hitbox") copy.name = "Hitbox (" + String(val) + ")"
        next[idx] = copy
        studioObjects = next
        if (autoCompile) compileDebounce.restart()
    }

    // === ДВУСТОРОННЯЯ СИНХРОНИЗАЦИЯ ТРАЕКТОРИИ: ХОЛСТ (ЛАССО/УЗЛЫ) <-> КОД followPath(...) ===
    readonly property var _fpParseRe: new RegExp("(?:follow_path|followPath)\\(\\s*(\\[\\[[\\s\\S]*?\\]\\])\\s*(?:,\\s*([^,\\)]+))?(?:,\\s*[\\x22\\x27]?(loop|pingpong|once)[\\x22\\x27]?)?\\s*\\)")

    function formatFollowPathCall(pts, speedPx, mode) {
        const coords = pts.map(p => "[" + win.toUnitX(p[0]) + "," + win.toUnitY(p[1]) + "]").join(",")
        const spd = Number(Number(speedPx || 24).toFixed(1))
        const md = (mode === "pingpong" || mode === "once") ? mode : "loop"
        return 'follow_path([' + coords + '], ' + spd + ', "' + md + '");'
    }

    function parseFollowPathFromText(txt) {
        if (!txt) return null
        const m = String(txt).match(_fpParseRe)
        if (!m) return null
        try {
            const pts = JSON.parse(m[1])
            if (!Array.isArray(pts) || pts.length < 2) return null
            const spdNum = m[2] ? Number(String(m[2]).trim()) : NaN
            const mode = m[3] || "loop"
            const screenPts = pts.map(p => [win.fromUnitX(p[0]), win.fromUnitY(p[1])])
            return { pts: screenPts, speedPx: isNaN(spdNum) ? null : spdNum, mode: mode }
        } catch (e) {
            return null
        }
    }

    function applyPathAndSyncCode(idx, pts, speedPx, mode, focusTick) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        const tr = Object.assign({}, copy.triggers || ({}))

        const spd = (speedPx !== undefined && speedPx !== null) ? Number(speedPx) : Number(copy.pathSpeedPx !== undefined ? copy.pathSpeedPx : 24)
        const md = mode || copy.pathMode || "loop"

        copy.path = pts || []
        copy.pathSpeedPx = spd
        copy.pathMode = md

        let targetKey = (underlayerDockRef && underlayerDockRef.activeTrigger === "onTime") ? "onTime" : "onTick"
        const order = ["onTick", "onTime", "onBeat", "onCursor", "onWorld", "onWindow"]
        for (let k = 0; k < order.length; k++) {
            if (tr[order[k]] && /(?:follow_path|followPath)\(/.test(String(tr[order[k]]))) {
                targetKey = order[k]
                break
            }
        }

        const existing = String(tr[targetKey] || "")
        if (!pts || pts.length < 2) {
            tr[targetKey] = existing.replace(/followPath\([^\n;]*\);?\s*/g, "").trim()
        } else {
            const callStr = formatFollowPathCall(pts, spd, md)
            if (/(?:follow_path|followPath)\([^\n;]*\);?/.test(existing)) {
                tr[targetKey] = existing.replace(/(?:follow_path|followPath)\([^\n;]*\);?/, callStr)
            } else {
                tr[targetKey] = existing.trim().length > 0 ? (callStr + "\n" + existing.trim()) : callStr
            }
        }

        copy.triggers = tr
        next[idx] = copy
        studioObjects = next
        if (focusTick && underlayerDockRef) underlayerDockRef.focusTrigger(targetKey)
        compileDebounce.restart()
    }

    function movePathPoint(idx, ptIdx, nx, ny) {
        if (idx < 0 || idx >= studioObjects.length) return
        const o = studioObjects[idx]
        if (!o || !Array.isArray(o.path) || ptIdx < 0 || ptIdx >= o.path.length) return
        const pts = o.path.slice(0)
        pts[ptIdx] = [nx, ny]
        applyPathAndSyncCode(idx, pts, o.pathSpeedPx, o.pathMode, false)
    }

    function removePathPoint(idx, ptIdx) {
        if (idx < 0 || idx >= studioObjects.length) return
        const o = studioObjects[idx]
        if (!o || !Array.isArray(o.path) || o.path.length <= 2) return
        const pts = o.path.slice(0)
        pts.splice(ptIdx, 1)
        applyPathAndSyncCode(idx, pts, o.pathSpeedPx, o.pathMode, false)
    }

    function insertPathPoint(idx, afterIdx, nx, ny) {
        if (idx < 0 || idx >= studioObjects.length) return
        const o = studioObjects[idx]
        if (!o || !Array.isArray(o.path) || o.path.length < 2) return
        const pts = o.path.slice(0)
        pts.splice(afterIdx + 1, 0, [nx, ny])
        applyPathAndSyncCode(idx, pts, o.pathSpeedPx, o.pathMode, false)
    }

    // === ДВУСТОРОННЯЯ СИНХРОНИЗАЦИЯ print(value, font_name) ===
    readonly property var _stripQuoteRe: new RegExp("^[\\x22\\x27]|[\\x22\\x27]$", "g")

    readonly property var _printParseRe: new RegExp("print\\(\\s*([^,\\)]+)(?:\\s*,\\s*([^\\)]+))?\\s*\\)")

    function parsePrintFromText(txt) {
        if (!txt) return null
        const m = String(txt).match(_printParseRe)
        if (!m) return null
        const valExpr = String(m[1] || "").trim()
        const fontRaw = m[2] ? String(m[2]).trim().replace(_stripQuoteRe, "") : ""
        return { expr: valExpr, font: fontRaw }
    }

    function formatPrintCall(valExpr, fontName) {
        const v = String(valExpr !== undefined ? valExpr : '""').trim() || '""'
        const f = String(fontName || "JetBrainsMono Nerd Font").trim().split('"').join("") || "JetBrainsMono Nerd Font"
        const isKnown = /^(?:time|clock|date|day|timer|t|bass|win|profile|ws)$/.test(v)
        const isQuoted = (v.length >= 2 && ((v[0] === '"' && v[v.length - 1] === '"') || (v[0] === "'" && v[v.length - 1] === "'")))
        const isExpr = v.indexOf("+") >= 0 || v.indexOf("(") >= 0
        const safeVal = (isKnown || isQuoted || isExpr) ? v : JSON.stringify(v)
        return 'print(' + safeVal + ', "' + f + '");'
    }

    function applyPrintAndSyncCode(idx, valExpr, fontName) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        const tr = Object.assign({}, copy.triggers || ({}))

        const rawV = String(valExpr !== undefined ? valExpr : '""')
        const f = String(fontName || copy.font || "JetBrainsMono Nerd Font").trim() || "JetBrainsMono Nerd Font"
        copy.printExpr = rawV
        copy.font = f
        copy.text = rawV.replace(_stripQuoteRe, "")

        let targetKey = (underlayerDockRef && (underlayerDockRef.activeTrigger === "onTime" || underlayerDockRef.activeTrigger === "onBeat")) ? underlayerDockRef.activeTrigger : "onTick"
        const order = ["onTick", "onTime", "onBeat", "onCursor", "onWorld", "onWindow"]
        for (let k = 0; k < order.length; k++) {
            if (tr[order[k]] && String(tr[order[k]]).indexOf("print(") >= 0) {
                targetKey = order[k]
                break
            }
        }

        const callStr = formatPrintCall(rawV, f)
        const existing = String(tr[targetKey] || "")
        if (/print\([^\n;]*\);?/.test(existing)) {
            tr[targetKey] = existing.replace(/print\([^\n;]*\);?/, callStr)
        } else {
            tr[targetKey] = existing.trim().length > 0 ? (existing.trim() + "\n" + callStr) : callStr
        }

        copy.triggers = tr
        next[idx] = copy
        studioObjects = next
        if (underlayerDockRef) underlayerDockRef.focusTrigger(targetKey)
        compileDebounce.restart()
    }

    function patchStudioTrigger(idx, tkey, code) {
        if (idx < 0 || idx >= studioObjects.length) return
        const next = studioObjects.slice(0)
        const copy = Object.assign({}, next[idx])
        const tr = Object.assign({}, copy.triggers || ({}))
        tr[tkey] = code
        copy.triggers = tr
        const parsed = parseFollowPathFromText(code)
        if (parsed) {
            copy.path = parsed.pts
            if (parsed.speedPx !== null) copy.pathSpeedPx = parsed.speedPx
            copy.pathMode = parsed.mode
        } else if (String(tr.onTick || "").indexOf("follow_path(") < 0 && String(tr.onTime || "").indexOf("follow_path(") < 0 && String(tr.onBeat || "").indexOf("follow_path(") < 0) {
            copy.path = []
        }
        next[idx] = copy
        studioObjects = next
        compileDebounce.restart()
    }

    Timer { id: compileDebounce; interval: 260; onTriggered: win.compileUnderlayer() }

    Process {
        id: compileProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingCompilePayload !== "") {
                compileProc.write(win._pendingCompilePayload)
                win._pendingCompilePayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.ok && d.path) {
                        win.sandboxSafe = !!d.safe
                        win.sandboxIssues = d.issues || []
                        win.loadErrorText = ""
                        if (d.code !== undefined) {
                            codeEditor.setCode(d.code)
                            win.isDirty = true
                        }
                        win.loadedDraftPath = d.path
                        if (d.dslWarnings && d.dslWarnings.length > 0) {
                            win.setStatus("⚠ DSL: " + d.dslWarnings[0], true)
                        } else {
                            win.setStatus(win.tr("studio_st_compiled", "Underlayer compiled -> rev #{rev} (Ctrl+S to save)", { rev: win.draftRev }), false)
                        }
                    } else {
                        win.setStatus(d.error || win.tr("studio_st_compile_failed", "Compile failed"), true)
                    }
                } catch (e) {}
            }
        }
    }

    function compileUnderlayer() {
        const isStudioCode = !!(codeEditor && (codeEditor.text.indexOf("Generated by Sonara Studio Underlayer") >= 0 || codeEditor.text.indexOf("Compiled from Sonara Studio Underlayer") >= 0))
        if ((!studioObjects || studioObjects.length === 0) && !hasStudioJson && !isStudioCode && codeEditor && codeEditor.text.trim().length > 0) {
            if (currentCanvasPath) loadedDraftPath = currentCanvasPath
            setStatus(win.tr("studio_st_procedural_guard", "Procedural canvas (no studio.json): add a layer first or edit in Split Code"), true)
            return
        }
        if (!currentCanvasId) return
        draftRev += 1
        if (compileProc.running) compileProc.running = false
        _pendingCompilePayload = JSON.stringify({ version: 1, bgMode: "solid", coordOrigin: "center", coordUnit: "pct_h", coordYMode: coordYMode, refW: canvasW, refH: canvasH, objects: studioObjects }) + "\n"
        compileProc.command = ["python3", studioTool, "compile-studio-line", currentCanvasId, String(draftRev)]
        compileProc.running = true
    }

    // === ЭТАП 4: ОПЦИОНАЛЬНЫЙ ИИ-СБОРЩИК (<hostname>d / BYOK / Ollama) + ЭКСПОРТ ПАКЕТА ===
    property string aiName: "Sonara AI"
    property string aiBadge: "AI"
    property var aiProviders: []
    property string aiSelectedProvider: "auto"
    property bool aiBusy: false
    property bool aiAutoFix: true
    property int aiFixAttempt: 0
    property int aiMaxFixAttempts: 3
    property string aiLastPrompt: ""
    property string aiPreCodeBackup: ""
    property string aiLogText: "Ready. Describe a canvas or edit request below."
    property bool _aiTriggeredLoad: false
    property string _pendingAiPayload: ""

    property bool exportModalOpen: false
    property bool exportBusy: false
    property string _pendingExportPayload: ""
    property string _pendingPubCfgPayload: ""
    property string _pendingUtilPayload: ""

    // === SONARA STUDIO AI API v1.0 (Guide / Editable Presets / Live Telemetry & IPC Bridge) ===
    property string aiAssistMode: "guide"
    property var aiSuggestedActions: []
    property string _pendingAssistPayload: ""
    property var aiPreObjectsBackup: null

    function buildLiveTelemetryObj() {
        const layers = []
        for (let i = 0; i < studioObjects.length; i++) {
            const o = studioObjects[i]
            if (!o) continue
            layers.push({
                idx: i,
                name: o.name || o.type,
                type: o.type,
                visible: o.visible !== false,
                x: o.x, y: o.y, size: o.size,
                scaleX: o.scaleX, scaleY: o.scaleY,
                triggers: Object.keys(o.triggers || {}).filter(k => String((o.triggers || {})[k] || "").trim().length > 0)
            })
        }
        return {
            canvasId: currentCanvasId,
            viewMode: viewMode,
            underlayerTool: underlayerTool,
            scalePivot: studioScalePivot,
            rightTab: rightTab,
            selectedIdx: selectedObjIdx,
            selectedLayer: (selectedObjIdx >= 0 && selectedObjIdx < studioObjects.length) ? studioObjects[selectedObjIdx] : null,
            layerCount: studioObjects.length,
            layers: layers,
            loadError: loadErrorText,
            sandboxSafe: sandboxSafe,
            sfxMuted: sfxMuted,
            simAudioMode: simAudioMode
        }
    }

    function applyStudioUiCommand(cmd) {
        if (!cmd || typeof cmd !== "object") return
        if (cmd.viewMode === "stage" || cmd.viewMode === "code" || cmd.viewMode === "underlayer") viewMode = cmd.viewMode
        if (cmd.toolMode === "move" || cmd.toolMode === "scale" || cmd.toolMode === "test") setUnderlayerTool(cmd.toolMode)
        if (cmd.rightTab === "sim" || cmd.rightTab === "cfg" || cmd.rightTab === "ai") rightTab = cmd.rightTab
        if (cmd.dockTab && typeof underlayerDockRef !== "undefined" && underlayerDockRef) underlayerDockRef.dockTab = String(cmd.dockTab)
        if (cmd.openColorPicker !== undefined && typeof underlayerDockRef !== "undefined" && underlayerDockRef) underlayerDockRef.colorPickerOpen = !!cmd.openColorPicker
        if (cmd.selectLayer !== undefined) {
            const li = Number(cmd.selectLayer)
            if (li >= -1 && li < studioObjects.length) selectedObjIdx = li
        }
        if (cmd.openHotkeys !== undefined) hotkeysModalOpen = !!cmd.openHotkeys
        if (cmd.setAudioMode && ["off", "sine", "beat", "edm", "live"].indexOf(String(cmd.setAudioMode)) >= 0) simAudioMode = String(cmd.setAudioMode)
        if (cmd.resetTime) resetSceneTime()
        if (cmd.toast) setStatus(String(cmd.toast), false)
    }

    function pushTelemetryNow() {
        if (!apiBridgeProc.running) apiBridgeProc.running = true
        apiBridgeProc.write(JSON.stringify(buildLiveTelemetryObj()) + "\n")
    }

    Timer {
        id: telemetryDebounce
        interval: 350
        repeat: false
        onTriggered: win.pushTelemetryNow()
    }

    Connections {
        target: win
        function onCurrentCanvasIdChanged() { telemetryDebounce.restart() }
        function onViewModeChanged() { telemetryDebounce.restart() }
        function onUnderlayerToolChanged() { telemetryDebounce.restart() }
        function onSelectedObjIdxChanged() { telemetryDebounce.restart() }
        function onStudioObjectsChanged() { telemetryDebounce.restart() }
        function onLoadErrorTextChanged() { telemetryDebounce.restart() }
    }

    Process {
        id: apiBridgeProc
        command: ["python3", "-u", win.studioTool, "api-watch"]
        stdinEnabled: true
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.action === "bridge_status") {
                        if (d.connected) win.setStatus("BridgeHub connected (:" + (d.port || 18420) + ")", false)
                    } else if (d.action === "bridge_say" && d.text) {
                        win.aiLogText = "󰚩 " + win.aiName + ": " + String(d.text)
                    } else if (d.action === "ui" && d.ui) {
                        win.applyStudioUiCommand(d.ui)
                    } else if (d.action === "reload_studio" && Array.isArray(d.objects)) {
                        if (!d.canvasId || d.canvasId === win.currentCanvasId) {
                            win.pushUndoSnapshot()
                            win.aiPreObjectsBackup = win.deepCloneObjects(win.studioObjects)
                            win.studioObjects = d.objects
                            win.selectedObjIdx = d.objects.length > 0 ? 0 : -1
                            if (d.switchUnderlayer) win.viewMode = "underlayer"
                            win.reloadCanvasAssets()
                            win.compileUnderlayer()
                            win.setStatus(d.status || ("AI API updated " + d.objects.length + " layer(s)"), false)
                        }
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: aiAssistProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingAssistPayload !== "") {
                aiAssistProc.write(win._pendingAssistPayload)
                win._pendingAssistPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    win.aiBusy = false
                    if (!d.ok) {
                        win.aiLogText = "⚠ " + (d.error || "AI assist failed")
                        win.setStatus(win.tr("studio_st_ai_err", "AI error: {err}", { err: d.error || "failed" }), true)
                        return
                    }
                    if (d.mode === "guide") {
                        win.aiLogText = String(d.reply || "")
                        win.aiSuggestedActions = Array.isArray(d.actions) ? d.actions : []
                        win.setStatus(win.tr("studio_st_ai_guide_reply", "Guide reply ({provider})", { provider: d.provider || "built-in" }), false)
                        return
                    }
                    if (d.mode === "preset" && Array.isArray(d.objects)) {
                        win.pushUndoSnapshot()
                        win.aiPreObjectsBackup = win.deepCloneObjects(win.studioObjects)
                        win.aiPreCodeBackup = codeEditor.text
                        win.studioObjects = d.objects
                        win.selectedObjIdx = d.objects.length > 0 ? 0 : -1
                        win.sandboxSafe = !!d.safe
                        win.sandboxIssues = d.issues || []
                        win.loadErrorText = ""
                        if (d.code !== undefined) {
                            codeEditor.setCode(d.code)
                            win.isDirty = true
                        }
                        if (d.path) win.loadedDraftPath = d.path
                        if (Array.isArray(d.sfxCreated) && d.sfxCreated.length > 0) win.reloadCanvasAssets()
                        win.viewMode = "underlayer"
                        win.aiSuggestedActions = [
                            { label: "󰐊 " + win.tr("studio_tool_test", "Test (T)"), cmd: { viewMode: "underlayer", toolMode: "test" } },
                            { label: "󰩨 " + win.tr("studio_tool_scale", "Scale (S)"), cmd: { viewMode: "underlayer", toolMode: "scale" } },
                            { label: "↺ t=0", cmd: { resetTime: true } }
                        ]
                        win.aiLogText = "✓ Preset (" + (d.provider || "AI") + "): " + String(d.summary || "")
                            + "\n• Layers: " + d.objects.length + (d.dslWarnings && d.dslWarnings.length > 0 ? ("\n⚠ " + d.dslWarnings.join("; ")) : "\n✓ Compiled & loaded into Underlayer (Ctrl+Z to undo)")
                        win.setStatus(win.tr("studio_st_ai_preset_loaded", "AI Preset loaded ({n} layers)", { n: d.objects.length }), false)
                    }
                } catch (e) {
                    win.aiBusy = false
                    win.aiLogText = "⚠ Parse error: " + e
                }
            }
        }
    }

    function runAiAssist(mode, prompt, provider, mergePreset) {
        if (!currentCanvasId || aiBusy || !prompt) return
        aiSelectedProvider = provider || aiSelectedProvider || "auto"
        aiBusy = true
        aiSuggestedActions = []
        aiLogText = mode === "guide"
            ? ("󰋗 Asking " + aiName + " Guide...")
            : ("󰐃 Building editable Underlayer preset via " + aiSelectedProvider + "...")
        draftRev += 1
        if (aiAssistProc.running) aiAssistProc.running = false
        _pendingAssistPayload = JSON.stringify({
            mode: mode,
            prompt: prompt,
            provider: aiSelectedProvider,
            presetMerge: !!mergePreset,
            liveState: buildLiveTelemetryObj(),
            objects: studioObjects
        }) + "\n"
        aiAssistProc.command = ["python3", studioTool, "ai-assist-line", currentCanvasId, String(draftRev)]
        aiAssistProc.running = true
    }

    Process {
        id: aiInfoProc
        command: ["python3", win.studioTool, "ai-info"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.aiEnabled !== undefined) win.aiEnabled = !!d.aiEnabled
                    if (d.name) win.aiName = d.name
                    if (d.badge) win.aiBadge = d.badge
                    if (Array.isArray(d.providers)) win.aiProviders = d.providers
                } catch (e) {}
            }
        }
    }

    Process {
        id: aiBuildProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingAiPayload !== "") {
                aiBuildProc.write(win._pendingAiPayload)
                win._pendingAiPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    win.aiBusy = false
                    if (!d.ok) {
                        win._aiTriggeredLoad = false
                        win.aiLogText = "⚠ " + (d.error || "AI build failed")
                        win.setStatus(win.tr("studio_st_ai_err", "AI error: {err}", { err: d.error || "failed" }), true)
                        return
                    }
                    win.sandboxSafe = !!d.safe
                    win.sandboxIssues = d.issues || []
                    win.loadErrorText = ""
                    if (d.code !== undefined) {
                        codeEditor.setCode(d.code)
                        win.isDirty = true
                    }
                    win.aiLogText = "✓ " + (d.provider || "AI") + " (" + (d.model || "") + ") -> rev #" + win.draftRev
                        + (d.safe ? "\n✓ Sandbox OK — verifying QML in 16:9 viewport..." : ("\n⚠ Sandbox issue: " + (d.issues && d.issues.length > 0 ? d.issues[0] : "blocked")))
                    win._aiTriggeredLoad = true
                    win.loadedDraftPath = d.path || ""

                    if (!d.safe && win.aiAutoFix && win.aiFixAttempt < win.aiMaxFixAttempts) {
                        autoFixTimer.pendingReason = "Sandbox violation: " + ((d.issues && d.issues.length > 0) ? d.issues.join("; ") : "forbidden import")
                        autoFixTimer.restart()
                    } else if (d.safe) {
                        win.setStatus(win.tr("studio_st_ai_built", "AI built rev #{rev} via {provider}", { rev: win.draftRev, provider: d.provider || "AI" }), false)
                    }
                } catch (e) {
                    win.aiBusy = false
                    win.aiLogText = "⚠ Parse error: " + e
                }
            }
        }
    }

    Timer {
        id: autoFixTimer
        interval: 260
        property string pendingReason: ""
        onTriggered: {
            if (pendingReason !== "" && win.aiEnabled && !win.aiBusy && win.aiFixAttempt < win.aiMaxFixAttempts) {
                win.runAiFix(win.aiSelectedProvider, pendingReason)
                pendingReason = ""
            }
        }
    }

    function runAiGenerate(prompt, provider) {
        if (!aiEnabled || !currentCanvasId || aiBusy) return
        aiPreCodeBackup = codeEditor.text
        aiLastPrompt = prompt
        aiSelectedProvider = provider || "auto"
        aiFixAttempt = 0
        aiBusy = true
        aiLogText = "󰔟 Sending prompt to " + aiName + " (" + aiSelectedProvider + ")..."
        draftRev += 1
        if (aiBuildProc.running) aiBuildProc.running = false
        _pendingAiPayload = JSON.stringify({
            mode: "generate",
            prompt: prompt,
            code: codeEditor.text,
            provider: aiSelectedProvider
        }) + "\n"
        aiBuildProc.command = ["python3", studioTool, "ai-build-line", currentCanvasId, String(draftRev)]
        aiBuildProc.running = true
    }

    function runAiFix(provider, explicitErr) {
        if (!aiEnabled || !currentCanvasId || aiBusy) return
        const err = explicitErr || loadErrorText || (sandboxIssues && sandboxIssues.length > 0 ? sandboxIssues.join("; ") : "")
        if (!err) return
        aiFixAttempt += 1
        aiSelectedProvider = provider || aiSelectedProvider || "auto"
        aiBusy = true
        aiLogText = "󰁨 Auto-Fix attempt " + aiFixAttempt + "/" + aiMaxFixAttempts + ":\n" + err.slice(0, 180)
        setStatus(win.tr("studio_st_ai_autofix", "AI Auto-Fix {cur}/{max}...", { cur: aiFixAttempt, max: aiMaxFixAttempts }), false)
        draftRev += 1
        if (aiBuildProc.running) aiBuildProc.running = false
        _pendingAiPayload = JSON.stringify({
            mode: "fix",
            prompt: aiLastPrompt,
            code: codeEditor.text,
            error: err,
            provider: aiSelectedProvider
        }) + "\n"
        aiBuildProc.command = ["python3", studioTool, "ai-build-line", currentCanvasId, String(draftRev)]
        aiBuildProc.running = true
    }

    function revertAiCode() {
        if (aiPreObjectsBackup && Array.isArray(aiPreObjectsBackup)) {
            studioObjects = deepCloneObjects(aiPreObjectsBackup)
            selectedObjIdx = studioObjects.length > 0 ? 0 : -1
            aiPreObjectsBackup = null
            compileUnderlayer()
            aiLogText = "↶ Reverted Underlayer layers to pre-AI state."
            return
        }
        if (!aiPreCodeBackup) return
        codeEditor.setCode(aiPreCodeBackup)
        isDirty = true
        aiLogText = "↶ Reverted to pre-AI code."
        triggerHotReload(true)
    }

    Process {
        id: exportProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingExportPayload !== "") {
                exportProc.write(win._pendingExportPayload)
                win._pendingExportPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    win.exportBusy = false
                    if (d.manifest) win.currentManifest = d.manifest
                    if (d.repoStatus) exportModalRef.applyPublishConfig(null, d.repoStatus)
                    if (d.ok) {
                        win.isDirty = false
                        exportModalRef.resultError = ""
                        exportModalRef.resultZip = d.zipPath || ""
                        exportModalRef.resultSha = d.sha256 || ""
                        exportModalRef.resultCatalogEntry = d.catalogEntry || null
                        exportModalRef.resultPublishNote = d.publishSummary || ""
                        exportModalRef.resultInfo = "Files: " + ((d.files || []).join(", ")) + " (" + (d.sizeKB || 0) + " KB)"
                        if (d.published) {
                            win.setStatus(win.tr("studio_pub_status_ok", "Published to Workshop: {msg}", { msg: d.publishSummary || "" }), false)
                        } else {
                            win.setStatus(win.tr("studio_st_exported", "Exported Workshop package: {path}", { path: d.zipPath || "" }), false)
                        }
                    } else {
                        if (d.zipPath) exportModalRef.resultZip = d.zipPath
                        if (d.sha256) exportModalRef.resultSha = d.sha256
                        if (d.catalogEntry) exportModalRef.resultCatalogEntry = d.catalogEntry
                        exportModalRef.resultError = d.error || "Export failed"
                        win.setStatus(win.tr("studio_st_export_failed", "Export failed: {err}", { err: d.error || "" }), true)
                    }
                } catch (e) {
                    win.exportBusy = false
                    exportModalRef.resultError = "Export parse error: " + e
                }
            }
        }
    }

    Process {
        id: pubCfgProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingPubCfgPayload !== "") {
                pubCfgProc.write(win._pendingPubCfgPayload)
                win._pendingPubCfgPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (d.ok) {
                        exportModalRef.applyPublishConfig(d.config || null, d.repoStatus || null)
                    } else if (d.error) {
                        exportModalRef.resultError = d.error
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: pubUtilProc
        stdinEnabled: true
        onRunningChanged: {
            if (running && win._pendingUtilPayload !== "") {
                pubUtilProc.write(win._pendingUtilPayload)
                win._pendingUtilPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const d = JSON.parse(s)
                    if (!d.ok && d.error) win.setStatus(d.error, true)
                } catch (e) {}
            }
        }
    }

    function loadPublishConfig() {
        if (pubCfgProc.running) pubCfgProc.running = false
        win._pendingPubCfgPayload = ""
        pubCfgProc.command = ["python3", win.studioTool, "publish-config-get"]
        pubCfgProc.running = true
    }

    function savePublishConfig(cfg) {
        if (pubCfgProc.running) pubCfgProc.running = false
        win._pendingPubCfgPayload = JSON.stringify(cfg || {}) + "\n"
        pubCfgProc.command = ["python3", win.studioTool, "publish-config-save-line"]
        pubCfgProc.running = true
    }

    function pickPublishRepoDir() {
        if (pubCfgProc.running) pubCfgProc.running = false
        win._pendingPubCfgPayload = ""
        pubCfgProc.command = ["python3", win.studioTool, "publish-pick-dir"]
        pubCfgProc.running = true
    }

    function openExportFolder(path) {
        if (!path) return
        if (pubUtilProc.running) pubUtilProc.running = false
        win._pendingUtilPayload = ""
        pubUtilProc.command = ["python3", win.studioTool, "open-path", path]
        pubUtilProc.running = true
    }

    function copyCatalogJson(entry) {
        if (!entry) return
        if (pubUtilProc.running) pubUtilProc.running = false
        win._pendingUtilPayload = JSON.stringify({ text: JSON.stringify(entry, null, 2) }) + "\n"
        pubUtilProc.command = ["python3", win.studioTool, "copy-text-line"]
        pubUtilProc.running = true
        win.setStatus(win.tr("studio_pub_copied_json", "Catalog JSON copied to clipboard"), false)
    }

    function submitToGithubWorkshop(info) {
        if (!info) return
        if (pubUtilProc.running) pubUtilProc.running = false
        win._pendingUtilPayload = JSON.stringify(info) + "\n"
        pubUtilProc.command = ["python3", win.studioTool, "open-submit-issue-line"]
        pubUtilProc.running = true
        win.setStatus(win.tr("studio_pub_opened_gh", "Opened GitHub submission & package folder (JSON copied)"), false)
    }

    function openExportModal() {
        if (!currentCanvasId) return
        exportModalRef.loadFromManifest(currentCanvasId, currentManifest, sceneCaps)
        loadPublishConfig()
        exportModalOpen = true
    }

    function _runExportOrPublish(meta, cmdName) {
        if (!currentCanvasId || exportBusy) return
        exportBusy = true
        exportModalRef.resultError = ""
        exportModalRef.resultZip = ""
        exportModalRef.resultPublishNote = ""

        function finishExport(tmpPngPath) {
            if (exportProc.running) exportProc.running = false
            const payload = Object.assign({}, meta, {
                code: codeEditor.text,
                tmpPreview: tmpPngPath || ""
            })
            win._pendingExportPayload = JSON.stringify(payload) + "\n"
            exportProc.command = ["python3", win.studioTool, cmdName, win.currentCanvasId]
            exportProc.running = true
        }

        if (meta && meta.autoCapturePreview) {
            const tmpPng = "/tmp/sonara_studio_export_" + currentCanvasId + ".png"
            stageSceneRoot.grabToImage(function(res) {
                if (res && res.saveToFile(tmpPng)) finishExport(tmpPng)
                else finishExport("")
            }, Qt.size(640, 360))
        } else {
            finishExport("")
        }
    }

    function runWorkshopExport(meta) {
        _runExportOrPublish(meta, "export-package-line")
    }

    function runWorkshopPublish(meta) {
        _runExportOrPublish(meta, "publish-workshop-line")
    }

    function openCanvas(cid) {
        if (!cid) return
        pickerOpen = false
        if (loadProc.running) loadProc.running = false
        loadProc.command = ["python3", studioTool, "load", cid]
        if (watchProc.running) { watchProc.running = false }
        loadProc.running = true
    }

    function triggerHotReload(markDirty) {
        if (!currentCanvasId) return
        if (markDirty) isDirty = true
        draftRev += 1
        if (draftProc.running) draftProc.running = false
        _pendingDraftPayload = JSON.stringify({ code: codeEditor.text }) + "\n"
        draftProc.command = ["python3", studioTool, "save-draft-line", currentCanvasId, String(draftRev)]
        draftProc.running = true
    }

    function saveCurrentCanvas() {
        if (!currentCanvasId) return
        if (saveProc.running) saveProc.running = false
        _pendingSavePayload = JSON.stringify({ code: codeEditor.text }) + "\n"
        saveProc.command = ["python3", studioTool, "save-canvas-line", currentCanvasId]
        saveProc.running = true
        triggerHotReload(false)
    }

    function snapPreviewPng() {
        if (!currentCanvasId) return
        const tmpPng = "/tmp/sonara_studio_snap_" + currentCanvasId + ".png"
        stageSceneRoot.grabToImage(function(res) {
            if (res && res.saveToFile(tmpPng)) {
                if (actionProc.running) actionProc.running = false
                actionProc.kind = "preview"
                actionProc.command = ["python3", studioTool, "save-preview", win.currentCanvasId, tmpPng]
                actionProc.running = true
            } else {
                win.setStatus(win.tr("studio_st_grab_failed", "Failed to capture preview image"), true)
            }
        }, Qt.size(640, 360))
    }

    function _runApplyNow() {
        if (!currentCanvasId) return
        if (actionProc.running) actionProc.running = false
        actionProc.kind = "apply"
        actionProc.command = ["python3", studioTool, "apply", currentCanvasId]
        actionProc.running = true
    }

    function applyToDesktop() {
        if (!currentCanvasId) return
        _applyAfterSave = true
        if (!saveProc.running) saveCurrentCanvas()
    }

    // =========================================================================
    // ГЕНЕРАТОР ТЕСТОВЫХ СИГНАЛОВ + ЗАТУХАНИЕ SIGNAL TRACING
    // =========================================================================
    Timer {
        interval: 25
        repeat: true
        running: true
        onTriggered: {
            const dt = 0.025
            win.simTime += dt
            win.liveSceneTime = (win.sceneItem && win.sceneItem.t !== undefined) ? Number(win.sceneItem.t) : 0
            // soundSeq handled immediately via sfxConn Connections

            if (win.traceBarsPulse > 0) win.traceBarsPulse = Math.max(0, win.traceBarsPulse - dt * 2.2)
            if (win.traceCursorPulse > 0) win.traceCursorPulse = Math.max(0, win.traceCursorPulse - dt * 2.5)
            if (win.traceClickPulse > 0) win.traceClickPulse = Math.max(0, win.traceClickPulse - dt * 1.6)
            if (win.traceWinPulse > 0) win.traceWinPulse = Math.max(0, win.traceWinPulse - dt * 2.0)
            if (win.traceWorldPulse > 0) win.traceWorldPulse = Math.max(0, win.traceWorldPulse - dt * 1.8)
            if (win.traceAiPulse > 0) win.traceAiPulse = Math.max(0, win.traceAiPulse - dt * 1.4)

            const n = 32
            const arr = new Array(n)
            const g = win.simAudioGain
            const t = win.simTime

            if (win.simAudioMode === "off" || win.simPaused) {
                for (let i = 0; i < n; i++) arr[i] = 0.0
            } else if (win.simAudioMode === "sine") {
                for (let i = 0; i < n; i++) {
                    const v = 0.45 + 0.42 * Math.sin(t * 3.8 - i * 0.28)
                    arr[i] = Math.max(0, Math.min(1, v * g))
                }
                if (win.simAudioMode !== "live") win.traceBarsPulse = 0.7
            } else if (win.simAudioMode === "beat") {
                const beatPhase = (t * 2.1) % 1.0
                const kick = Math.pow(Math.max(0, 1.0 - beatPhase * 3.2), 2.2)
                const snarePhase = ((t * 2.1) + 0.5) % 1.0
                const snare = Math.pow(Math.max(0, 1.0 - snarePhase * 4.5), 2.0)
                for (let i = 0; i < n; i++) {
                    const f = i / (n - 1)
                    const low = Math.exp(-f * 4.2) * kick
                    const mid = Math.exp(-Math.pow((f - 0.45) * 4.0, 2)) * snare * 0.78
                    const hi = (0.14 + 0.18 * Math.abs(Math.sin(t * 7.0 + i * 0.9))) * f
                    arr[i] = Math.max(0, Math.min(1, (low + mid + hi) * g))
                }
                if (kick > 0.35) win.traceBarsPulse = 1.0
            } else {
                const drop = Math.pow(Math.max(0, 1.0 - ((t * 2.45) % 1.0) * 2.6), 1.8)
                for (let i = 0; i < n; i++) {
                    const f = i / (n - 1)
                    const wave = 0.5 + 0.5 * Math.sin(t * (5.5 + f * 6.0) + i * 0.7)
                    const v = (0.28 + drop * 0.58 * (1.0 - f * 0.5) + wave * 0.34) * g
                    arr[i] = Math.max(0, Math.min(1, v))
                }
                if (win.simAudioMode !== "live") win.traceBarsPulse = 0.95
            }
            if (win.simAudioMode !== "live") win.simBars = arr
        }
    }

    Shortcut { sequence: "Shift+Tab"; enabled: !codeEditor.editorFocused; onActivated: win.cycleViewMode() }
    Shortcut { sequence: "Ctrl+R"; onActivated: win.triggerHotReload(false) }
    Shortcut { sequence: "Ctrl+S"; onActivated: win.saveCurrentCanvas() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    Shortcut {
        sequence: "Escape"
        onActivated: {
            if (win.exportModalOpen) { if (!win.exportBusy) win.exportModalOpen = false; return }
            if (win.hotkeysModalOpen) { win.hotkeysModalOpen = false; return }
            if (win.newModalOpen) { win.newModalOpen = false; return }
            if (win.renameModalOpen) { win.renameModalOpen = false; return }
            if (win.viewMode === "underlayer" && !win.isTextInputFocused && win.selectedObjIdx >= 0) { win.selectedObjIdx = -1; win.setStatus(win.tr("studio_st_selection_cleared", "Selection cleared"), false); return }
            if (win.pickerOpen) { win.pickerOpen = false; return }
            if (codeEditor.editorFocused) { if (codeEditor.handleEscape()) return; codeEditor.clearFocus(); return }
        }
    }

    // =========================================================================
    // UI-КОМПОНЕНТЫ В СТИЛЕ SONARA
    // =========================================================================
    component StudioBtn: Rectangle {
        id: sBtn
        property string text: ""
        property bool active: false
        property bool danger: false
        property bool subtle: false
        property int btnH: 28
        property string tooltip: ""
        signal clicked()

        readonly property bool cyberAct: active && !danger && win.isCyber
        readonly property bool fluxAct: active && !danger && win.isFlux
        readonly property bool hasMark: (cyberAct || fluxAct) && btnLbl.implicitWidth > 14

        implicitHeight: btnH
        implicitWidth: Math.max(btnH, btnLbl.implicitWidth + (hasMark ? 26 : 18))
        radius: win.pillRadius === 999 ? Math.round(btnH / 2) : win.ctrlRadius
        color: danger
            ? (btnMa.containsMouse ? "#45ff4d6d" : "#22ff4d6d")
            : (cyberAct
                ? win.accentDim
                : (fluxAct
                    ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.22)
                    : (active
                        ? win.accent
                        : (btnMa.containsMouse ? "#28ffffff" : (subtle ? "#12ffffff" : "#1cffffff")))))
        border.width: danger
            ? 1
            : ((cyberAct || fluxAct)
                ? 1.5
                : (win.isCyber ? 1.1 : (win.isMaterial ? 0 : (active ? 0 : 1))))
        border.color: danger
            ? "#aaff4d6d"
            : ((cyberAct || fluxAct) ? win.accent : win.cardBorderColor)
        Behavior on color { ColorAnimation { duration: 110 } }
        ToolTip.visible: btnMa.containsMouse && sBtn.tooltip !== ""
        ToolTip.text: sBtn.tooltip
        ToolTip.delay: 320

        // Тактический неоновый маркер слева (cyber-hud)
        Rectangle {
            visible: sBtn.cyberAct && sBtn.hasMark
            anchors.left: parent.left
            anchors.leftMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: Math.round(parent.height * 0.54)
            radius: 1
            color: win.accent
        }

        // Орбитальная точка-спутник слева (flux-dial)
        Rectangle {
            visible: sBtn.fluxAct && sBtn.hasMark
            anchors.left: parent.left
            anchors.leftMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            width: 5
            height: 5
            radius: 2.5
            color: win.accent
        }

        Text {
            id: btnLbl
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: sBtn.hasMark ? 4 : 0
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: sBtn.text
            color: sBtn.danger
                ? "#ffd6df"
                : ((sBtn.cyberAct || sBtn.fluxAct) ? win.textMain : (sBtn.active ? win.textOnAccent : win.textMain))
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
            font.bold: sBtn.active || sBtn.danger
        }
        MouseArea {
            id: btnMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sBtn.clicked()
        }
    }

    component SimCard: Rectangle {
        Layout.fillWidth: true
        radius: win.cardRadius
        color: win.cardBgColor
        border.width: 1
        border.color: win.cardBorderColor
    }

    component SimSlider: Item {
        id: sSld
        property real lo: 0
        property real hi: 1
        property real step: 0.05
        property real value: 0.5
        signal moved(real v)
        implicitHeight: 20
        readonly property real frac: Math.max(0, Math.min(1, (value - lo) / Math.max(0.0001, hi - lo)))

        function applyX(mx) {
            const f = Math.max(0, Math.min(1, mx / Math.max(1, width)))
            let v = lo + f * (hi - lo)
            if (step > 0) v = Math.round((v - lo) / step) * step + lo
            v = Math.max(lo, Math.min(hi, v))
            v = Number(v.toFixed(3))
            moved(v)
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 5; radius: 2.5
            color: "#28ffffff"
            Rectangle {
                width: parent.width * sSld.frac
                height: parent.height; radius: parent.radius
                color: win.accent
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * sSld.frac - width * 0.5))
            width: 14; height: 14; radius: 7
            color: "#ffffff"
            border.width: 2; border.color: win.accent
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => sSld.applyX(mouse.x)
            onPositionChanged: mouse => { if (pressed) sSld.applyX(mouse.x) }
        }
    }

    // =========================================================================
    // БИНДИНГИ CANVAS_API v1.1 В ЗАГРУЖЕННУЮ СЦЕНУ
    // =========================================================================
    Binding { target: win.sceneCaps.bars         ? win.sceneItem : null; property: "bars";         value: win.simBars }
    Binding { target: win.sceneCaps.accent       ? win.sceneItem : null; property: "accent";       value: win.simPaletteOverride ? win.simAccent : win.accent }
    Binding { target: win.sceneCaps.bg           ? win.sceneItem : null; property: "bg";           value: win.simBg }
    Binding { target: win.sceneCaps.cursorX      ? win.sceneItem : null; property: "cursorX";      value: win.simCursorX }
    Binding { target: win.sceneCaps.cursorY      ? win.sceneItem : null; property: "cursorY";      value: win.simCursorY }
    Binding { target: win.sceneCaps.cursorActive ? win.sceneItem : null; property: "cursorActive"; value: (win.simInputMode !== "off") && win.simCursorActive }
    Binding { target: win.sceneCaps.clickX       ? win.sceneItem : null; property: "clickX";       value: win.simClickX }
    Binding { target: win.sceneCaps.clickY       ? win.sceneItem : null; property: "clickY";       value: win.simClickY }
    Binding { target: win.sceneCaps.clickButton  ? win.sceneItem : null; property: "clickButton";  value: win.simClickButton }
    Binding { target: win.sceneCaps.clickSeq     ? win.sceneItem : null; property: "clickSeq";     value: win.simClickSeq }
    Binding { target: win.sceneCaps.inputMode    ? win.sceneItem : null; property: "inputMode";    value: win.simInputMode }
    Binding { target: win.sceneCaps.paused       ? win.sceneItem : null; property: "paused";       value: win.simPaused }
    Binding { target: win.sceneCaps.onBattery    ? win.sceneItem : null; property: "onBattery";    value: win.simOnBattery }
    Binding { target: win.sceneCaps.powerProfile ? win.sceneItem : null; property: "powerProfile"; value: win.simPaused ? "power-saver" : "balanced" }
    Binding { target: win.sceneCaps.cfg          ? win.sceneItem : null; property: "cfg";          value: win.simCfg }
    Binding { target: win.sceneCaps.winRects     ? win.sceneItem : null; property: "winRects";     value: win.simWinRects }
    Binding { target: win.sceneCaps.frameInsets  ? win.sceneItem : null; property: "frameInsets";  value: win.simFrameInsets }
    Binding { target: win.sceneCaps.worldX       ? win.sceneItem : null; property: "worldX";       value: win.simWorldX }
    Binding { target: win.sceneCaps.worldY       ? win.sceneItem : null; property: "worldY";       value: win.simWorldY }
    Binding { target: win.sceneCaps.perches      ? win.sceneItem : null; property: "perches";      value: win.simPerches }
    Binding { target: win.sceneCaps.profileName  ? win.sceneItem : null; property: "profileName";  value: win.simProfile }
    Binding { target: win.sceneCaps.activeWin    ? win.sceneItem : null; property: "activeWin";    value: win.simWinCount > 0 ? win.simActiveWin : "" }
    Binding { target: win.sceneCaps.inFullscreen ? win.sceneItem : null; property: "inFullscreen"; value: win.simFullscreen }
    Binding { target: win.sceneCaps.aiState      ? win.sceneItem : null; property: "aiState";      value: win.simAiState }
    Binding { target: win.sceneCaps.aiEnabled    ? win.sceneItem : null; property: "aiEnabled";    value: win.aiEnabled }

    // =========================================================================
    // КОРНЕВОЕ ОКНО
    // =========================================================================
    Item {
        anchors.fill: parent

        Rectangle {
            id: studioFrame
            anchors.fill: parent
            radius: 0
            color: win.winBgColor
            border.width: 0
            clip: true

            // Фирменный выразительный фон Material 3 Expressive (chroma-stack)
            Rectangle {
                anchors.fill: parent
                visible: win.isMaterial
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(win.accent.r * 0.24 + 0.04, win.accent.g * 0.24 + 0.04, win.accent.b * 0.24 + 0.05, 1.0) }
                    GradientStop { position: 0.34; color: win.mixOpaque(0.54, 0.11) }
                    GradientStop { position: 1.0; color: win.mixOpaque(0.38, 0.07) }
                }
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 3
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.85) }
                        GradientStop { position: 0.5; color: Qt.hsla((win.accent.hslHue + 0.12) % 1.0, 0.78, 0.72, 0.92) }
                        GradientStop { position: 1.0; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.35) }
                    }
                }
            }

            // Обсидиановая орбита: концентрические кольца на фоне + двойной обод + луч (flux-dial)
            Item {
                visible: win.isFlux
                anchors.fill: parent
                clip: true
                Repeater {
                    model: [460, 740, 1060, 1420]
                    delegate: Rectangle {
                        required property int modelData
                        width: modelData
                        height: modelData
                        radius: modelData * 0.5
                        anchors.centerIn: parent
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, modelData <= 460 ? 0.14 : (modelData <= 740 ? 0.09 : 0.05))
                    }
                }
            }
            Rectangle {
                visible: win.isFlux
                anchors.fill: parent
                anchors.margins: 4
                radius: 12
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.36)
                z: 45
            }
            Rectangle {
                visible: win.isFlux
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: 2
                width: parent.width * 0.44
                height: 2
                radius: 1
                z: 46
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.92) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            // Жидкое стекло: световой градиент + верхний блик (quad-frame)
            Rectangle {
                anchors.fill: parent
                visible: win.isGlass
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: "#28ffffff" }
                    GradientStop { position: 0.18; color: "#08ffffff" }
                    GradientStop { position: 0.85; color: "#05000000" }
                    GradientStop { position: 1.0; color: "#1cffffff" }
                }
            }
            Rectangle {
                visible: win.isGlass
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                height: 1
                color: "#66ffffff"
                z: 45
            }

            // Тактический неон: скан-полоса сверху + 4 угловых HUD-скобки ⌜ ⌝ ⌞ ⌟ (cyber-hud)
            Rectangle {
                visible: win.isCyber
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 2
                color: win.accent
                opacity: 0.92
                z: 45
            }
            Item {
                visible: win.isCyber
                anchors.fill: parent
                z: 47
                Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 5; width: 22; height: 2; color: win.accent }
                Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 5; width: 2; height: 22; color: win.accent }
                Rectangle { anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 5; width: 22; height: 2; color: win.accent }
                Rectangle { anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 5; width: 2; height: 22; color: win.accent }
                Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.margins: 5; width: 22; height: 2; color: win.accent }
                Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.margins: 5; width: 2; height: 22; color: win.accent }
                Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: 5; width: 22; height: 2; color: win.accent }
                Rectangle { anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: 5; width: 2; height: 22; color: win.accent }
            }

            // Чистый контур окна под активный профиль
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: win.winBorderW
                border.color: win.winBorderColor
                z: 46
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    if (win.pickerOpen) win.pickerOpen = false
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ВЕРХНЯЯ ПАНЕЛЬ ИНСТРУМЕНТОВ
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: win.cardRadius
                    color: win.panelBgColor
                    border.width: 1
                    border.color: win.cardBorderColor

                    Shortcut {
                        sequence: "Ctrl+B"
                        onActivated: if (win.viewMode !== "stage") win.leftDockVisible = !win.leftDockVisible
                    }
                    Shortcut {
                        sequence: "Ctrl+Shift+B"
                        onActivated: win.rightDockVisible = !win.rightDockVisible
                    }
                    RowLayout {
                        id: topBarRow
                        readonly property bool hideBrandText: studioFrame.width < 1460
                        readonly property bool compactActions: studioFrame.width < 1380
                        readonly property bool ultraCompact: studioFrame.width < 1080
                        anchors.fill: parent
                        anchors.leftMargin: compactActions ? 8 : 12
                        anchors.rightMargin: compactActions ? 8 : 10
                        spacing: compactActions ? 5 : 8

                        // Идеально отцентрованная векторная иконка Sonara Studio (без смещения глифов Nerd Font)
                        Rectangle {
                            width: 30; height: 30; radius: 9
                            color: win.accentDim
                            border.width: 1.2
                            border.color: win.accent

                            Canvas {
                                id: brandLogoCanvas
                                anchors.fill: parent
                                antialiasing: true
                                readonly property color strokeCol: win.accent
                                onStrokeColChanged: requestPaint()
                                onAvailableChanged: if (available) requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d")
                                    if (!ctx || width <= 0 || height <= 0) return
                                    ctx.clearRect(0, 0, width, height)
                                    const cx = width * 0.5
                                    const cy = height * 0.5
                                    ctx.strokeStyle = strokeCol
                                    ctx.fillStyle = strokeCol
                                    ctx.lineWidth = 1.9
                                    ctx.lineCap = "round"
                                    ctx.lineJoin = "round"

                                    // Левая скобка {
                                    ctx.beginPath()
                                    ctx.moveTo(cx - 3.0, cy - 6.8)
                                    ctx.quadraticCurveTo(cx - 6.2, cy - 6.8, cx - 6.2, cy - 3.6)
                                    ctx.lineTo(cx - 6.2, cy - 1.6)
                                    ctx.quadraticCurveTo(cx - 6.2, cy, cx - 8.2, cy)
                                    ctx.quadraticCurveTo(cx - 6.2, cy, cx - 6.2, cy + 1.6)
                                    ctx.lineTo(cx - 6.2, cy + 3.6)
                                    ctx.quadraticCurveTo(cx - 6.2, cy + 6.8, cx - 3.0, cy + 6.8)
                                    ctx.stroke()

                                    // Правая скобка }
                                    ctx.beginPath()
                                    ctx.moveTo(cx + 3.0, cy - 6.8)
                                    ctx.quadraticCurveTo(cx + 6.2, cy - 6.8, cx + 6.2, cy - 3.6)
                                    ctx.lineTo(cx + 6.2, cy - 1.6)
                                    ctx.quadraticCurveTo(cx + 6.2, cy, cx + 8.2, cy)
                                    ctx.quadraticCurveTo(cx + 6.2, cy, cx + 6.2, cy + 1.6)
                                    ctx.lineTo(cx + 6.2, cy + 3.6)
                                    ctx.quadraticCurveTo(cx + 6.2, cy + 6.8, cx + 3.0, cy + 6.8)
                                    ctx.stroke()

                                    // Центральная искра-ромб (знак живого канваса)
                                    ctx.beginPath()
                                    ctx.moveTo(cx, cy - 3.1)
                                    ctx.lineTo(cx + 2.6, cy)
                                    ctx.lineTo(cx, cy + 3.1)
                                    ctx.lineTo(cx - 2.6, cy)
                                    ctx.closePath()
                                    ctx.fill()
                                }
                            }
                        }
                        Text {
                            visible: !topBarRow.hideBrandText
                            text: "SONARA STUDIO"
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Rectangle { width: 1; height: 18; color: "#28ffffff" }

                        StudioBtn {
                            text: (win.currentCanvasId || win.tr("studio_select_canvas", "Select canvas")) + (win.isDirty ? " ●" : "") + " ▾"
                            active: win.pickerOpen
                            onClicked: win.pickerOpen = !win.pickerOpen
                        }
                        StudioBtn {
                            text: topBarRow.ultraCompact ? "+" : win.tr("studio_btn_new", "+ New")
                            tooltip: topBarRow.ultraCompact ? win.tr("studio_btn_new", "+ New") : ""
                            subtle: true
                            onClicked: {
                                newIdField.text = ""
                                newTitleField.text = ""
                                win.newAutoId = true
                                win.newModalOpen = true
                                newTitleField.forceActiveFocus()
                            }
                        }
                        StudioBtn {
                            text: "✎"
                            tooltip: win.tr("studio_btn_rename", "Rename")
                            subtle: true
                            btnH: 28
                            opacity: win.currentCanvasId !== "" ? 1.0 : 0.45
                            onClicked: if (win.currentCanvasId !== "") win.openRenameModal(win.currentCanvasId, "")
                        }
                        StudioBtn {
                            visible: win.viewMode !== "stage"
                            text: "◧"
                            tooltip: (win.viewMode === "code" ? win.tr("studio_mode_code", "Code") : win.tr("studio_mode_underlayer", "Underlayer")) + " (Ctrl+B)"
                            active: win.leftDockVisible
                            subtle: true
                            btnH: 28
                            onClicked: win.leftDockVisible = !win.leftDockVisible
                        }

                        Item { Layout.fillWidth: true }

                        RowLayout {
                            spacing: 4
                            StudioBtn { text: "󰍹  " + win.tr("studio_mode_stage", "Stage"); active: win.viewMode === "stage"; onClicked: win.viewMode = "stage" }
                            StudioBtn { text: "󰆍  " + win.tr("studio_mode_code", "Split Code"); active: win.viewMode === "code"; onClicked: win.viewMode = "code" }
                            StudioBtn { text: "󱐋  " + win.tr("studio_mode_underlayer", "Underlayer"); active: win.viewMode === "underlayer"; onClicked: win.viewMode = "underlayer" }
                        }

                        Item { Layout.fillWidth: true }

                        StudioBtn { text: topBarRow.compactActions ? "󰑓" : ("󰑓  " + win.tr("studio_btn_reload", "Reload")); tooltip: topBarRow.compactActions ? win.tr("studio_btn_reload", "Reload") : ""; subtle: true; onClicked: win.triggerHotReload(false) }
                        StudioBtn { text: topBarRow.ultraCompact ? "󰆓" : ("󰆓  " + win.tr("studio_btn_save", "Save")); tooltip: topBarRow.ultraCompact ? win.tr("studio_btn_save", "Save") : ""; active: win.isDirty; onClicked: win.saveCurrentCanvas() }
                        StudioBtn { text: topBarRow.compactActions ? "󰄀" : ("󰄀  " + win.tr("studio_btn_snap", "Snap PNG")); tooltip: topBarRow.compactActions ? win.tr("studio_btn_snap", "Snap PNG") : ""; subtle: true; onClicked: win.snapPreviewPng() }
                        StudioBtn { text: topBarRow.compactActions ? "󰏗" : ("󰏗  " + win.tr("studio_btn_export", "Export")); tooltip: topBarRow.compactActions ? win.tr("studio_btn_export", "Export") : ""; subtle: true; onClicked: win.openExportModal() }
                        StudioBtn { text: topBarRow.ultraCompact ? "󰄬" : ("󰄬  " + win.tr("studio_btn_apply", "Apply")); tooltip: topBarRow.ultraCompact ? win.tr("studio_btn_apply", "Apply") : ""; subtle: true; onClicked: win.applyToDesktop() }
                        StudioBtn { text: "◨"; tooltip: win.tr("studio_tab_signals", "Signals") + " / " + win.tr("studio_tab_scene_cfg", "Options") + " (Ctrl+Shift+B)"; active: win.rightDockVisible; subtle: true; btnH: 28; onClicked: win.rightDockVisible = !win.rightDockVisible }
                        StudioBtn { text: "✕"; tooltip: win.tr("studio_btn_close", "Close") + " (Ctrl+Q)"; danger: true; btnH: 28; onClicked: Qt.quit() }
                    }
                }

                // ОСНОВНАЯ РАБОЧАЯ ОБЛАСТЬ
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // ЛЕВАЯ ПАНЕЛЬ: КОНСТРУКТОР «ИЗНАНКИ»
                    Rectangle {
                        visible: win.viewMode === "underlayer" && win.leftDockVisible
                        Layout.preferredWidth: studioFrame.width < 1360 ? 276 : 318
                        Layout.minimumWidth: 240
                        Layout.fillHeight: true
                        radius: win.cardRadius
                        color: win.panelBgColor
                        border.width: 1
                        border.color: win.accent
                        clip: true

                        UnderlayerDock {
                            id: underlayerDockRef
                            i18n: win.i18n
                            i18nRev: win.i18nRev
                            cardRadius: win.cardRadius
                            ctrlRadius: win.ctrlRadius
                            pillRadius: win.pillRadius
                            isCyber: win.isCyber
                            isFlux: win.isFlux
                            isMaterial: win.isMaterial
                            isGlass: win.isGlass
                            anchors.fill: parent
                            objects: win.studioObjects
                            canvasW: win.canvasW
                            canvasH: win.canvasH
                            coordYMode: win.coordYMode
                            onSetCoordYModeRequested: md => win.setCoordYMode(md)
                            onSetPosRequested: (idx, xPx, yPx) => { win.patchStudioObject(idx, "x", Math.round(xPx), false); win.patchStudioObject(idx, "y", Math.round(yPx), true) }
                            selectedIdx: win.selectedObjIdx
                            selectedIndices: win.selectedIndices
                            accent: win.accent
                            accentDim: win.accentDim
                            dim: win.dim
                            textMain: win.textMain
                            textOnAccent: win.textOnAccent
                            borderColor: win.cardBorderColor
                            cardBg: win.cardBgColor
                            onAddObject: kind => win.addStudioObject(kind)
                            onSelectObject: idx => win.selectSingleObject(idx)
                            onToggleSelectObject: idx => win.toggleObjectSelection(idx)
                            onRemoveObject: idx => win.removeStudioObject(idx)
                            onReorderObject: (idx, delta) => win.moveStudioObject(idx, delta)
                            onUpdateObjectProp: (idx, prop, val) => win.patchStudioObject(idx, prop, val, true)
                            onUpdateObjectTrigger: (idx, tkey, code) => win.patchStudioTrigger(idx, tkey, code)
                            onClearObjectPath: idx => win.applyPathAndSyncCode(idx, [], null, null, false)
                            onUpdatePathParams: (idx, spd, md) => win.applyPathAndSyncCode(idx, (win.studioObjects[idx] && win.studioObjects[idx].path) || [], spd, md, false)
                            onUpdateTimeParams: (idx, val, unit, mode) => win.patchStudioTime(idx, val, unit, mode)
                            onUpdateTimeConfig: (idx, cfg) => win.patchStudioTimeObj(idx, cfg)
                            onResetSceneTimeRequested: win.resetSceneTime()
                            onUpdatePrintParams: (idx, val, fnt) => win.applyPrintAndSyncCode(idx, val, fnt)
                            scalePivot: win.studioScalePivot
                            onScalePivotChanged: win.studioScalePivot = scalePivot
                            onResetScaleRequested: idx => win.patchStudioTransform(idx, -1, -1, -1, 1.0, 1.0)
                            onApplyCavaPresetRequested: (idx, pid) => win.applyCavaPreset(idx, pid)
                            canvasAssets: win.canvasAssets
                            onApplyPartPresetRequested: (idx, pid) => win.applyPartPreset(idx, pid)
                            onImportAssetRequested: idx => win.pickAssetForLayer(idx)
                            onImportAssetPathRequested: (idx, sp) => win.importAssetPathForLayer(idx, sp)
                            onSelectAssetForLayerRequested: (idx, rel, fn) => win.assignAssetToLayer(idx, rel, fn)
                            onDeleteAssetRequested: fn => win.deleteCanvasAsset(fn)
                            onRefreshAssetsRequested: win.reloadCanvasAssets()
                            onImportSoundRequested: win.pickSoundAsset()
                            onGenBuiltinSoundRequested: pr => win.genBuiltinSound(pr)
                            onPreviewSoundRequested: (rel, vol) => win.playCanvasSfx(rel, vol)
                            onCompileRequested: win.compileUnderlayer()
                        }
                    }

                    // ЛЕВАЯ ПАНЕЛЬ: РЕДАКТОР СЫРОГО QML (VS Code режим)
                    Rectangle {
                        visible: win.viewMode === "code" && win.leftDockVisible
                        Layout.preferredWidth: Math.min(580, Math.max(280, studioFrame.width * 0.34))
                        Layout.minimumWidth: 260
                        Layout.fillHeight: true
                        radius: win.cardRadius
                        color: "#e6090b12"
                        border.width: 1
                        border.color: win.sandboxSafe ? win.cardBorderColor : "#ccff4d6d"
                        clip: true

                        CodeEditorPane {
                            id: codeEditor
                            i18n: win.i18n
                            i18nRev: win.i18nRev
                            cardRadius: win.cardRadius
                            ctrlRadius: win.ctrlRadius
                            pillRadius: win.pillRadius
                            isCyber: win.isCyber
                            isFlux: win.isFlux
                            isMaterial: win.isMaterial
                            isGlass: win.isGlass
                            anchors.fill: parent
                            fileName: (win.currentCanvasId || "untitled") + "/main.qml"
                            sandboxSafe: win.sandboxSafe
                            accent: win.accent
                            accentDim: win.accentDim
                            dim: win.dim
                            textMain: win.textMain
                            textOnAccent: win.textOnAccent
                            borderColor: win.cardBorderColor
                            onCodeEdited: win.isDirty = true
                            onReloadRequested: win.triggerHotReload(false)
                            onSaveRequested: win.saveCurrentCanvas()
                            onOpenExternalNvim: win.launchExternalNvim()
                        }
                    }

                    // ЦЕНТР: ИЗОЛИРОВАННЫЙ 16:9 ЖИВОЙ ВЬЮПОРТ (1920x1080)
                    Rectangle {
                        id: viewportHost
                        Layout.minimumWidth: 260
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: win.cardRadius
                        color: "#07090f"
                        border.width: 1
                        border.color: win.viewMode === "underlayer" ? win.accent : win.cardBorderColor
                        clip: true

                        readonly property real fitScale: Math.min(
                            (width - 24) / 1920.0,
                            (height - 54) / 1080.0
                        )

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            Item {
                                id: vpHeaderWrap
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: 26
                                clip: true
                                readonly property bool compact: width < 760
                                readonly property bool tight: width < 520
                            RowLayout {
                                anchors.fill: parent
                                spacing: 10
                                StudioBtn {
                                    btnH: 20
                                    subtle: true
                                    text: "󰔛 " + win.liveSceneTime.toFixed(1) + "s  ↺"
                                    onClicked: win.resetSceneTime()
                                }
                                Text {
                                    text: "1920×1080 · " + Math.round(viewportHost.fitScale * win.stageZoom * 100) + "% · " + win.simProfile
                                    color: win.dim
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                RowLayout {
                                    id: stageZoomControls
                                    spacing: 3
                                    readonly property bool isTransformed: Math.abs(win.stageZoom - 1.0) > 0.01 || Math.abs(win.stagePanX) > 1 || Math.abs(win.stagePanY) > 1
                                    Rectangle {
                                        implicitWidth: 20; implicitHeight: 20; radius: win.ctrlRadius
                                        color: zOutMa.containsMouse ? "#28ffffff" : "#14ffffff"
                                        border.width: 1; border.color: win.cardBorderColor
                                        Text { anchors.centerIn: parent; text: "−"; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                        MouseArea { id: zOutMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.zoomStageAt(1.0 / 1.2, stageViewportWrap.width * 0.5, stageViewportWrap.height * 0.5, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
                                    }
                                    Rectangle {
                                        implicitWidth: Math.max(34, zFitLbl.implicitWidth + 10); implicitHeight: 20; radius: win.ctrlRadius
                                        color: stageZoomControls.isTransformed ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.24) : (zFitMa.containsMouse ? "#28ffffff" : "#14ffffff")
                                        border.width: 1; border.color: stageZoomControls.isTransformed ? win.accent : win.cardBorderColor
                                        Text { id: zFitLbl; anchors.centerIn: parent; text: stageZoomControls.isTransformed ? "Fit" : "1:1"; color: stageZoomControls.isTransformed ? win.textMain : win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: stageZoomControls.isTransformed }
                                        MouseArea { id: zFitMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (stageZoomControls.isTransformed) win.resetStageView(); else win.setStageReal100(stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
                                    }
                                    Rectangle {
                                        implicitWidth: 20; implicitHeight: 20; radius: win.ctrlRadius
                                        color: zInMa.containsMouse ? "#28ffffff" : "#14ffffff"
                                        border.width: 1; border.color: win.cardBorderColor
                                        Text { anchors.centerIn: parent; text: "+"; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                        MouseArea { id: zInMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.zoomStageAt(1.2, stageViewportWrap.width * 0.5, stageViewportWrap.height * 0.5, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale) }
                                    }
                                }
                                Text {
                                    visible: win.simCursorActive && !vpHeaderWrap.tight
                                    text: "󰍽 " + Math.round(win.simCursorX) + ", " + Math.round(win.simCursorY)
                                    color: win.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Text {
                                    visible: win.simClickSeq > 0 && !vpHeaderWrap.compact
                                    text: "● Click #" + win.simClickSeq + " (B" + win.simClickButton + ") @ (" + win.toUnitX(win.simClickX).toFixed(1) + ", " + win.toUnitY(win.simClickY).toFixed(1) + ") %H"
                                    color: "#f4b8e4"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Item { Layout.fillWidth: true }
                            RowLayout {
                                spacing: 5

                                // Кнопки режимов Underlayer (Move / Scale / Test) — работают и мышкой, и по V/S/T
                                RowLayout {
                                    visible: win.viewMode === "underlayer"
                                    spacing: 3
                                    Repeater {
                                        model: [
                                            { id: "move",  shortLbl: "󰆾 V", lbl: "󰆾 " + win.tr("studio_tool_move", "Move (V)") },
                                            { id: "scale", shortLbl: "󰩨 S", lbl: "󰩨 " + win.tr("studio_tool_scale", "Scale (S)") },
                                            { id: "test",  shortLbl: "󰐊 T", lbl: "󰐊 " + win.tr("studio_tool_test", "Test (T)") }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool act: win.underlayerTool === modelData.id
                                            implicitHeight: 22
                                            implicitWidth: tLbl.implicitWidth + (vpHeaderWrap.compact ? 10 : 14)
                                            ToolTip.visible: toolBtnMa.containsMouse && vpHeaderWrap.compact
                                            ToolTip.text: modelData.lbl
                                            ToolTip.delay: 280
                                            radius: 6
                                            color: act ? (modelData.id === "test" ? "#334ade80" : (modelData.id === "scale" ? "#3338bdf8" : win.accentDim)) : "#16ffffff"
                                            border.width: 1
                                            border.color: act ? (modelData.id === "test" ? "#4ade80" : (modelData.id === "scale" ? "#38bdf8" : win.accent)) : "#26ffffff"
                                            Text {
                                                id: tLbl
                                                anchors.centerIn: parent
                                                text: vpHeaderWrap.compact ? parent.modelData.shortLbl : parent.modelData.lbl
                                                color: parent.act ? "#ffffff" : win.dim
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 10
                                                font.bold: parent.act
                                            }
                                            MouseArea {
                                                id: toolBtnMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.setUnderlayerTool(parent.modelData.id)
                                            }
                                        }
                                    }
                                }

                                // Кнопка сводки всех горячих клавиш (доступна во всех режимах)
                                Rectangle {
                                    id: gridToolbarBtn
                                    visible: win.viewMode === "underlayer"
                                    implicitHeight: 22
                                    implicitWidth: Math.max(24, gridToolbarLbl.implicitWidth + (vpHeaderWrap.compact ? 10 : 14))
                                    ToolTip.visible: gridToolbarMa.containsMouse && vpHeaderWrap.compact
                                    ToolTip.text: win.underlayerGridMode === 2 ? win.tr("studio_grid_10", "# Grid 10%") : (win.underlayerGridMode === 1 ? win.tr("studio_grid_axes", "+ Axes") : win.tr("studio_grid_off", "# Grid Off"))
                                    ToolTip.delay: 280
                                    radius: 6
                                    color: win.underlayerGridMode === 2 ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.24) : (gridToolbarMa.containsMouse ? "#28ffffff" : "#16ffffff")
                                    border.width: 1
                                    border.color: win.underlayerGridMode > 0 ? win.accent : win.cardBorderColor
                                    Text {
                                        id: gridToolbarLbl
                                        anchors.centerIn: parent
                                        text: vpHeaderWrap.compact ? (win.underlayerGridMode === 1 ? "+" : "#") : (win.underlayerGridMode === 2 ? win.tr("studio_grid_10", "# Grid 10%") : (win.underlayerGridMode === 1 ? win.tr("studio_grid_axes", "+ Axes") : win.tr("studio_grid_off", "# Grid Off")))
                                        color: win.underlayerGridMode > 0 ? win.textMain : win.dim
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                        font.bold: win.underlayerGridMode === 2
                                    }
                                    MouseArea {
                                        id: gridToolbarMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.underlayerGridMode = (win.underlayerGridMode + 2) % 3
                                    }
                                }
                                Rectangle {
                                    implicitHeight: 22
                                    implicitWidth: hkBtnLbl.implicitWidth + (vpHeaderWrap.compact ? 10 : 14)
                                    ToolTip.visible: hkBtnMa.containsMouse && vpHeaderWrap.compact
                                    ToolTip.text: win.tr("studio_btn_keys", "Keys (?)")
                                    ToolTip.delay: 280
                                    radius: 6
                                    color: win.hotkeysModalOpen ? win.accentDim : "#18ffffff"
                                    border.width: 1
                                    border.color: win.hotkeysModalOpen ? win.accent : "#30ffffff"
                                    Text {
                                        id: hkBtnLbl
                                        anchors.centerIn: parent
                                        text: vpHeaderWrap.compact ? "󰌌 ?" : ("󰌌 " + win.tr("studio_btn_keys", "Keys (?)"))
                                        color: win.hotkeysModalOpen ? "#ffffff" : win.accent
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    MouseArea {
                                        id: hkBtnMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.hotkeysModalOpen = !win.hotkeysModalOpen
                                    }
                                }
                            }
                            }
                            }

                            Item {
                                id: stageViewportWrap
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.fillHeight: true
                                clip: true
                                readonly property real effScale: Math.max(0.18, Math.min(4.0, viewportHost.fitScale * win.stageZoom))
                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Space && !event.isAutoRepeat && !win.isTextInputFocused) {
                                        win.spacePanHeld = true
                                        event.accepted = true
                                    }
                                }
                                Keys.onReleased: event => {
                                    if (event.key === Qt.Key_Space && !event.isAutoRepeat) {
                                        win.spacePanHeld = false
                                        event.accepted = true
                                    }
                                }
                                WheelHandler {
                                    id: stageWheelHandler
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                    onWheel: event => {
                                        const dy = event.angleDelta.y
                                        const dx = event.angleDelta.x
                                        if (dy === 0 && dx === 0) return
                                        if (event.modifiers & Qt.ShiftModifier) {
                                            win.panStageBy((dx !== 0 ? dx : dy) * 0.45, 0, stageViewportWrap.width, stageViewportWrap.height, stageViewportWrap.effScale)
                                            event.accepted = true
                                            return
                                        }
                                        if (event.modifiers & Qt.AltModifier) {
                                            win.panStageBy(0, dy * 0.45, stageViewportWrap.width, stageViewportWrap.height, stageViewportWrap.effScale)
                                            event.accepted = true
                                            return
                                        }
                                        const factor = Math.pow(1.16, dy / 120.0)
                                        const mx = (stageWheelHandler.point && stageWheelHandler.point.position) ? stageWheelHandler.point.position.x : (stageViewportWrap.width * 0.5)
                                        const my = (stageWheelHandler.point && stageWheelHandler.point.position) ? stageWheelHandler.point.position.y : (stageViewportWrap.height * 0.5)
                                        win.zoomStageAt(factor, mx, my, stageViewportWrap.width, stageViewportWrap.height, viewportHost.fitScale)
                                        event.accepted = true
                                    }
                                }

                                Rectangle {
                                    id: stageBox
                                    width: Math.max(160, Math.round(1920 * stageViewportWrap.effScale))
                                    height: Math.max(90, Math.round(1080 * stageViewportWrap.effScale))
                                    x: Math.round((stageViewportWrap.width - width) * 0.5 + win.stagePanX)
                                    y: Math.round((stageViewportWrap.height - height) * 0.5 + win.stagePanY)
                                    color: "#0c0e16"
                                    border.width: 1.5
                                    border.color: win.viewMode === "underlayer" ? win.accent : "#38ffffff"
                                    clip: true

                                    Item {
                                        id: stageSceneRoot
                                        width: 1920
                                        height: 1080
                                        transformOrigin: Item.TopLeft
                                        scale: stageBox.width / 1920.0

                                        Loader {
                                            id: bgLoader
                                            anchors.fill: parent
                                            active: win.loadedDraftPath !== ""
                                            source: win.loadedDraftPath !== "" ? ("file://" + win.loadedDraftPath) : ""
                                            onStatusChanged: win.syncSceneCaps()
                                            onItemChanged: win.syncSceneCaps()
                                        }

                                        Repeater {
                                            model: win.simWinCount
                                            delegate: Rectangle {
                                                id: mockWin
                                                required property int index
                                                x: index === 0 ? win.simWin1X : win.simWin2X
                                                y: index === 0 ? win.simWin1Y : win.simWin2Y
                                                width: index === 0 ? win.simWin1W : win.simWin2W
                                                height: index === 0 ? win.simWin1H : win.simWin2H
                                                z: 95 + index
                                                radius: 16
                                                color: "#cc10131e"
                                                border.width: 2.5
                                                border.color: index === 0 ? win.accent : "#66ffffff"

                                                Rectangle {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    height: 36
                                                    radius: 14
                                                    color: "#22ffffff"
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.left: parent.left
                                                        anchors.leftMargin: 16
                                                        text: (mockWin.index === 0 ? (win.simActiveWin || "kitty") : "Zen Browser") + win.tr("studio_drag_me", "  [drag me]")
                                                        color: "#e6e8f2"
                                                        font.family: "JetBrainsMono Nerd Font"
                                                        font.pixelSize: 15
                                                        font.bold: true
                                                    }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.OpenHandCursor
                                                    acceptedButtons: Qt.LeftButton
                                                    hoverEnabled: true
                                                    preventStealing: true
                                                    property real grabX: 0
                                                    property real grabY: 0
                                                    onPressed: mouse => {
                                                        grabX = mouse.x
                                                        grabY = mouse.y
                                                        cursorShape = Qt.ClosedHandCursor
                                                        mouse.accepted = true
                                                    }
                                                    onPositionChanged: mouse => {
                                                        if (!pressed) return
                                                        const nx = Math.max(0, Math.min(1920 - mockWin.width, mockWin.x + mouse.x - grabX))
                                                        const ny = Math.max(0, Math.min(1080 - mockWin.height, mockWin.y + mouse.y - grabY))
                                                        if (mockWin.index === 0) { win.simWin1X = nx; win.simWin1Y = ny }
                                                        else { win.simWin2X = nx; win.simWin2Y = ny }
                                                        win.traceWinPulse = 1.0
                                                    }
                                                    onReleased: cursorShape = Qt.OpenHandCursor
                                                }
                                            }
                                        }

                                        Loader {
                                            id: fgLoader
                                            anchors.fill: parent
                                            z: 45
                                            active: win.sceneItem !== null
                                                && !!win.sceneCaps.foregroundOverlay
                                                && win.sceneItem.foregroundOverlay !== null
                                                && win.sceneItem.foregroundOverlay !== undefined
                                                && !win.simFullscreen
                                            sourceComponent: active ? win.sceneItem.foregroundOverlay : null
                                        }

                                        Item {
                                            anchors.fill: parent
                                            z: 60
                                            visible: win.showPerchesOverlay

                                            Rectangle {
                                                x: win.simFrameInsets.l
                                                y: win.simFrameInsets.t
                                                width: 1920 - win.simFrameInsets.l - win.simFrameInsets.r
                                                height: 1080 - win.simFrameInsets.t - win.simFrameInsets.b
                                                color: "transparent"
                                                border.width: 2
                                                border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.35)
                                            }

                                            Repeater {
                                                model: win.simPerches
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    x: modelData.xStart
                                                    y: modelData.y - 3
                                                    width: Math.max(20, modelData.xEnd - modelData.xStart)
                                                    height: 6
                                                    radius: 3
                                                    color: "#cc22d3ee"
                                                    Text {
                                                        anchors.bottom: parent.top
                                                        anchors.bottomMargin: 4
                                                        text: "perch: " + modelData.id
                                                        color: "#a5f3fc"
                                                        font.family: "JetBrainsMono Nerd Font"
                                                        font.pixelSize: 16
                                                        font.bold: true
                                                    }
                                                }
                                            }
                                        }

                                        UnderlayerStage {
                                            i18n: win.i18n
                                            i18nRev: win.i18nRev
                                            z: 75
                                            visible: win.viewMode === "underlayer"
                                            objects: win.studioObjects
                                            selectedIdx: win.selectedObjIdx
                                            selectedIndices: win.selectedIndices
                                            accent: win.accent
                                            pulseBars: win.traceBarsPulse
                                            pulseCursor: win.traceCursorPulse
                                            pulseClick: win.traceClickPulse
                                            pulseWin: win.traceWinPulse
                                            pulseWorld: win.traceWorldPulse
                                            animTime: win.simTime
                                            sceneTime: win.liveSceneTime
                                            onSelectObject: idx => win.selectSingleObject(idx)
                                            onToggleSelectObject: idx => win.toggleObjectSelection(idx)
                                            onSetSelection: (arr, prim) => win.setSelection(arr, prim)
                                            onBatchTransformObjects: updates => win.patchStudioBatchTransform(updates)
                                            onBeginEdit: win.pushUndoSnapshot()
                                            onMoveObject: (idx, nx, ny) => {
                                                win.patchStudioObject(idx, "x", nx, false)
                                                win.patchStudioObject(idx, "y", ny, true)
                                            }
                                            scalePivot: win.studioScalePivot
                                            toolMode: win.underlayerTool
                                            canvasW: win.canvasW
                                            canvasH: win.canvasH
                                            coordYMode: win.coordYMode
                                            gridMode: win.underlayerGridMode
                                            liveHitBoxes: (win.sceneItem && win.sceneItem._hitBoxes) ? win.sceneItem._hitBoxes : ({})
                                            onTestStageHover: (sx, sy, act) => win.handleUnderlayerTestHover(sx, sy, act)
                                            onTestStageClick: (sx, sy, btn) => win.handleUnderlayerTestClick(sx, sy, btn)
                                            onResizeObject: (idx, nsz) => win.patchStudioObject(idx, "size", nsz, true)
                                            onTransformObject: (idx, nx, ny, nsize, nsx, nsy) => win.patchStudioTransform(idx, nx, ny, nsize, nsx, nsy)
                                            onCommitLassoPath: (idx, pts) => win.applyPathAndSyncCode(idx, pts, null, null, true)
                                            onMovePathPoint: (idx, ptIdx, nx, ny) => win.movePathPoint(idx, ptIdx, nx, ny)
                                            onRemovePathPoint: (idx, ptIdx) => win.removePathPoint(idx, ptIdx)
                                            onInsertPathPoint: (idx, afterIdx, nx, ny) => win.insertPathPoint(idx, afterIdx, nx, ny)
                                        }

                                        HoverHandler {
                                            id: stageHover
                                            enabled: win.simInputMode !== "off"
                                            onPointChanged: {
                                                win.simCursorX = point.position.x
                                                win.simCursorY = point.position.y
                                                win.traceCursorPulse = 0.85
                                            }
                                            onHoveredChanged: win.simCursorActive = hovered
                                        }

                                        MouseArea {
                                            id: stageClickCatcher
                                            anchors.fill: parent
                                            z: 90
                                            enabled: win.simInputMode === "clicks" && win.viewMode !== "underlayer"
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                            propagateComposedEvents: true
                                            onPressed: mouse => {
                                                win.simClickX = mouse.x
                                                win.simClickY = mouse.y
                                                win.simClickButton = (mouse.button === Qt.RightButton) ? 2 : (mouse.button === Qt.MiddleButton ? 3 : 1)
                                                win.simClickSeq += 1
                                                win.traceClickPulse = 1.0
                                                mouse.accepted = false
                                            }
                                        }
                                    }

                                    // Заменён на живые провода Signal Tracing в UnderlayerStage
                                    Rectangle {
                                        visible: false
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        width: 268
                                        height: Math.min(parent.height - 24, traceCol.implicitHeight + 20)
                                        radius: win.cardRadius
                                        color: "#e6080b14"
                                        border.width: 1.5
                                        border.color: win.accent

                                        ColumnLayout {
                                            id: traceCol
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 6

                                            Text {
                                                text: "󱐋 " + win.tr("studio_tracing_title", "SIGNAL TRACING (CANVAS_API)")
                                                color: win.accent
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 10
                                                font.bold: true
                                            }
                                            Text {
                                                text: "Live bus hooks in " + (win.currentCanvasId || "scene")
                                                color: win.dim
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 9
                                            }

                                            Repeater {
                                                model: [
                                                    { key: "bars", label: "bars[] (CAVA)", pulse: "bars" },
                                                    { key: "cursorX", label: "cursorX / cursorY", pulse: "cursor" },
                                                    { key: "clickSeq", label: "clickX / Y / Seq", pulse: "click" },
                                                    { key: "winRects", label: "winRects[]", pulse: "win" },
                                                    { key: "worldX", label: "worldX / worldY (3×3)", pulse: "world" },
                                                    { key: "perches", label: "perches[]", pulse: "none" },
                                                    { key: "foregroundOverlay", label: "foregroundOverlay", pulse: "none" },
                                                    { key: "aiState", label: "aiState (<hostname>d)", pulse: "ai" },
                                                    { key: "cfg", label: "cfg (manifest.json)", pulse: "none" }
                                                ]
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    readonly property bool hasCap: !!win.sceneCaps[modelData.key]
                                                    readonly property real pVal: modelData.pulse === "bars" ? win.traceBarsPulse
                                                        : (modelData.pulse === "cursor" ? win.traceCursorPulse
                                                        : (modelData.pulse === "click" ? win.traceClickPulse
                                                        : (modelData.pulse === "win" ? win.traceWinPulse
                                                        : (modelData.pulse === "world" ? win.traceWorldPulse
                                                        : (modelData.pulse === "ai" ? win.traceAiPulse : 0)))))
                                                    Layout.fillWidth: true
                                                    height: 24
                                                    radius: 6
                                                    color: hasCap
                                                        ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.12 + pVal * 0.28)
                                                        : "#0affffff"
                                                    border.width: 1
                                                    border.color: hasCap
                                                        ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.35 + pVal * 0.65)
                                                        : "#18ffffff"

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 8
                                                        anchors.rightMargin: 8
                                                        spacing: 6
                                                        Rectangle {
                                                            width: 7; height: 7; radius: 3.5
                                                            color: parent.parent.hasCap
                                                                ? (parent.parent.pVal > 0.15 ? "#4ade80" : win.accent)
                                                                : "#44ffffff"
                                                        }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            color: parent.parent.hasCap ? win.textMain : "#66ffffff"
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 10
                                                        }
                                                        Text {
                                                            text: parent.parent.hasCap ? win.tr("studio_tracing_active", "ACTIVE") : win.tr("studio_tracing_idle", "IDLE")
                                                            color: parent.parent.hasCap ? win.accent : "#44ffffff"
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 8
                                                            font.bold: true
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Изолированный перехватчик ошибок компиляции QML
                                    Rectangle {
                                        visible: win.loadErrorText !== ""
                                        anchors.fill: parent
                                        color: "#cc16060b"
                                        z: 120
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width - 48, 520)
                                            spacing: 10
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: "⚠ " + win.tr("studio_qml_err_title", "QML Loader Error")
                                                color: "#fda4af"
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 16
                                                font.bold: true
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignHCenter
                                                wrapMode: Text.WordWrap
                                                text: win.loadErrorText
                                                color: "#ffe4e6"
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 12
                                            }
                                            RowLayout {
                                                Layout.alignment: Qt.AlignHCenter
                                                spacing: 8
                                                StudioBtn {
                                                    text: win.tr("studio_btn_open_code", "Open Split Code")
                                                    active: !win.aiEnabled
                                                    onClicked: win.viewMode = "code"
                                                }
                                                StudioBtn {
                                                    visible: win.aiEnabled
                                                    text: win.aiBusy ? win.tr("studio_btn_fixing", "Fixing...") : ("󰁨  " + win.tr("studio_btn_autofix_ai", "Auto-Fix with AI"))
                                                    active: true
                                                    onClicked: { win.rightTab = "ai"; win.runAiFix(win.aiSelectedProvider, win.loadErrorText) }
                                                }
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: stagePanOverlay
                                    anchors.fill: parent
                                    z: 120
                                    acceptedButtons: win.spacePanHeld ? (Qt.LeftButton | Qt.RightButton) : Qt.RightButton
                                    propagateComposedEvents: true
                                    hoverEnabled: win.spacePanHeld
                                    cursorShape: pressed ? Qt.ClosedHandCursor : (win.spacePanHeld ? Qt.OpenHandCursor : Qt.ArrowCursor)
                                    property real lastX: 0
                                    property real lastY: 0
                                    onPressed: m => {
                                        if (m.button === Qt.RightButton) {
                                            if (win.viewMode === "underlayer" && win.underlayerTool === "test") {
                                                m.accepted = false
                                                return
                                            }
                                        }
                                        lastX = m.x
                                        lastY = m.y
                                        m.accepted = true
                                    }
                                    onPositionChanged: m => {
                                        if (!pressed) return
                                        const dx = m.x - lastX
                                        const dy = m.y - lastY
                                        lastX = m.x
                                        lastY = m.y
                                        win.panStageBy(dx, dy, stageViewportWrap.width, stageViewportWrap.height, stageViewportWrap.effScale)
                                    }
                                }
                            }
                        }
                    }

                    // ПРАВАЯ ПАНЕЛЬ: СИМУЛЯТОР СИГНАЛОВ И НАСТРОЙКИ СЦЕНЫ
                    Rectangle {
                        visible: win.rightDockVisible
                        Layout.preferredWidth: studioFrame.width < 1360 ? 272 : 312
                        Layout.minimumWidth: 240
                        Layout.fillHeight: true
                        radius: win.cardRadius
                        color: win.panelBgColor
                        border.width: 1
                        border.color: win.cardBorderColor
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                StudioBtn { Layout.fillWidth: true; text: "󱐋  " + win.tr("studio_tab_signals", "Signals"); active: win.rightTab === "sim"; onClicked: win.rightTab = "sim" }
                                StudioBtn { Layout.fillWidth: true; text: "󰒓  " + win.tr("studio_tab_scene_cfg", "Scene Cfg"); active: win.rightTab === "cfg"; onClicked: win.rightTab = "cfg" }
                                StudioBtn { visible: win.aiEnabled; Layout.fillWidth: true; text: "󰚩  " + win.tr("studio_tab_ai", "AI"); active: win.rightTab === "ai"; onClicked: win.rightTab = "ai" }
                            }

                            // ВКЛАДКА 3: ОПЦИОНАЛЬНЫЙ ИИ-СБОРЩИК (скрыт при --no-ai)
                            AiBuilderPane {
                                i18n: win.i18n
                                i18nRev: win.i18nRev
                                cardRadius: win.cardRadius
                                ctrlRadius: win.ctrlRadius
                                pillRadius: win.pillRadius
                                isCyber: win.isCyber
                                isFlux: win.isFlux
                                isMaterial: win.isMaterial
                                isGlass: win.isGlass
                                visible: win.aiEnabled && win.rightTab === "ai"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                aiName: win.aiName
                                aiBadge: win.aiBadge
                                providers: win.aiProviders
                                selectedProvider: win.aiSelectedProvider
                                busy: win.aiBusy
                                autoFix: win.aiAutoFix
                                fixAttempt: win.aiFixAttempt
                                maxFixAttempts: win.aiMaxFixAttempts
                                assistMode: win.aiAssistMode
                                canRevert: win.aiPreCodeBackup.length > 0 || (win.aiPreObjectsBackup !== null)
                                contextSummary: (win.currentCanvasId || "none") + " · " + win.studioObjects.length + "L · " + win.underlayerTool
                                suggestedActions: win.aiSuggestedActions
                                hasError: win.loadErrorText !== "" || !win.sandboxSafe
                                logText: win.aiLogText
                                accent: win.accent
                                accentDim: win.accentDim
                                dim: win.dim
                                textMain: win.textMain
                                textOnAccent: win.textOnAccent
                                borderColor: win.cardBorderColor
                                cardBg: win.cardBgColor
                                onSelectedProviderChanged: win.aiSelectedProvider = selectedProvider
                                onAutoFixChanged: win.aiAutoFix = autoFix
                                onAssistModeChanged: win.aiAssistMode = assistMode
                                onAssistRequested: (md, prompt, prov, mergeP) => win.runAiAssist(md, prompt, prov, mergeP)
                                onUiActionRequested: cmdJson => { try { win.applyStudioUiCommand(JSON.parse(cmdJson)) } catch (e) {} }
                                onGenerateRequested: (prompt, prov) => win.runAiGenerate(prompt, prov)
                                onFixErrorRequested: prov => win.runAiFix(prov, "")
                                onRevertRequested: win.revertAiCode()
                                onRefreshProvidersRequested: { if (aiInfoProc.running) aiInfoProc.running = false; aiInfoProc.running = true }
                            }

                            // ВКЛАДКА 1: СИМУЛЯТОР СИГНАЛОВ
                            Flickable {
                                visible: win.rightTab === "sim"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: simCol.implicitHeight

                                ColumnLayout {
                                    id: simCol
                                    width: parent.width
                                    spacing: 8

                                    SimCard {
                                        implicitHeight: audCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: audCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: "󰝚 " + win.tr("studio_sig_cava", "AUDIO BARS (CAVA)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                                Text { text: Math.round(win.simAudioGain * 100) + "%"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 4
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_off", "Off"); active: win.simAudioMode === "off"; onClicked: win.simAudioMode = "off" }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_sine", "Sine"); active: win.simAudioMode === "sine"; onClicked: win.simAudioMode = "sine" }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_beat", "Beat"); active: win.simAudioMode === "beat"; onClicked: win.simAudioMode = "beat" }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_edm", "EDM"); active: win.simAudioMode === "edm"; onClicked: win.simAudioMode = "edm" }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_live", "Live"); active: win.simAudioMode === "live"; onClicked: win.simAudioMode = "live" }
                                            }
                                            SimSlider {
                                                Layout.fillWidth: true
                                                lo: 0.1; hi: 1.4; step: 0.05; value: win.simAudioGain
                                                onMoved: v => win.simAudioGain = v
                                            }
                                            Row {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 24
                                                spacing: 3
                                                Repeater {
                                                    model: 24
                                                    delegate: Item {
                                                        required property int index
                                                        width: Math.max(4, (audCol.width - 23 * 3) / 24)
                                                        height: 24
                                                        readonly property real bv: (win.simBars && index < win.simBars.length) ? Number(win.simBars[index] || 0) : 0
                                                        Rectangle {
                                                            anchors.bottom: parent.bottom
                                                            width: parent.width
                                                            height: Math.max(2, parent.height * parent.bv)
                                                            radius: 2
                                                            color: win.accent
                                                            opacity: 0.45 + parent.bv * 0.55
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SimCard {
                                        implicitHeight: curCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: curCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: "󰍽 " + win.tr("studio_sig_cursor", "CURSOR & CLICKS"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                                Text { text: win.simCursorActive ? ("(" + win.toUnitX(win.simCursorX).toFixed(1) + ", " + win.toUnitY(win.simCursorY).toFixed(1) + ") %H") : "—"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 4
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_off", "Off"); active: win.simInputMode === "off"; onClicked: { win.simInputMode = "off"; win.updateSimCfg("inputMode", "off") } }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_hover", "Hover"); active: win.simInputMode === "hover"; onClicked: { win.simInputMode = "hover"; win.updateSimCfg("inputMode", "hover") } }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_clicks", "Clicks"); active: win.simInputMode === "clicks"; onClicked: { win.simInputMode = "clicks"; win.updateSimCfg("inputMode", "clicks") } }
                                            }
                                        }
                                    }

                                    SimCard {
                                        implicitHeight: wsCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: wsCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: "󰕰 " + win.tr("studio_sig_ws", "WORKSPACE 3×3 (WORLD X/Y)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                                Text { text: win.simGridCol + ", " + win.simGridRow; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                            }
                                            GridLayout {
                                                Layout.alignment: Qt.AlignHCenter
                                                columns: 3; columnSpacing: 4; rowSpacing: 4
                                                Repeater {
                                                    model: [
                                                        { c: -1, r: -1, id: 8 }, { c: 0, r: -1, id: 7 }, { c: 1, r: -1, id: 9 },
                                                        { c: -1, r:  0, id: 2 }, { c: 0, r:  0, id: 1 }, { c: 1, r:  0, id: 3 },
                                                        { c: -1, r:  1, id: 5 }, { c: 0, r:  1, id: 4 }, { c: 1, r:  1, id: 6 }
                                                    ]
                                                    delegate: StudioBtn {
                                                        required property var modelData
                                                        Layout.preferredWidth: 58; btnH: 24
                                                        text: String(modelData.id)
                                                        active: win.simGridCol === modelData.c && win.simGridRow === modelData.r
                                                        onClicked: {
                                                            win.simGridCol = modelData.c
                                                            win.simGridRow = modelData.r
                                                            win.traceWorldPulse = 1.0
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SimCard {
                                        implicitHeight: winCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: winCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "󰖯 " + win.tr("studio_sig_wins", "FAKE WINDOWS (winRects)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 4
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: "0"; active: win.simWinCount === 0; onClicked: { win.simWinCount = 0; win.traceWinPulse = 1.0 } }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_1win", "1 Win"); active: win.simWinCount === 1; onClicked: { win.simWinCount = 1; win.traceWinPulse = 1.0 } }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: win.tr("studio_opt_2wins", "2 Wins"); active: win.simWinCount === 2; onClicked: { win.simWinCount = 2; win.traceWinPulse = 1.0 } }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 4
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: "kitty"; active: win.simActiveWin === "kitty"; onClicked: win.simActiveWin = "kitty" }
                                                StudioBtn { Layout.fillWidth: true; btnH: 24; text: "YouTube"; active: win.simActiveWin.indexOf("YouTube") >= 0; onClicked: win.simActiveWin = "Lofi Girl — YouTube — Zen" }
                                                StudioBtn { btnH: 24; text: "FS"; active: win.simFullscreen; onClicked: win.simFullscreen = !win.simFullscreen }
                                            }
                                        }
                                    }

                                    SimCard {
                                        implicitHeight: prfCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: prfCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: "󰔎 " + win.tr("studio_sig_profile", "PROFILE & PERCHES"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                                StudioBtn { btnH: 20; text: win.showPerchesOverlay ? win.tr("studio_opt_wire_on", "Wire ON") : win.tr("studio_opt_wire", "Wire"); active: win.showPerchesOverlay; onClicked: win.showPerchesOverlay = !win.showPerchesOverlay }
                                            }
                                            Flow {
                                                Layout.fillWidth: true; spacing: 4
                                                Repeater {
                                                    model: ["chroma-stack", "quad-frame", "flux-dial", "cyber-hud"]
                                                    delegate: StudioBtn {
                                                        required property string modelData
                                                        btnH: 24; text: modelData
                                                        active: win.simProfile === modelData
                                                        onClicked: win.simProfile = modelData
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SimCard {
                                        implicitHeight: palCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: palCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: "󰏘 " + win.tr("studio_sig_palette", "MATUGEN PALETTE"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                                StudioBtn { btnH: 20; text: win.tr("studio_opt_system", "System"); active: !win.simPaletteOverride; onClicked: { win.simPaletteOverride = false; win.simPaletteHex = ""; win.simAccent = win.accent; win.simBg = "#0e1018" } }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 6
                                                Repeater {
                                                    model: [
                                                        { acc: "#f598d8", bg: "#120c14" },
                                                        { acc: "#38bdf8", bg: "#08121c" },
                                                        { acc: "#4ade80", bg: "#08140e" },
                                                        { acc: "#fbbf24", bg: "#161108" },
                                                        { acc: "#c084fc", bg: "#100a18" },
                                                        { acc: "#fb7185", bg: "#160a0d" }
                                                    ]
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        height: 24; radius: 8
                                                        color: modelData.acc
                                                        border.width: (win.simPaletteOverride && win.simPaletteHex === modelData.acc) ? 2.5 : 1
                                                        border.color: "#ccffffff"
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                win.simPaletteOverride = true
                                                                win.simPaletteHex = modelData.acc
                                                                win.simAccent = modelData.acc
                                                                win.simBg = modelData.bg
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SimCard {
                                        visible: win.aiEnabled
                                        implicitHeight: aiCol.implicitHeight + 16
                                        ColumnLayout {
                                            id: aiCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "󰚩 " + win.tr("studio_sig_ai_state", "AI DAEMON STATE"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 4
                                                Repeater {
                                                    model: ["idle", "thinking", "speaking", "listening"]
                                                    delegate: StudioBtn {
                                                        required property string modelData
                                                        Layout.fillWidth: true; btnH: 24
                                                        text: modelData === "idle" ? "Idle" : (modelData === "thinking" ? "Think" : (modelData === "speaking" ? "Voice" : "Listen"))
                                                        active: win.simAiStatus === modelData
                                                        onClicked: {
                                                            win.simAiStatus = modelData
                                                            win.simAiSeq += 1
                                                            win.traceAiPulse = 1.0
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ВКЛАДКА 2: ЖИВЫЕ НАСТРОЙКИ СЦЕНЫ
                            Flickable {
                                visible: win.rightTab === "cfg"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: cfgCol.implicitHeight

                                ColumnLayout {
                                    id: cfgCol
                                    width: parent.width
                                    spacing: 8

                                    Text {
                                        visible: win.currentSettings.length === 0
                                        text: win.tr("studio_no_manifest_cfg", "No manifest.json settings in this canvas.")
                                        color: win.dim
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                    }

                                    Repeater {
                                        model: win.currentSettings
                                        delegate: Item {
                                            id: scItem
                                            required property var modelData
                                            readonly property bool isSec: modelData.type === "section"
                                            readonly property string lbl: (typeof modelData.label === "object" && modelData.label !== null)
                                                ? (modelData.label[win.langCode] || modelData.label.en || modelData.key || "")
                                                : String(modelData.label || modelData.key || "")
                                            readonly property var curVal: isSec ? null : (win.simCfg && win.simCfg[modelData.key] !== undefined ? win.simCfg[modelData.key] : modelData["default"])
                                            Layout.fillWidth: true
                                            implicitHeight: isSec ? 20 : (scInner.implicitHeight + 16)

                                            RowLayout {
                                                visible: scItem.isSec
                                                anchors.fill: parent
                                                spacing: 6
                                                Text {
                                                    text: scItem.lbl.toUpperCase()
                                                    color: win.dim
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 9
                                                    font.bold: true
                                                }
                                                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.25) }
                                            }

                                            SimCard {
                                                visible: !scItem.isSec
                                                anchors.fill: parent
                                                ColumnLayout {
                                                    id: scInner; anchors.fill: parent; anchors.margins: 8; spacing: 5

                                                    RowLayout {
                                                        visible: scItem.modelData.type === "slider"
                                                        Layout.fillWidth: true
                                                        Text { Layout.fillWidth: true; text: scItem.lbl; elide: Text.ElideRight; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                                        Text { text: String(scItem.curVal); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                                    }
                                                    SimSlider {
                                                        visible: scItem.modelData.type === "slider"
                                                        Layout.fillWidth: true
                                                        lo: Number(scItem.modelData.min || 0)
                                                        hi: Number(scItem.modelData.max || 1)
                                                        step: Number(scItem.modelData.step || 0.1)
                                                        value: Number(scItem.curVal || 0)
                                                        onMoved: v => win.updateSimCfg(scItem.modelData.key, v)
                                                    }

                                                    RowLayout {
                                                        visible: scItem.modelData.type === "toggle"
                                                        Layout.fillWidth: true
                                                        Text { Layout.fillWidth: true; text: scItem.lbl; elide: Text.ElideRight; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                                        StudioBtn {
                                                            btnH: 22
                                                            text: scItem.curVal ? win.tr("studio_opt_on", "ON") : win.tr("studio_opt_off_upper", "OFF")
                                                            active: !!scItem.curVal
                                                            onClicked: win.updateSimCfg(scItem.modelData.key, !scItem.curVal)
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        visible: scItem.modelData.type === "select"
                                                        Layout.fillWidth: true; spacing: 4
                                                        Text { text: scItem.lbl; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                                        Flow {
                                                            Layout.fillWidth: true; spacing: 4
                                                            Repeater {
                                                                model: scItem.modelData.options || []
                                                                delegate: StudioBtn {
                                                                    required property var modelData
                                                                    btnH: 22
                                                                    text: String(modelData.label || modelData.value)
                                                                    active: scItem.curVal === modelData.value
                                                                    onClicked: win.updateSimCfg(scItem.modelData.key, modelData.value)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // НИЖНЯЯ СТРОКА СТАТУСА
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 8; height: 8; radius: 4
                        color: win.statusIsErr ? "#ff4d6d" : "#4ade80"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: win.statusMsg
                        elide: Text.ElideRight
                        color: win.statusIsErr ? "#fda4af" : win.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 10
                    }
                    StudioBtn {
                        btnH: 22
                        text: win.externalWatch ? "● " + win.tr("studio_watch_on", "Watch :w") : "󰆍 Nvim"
                        active: win.externalWatch
                        onClicked: win.externalWatch ? (win.externalWatch = false) : win.launchExternalNvim()
                    }
                    Rectangle { implicitHeight: 22; implicitWidth: sfxLbl.implicitWidth + 14; radius: 6; color: win.sfxMuted ? "#33ff4d6d" : "#18ffffff"; border.width: 1; border.color: win.sfxMuted ? "#ff4d6d" : "#28ffffff"; Text { id: sfxLbl; anchors.centerIn: parent; text: win.sfxMuted ? "󰖁 " + win.tr("studio_sfx_off", "SFX Off") : ("󰕾 " + Math.round(win.sfxVolume * 100) + "%"); color: win.sfxMuted ? "#ffd6df" : "#e6e8f2"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.sfxMuted = !win.sfxMuted } }
                    StudioBtn {
                        btnH: 22
                        text: win.simPaused ? "▶ " + win.tr("studio_btn_resume", "Resume") : ("⏸ " + win.tr("studio_btn_pause", "Pause"))
                        active: win.simPaused
                        onClicked: win.simPaused = !win.simPaused
                    }
                }
            }

            // ВЫПАДАЮЩИЙ СПИСОК ВЫБОРА КАНВАСА
            Rectangle {
                visible: win.pickerOpen
                x: 180; y: 62
                width: 324
                height: Math.min(360, pickerCol.implicitHeight + 16)
                z: 200
                radius: win.cardRadius
                color: "#f40b0e18"
                border.width: 1.5
                border.color: win.accent
                clip: true

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 8
                    contentWidth: width
                    contentHeight: pickerCol.implicitHeight
                    ColumnLayout {
                        id: pickerCol
                        width: parent.width
                        spacing: 4
                        Repeater {
                            model: win.canvases
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 4
                                StudioBtn {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    btnH: 30
                                    text: (modelData.name || modelData.id) + " (" + modelData.id + ")"
                                    active: win.currentCanvasId === modelData.id
                                    onClicked: win.openCanvas(modelData.id)
                                }
                                StudioBtn {
                                    Layout.preferredWidth: 30
                                    btnH: 30
                                    subtle: true
                                    text: "✎"
                                    onClicked: win.openRenameModal(modelData.id, modelData.name || modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // МОДАЛКА ЭКСПОРТА ПАКЕТА В МАСТЕРСКУЮ
        
    HotkeysModal {
        i18n: win.i18n
        i18nRev: win.i18nRev
        cardRadius: win.cardRadius
        ctrlRadius: win.ctrlRadius
        pillRadius: win.pillRadius
        isCyber: win.isCyber
        isFlux: win.isFlux
        isMaterial: win.isMaterial
        isGlass: win.isGlass
        visible: win.hotkeysModalOpen
        accent: win.accent
        accentDim: win.accentDim
        textMain: win.textMain
        dim: win.dim
        borderColor: win.borderColor
        onCloseRequested: win.hotkeysModalOpen = false
    }

    ExportModal {
                id: exportModalRef
        i18n: win.i18n
        i18nRev: win.i18nRev
        cardRadius: win.cardRadius
        ctrlRadius: win.ctrlRadius
        pillRadius: win.pillRadius
        isCyber: win.isCyber
        isFlux: win.isFlux
        isMaterial: win.isMaterial
        isGlass: win.isGlass
                visible: win.exportModalOpen
                z: 260
                sandboxSafe: win.sandboxSafe
                sandboxIssues: win.sandboxIssues
                busy: win.exportBusy
                accent: win.accent
                accentDim: win.accentDim
                dim: win.dim
                textMain: win.textMain
                textOnAccent: win.textOnAccent
                borderColor: win.cardBorderColor
                onCloseRequested: win.exportModalOpen = false
                onExportSubmitted: meta => win.runWorkshopExport(meta)
                onPublishSubmitted: meta => win.runWorkshopPublish(meta)
                onPickRepoRequested: win.pickPublishRepoDir()
                onRepoConfigChanged: cfg => win.savePublishConfig(cfg)
                onOpenFolderRequested: p => win.openExportFolder(p)
                onCopyJsonRequested: entry => win.copyCatalogJson(entry)
                onSubmitGithubRequested: info => win.submitToGithubWorkshop(info)
            }

            // МОДАЛКА «ПЕРЕИМЕНОВАТЬ ПРОЕКТ»
            Rectangle {
                visible: win.renameModalOpen
                anchors.fill: parent
                z: 255
                color: "#8804060c"
                MouseArea { anchors.fill: parent; onClicked: win.renameModalOpen = false }

                Rectangle {
                    anchors.centerIn: parent
                    width: 420
                    height: renameCol.implicitHeight + 28
                    radius: win.cardRadius
                    color: "#f50d101b"
                    border.width: 1.5
                    border.color: win.accent
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: renameCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        readonly property string cleanNewId: renameIdField.text.trim().toLowerCase()
                        readonly property bool idValid: /^[a-z0-9][a-z0-9_-]{1,40}$/.test(cleanNewId)
                        readonly property bool idTaken: win.canvasIdExists(cleanNewId, win.renameTargetId)
                        readonly property bool canSubmit: win.renameTargetId !== "" && idValid && !idTaken

                        Text {
                            text: "✎  " + win.tr("studio_rename_title", "Rename Project") + " · " + win.renameTargetId
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Text {
                            text: win.tr("studio_field_display_title", "Display title:")
                            color: win.dim
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                        }
                        TextField {
                            id: renameTitleField
                            Layout.fillWidth: true
                            placeholderText: "Echo Pool"
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            background: Rectangle { radius: 8; color: "#18ffffff"; border.width: 1; border.color: renameTitleField.activeFocus ? win.accent : win.cardBorderColor }
                            onTextEdited: {
                                if (win.renameAutoId) renameIdField.text = win.slugifyCanvasId(text, win.renameTargetId)
                            }
                            onAccepted: if (renameCol.canSubmit) win.submitRenameProject()
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                Layout.fillWidth: true
                                text: win.tr("studio_field_folder_id", "Folder ID (a-z, 0-9, -, _):")
                                color: win.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                            StudioBtn {
                                btnH: 20
                                text: "⚡ " + win.tr("studio_btn_auto", "Auto")
                                active: win.renameAutoId
                                subtle: !win.renameAutoId
                                onClicked: {
                                    win.renameAutoId = !win.renameAutoId
                                    if (win.renameAutoId) renameIdField.text = win.slugifyCanvasId(renameTitleField.text, win.renameTargetId)
                                }
                            }
                            StudioBtn {
                                btnH: 20
                                text: win.tr("studio_btn_keep_id", "Keep ID")
                                subtle: true
                                onClicked: {
                                    win.renameAutoId = false
                                    renameIdField.text = win.renameTargetId
                                }
                            }
                        }
                        TextField {
                            id: renameIdField
                            Layout.fillWidth: true
                            placeholderText: "echo-pool"
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            background: Rectangle {
                                radius: 8
                                color: "#18ffffff"
                                border.width: 1
                                border.color: (!renameCol.idValid || renameCol.idTaken) ? "#ccff4d6d" : (renameIdField.activeFocus ? win.accent : win.cardBorderColor)
                            }
                            onTextEdited: win.renameAutoId = false
                            onAccepted: if (renameCol.canSubmit) win.submitRenameProject()
                        }
                        Text {
                            visible: !renameCol.idValid || renameCol.idTaken
                            Layout.fillWidth: true
                            text: renameCol.idTaken
                                ? ("⚠ " + win.tr("studio_err_id_taken", "Folder ID \'{id}\' already exists", { id: renameCol.cleanNewId }))
                                : ("⚠ " + win.tr("studio_err_id_invalid", "Use 2–41 chars: a-z, 0-9, -, _ (must start with letter/digit)"))
                            color: "#fda4af"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            StudioBtn { text: win.tr("studio_btn_cancel", "Cancel"); subtle: true; onClicked: win.renameModalOpen = false }
                            StudioBtn {
                                text: win.tr("studio_btn_rename", "Rename")
                                active: true
                                opacity: renameCol.canSubmit ? 1.0 : 0.45
                                onClicked: if (renameCol.canSubmit) win.submitRenameProject()
                            }
                        }
                    }
                }
            }

            // МОДАЛКА «НОВЫЙ КАНВАС»
            Rectangle {
                visible: win.newModalOpen
                anchors.fill: parent
                z: 250
                color: "#8804060c"
                MouseArea { anchors.fill: parent; onClicked: win.newModalOpen = false }

                Rectangle {
                    anchors.centerIn: parent
                    width: 420
                    height: newCol.implicitHeight + 28
                    radius: win.cardRadius
                    color: "#f50d101b"
                    border.width: 1.5
                    border.color: win.accent
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: newCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        readonly property string cleanNewId: newIdField.text.trim().toLowerCase()
                        readonly property bool hasInput: cleanNewId.length > 0 || newTitleField.text.trim().length > 0
                        readonly property bool idValid: /^[a-z0-9][a-z0-9_-]{1,40}$/.test(cleanNewId)
                        readonly property bool idTaken: win.canvasIdExists(cleanNewId, "")
                        readonly property bool canSubmit: idValid && !idTaken

                        function submitNew() {
                            if (!canSubmit) return
                            if (actionProc.running) actionProc.running = false
                            actionProc.kind = "new"
                            actionProc.command = ["python3", win.studioTool, "new-canvas", cleanNewId, newTitleField.text.trim()]
                            actionProc.running = true
                        }

                        Text {
                            text: win.tr("studio_new_title", "+ New CANVAS_API v1.1 Scene")
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Text {
                            text: win.tr("studio_field_display_title", "Display title:")
                            color: win.dim
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                        }
                        TextField {
                            id: newTitleField
                            Layout.fillWidth: true
                            placeholderText: "Echo Pool"
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            background: Rectangle {
                                radius: 8
                                color: "#18ffffff"
                                border.width: 1
                                border.color: newTitleField.activeFocus ? win.accent : win.cardBorderColor
                            }
                            onTextEdited: {
                                if (win.newAutoId) {
                                    newIdField.text = text.trim().length > 0 ? win.slugifyCanvasId(text, "") : ""
                                }
                            }
                            onAccepted: newCol.submitNew()
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                Layout.fillWidth: true
                                text: win.tr("studio_field_folder_id", "Folder ID (a-z, 0-9, -, _):")
                                color: win.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                            StudioBtn {
                                btnH: 20
                                text: "⚡ " + win.tr("studio_btn_auto", "Auto")
                                active: win.newAutoId
                                subtle: !win.newAutoId
                                onClicked: {
                                    win.newAutoId = !win.newAutoId
                                    if (win.newAutoId && newTitleField.text.trim().length > 0) {
                                        newIdField.text = win.slugifyCanvasId(newTitleField.text, "")
                                    }
                                }
                            }
                        }
                        TextField {
                            id: newIdField
                            Layout.fillWidth: true
                            placeholderText: "echo-pool"
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            background: Rectangle {
                                radius: 8
                                color: "#18ffffff"
                                border.width: 1
                                border.color: (newCol.hasInput && (!newCol.idValid || newCol.idTaken))
                                    ? "#ccff4d6d"
                                    : (newIdField.activeFocus ? win.accent : win.cardBorderColor)
                            }
                            onTextEdited: win.newAutoId = false
                            onAccepted: newCol.submitNew()
                        }
                        Text {
                            visible: newCol.hasInput && (!newCol.idValid || newCol.idTaken)
                            Layout.fillWidth: true
                            text: newCol.idTaken
                                ? ("⚠ " + win.tr("studio_err_id_taken", "Folder ID '{id}' already exists", { id: newCol.cleanNewId }))
                                : ("⚠ " + win.tr("studio_err_id_invalid", "Use 2–41 chars: a-z, 0-9, -, _ (must start with letter/digit)"))
                            color: "#fda4af"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            StudioBtn {
                                text: win.tr("studio_btn_cancel", "Cancel")
                                subtle: true
                                onClicked: win.newModalOpen = false
                            }
                            StudioBtn {
                                text: win.tr("studio_btn_create", "Create")
                                active: true
                                opacity: newCol.canSubmit ? 1.0 : 0.45
                                onClicked: newCol.submitNew()
                            }
                        }
                    }
                }
            }
        }
    }
}
