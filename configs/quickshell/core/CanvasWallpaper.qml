import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.core

Scope {
    id: canvasRoot

    readonly property bool isActive: AppState.activeCanvasPath !== ""
    readonly property bool isPaused: AppState.powerProfile === "power-saver" || AppState.inFullscreen
    property bool isOnBattery: false

    readonly property string inputMode: {
        const c = AppState.activeCanvasCfg
        const m = (c && c.inputMode !== undefined) ? String(c.inputMode) : ""
        return (m === "off" || m === "hover" || m === "clicks") ? m : "clicks"
    }
    readonly property bool allowHover: inputMode === "hover" || inputMode === "clicks"
    readonly property bool allowClicks: inputMode === "clicks"
    property real lastClickX: 0
    property real lastClickY: 0
    property int lastClickButton: 0
    property int lastClickSeq: 0

    readonly property var insetsObj: AppState.profileName === "cyber-hud"
        ? ({
            l: AppState.drawerSide === "left"  ? (AppState.barH + (AppState.drawerOpen ? AppState.drawerW : 0) + 4) : 4,
            r: AppState.drawerSide === "right" ? (AppState.barH + (AppState.drawerOpen ? AppState.drawerW : 0) + 4) : 4,
            t: AppState.barPos === "top"       ? (AppState.barH + 4) : 4,
            b: AppState.barPos === "bottom"    ? (AppState.barH + 4) : 4
        })
        : (AppState.profileName === "flux-dial"
            ? ({ l: 32, r: 32, t: 32, b: 32 })
            : ({ l: AppState.frameT + 4, t: AppState.frameT + 4, r: AppState.frameT + 4, b: AppState.frameT + 4 }))

    onIsPausedChanged: {
        if (!isPaused && isActive && !batCheckProc.running) batCheckProc.running = true
    }

    Process {
        id: batCheckProc
        command: ["sh", "-c", "grep -q '^Discharging' /sys/class/power_supply/BAT*/status 2>/dev/null && echo 1 || echo 0"]
        running: canvasRoot.isActive && !canvasRoot.isPaused
        stdout: SplitParser {
            onRead: line => {
                const v = line.trim()
                if (v === "1" || v === "0") canvasRoot.isOnBattery = (v === "1")
            }
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: canvasRoot.isActive && !canvasRoot.isPaused
        onTriggered: {
            if (!batCheckProc.running) batCheckProc.running = true
        }
    }

    property string loadedPath: ""
    property string pendingPath: AppState.activeCanvasPath
    property int reloadRev: 0
    property string _lastRevKey: ""
    property bool _revInitialized: false

    readonly property string currentCid: {
        if ("activeCanvas" in AppState && AppState.activeCanvas) return String(AppState.activeCanvas)
        if ("activeCanvasId" in AppState && AppState.activeCanvasId) return String(AppState.activeCanvasId)
        const p = String(loadedPath || pendingPath || "")
        const m1 = p.match(new RegExp("/([^/]+)/main\\.qml$"))
        if (m1) return m1[1]
        const m2 = p.match(new RegExp("/([^/]+)\\.qml$"))
        return m2 ? m2[1] : ""
    }

    function applyRevJson(raw) {
        const s = String(raw || "").trim()
        if (!s || s === "{}") {
            _revInitialized = true
            return
        }
        try {
            const d = JSON.parse(s)
            if (d && d.id && d.rev !== undefined) {
                const key = String(d.id) + ":" + String(d.rev)
                if (!_revInitialized) {
                    _lastRevKey = key
                    _revInitialized = true
                    return
                }
                if (key !== _lastRevKey) {
                    _lastRevKey = key
                    sceneItem = null
                    sceneCaps = ({})
                    reloadRev += 1
                }
            }
        } catch (e) {}
    }

    Component.onCompleted: {
        AppState.sh("[ -f /tmp/sonara_canvas_rev ] || printf '{}' > /tmp/sonara_canvas_rev")
        revReloadDebounce.restart()
    }

    Timer {
        id: revReloadDebounce
        interval: 80
        repeat: false
        onTriggered: revWatcher.reload()
    }

    Timer {
        id: revPollGuard
        interval: 1200
        repeat: true
        running: canvasRoot.isActive
        onTriggered: revWatcher.reload()
    }

    FileView {
        id: revWatcher
        path: "/tmp/sonara_canvas_rev"
        watchChanges: true
        onFileChanged: revReloadDebounce.restart()
        onLoaded: canvasRoot.applyRevJson(text())
    }

    function setLoadedPath(nextPath) {
        if (loadedPath === nextPath) return
        sceneItem = null
        sceneCaps = ({})
        loadedPath = nextPath
    }

    onPendingPathChanged: {
        if (!pendingPath) {
            sceneSwitchDebounce.stop()
            setLoadedPath("")
        } else if (!loadedPath) {
            setLoadedPath(pendingPath)
        } else {
            sceneSwitchDebounce.restart()
        }
    }

    Timer {
        id: sceneSwitchDebounce
        interval: 150
        onTriggered: canvasRoot.setLoadedPath(canvasRoot.pendingPath)
    }

    property var sceneItem: null
    property var sceneCaps: ({})

    readonly property bool hasForeground: isActive
        && sceneItem !== null
        && !!sceneCaps.foregroundOverlay
        && sceneItem.foregroundOverlay !== null
        && sceneItem.foregroundOverlay !== undefined

    readonly property rect fgHitRect: (hasForeground && sceneCaps.foregroundHitRect && sceneItem.foregroundHitRect)
        ? sceneItem.foregroundHitRect
        : Qt.rect(0, 0, 0, 0)

    function syncSceneCaps() {
        if (sceneLoader.status === Loader.Ready && sceneLoader.item) {
            const it = sceneLoader.item
            if (sceneItem === it) return
            const props = [
                "bars", "accent", "bg", "cursorX", "cursorY", "cursorActive",
                "paused", "onBattery", "powerProfile", "cfg", "winRects",
                "ambiTop", "ambiBottom", "ambiLeft", "ambiRight", "ambiActive",
                "frameInsets", "worldX", "worldY",
                "perches", "profileName", "activeWin", "inFullscreen", "aiState", "aiEnabled",
                "clickX", "clickY", "clickButton", "clickSeq", "inputMode",
                "foregroundOverlay", "foregroundHitRect"
            ]
            const caps = {}
            for (let i = 0; i < props.length; i++) {
                caps[props[i]] = (props[i] in it)
            }
            sceneItem = null
            sceneCaps = caps
            sceneItem = it
        } else {
            sceneItem = null
            sceneCaps = ({})
        }
    }

    PanelWindow {
        id: bgWin
        visible: canvasRoot.isActive
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "qs-canvas-wp"
        color: "transparent"

        mask: Region { item: bgHitItem }

        Item {
            id: bgHitItem
            x: 0; y: 0
            width: canvasRoot.allowHover ? bgWin.width : 0
            height: canvasRoot.allowHover ? bgWin.height : 0
        }

        HoverHandler {
            id: bgHover
            enabled: canvasRoot.allowHover
        }

        MouseArea {
            id: bgClickCatcher
            anchors.fill: parent
            z: 999
            enabled: canvasRoot.allowClicks
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            propagateComposedEvents: true
            onPressed: mouse => {
                canvasRoot.lastClickX = mouse.x
                canvasRoot.lastClickY = mouse.y
                canvasRoot.lastClickButton = (mouse.button === Qt.RightButton) ? 2 : (mouse.button === Qt.MiddleButton ? 3 : 1)
                canvasRoot.lastClickSeq += 1
                mouse.accepted = false
            }
        }

        Loader {
            id: sceneLoader
            anchors.fill: parent
            active: canvasRoot.loadedPath !== ""
            source: canvasRoot.loadedPath !== "" ? ("file://" + canvasRoot.loadedPath + "?v=" + canvasRoot.reloadRev) : ""
            onStatusChanged: canvasRoot.syncSceneCaps()
            onItemChanged: canvasRoot.syncSceneCaps()
        }
    }

    PanelWindow {
        id: fgWin
        visible: canvasRoot.hasForeground && !AppState.inFullscreen
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "qs-canvas-fg"
        color: "transparent"

        mask: Region { item: fgHitItem }

        Item {
            id: fgHitItem
            x: canvasRoot.allowHover ? canvasRoot.fgHitRect.x : 0
            y: canvasRoot.allowHover ? canvasRoot.fgHitRect.y : 0
            width: canvasRoot.allowHover ? Math.max(0, canvasRoot.fgHitRect.width) : 0
            height: canvasRoot.allowHover ? Math.max(0, canvasRoot.fgHitRect.height) : 0
        }

        Loader {
            id: fgLoader
            anchors.fill: parent
            active: fgWin.visible
            sourceComponent: active ? canvasRoot.sceneItem.foregroundOverlay : null
        }
    }

    Binding { target: canvasRoot.sceneCaps.bars         ? canvasRoot.sceneItem : null; property: "bars";         value: AppState.cavaBars }
    Binding { target: canvasRoot.sceneCaps.accent       ? canvasRoot.sceneItem : null; property: "accent";       value: AppState.accent }
    Binding { target: canvasRoot.sceneCaps.bg           ? canvasRoot.sceneItem : null; property: "bg";           value: AppState.bg }
    Binding { target: canvasRoot.sceneCaps.cursorX      ? canvasRoot.sceneItem : null; property: "cursorX";      value: bgHover.point.position.x }
    Binding { target: canvasRoot.sceneCaps.cursorY      ? canvasRoot.sceneItem : null; property: "cursorY";      value: bgHover.point.position.y }
    Binding { target: canvasRoot.sceneCaps.cursorActive ? canvasRoot.sceneItem : null; property: "cursorActive"; value: canvasRoot.allowHover && bgHover.hovered }
    Binding { target: canvasRoot.sceneCaps.paused       ? canvasRoot.sceneItem : null; property: "paused";       value: canvasRoot.isPaused }
    Binding { target: canvasRoot.sceneCaps.onBattery    ? canvasRoot.sceneItem : null; property: "onBattery";    value: canvasRoot.isOnBattery }
    Binding { target: canvasRoot.sceneCaps.powerProfile ? canvasRoot.sceneItem : null; property: "powerProfile"; value: AppState.powerProfile }
    Binding { target: canvasRoot.sceneCaps.cfg          ? canvasRoot.sceneItem : null; property: "cfg";          value: AppState.activeCanvasCfg || ({}) }
    Binding { target: canvasRoot.sceneCaps.winRects     ? canvasRoot.sceneItem : null; property: "winRects";     value: AppState.winRects }
    Binding { target: canvasRoot.sceneCaps.ambiTop      ? canvasRoot.sceneItem : null; property: "ambiTop";      value: AppState.ambiTop }
    Binding { target: canvasRoot.sceneCaps.ambiBottom   ? canvasRoot.sceneItem : null; property: "ambiBottom";   value: AppState.ambiBottom }
    Binding { target: canvasRoot.sceneCaps.ambiLeft     ? canvasRoot.sceneItem : null; property: "ambiLeft";     value: AppState.ambiLeft }
    Binding { target: canvasRoot.sceneCaps.ambiRight    ? canvasRoot.sceneItem : null; property: "ambiRight";    value: AppState.ambiRight }
    Binding { target: canvasRoot.sceneCaps.ambiActive   ? canvasRoot.sceneItem : null; property: "ambiActive";   value: AppState.ambiActive }
    Binding { target: canvasRoot.sceneCaps.frameInsets  ? canvasRoot.sceneItem : null; property: "frameInsets";  value: canvasRoot.insetsObj }
    Binding { target: canvasRoot.sceneCaps.worldX       ? canvasRoot.sceneItem : null; property: "worldX";       value: AppState.worldX }
    Binding { target: canvasRoot.sceneCaps.worldY       ? canvasRoot.sceneItem : null; property: "worldY";       value: AppState.worldY }
    Binding { target: canvasRoot.sceneCaps.perches      ? canvasRoot.sceneItem : null; property: "perches";      value: AppState.shellPerches }
    Binding { target: canvasRoot.sceneCaps.profileName  ? canvasRoot.sceneItem : null; property: "profileName";  value: AppState.profileName }
    Binding { target: canvasRoot.sceneCaps.activeWin    ? canvasRoot.sceneItem : null; property: "activeWin";    value: AppState.activeWin }
    Binding { target: canvasRoot.sceneCaps.inFullscreen ? canvasRoot.sceneItem : null; property: "inFullscreen"; value: AppState.inFullscreen }
    Binding { target: canvasRoot.sceneCaps.aiState      ? canvasRoot.sceneItem : null; property: "aiState";      value: AppState.nitraState }
    Binding { target: canvasRoot.sceneCaps.aiEnabled    ? canvasRoot.sceneItem : null; property: "aiEnabled";    value: AppState.aiEnabled }
    Binding { target: canvasRoot.sceneCaps.clickX       ? canvasRoot.sceneItem : null; property: "clickX";       value: canvasRoot.lastClickX }
    Binding { target: canvasRoot.sceneCaps.clickY       ? canvasRoot.sceneItem : null; property: "clickY";       value: canvasRoot.lastClickY }
    Binding { target: canvasRoot.sceneCaps.clickButton  ? canvasRoot.sceneItem : null; property: "clickButton";  value: canvasRoot.lastClickButton }
    Binding { target: canvasRoot.sceneCaps.clickSeq     ? canvasRoot.sceneItem : null; property: "clickSeq";     value: canvasRoot.lastClickSeq }
    Binding { target: canvasRoot.sceneCaps.inputMode    ? canvasRoot.sceneItem : null; property: "inputMode";    value: canvasRoot.inputMode }

    // Воспроизведение безопасных SFX из папки assets/ активного канваса (уважает паузу и фуллскрин)
    Connections {
        target: canvasRoot.sceneItem
        ignoreUnknownSignals: true
        function onSoundSeqChanged() {
            if (canvasRoot.isPaused || AppState.inFullscreen || !canvasRoot.sceneItem || !canvasRoot.sceneItem.soundFile) return
            const cid = canvasRoot.currentCid
            if (!cid) return
            const vol = Math.max(0.0, Math.min(1.0, Number(canvasRoot.sceneItem.soundVol !== undefined ? canvasRoot.sceneItem.soundVol : 0.75)))
            AppState.sh("python3 ~/.config/hypr/scripts/studio_tool.py sound-play " + JSON.stringify(cid) + " " + JSON.stringify(String(canvasRoot.sceneItem.soundFile)) + " " + vol.toFixed(3))
        }
    }

}
