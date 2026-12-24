import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.core

PanelWindow {
    id: canvasWin

    readonly property bool isActive: AppState.activeCanvasPath !== ""
    readonly property bool isPaused: AppState.powerProfile === "power-saver" || AppState.inFullscreen
    property bool isOnBattery: false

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

    visible: isActive
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "qs-canvas-wp"
    color: "transparent"

    onIsPausedChanged: {
        if (!isPaused && isActive && !batCheckProc.running) batCheckProc.running = true
    }

    Process {
        id: batCheckProc
        command: ["sh", "-c", "grep -q '^Discharging' /sys/class/power_supply/BAT*/status 2>/dev/null && echo 1 || echo 0"]
        running: canvasWin.isActive && !canvasWin.isPaused
        stdout: SplitParser {
            onRead: line => {
                const v = line.trim()
                if (v === "1" || v === "0") canvasWin.isOnBattery = (v === "1")
            }
        }
    }

    Timer {
        interval: 10000
        repeat: true
        running: canvasWin.isActive && !canvasWin.isPaused
        onTriggered: {
            if (!batCheckProc.running) batCheckProc.running = true
        }
    }

    HoverHandler { id: bgHover }

    property string loadedPath: ""
    property string pendingPath: AppState.activeCanvasPath

    onPendingPathChanged: {
        if (!pendingPath) {
            sceneSwitchDebounce.stop()
            loadedPath = ""
        } else if (!loadedPath) {
            loadedPath = pendingPath
        } else {
            sceneSwitchDebounce.restart()
        }
    }

    Timer {
        id: sceneSwitchDebounce
        interval: 150
        onTriggered: canvasWin.loadedPath = canvasWin.pendingPath
    }

    property var sceneItem: null
    property var sceneCaps: ({})

    function syncSceneCaps() {
        if (sceneLoader.status === Loader.Ready && sceneLoader.item) {
            const it = sceneLoader.item
            if (sceneItem === it) return
            const props = [
                "bars", "accent", "bg", "cursorX", "cursorY", "cursorActive",
                "paused", "onBattery", "powerProfile", "cfg", "winRects",
                "ambiTop", "ambiBottom", "ambiLeft", "ambiRight", "ambiActive", "frameInsets", "worldX", "worldY"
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

    Loader {
        id: sceneLoader
        anchors.fill: parent
        active: canvasWin.loadedPath !== ""
        source: canvasWin.loadedPath !== "" ? ("file://" + canvasWin.loadedPath) : ""
        onStatusChanged: canvasWin.syncSceneCaps()
        onItemChanged: canvasWin.syncSceneCaps()
    }

    Binding { target: canvasWin.sceneCaps.bars         ? canvasWin.sceneItem : null; property: "bars";         value: AppState.cavaBars }
    Binding { target: canvasWin.sceneCaps.accent       ? canvasWin.sceneItem : null; property: "accent";       value: AppState.accent }
    Binding { target: canvasWin.sceneCaps.bg           ? canvasWin.sceneItem : null; property: "bg";           value: AppState.bg }
    Binding { target: canvasWin.sceneCaps.cursorX      ? canvasWin.sceneItem : null; property: "cursorX";      value: bgHover.point.position.x }
    Binding { target: canvasWin.sceneCaps.cursorY      ? canvasWin.sceneItem : null; property: "cursorY";      value: bgHover.point.position.y }
    Binding { target: canvasWin.sceneCaps.cursorActive ? canvasWin.sceneItem : null; property: "cursorActive"; value: bgHover.hovered }
    Binding { target: canvasWin.sceneCaps.paused       ? canvasWin.sceneItem : null; property: "paused";       value: canvasWin.isPaused }
    Binding { target: canvasWin.sceneCaps.onBattery    ? canvasWin.sceneItem : null; property: "onBattery";    value: canvasWin.isOnBattery }
Binding { target: canvasWin.sceneCaps.powerProfile ? canvasWin.sceneItem : null; property: "powerProfile"; value: AppState.powerProfile }
    Binding { target: canvasWin.sceneCaps.cfg          ? canvasWin.sceneItem : null; property: "cfg";          value: AppState.activeCanvasCfg || ({}) }

    Binding { target: canvasWin.sceneCaps.winRects     ? canvasWin.sceneItem : null; property: "winRects";     value: AppState.winRects }
    Binding { target: canvasWin.sceneCaps.ambiTop      ? canvasWin.sceneItem : null; property: "ambiTop";      value: AppState.ambiTop }
    Binding { target: canvasWin.sceneCaps.ambiBottom   ? canvasWin.sceneItem : null; property: "ambiBottom";   value: AppState.ambiBottom }
    Binding { target: canvasWin.sceneCaps.ambiLeft     ? canvasWin.sceneItem : null; property: "ambiLeft";     value: AppState.ambiLeft }
    Binding { target: canvasWin.sceneCaps.ambiRight    ? canvasWin.sceneItem : null; property: "ambiRight";    value: AppState.ambiRight }
    Binding { target: canvasWin.sceneCaps.ambiActive   ? canvasWin.sceneItem : null; property: "ambiActive";   value: AppState.ambiActive }
    Binding { target: canvasWin.sceneCaps.frameInsets  ? canvasWin.sceneItem : null; property: "frameInsets";  value: canvasWin.insetsObj }
    Binding { target: canvasWin.sceneCaps.worldX       ? canvasWin.sceneItem : null; property: "worldX";       value: AppState.worldX }
    Binding { target: canvasWin.sceneCaps.worldY       ? canvasWin.sceneItem : null; property: "worldY";       value: AppState.worldY }
}
