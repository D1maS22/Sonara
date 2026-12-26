import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.core

Scope {
    id: root

    readonly property bool isNeon: AppState.profileName === "cyber-hud" || AppState.hudStyle === "neon"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isChroma: AppState.profileName === "chroma-stack" || AppState.hudStyle === "chroma-stack"
    readonly property bool isQuad: !isNeon && !isFlux && !isChroma

    readonly property bool isInteractiveMode: AppState.submapMode === "sys_power"
        || AppState.submapMode === "themes"

    readonly property bool interactiveActive: isInteractiveMode && AppState.submapMapped && AppState.submapVisible

    property int selectedIndex: 0
    property var themeItems: []
    property string profilesBuf: ""

    function clamp01(v) { return Math.max(0.0, Math.min(1.0, v)) }
    function mixOpaque(c1, c2, t) {
        const k = clamp01(t)
        return Qt.rgba(clamp01(c1.r + (c2.r - c1.r) * k), clamp01(c1.g + (c2.g - c1.g) * k), clamp01(c1.b + (c2.b - c1.b) * k), 1.0)
    }
    function scaleOpaque(c, f) {
        return Qt.rgba(clamp01(c.r * f), clamp01(c.g * f), clamp01(c.b * f), 1.0)
    }

    readonly property color rawBase: Qt.rgba(AppState.themeBg.r, AppState.themeBg.g, AppState.themeBg.b, 1.0)
    readonly property color accA: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 1.0)
    readonly property color m3Deep: mixOpaque(scaleOpaque(rawBase, 0.66), accA, 0.11)
    readonly property color m3Tonal: mixOpaque(rawBase, accA, 0.25)
    readonly property color m3OnAcc: ((0.299 * accA.r + 0.587 * accA.g + 0.114 * accA.b) > 0.54)
        ? Qt.rgba(0.06, 0.07, 0.11, 1.0) : Qt.rgba(0.98, 0.98, 1.00, 1.0)

    readonly property color hudBg: isNeon
        ? AppState.bg
        : (isChroma
            ? m3Deep
            : (isFlux
                ? Qt.rgba(0.032, 0.038, 0.068, 0.91)
                : AppState.glassTint(0.74)))

    readonly property real hudBorderW: isChroma ? 0 : (isNeon ? AppState.bd : (isFlux ? 2.0 : 1.0))
    readonly property color hudBorderCol: isNeon
        ? AppState.accent
        : (isFlux ? Qt.rgba(accA.r, accA.g, accA.b, 0.78) : "#48ffffff")

    readonly property color tileFill: isChroma
        ? m3Tonal
        : (isNeon
            ? "#0affffff"
            : (isFlux
                ? Qt.rgba(0.075, 0.088, 0.145, 0.84)
                : "#16ffffff"))

    readonly property color tileHoverFill: isChroma
        ? mixOpaque(m3Tonal, accA, 0.22)
        : (isFlux
            ? Qt.rgba(accA.r, accA.g, accA.b, 0.22)
            : Qt.rgba(accA.r, accA.g, accA.b, isNeon ? 0.18 : 0.20))

    readonly property int tileRad: isChroma ? 14 : (isFlux ? 18 : 10)

    function fallbackThemes() {
        const cur = AppState.profileName || "quad-frame"
        const names = ["chroma-stack", "cyber-hud", "flux-dial", "quad-frame"]
        return names.map(n => ({ name: n, active: n === cur, thumb: "" }))
    }

    function themeGlyph(name) {
        if (name === "chroma-stack") return "󰕮"
        if (name === "quad-frame") return "󰖲"
        if (name === "flux-dial") return "󰑓"
        if (name === "cyber-hud") return "󰞷"
        return "󰏘"
    }

    function themeDesc(name) {
        if (name === "chroma-stack") return AppState.tr("profile_desc_chroma", "Material 3 Expressive · opaque decks")
        if (name === "quad-frame") return AppState.tr("profile_desc_quad", "Liquid glass · 4 corner hubs")
        if (name === "flux-dial") return AppState.tr("profile_desc_flux", "Radial gear · wave core")
        if (name === "cyber-hud") return AppState.tr("profile_desc_cyber", "Neon bar & side drawer")
        return AppState.tr("profile_desc_custom", "Custom Sonara profile")
    }

    function activeItems() {
        if (AppState.submapMode === "sys_power") return AppState.powerItems || []
        if (AppState.submapMode === "themes") return root.themeItems.length > 0 ? root.themeItems : fallbackThemes()
        return []
    }

    function resetSelectionForMode() {
        const items = activeItems()
        if (AppState.submapMode === "themes") {
            for (let i = 0; i < items.length; i++) {
                if (items[i].name === AppState.profileName || items[i].active) {
                    selectedIndex = i
                    return
                }
            }
        }
        selectedIndex = 0
    }

    function refreshThemes() {
        if (profilesProc.running) return
        root.profilesBuf = ""
        profilesProc.running = true
    }

    function normalizeCharKey(event) {
        if (event.key === Qt.Key_Space) return "Space"
        if (event.key === Qt.Key_Backspace) return "Backspace"
        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            return String(event.key - Qt.Key_0)
        }
        if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z) {
            return String.fromCharCode(event.key)
        }
        const raw = (event.text || "").toLowerCase()
        if (!raw) return ""
        const map = {
            "ф": "A", "и": "B", "с": "C", "в": "D", "у": "E", "а": "F", "п": "G",
            "р": "H", "ш": "I", "о": "J", "л": "K", "д": "L", "ь": "M", "т": "N",
            "щ": "O", "з": "P", "й": "Q", "к": "R", "ы": "S", "і": "S", "е": "T",
            "г": "U", "м": "V", "ц": "W", "ч": "X", "н": "Y", "я": "Z"
        }
        if (map[raw]) return map[raw]
        return raw.toUpperCase()
    }

    function moveLinear(delta) {
        const n = activeItems().length
        if (n <= 0) return
        let next = (selectedIndex + delta) % n
        if (next < 0) next += n
        selectedIndex = next
    }

    function moveVertical(dir) {
        const mode = AppState.submapMode
        const n = activeItems().length
        if (n <= 0) return

        if (mode === "sys_power") {
            moveLinear(dir)
            return
        }
        if (mode === "themes") {
            const cols = n >= 4 ? 2 : 1
            moveLinear(dir * cols)
        }
    }

    function moveHorizontal(dir) {
        const mode = AppState.submapMode
        const n = activeItems().length
        if (n <= 0) return
        moveLinear(dir)
    }

    function powerCmdForKey(k) {
        if (k === "D") return "systemctl poweroff"
        if (k === "S") return "systemctl suspend"
        if (k === "R") return "systemctl reboot"
        if (k === "L") return "$HOME/.config/hypr/scripts/sonara-lock-info lock"
        return ""
    }


    function emitHud(kind, a, b) {
        const seq = Date.now()
        Quickshell.execDetached([
            "sh", "-c",
            "printf '%s|%s|%s|%s\\n' \"$1\" \"$2\" \"$3\" \"$4\" > /tmp/qs_hud",
            "_", String(seq), String(kind), String(a || ""), String(b || "")
        ])
    }

    function cancelOverlay() {
        if (typeof AppState.closeSubmap === "function") {
            AppState.closeSubmap()
        } else {
            emitHud("submap_exit", AppState.submapMode, "")
        }
    }

    function flashPick(mode, key, label) {
        if (typeof AppState.pickSubmapKey === "function") {
            AppState.pickSubmapKey(mode, key, label, false)
        } else {
            emitHud("submap_pick", mode, key + ":" + label)
        }
    }

    function activateIndex(idx) {
        const mode = AppState.submapMode
        const items = activeItems()
        if (idx < 0 || idx >= items.length) return
        const item = items[idx]

        if (mode === "sys_power") {
            const cmd = powerCmdForKey(item.key)
            flashPick("sys_power", item.key, item.label)
            if (cmd) {
                Quickshell.execDetached(["bash", "-c", "sleep 0.24; " + cmd])
            }
            return
        }


        if (mode === "themes") {
            const name = item.name || ""
            const keyStr = idx < 9 ? String(idx + 1) : name
            flashPick("themes", keyStr, name)
            if (name && name !== AppState.profileName) {
                Quickshell.execDetached([
                    "bash", "-c",
                    'sleep 0.16; '
                    + 'if command -v sonaractl >/dev/null 2>&1; then exec sonaractl theme "$1"; '
                    + 'elif [ -x "$HOME/.local/bin/sonara-theme" ]; then exec "$HOME/.local/bin/sonara-theme" "$1"; '
                    + 'elif [ -x "$HOME/.config/hypr/scripts/sonaractl" ]; then exec "$HOME/.config/hypr/scripts/sonaractl" theme "$1"; '
                    + 'else exec python3 "$HOME/.config/hypr/scripts/settings_tool.py" profile-apply "$1"; fi',
                    "_", name
                ])
            }
        }
    }

    function handleKey(event) {
        if (!root.interactiveActive) return
        if (event.key === Qt.Key_Escape) {
            cancelOverlay()
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            activateIndex(selectedIndex)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Tab) {
            moveLinear(1)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Backtab) {
            moveLinear(-1)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Right) {
            moveHorizontal(1)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Left) {
            moveHorizontal(-1)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Down) {
            moveVertical(1)
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Up) {
            moveVertical(-1)
            event.accepted = true
            return
        }

        const mode = AppState.submapMode
        const k = normalizeCharKey(event)
        if (!k) return

        // Space активирует выбранный пункт
        if (k === "Space") {
            activateIndex(selectedIndex)
            event.accepted = true
            return
        }

        if (mode === "themes") {
            const num = parseInt(k, 10)
            if (!isNaN(num) && num >= 1 && num <= 9) {
                const idx = num - 1
                if (idx < activeItems().length) {
                    selectedIndex = idx
                    activateIndex(idx)
                    event.accepted = true
                }
            }
            return
        }

        let targetKey = k
        const items = activeItems()
        for (let i = 0; i < items.length; i++) {
            if (String(items[i].key).toUpperCase() === targetKey.toUpperCase()) {
                selectedIndex = i
                activateIndex(i)
                event.accepted = true
                return
            }
        }
    }

    Process {
        id: profilesProc
        command: ["python3", (Quickshell.env("HOME") || "") + "/.config/hypr/scripts/settings_tool.py", "profiles-list"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => { root.profilesBuf += data }
        }
        onExited: (code) => {
            if (code !== 0) return
            try {
                const parsed = JSON.parse(root.profilesBuf.trim())
                if (parsed && Array.isArray(parsed.items) && parsed.items.length > 0) {
                    root.themeItems = parsed.items
                    if (AppState.submapMode === "themes" && AppState.submapVisible) {
                        root.resetSelectionForMode()
                    }
                }
            } catch (e) {}
        }
    }

    Component.onCompleted: {
        root.themeItems = fallbackThemes()
        refreshThemes()
    }

    Connections {
        target: AppState
        function onSubmapVisibleChanged() {
            if (AppState.submapVisible) {
                if (AppState.submapMode === "themes") root.refreshThemes()
                root.resetSelectionForMode()
                if (root.isInteractiveMode) keyTrap.forceActiveFocus()
            }
        }
        function onSubmapModeChanged() {
            if (AppState.submapVisible) {
                if (AppState.submapMode === "themes") root.refreshThemes()
                root.resetSelectionForMode()
                if (root.isInteractiveMode) keyTrap.forceActiveFocus()
            }
        }
    }

    Region { id: emptyMask }

    // 1. Центральное окно субмапов и интерактивного выбора
    PanelWindow {
        id: submapWin
        visible: AppState.submapMapped
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: root.isNeon ? "qs-hud-submap" : (root.isChroma ? "qs-chroma-submap" : "qs-quad-hud-submap")
        WlrLayershell.keyboardFocus: root.interactiveActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "transparent"
        mask: root.interactiveActive ? null : emptyMask

        MouseArea {
            anchors.fill: parent
            enabled: root.interactiveActive
            onClicked: root.cancelOverlay()
        }

        Item {
            id: keyTrap
            anchors.fill: parent
            focus: root.interactiveActive
            Keys.onPressed: event => root.handleKey(event)
        }

        Rectangle {
            id: submapCard
            anchors.centerIn: parent
            width: cardCol.implicitWidth + (root.isFlux ? 44 : 34)
            height: cardCol.implicitHeight + (root.isFlux ? 36 : 30)
            radius: root.isChroma ? 22 : (root.isFlux ? 36 : (root.isNeon ? 10 : 12))
            color: root.hudBg
            border.width: root.hudBorderW
            border.color: root.hudBorderCol
            opacity: AppState.submapVisible ? 1.0 : 0.0
            scale: AppState.submapVisible ? 1.0 : 0.96
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            // Внешнее орбитальное кольцо-ореол для flux-dial
            Rectangle {
                visible: root.isFlux
                anchors.fill: parent
                anchors.margins: -6
                radius: parent.radius + 6
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.30)
            }

            // Верхний тонкий стеклянный блик для quad-frame
            Rectangle {
                visible: root.isQuad
                anchors.top: parent.top
                anchors.topMargin: 1
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 28
                height: 1
                color: "#36ffffff"
            }

            // 4 угловых кронштейна для quad-frame (отсылка к CornerHubs)
            Item {
                visible: root.isQuad
                anchors.fill: parent
                readonly property color cCol: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.85)

                Rectangle { x: 0; y: 0; width: 14; height: 2; radius: 1; color: parent.cCol }
                Rectangle { x: 0; y: 0; width: 2; height: 14; radius: 1; color: parent.cCol }

                Rectangle { anchors.right: parent.right; y: 0; width: 14; height: 2; radius: 1; color: parent.cCol }
                Rectangle { anchors.right: parent.right; y: 0; width: 2; height: 14; radius: 1; color: parent.cCol }

                Rectangle { x: 0; anchors.bottom: parent.bottom; width: 14; height: 2; radius: 1; color: parent.cCol }
                Rectangle { x: 0; anchors.bottom: parent.bottom; width: 2; height: 14; radius: 1; color: parent.cCol }

                Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 14; height: 2; radius: 1; color: parent.cCol }
                Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; width: 2; height: 14; radius: 1; color: parent.cCol }
            }

            MouseArea { anchors.fill: parent; enabled: root.interactiveActive }

            Column {
                id: cardCol
                anchors.centerIn: parent
                spacing: root.isFlux ? 12 : 8

                readonly property int themeCols: root.activeItems().length >= 4 ? 2 : 1
                readonly property int bodyW: AppState.submapMode === "themes"
                    ? (themeCols === 2 ? (root.isFlux ? 668 : 648) : 344)
                    : (AppState.submapMode === "sys_power"
                        ? 520
                        : 488)

                readonly property string headerTitle: AppState.submapMode === "sys_power"
                    ? ((root.isNeon ? "\uf011  " : "󰐥  ") + AppState.tr("power_system", "System power").toUpperCase())
                    : (AppState.submapMode === "themes"
                        ? ((root.isNeon ? "\uf53f  " : "󰏘  ") + AppState.tr("theme_picker_title", "Switch Profile").toUpperCase())
                        : ((root.isNeon ? "\uf130  " : "󰚩  ") + AppState.tr("nitra_voice_title", "Nitra Voice").toUpperCase()))

                // Заголовок: у flux-dial — орбитальная центрированная пилюля с боковыми лучами
                Item {
                    width: cardCol.bodyW
                    height: root.isFlux ? 26 : 22

                    Rectangle {
                        visible: root.isFlux
                        anchors.left: parent.left
                        anchors.right: fluxTitlePill.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.55) }
                        }
                    }

                    Rectangle {
                        visible: root.isFlux
                        anchors.left: fluxTitlePill.right
                        anchors.leftMargin: 12
                        anchors.right: rightControls.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.55) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    Rectangle {
                        id: fluxTitlePill
                        visible: root.isFlux
                        anchors.centerIn: parent
                        width: fluxTitleLbl.implicitWidth + 24
                        height: 24
                        radius: 12
                        color: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.50)

                        Text {
                            id: fluxTitleLbl
                            anchors.centerIn: parent
                            text: cardCol.headerTitle
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                        }
                    }

                    Text {
                        visible: !root.isFlux
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: cardCol.headerTitle
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    }

                    Row {
                        id: rightControls
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Text {
                            visible: root.isInteractiveMode && !root.isFlux
                            anchors.verticalCenter: parent.verticalCenter
                            text: "↑↓←→ · Enter"
                            color: AppState.dim
                            opacity: 0.72
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: escLbl.implicitWidth + (root.isFlux ? 16 : 0)
                            height: root.isFlux ? 22 : escLbl.implicitHeight
                            radius: root.isFlux ? 11 : 0
                            color: root.isFlux
                                ? (cancelMa.containsMouse ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.22) : "#14ffffff")
                                : "transparent"
                            border.width: root.isFlux ? 1 : 0
                            border.color: root.isFlux ? "#28ffffff" : "transparent"

                            Text {
                                id: escLbl
                                anchors.centerIn: parent
                                text: root.isFlux ? "Esc" : ("[Esc] " + AppState.tr("common_cancel", "Cancel"))
                                color: cancelMa.containsMouse ? AppState.accent : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            }

                            MouseArea {
                                id: cancelMa
                                anchors.fill: parent
                                enabled: root.interactiveActive
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.cancelOverlay()
                            }
                        }
                    }
                }

                Rectangle {
                    visible: !root.isChroma && !root.isFlux
                    width: cardCol.bodyW
                    height: 1
                    color: root.isNeon ? "#14ffffff" : "#22ffffff"
                }

                // Режим 1: Питание системы (у flux-dial — 4 круглых орбитальных диска-медальона)
                Row {
                    visible: AppState.submapMode === "sys_power"
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.isFlux ? 14 : 8
                    Repeater {
                        model: AppState.powerItems
                        Rectangle {
                            id: pCard
                            required property var modelData
                            required property int index
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            readonly property bool focused: root.interactiveActive && root.selectedIndex === index && !ignited
                            width: root.isFlux ? 118 : 124
                            height: root.isFlux ? 118 : 64
                            radius: root.isFlux ? 59 : root.tileRad
                            color: ignited ? AppState.accent : (focused ? root.tileHoverFill : root.tileFill)
                            border.width: ignited
                                ? (root.isNeon || root.isFlux ? 2 : 1)
                                : (focused ? (root.isFlux ? 2 : 1.5) : (root.isChroma ? 0 : 1))
                            border.color: ignited
                                ? "#ffffff"
                                : (focused
                                    ? AppState.accent
                                    : (root.isFlux
                                        ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.28)
                                        : (root.isNeon ? "#12ffffff" : "#24ffffff")))
                            Behavior on color { ColorAnimation { duration: 90 } }

                            Rectangle {
                                visible: root.isFlux && (pCard.focused || pCard.ignited)
                                anchors.fill: parent
                                anchors.margins: 5
                                radius: 54
                                color: "transparent"
                                border.width: 1
                                border.color: pCard.ignited
                                    ? "#440f0f14"
                                    : Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.45)
                            }

                            Rectangle {
                                visible: root.isNeon && pCard.ignited
                                anchors.fill: parent; anchors.margins: -3; radius: 10
                                color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: root.isFlux ? 10 : 6
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: root.isFlux ? 30 : Math.max(26, pkLbl.implicitWidth + 14)
                                    height: root.isFlux ? 30 : 22
                                    radius: root.isFlux ? 15 : (root.isChroma ? 11 : 5)
                                    color: pCard.ignited
                                        ? "#0f0f14"
                                        : (pCard.focused
                                            ? AppState.accent
                                            : (root.isChroma
                                                ? root.m3Deep
                                                : (root.isFlux ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.16) : "#1cffffff")))
                                    border.width: (root.isNeon || root.isFlux) ? 1 : 0
                                    border.color: pCard.ignited
                                        ? "#0f0f14"
                                        : (root.isFlux ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.55) : AppState.accentDim)
                                    Text {
                                        id: pkLbl; anchors.centerIn: parent
                                        text: pCard.modelData.key
                                        color: pCard.focused ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: root.isFlux ? 13 : 12
                                        font.bold: true
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: root.isFlux ? 106 : implicitWidth
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: pCard.modelData.label
                                    color: pCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: root.isFlux ? 11 : 12
                                    font.bold: pCard.ignited || pCard.focused
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: root.interactiveActive
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = pCard.index
                                onClicked: root.activateIndex(pCard.index)
                            }
                        }
                    }
                }


                // Режим 3: Голосовая связь Nitra (нативный submap для работы поверх hyprlock)
                Row {
                    visible: AppState.submapMode === "nitra_voice"
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.isFlux ? 12 : 8
                    Repeater {
                        model: AppState.nitraVoiceItems
                        Rectangle {
                            id: vCard
                            required property var modelData
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            width: 240; height: 64; radius: root.isFlux ? 32 : root.tileRad
                            color: ignited ? AppState.accent : root.tileFill
                            border.width: root.isChroma ? 0 : ((root.isNeon && ignited) ? 2 : 1)
                            border.color: ignited
                                ? "#ffffff"
                                : (root.isFlux ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.30) : (root.isNeon ? "#12ffffff" : "#22ffffff"))

                            Rectangle {
                                visible: root.isNeon && vCard.ignited
                                anchors.fill: parent; anchors.margins: -3; radius: 10
                                color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                            }

                            Column {
                                anchors.centerIn: parent; spacing: 6
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.max(28, vkLbl.implicitWidth + 14); height: 22
                                    radius: (root.isChroma || root.isFlux) ? 11 : 5
                                    color: vCard.ignited ? "#0f0f14" : (root.isChroma ? root.m3Deep : "#18ffffff")
                                    border.width: root.isNeon ? 1 : 0
                                    border.color: vCard.ignited ? "#0f0f14" : AppState.accentDim
                                    Text {
                                        id: vkLbl; anchors.centerIn: parent
                                        text: vCard.modelData.key; color: AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: vCard.modelData.label
                                    color: vCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: vCard.ignited
                                }
                            }
                        }
                    }
                }

                // Режим 4: Выбор профиля Sonara (Win+T)
                Grid {
                    visible: AppState.submapMode === "themes"
                    columns: cardCol.themeCols
                    spacing: root.isFlux ? 12 : 8

                    Repeater {
                        model: root.activeItems()
                        Rectangle {
                            id: tCard
                            required property var modelData
                            required property int index
                            readonly property string keyNum: index < 9 ? String(index + 1) : ""
                            readonly property bool isCur: modelData.name === AppState.profileName || !!modelData.active
                            readonly property bool ignited: AppState.pickedKey === keyNum || AppState.pickedKey === modelData.name
                            readonly property bool focused: root.interactiveActive && root.selectedIndex === index && !ignited

                            width: cardCol.themeCols === 2 ? (root.isFlux ? 328 : 320) : 344
                            height: 76
                            radius: root.isFlux ? 38 : root.tileRad
                            color: ignited ? AppState.accent : (focused ? root.tileHoverFill : root.tileFill)
                            border.width: ignited
                                ? (root.isNeon || root.isFlux ? 2 : 1)
                                : (focused ? (root.isFlux ? 2 : 1.5) : (isCur ? 1 : (root.isChroma ? 0 : 1)))
                            border.color: ignited
                                ? "#ffffff"
                                : (focused
                                    ? AppState.accent
                                    : (isCur
                                        ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.58)
                                        : (root.isFlux
                                            ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.24)
                                            : (root.isNeon ? "#12ffffff" : "#22ffffff"))))
                            Behavior on color { ColorAnimation { duration: 90 } }

                            Rectangle {
                                visible: root.isNeon && tCard.ignited
                                anchors.fill: parent; anchors.margins: -3; radius: 10
                                color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: root.isFlux ? 14 : 10
                                anchors.rightMargin: root.isFlux ? 18 : 10
                                anchors.topMargin: 10
                                anchors.bottomMargin: 10
                                spacing: 10

                                // Для flux-dial: концентрический круглый узел 1..9 слева от превью
                                Rectangle {
                                    visible: root.isFlux && tCard.keyNum.length > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 28; height: 28; radius: 14
                                    color: tCard.ignited
                                        ? "#0f0f14"
                                        : (tCard.focused ? AppState.accent : Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.16))
                                    border.width: 1
                                    border.color: tCard.ignited
                                        ? "#0f0f14"
                                        : Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.55)

                                    Text {
                                        anchors.centerIn: parent
                                        text: tCard.keyNum
                                        color: tCard.focused ? "#0f0f14" : AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                    }
                                }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: root.isFlux ? 50 : 56
                                    height: root.isFlux ? 50 : 56
                                    radius: root.isChroma ? 12 : (root.isFlux ? 10 : 7)
                                    clip: true
                                    color: tCard.ignited ? "#1a0f0f14" : (root.isChroma ? root.m3Deep : "#18ffffff")
                                    border.width: root.isChroma ? 0 : 1
                                    border.color: tCard.focused
                                        ? AppState.accent
                                        : (root.isFlux ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.40) : "#22ffffff")

                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: root.isFlux ? 2 : 0
                                        visible: !!(tCard.modelData.thumb && tCard.modelData.thumb.length > 0)
                                        source: tCard.modelData.thumb ? ("file://" + tCard.modelData.thumb) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        smooth: true
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: !(tCard.modelData.thumb && tCard.modelData.thumb.length > 0)
                                        text: root.themeGlyph(tCard.modelData.name)
                                        color: tCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 22
                                    }

                                    Rectangle {
                                        visible: !root.isFlux && tCard.keyNum.length > 0
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 4
                                        width: 19; height: 19
                                        radius: root.isChroma ? 9 : 4
                                        color: tCard.ignited
                                            ? "#0f0f14"
                                            : (tCard.focused ? AppState.accent : "#b80d0e14")

                                        Text {
                                            anchors.centerIn: parent
                                            text: tCard.keyNum
                                            color: tCard.focused ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : AppState.accent
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                        }
                                    }
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - (root.isFlux ? 98 : 66)
                                    spacing: 4

                                    Row {
                                        width: parent.width
                                        spacing: 6

                                        Text {
                                            text: tCard.modelData.name || ""
                                            color: tCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: tCard.isCur
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: actLbl.implicitWidth + 10; height: 17
                                            radius: (root.isChroma || root.isFlux) ? 9 : 4
                                            color: tCard.ignited ? "#220f0f14" : Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.22)
                                            border.width: root.isChroma ? 0 : 1
                                            border.color: tCard.ignited ? "#440f0f14" : AppState.accent
                                            Text {
                                                id: actLbl; anchors.centerIn: parent
                                                text: AppState.tr("theme_picker_active", "ACTIVE")
                                                color: tCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : AppState.accent
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: root.themeDesc(tCard.modelData.name)
                                        color: tCard.ignited
                                            ? (root.isChroma ? root.m3OnAcc : "#0f0f14")
                                            : AppState.dim
                                        opacity: tCard.ignited ? 0.85 : 1.0
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: root.interactiveActive
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = tCard.index
                                onClicked: root.activateIndex(tCard.index)
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Нижний островок хоткеев
    PanelWindow {
        visible: AppState.toastMapped
        anchors.bottom: true
        margins.bottom: root.isNeon
            ? (AppState.barPos === "bottom" ? (AppState.barH + 14) : 30)
            : (root.isChroma ? 22 : (AppState.frameT + 14))
        implicitWidth: 540
        implicitHeight: root.isNeon ? 140 : 68
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: root.isNeon ? "qs-hud-toast" : (root.isChroma ? "qs-chroma-toast" : "qs-quad-hud-toast")
        color: "transparent"
        mask: Region {}

        Item {
            anchors.fill: parent
            clip: true

            readonly property real centerLift: (root.isNeon && AppState.barPos === "bottom")
                ? (AppState.modHeights[4] || 0)
                : 0

            Rectangle {
                id: toastBox
                readonly property bool isWarnToast: AppState.combo.indexOf("⚠") >= 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: AppState.toastOpen ? (parent.height - height - 6 - parent.centerLift) : (parent.height + 12)
                width: toastRow.implicitWidth + 30
                height: 40
                radius: (root.isChroma || root.isFlux) ? 20 : 10
                color: root.hudBg
                border.width: root.hudBorderW
                border.color: toastBox.isWarnToast ? "#ffb703" : root.hudBorderCol
                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Row {
                    id: toastRow
                    anchors.centerIn: parent
                    spacing: 10

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        Repeater {
                            model: AppState.combo.split("+").map(k => k.trim()).filter(k => k.length > 0)
                            Rectangle {
                                required property string modelData
                                width: Math.max(26, kbTextLbl.implicitWidth + 16)
                                height: 24
                                radius: (root.isChroma || root.isFlux) ? 12 : 5
                                color: toastBox.isWarnToast
                                    ? (root.isChroma ? "#ffb703" : "#38ffb703")
                                    : (root.isChroma
                                        ? root.m3Tonal
                                        : (root.isNeon
                                            ? "#14ffffff"
                                            : (root.isFlux ? Qt.rgba(root.accA.r, root.accA.g, root.accA.b, 0.16) : "#18ffffff")))
                                border.width: root.isChroma ? 0 : 1
                                border.color: toastBox.isWarnToast ? "#ffb703" : AppState.accentDim
                                Text {
                                    id: kbTextLbl
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: toastBox.isWarnToast ? (root.isChroma ? "#111218" : "#ffd166") : AppState.accent
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: AppState.desc.length > 0 && !root.isChroma
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 18
                        color: "#24ffffff"
                    }

                    Text {
                        visible: AppState.desc.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: AppState.desc
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13
                    }
                }
            }
        }
    }
}
