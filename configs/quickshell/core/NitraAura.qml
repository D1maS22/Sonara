import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.core

Scope {
    id: root

    readonly property bool isCyber: AppState.profileName === "cyber-hud"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isSplitTopPill: isFlux
    readonly property int splitCenterGap: 480
    readonly property bool isMaterial: AppState.profileName === "chroma-stack"
    readonly property bool isEco: AppState.powerProfile === "power-saver"

    readonly property var st: AppState.nitraState || ({})
    readonly property string status: AppState.nitraStatus || "offline"
    readonly property string detail: (st && st.detail) ? String(st.detail) : ""
    readonly property string modelName: (st && st.model) ? String(st.model) : ""
    readonly property int delegatingCount: (st && st.delegating) ? Number(st.delegating) : 0
    readonly property bool isLive: !!(st && st.live)
    readonly property bool isPaused: !!(st && st.paused) || status === "paused"
    readonly property var bridgesList: (st && Array.isArray(st.bridges)) ? st.bridges : []
    readonly property int bridgeCount: bridgesList.length
    readonly property string bridgeSummary: bridgeCount === 1
        ? String(bridgesList[0])
        : (bridgeCount > 1 ? (bridgeCount + " bridges") : "")

    readonly property bool isActiveState: status === "queued"
        || status === "thinking"
        || status === "deep"
        || status === "cmd"
        || status === "looking"
        || status === "listening"
        || status === "speaking"

    readonly property bool isBusySweep: status === "thinking" || status === "deep" || status === "cmd"

    // Разовые импульсы событий (memory_add, look, silent, bridge_action, delegate_*, error)
    property string pulseEvent: ""
    property string pulseDetail: ""
    property color pulseColor: AppState.accent
    property real pulseStrength: 0.0

    // Вспышка блюра при [LOOK] (отдельный слой с нативным blur + fade Hyprland)
    property bool lookFlashActive: false
    property double _lastLookMs: 0

    // Непрерывные фазы анимаций
    property real breath: 0.5
    property real sweepX: -0.25
    property real voiceLevel: 0.0
    property var eqLevels: [0.22, 0.35, 0.52, 0.35, 0.22]

    // Верхняя капсула статуса
    property bool pillMapped: false
    property bool pillOpen: false
    property bool pillSticky: false
    property bool pillIsBridgeOnly: false
    property string pillGlyph: "󰚩"
    property string pillTitle: ""
    property string pillSub: ""
    property color pillTone: AppState.accent

    // Непрозрачные M3-тона для chroma-stack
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
    readonly property color m3PillBg: mixOpaque(scaleOpaque(rawBase, 0.72), accA, 0.14)
    readonly property color m3BtnBg: mixOpaque(rawBase, accA, 0.26)
    readonly property color m3BtnHover: mixOpaque(rawBase, accA, 0.38)

    // Основной цвет ауры под текущее состояние
    readonly property color stateTone: {
        if (status === "deep") return "#b88cff"
        if (status === "cmd") return "#4de8ff"
        if (status === "looking") return "#66f2ff"
        if (status === "listening") return "#50fa7b"
        if (status === "speaking") return AppState.accent
        if (status === "queued") return AppState.accent
        return AppState.accent
    }

    readonly property color activeAuraColor: pulseStrength > 0.05 ? pulseColor : stateTone

    readonly property real targetAuraOpacity: {
        if (AppState.inFullscreen) return 0.0
        if (pulseStrength > 0.02) {
            if (pulseEvent === "silent") return 0.24 * pulseStrength
            return Math.min(1.0, 0.85 * pulseStrength)
        }
        if (status === "speaking") return 0.42 + voiceLevel * 0.50
        if (status === "listening") return 0.36 + breath * 0.26
        if (status === "deep") return 0.46 + breath * 0.34
        if (status === "looking") return 0.72
        if (status === "cmd") return 0.40 + breath * 0.25
        if (status === "thinking") return 0.26 + breath * 0.24
        if (status === "queued") return 0.18 + breath * 0.14
        return 0.0
    }

    readonly property int edgeThickness: {
        if (status === "speaking") return Math.round(14 + voiceLevel * 24)
        if (status === "deep" || status === "looking") return 26
        if (pulseEvent === "silent" && pulseStrength > 0.02) return 10
        if (isActiveState || pulseStrength > 0.02) return 18
        return 12
    }

    readonly property bool auraVisible: AppState.aiEnabled && !AppState.inFullscreen
        && (isActiveState || pulseStrength > 0.01)

    function shortModel(m) {
        if (!m) return ""
        let s = String(m)
        const slash = s.lastIndexOf("/")
        if (slash >= 0) s = s.slice(slash + 1)
        const colon = s.indexOf(":")
        if (s.startsWith("nv:")) s = s.slice(3)
        else if (s.startsWith("ollama:")) s = s.slice(7)
        else if (colon > 0 && s.endsWith(":free")) s = s.slice(0, colon)
        return s.length > 24 ? (s.slice(0, 23) + "…") : s
    }

    function shortDetail(d, maxLen) {
        const s = String(d || "").replace(/\s+/g, " ").trim()
        const lim = maxLen || 34
        return s.length > lim ? (s.slice(0, lim - 1) + "…") : s
    }

    function showPill(glyph, title, sub, tone, sticky, durationMs, bridgeOnly) {
        pillHideTimer.stop()
        pillUnmapTimer.stop()
        pillGlyph = glyph
        pillTitle = title
        pillSub = sub || ""
        pillTone = tone
        pillSticky = !!sticky
        pillIsBridgeOnly = !!bridgeOnly
        if (!pillMapped) {
            pillMapped = true
            pillOpenTimer.restart()
        } else {
            pillOpen = true
        }
        if (!sticky) {
            pillHideTimer.interval = durationMs || 2400
            pillHideTimer.restart()
        }
    }

    function hidePill() {
        pillOpenTimer.stop()
        pillHideTimer.stop()
        pillSticky = false
        pillIsBridgeOnly = false
        pillOpen = false
        pillUnmapTimer.restart()
    }

    function syncPillFromState() {
        if (status === "thinking") {
            showPill("󰚩", AppState.tr("nitra_thinking", "Думает"), shortModel(modelName) || shortDetail(detail, 26), AppState.accent, true, 0, false)
        } else if (status === "deep") {
            showPill("󰘦", "Antigravity", shortModel(modelName) || shortDetail(detail, 26), "#b88cff", true, 0, false)
        } else if (status === "cmd") {
            showPill("󰆍", AppState.tr("nitra_cmd", "Команда"), shortDetail(detail, 34), "#4de8ff", true, 0, false)
        } else if (status === "looking") {
            showPill("󰈈", AppState.tr("nitra_looking", "Смотрит на экран"), "", "#66f2ff", true, 0, false)
            triggerLookFlash()
        } else if (status === "listening" || isLive) {
            showPill("󰍬", isLive ? "Live Audio" : AppState.tr("nitra_listening", "Слушает"), shortModel(modelName), "#50fa7b", true, 0, false)
        } else if (status === "speaking") {
            showPill("󰕾", AppState.tr("nitra_speaking", "Говорит"), shortDetail(detail, 30), AppState.accent, true, 0, false)
        } else if (status === "queued") {
            showPill("󰚩", AppState.tr("nitra_queued", "В буфере"), "", AppState.accent, true, 0, false)
        } else if (delegatingCount > 0) {
            showPill("󰘦", AppState.tr("agent_count", "Агент ({n})", { n: delegatingCount }), shortDetail(detail, 28), "#b88cff", true, 0, false)
        } else if (bridgeCount > 0) {
            showPill("󰊗", bridgeSummary, isPaused ? AppState.tr("nitra_paused_short", "Пауза") : "Bridge", isPaused ? "#ffcc66" : "#4de8ff", true, 0, true)
        } else if (pillSticky) {
            hidePill()
        }
    }

    function triggerPulse(evName, col, holdMs) {
        pulseAnim.stop()
        pulseEvent = evName
        pulseColor = col
        pulseStrength = 1.0
        pulseAnim.fadeMs = holdMs || 650
        pulseAnim.restart()
    }

    function triggerLookFlash() {
        if (AppState.inFullscreen || isEco) return
        const now = Date.now()
        if ((now - _lastLookMs) < 400) return
        _lastLookMs = now
        lookHoldTimer.stop()
        lookFlashActive = false
        lookDelayTimer.restart()
    }

    function handleEvent(evName, evDetail) {
        if (!evName || AppState.inFullscreen) return
        pulseDetail = evDetail || ""

        if (evName === "look") {
            triggerLookFlash()
            triggerPulse("look", "#66f2ff", 720)
        } else if (evName === "deep") {
            triggerPulse("deep", "#b88cff", 850)
        } else if (evName === "cmd") {
            triggerPulse("cmd", "#4de8ff", 480)
        } else if (evName === "memory_add") {
            triggerPulse("memory_add", "#ffd166", 900)
            showPill("󰆓", AppState.tr("nitra_mem_add", "Запомнила"), shortDetail(evDetail, 32), "#ffd166", false, 2800, false)
        } else if (evName === "memory_del") {
            triggerPulse("memory_del", "#ff9e64", 750)
            showPill("󰆴", AppState.tr("nitra_mem_del", "Забыла"), shortDetail(evDetail, 28), "#ff9e64", false, 2400, false)
        } else if (evName === "bridge_action") {
            triggerPulse("bridge_action", "#4de8ff", 650)
            showPill("󰊗", "Bridge", shortDetail(evDetail, 30), "#4de8ff", false, 2200, false)
        } else if (evName === "delegate_start") {
            triggerPulse("delegate_start", "#b88cff", 800)
            showPill("󰘦", AppState.tr("agent_started", AppState.tr("agent_started", "Agent started")), shortDetail(evDetail, 30), "#b88cff", false, 2800, false)
        } else if (evName === "delegate_done") {
            triggerPulse("delegate_done", "#50fa7b", 900)
            showPill("󰄬", AppState.tr("agent_finished", AppState.tr("agent_finished", "Agent finished")), shortDetail(evDetail, 30), "#50fa7b", false, 3200, false)
        } else if (evName === "silent") {
            triggerPulse("silent", AppState.accent, 950)
        } else if (evName === "error") {
            triggerPulse("error", "#ff4d6d", 750)
            showPill("󰀦", AppState.aiName, shortDetail(evDetail, 34), "#ff4d6d", false, 3000, false)
        } else if (evName === "pause") {
            triggerPulse("pause", "#ffcc66", 600)
            showPill("󰏤", AppState.tr("nitra_paused", "Облако на паузе"), "", "#ffcc66", false, 2600, false)
        } else if (evName === "resume") {
            triggerPulse("resume", "#50fa7b", 600)
            showPill("󰐊", AppState.tr("nitra_resumed", "Облако активно"), "", "#50fa7b", false, 1800, false)
        }
    }

    Component.onCompleted: syncPillFromState()
    onStatusChanged: syncPillFromState()
    onDetailChanged: if (isActiveState || delegatingCount > 0) syncPillFromState()
    onDelegatingCountChanged: if (!isActiveState) syncPillFromState()
    onBridgeCountChanged: syncPillFromState()
    onIsLiveChanged: syncPillFromState()
    onIsPausedChanged: if (pillSticky) syncPillFromState()

    Connections {
        target: AppState
        function onNitraEvent(eventName, detail, seq) {
            root.handleEvent(eventName, detail)
        }
        function onCavaBarsChanged() {
            if (root.status !== "speaking" && root.status !== "listening") {
                if (root.voiceLevel > 0.01) root.voiceLevel = 0.0
                return
            }
            const bars = AppState.cavaBars || []
            if (bars.length === 0) {
                root.voiceLevel = 0.0
                return
            }
            const idxs = [4, 14, 26, 40, 52]
            const nextEq = []
            let sum = 0
            for (let i = 0; i < idxs.length; i++) {
                const v = Math.min(100, bars[Math.min(bars.length - 1, idxs[i])] || 0) / 100.0
                nextEq.push(Math.max(0.18, Math.min(1.0, v * 1.25)))
                sum += v
            }
            root.eqLevels = nextEq
            root.voiceLevel = Math.min(1.0, (sum / idxs.length) * 1.45)
        }
    }

    Timer { id: pillOpenTimer; interval: 20; onTriggered: root.pillOpen = true }
    Timer {
        id: pillHideTimer
        interval: 2400
        onTriggered: {
            if (pillHover.hovered || splitLeftHover.hovered || splitRightHover.hovered) {
                pillHideTimer.interval = 900
                pillHideTimer.restart()
                return
            }
            if (root.isActiveState || root.delegatingCount > 0 || root.isLive || root.bridgeCount > 0) {
                root.syncPillFromState()
            } else {
                root.hidePill()
            }
        }
    }
    Timer { id: pillUnmapTimer; interval: 200; onTriggered: if (!root.pillOpen) root.pillMapped = false }

    // Плавное дыхание ауры
    SequentialAnimation {
        running: root.auraVisible && root.isActiveState && !root.isEco
        loops: Animation.Infinite
        NumberAnimation {
            target: root; property: "breath"; from: 0.15; to: 1.0
            duration: root.status === "deep" ? 900 : 1350
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: root; property: "breath"; from: 1.0; to: 0.15
            duration: root.status === "deep" ? 900 : 1350
            easing.type: Easing.InOutSine
        }
    }

    // Бегущий световой импульс по краю во время thinking / deep / cmd
    NumberAnimation {
        target: root
        property: "sweepX"
        from: -0.22
        to: 1.22
        duration: root.status === "deep" ? 1150 : 1650
        loops: Animation.Infinite
        running: root.auraVisible && root.isBusySweep && !root.isEco
        easing.type: Easing.InOutSine
    }

    // Затухание разового импульса
    SequentialAnimation {
        id: pulseAnim
        property int fadeMs: 650
        PauseAnimation { duration: 120 }
        NumberAnimation {
            target: root
            property: "pulseStrength"
            from: 1.0
            to: 0.0
            duration: pulseAnim.fadeMs
            easing.type: Easing.OutCubic
        }
        onFinished: {
            root.pulseEvent = ""
            root.pulseStrength = 0.0
        }
    }

    // Задержка 120 мс даёт grim снять чёткий экран до наложения блюра
    Timer {
        id: lookDelayTimer
        interval: 120
        onTriggered: {
            if (AppState.aiEnabled && !AppState.inFullscreen && !root.isEco) {
                root.lookFlashActive = true
                lookHoldTimer.restart()
            }
        }
    }

    // Держим пик ~165 мс (под layersIn 150 мс), затем unmap -> плавный 500 мс layersOut blur-fade
    Timer {
        id: lookHoldTimer
        interval: 165
        onTriggered: root.lookFlashActive = false
    }

    // Компактная кнопка действия на капсуле
    component PillActionBtn: Rectangle {
        id: pab
        property string glyph: ""
        property bool active: false
        property color activeCol: AppState.accent
        signal clicked()

        width: 26; height: 26
        radius: (root.isFlux || root.isMaterial) ? 13 : 7
        color: {
            if (active) return activeCol
            if (root.isMaterial) return pabMa.containsMouse ? root.m3BtnHover : root.m3BtnBg
            if (root.isCyber) return pabMa.containsMouse ? AppState.accentDim : "#14ffffff"
            return pabMa.containsMouse ? "#34ffffff" : "#18ffffff"
        }
        border.width: root.isMaterial ? 0 : 1
        border.color: active ? activeCol : (pabMa.containsMouse ? "#44ffffff" : "#1cffffff")
        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
            anchors.centerIn: parent
            text: pab.glyph
            color: pab.active ? "#0b0d14" : "#ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.bold: true
        }
        MouseArea {
            id: pabMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pab.clicked()
        }
    }

    // =========================================================================
    // 1. ПЕРИМЕТРАЛЬНАЯ АУРА (без блюра, 0 оверхеда)
    // =========================================================================
    PanelWindow {
        id: auraWin
        visible: root.auraVisible
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        margins.top: (root.isCyber && AppState.barPos === "top") ? AppState.barH : 0
        margins.bottom: (root.isCyber && AppState.barPos === "bottom") ? AppState.barH : 0
        margins.left: (root.isCyber && AppState.drawerSide === "left") ? AppState.barH : 0
        margins.right: (root.isCyber && AppState.drawerSide === "right") ? AppState.barH : 0

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-nitra-aura"
        color: "transparent"
        mask: Region {}

        Item {
            id: auraBox
            anchors.fill: parent
            opacity: root.targetAuraOpacity
            Behavior on opacity { NumberAnimation { duration: 160 } }

            readonly property color edgeStrong: Qt.rgba(root.activeAuraColor.r, root.activeAuraColor.g, root.activeAuraColor.b, 0.52)
            readonly property color edgeMid: Qt.rgba(root.activeAuraColor.r, root.activeAuraColor.g, root.activeAuraColor.b, 0.16)
            readonly property bool topOnlyWhisper: root.pulseEvent === "silent" && !root.isActiveState

            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: root.edgeThickness
                Behavior on height { NumberAnimation { duration: 110 } }
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: auraBox.edgeStrong }
                    GradientStop { position: 0.45; color: auraBox.edgeMid }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Rectangle {
                visible: !parent.topOnlyWhisper
                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                height: root.edgeThickness
                Behavior on height { NumberAnimation { duration: 110 } }
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.55; color: auraBox.edgeMid }
                    GradientStop { position: 1.0; color: auraBox.edgeStrong }
                }
            }

            Rectangle {
                visible: !parent.topOnlyWhisper
                anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                width: root.edgeThickness
                Behavior on width { NumberAnimation { duration: 110 } }
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: auraBox.edgeStrong }
                    GradientStop { position: 0.45; color: auraBox.edgeMid }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Rectangle {
                visible: !parent.topOnlyWhisper
                anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                width: root.edgeThickness
                Behavior on width { NumberAnimation { duration: 110 } }
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.55; color: auraBox.edgeMid }
                    GradientStop { position: 1.0; color: auraBox.edgeStrong }
                }
            }

            Rectangle {
                visible: root.isBusySweep && !root.isEco
                y: 0
                x: parent.width * root.sweepX - width * 0.5
                width: Math.max(180, parent.width * 0.22)
                height: root.isCyber ? 3 : 4
                radius: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: root.activeAuraColor }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }
    }

    // =========================================================================
    // 1b. ВСПЫШКА БЛЮРА ПРИ [LOOK] (нативный blur + layersIn/layersOut fade)
    // =========================================================================
    PanelWindow {
        id: lookBlurWin
        visible: root.lookFlashActive && !AppState.inFullscreen
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-nitra-look"
        color: "transparent"
        mask: Region {}

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(
                AppState.accent.r * 0.35 + 0.50,
                AppState.accent.g * 0.35 + 0.62,
                AppState.accent.b * 0.35 + 0.65,
                0.10
            )
            border.width: 2
            border.color: Qt.rgba(
                AppState.accent.r * 0.4 + 0.6,
                AppState.accent.g * 0.4 + 0.6,
                AppState.accent.b * 0.4 + 0.6,
                0.38
            )
        }
    }

    // =========================================================================
    // 2. ИНТЕРАКТИВНАЯ ВЕРХНЯЯ КАПСУЛА СТАТУСА НИТРЫ + БЕЙДЖ BRIDGES
    // =========================================================================
    PanelWindow {
        id: pillWin
        visible: AppState.aiEnabled && root.pillMapped && !AppState.inFullscreen && !root.isSplitTopPill
        anchors.top: true
        margins.top: (AppState.profileName === "cyber-hud" && AppState.barPos === "top") ? (AppState.barH + 4) : 4
        implicitWidth: 660
        implicitHeight: 54

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: root.isMaterial ? "qs-chroma-pill" : (root.isCyber ? "qs-hud-nitra-pill" : "qs-nitra-pill")
        color: "transparent"

        // Клики ловит строго сама карточка капсулы; всё вокруг остаётся сквозным
        Item {
            id: pillHitProxy
            x: pillCard.x
            y: pillCard.y
            width: root.pillOpen ? pillCard.width : 0
            height: root.pillOpen ? pillCard.height : 0
        }
        mask: Region { item: pillHitProxy }

        Item {
            anchors.fill: parent
            clip: true

            Rectangle {
                id: pillCard
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.pillOpen ? 4 : (-height - 14)
                width: Math.min(parent.width - 16, pillMainRow.implicitWidth + 24)
                height: 40
                radius: (root.isFlux || root.isMaterial) ? 20 : (root.isCyber ? 10 : 12)

                color: {
                    if (root.isCyber) return "#f5000000"
                    if (root.isMaterial) return root.m3PillBg
                    if (root.isFlux) return Qt.rgba(0.035, 0.042, 0.072, 0.86)
                    return AppState.glassTint(0.84)
                }
                border.width: root.isMaterial ? 0 : (root.isCyber ? AppState.bd : (root.isFlux ? 1.5 : 1.0))
                border.color: root.isCyber
                    ? root.pillTone
                    : Qt.rgba(root.pillTone.r, root.pillTone.g, root.pillTone.b, root.isFlux ? 0.68 : 0.50)

                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                HoverHandler {
                    id: pillHover
                    onHoveredChanged: {
                        if (!hovered && !root.pillSticky && root.pillOpen && !pillHideTimer.running) {
                            pillHideTimer.interval = 900
                            pillHideTimer.restart()
                        }
                    }
                }

                Row {
                    id: pillMainRow
                    anchors.centerIn: parent
                    spacing: 8

                    // Кликабельная зона статуса (открывает чат Нитры в текущем профиле)
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: statusRow.implicitWidth + 4
                        height: 30

                        Row {
                            id: statusRow
                            anchors.centerIn: parent
                            spacing: 8

                            Row {
                                visible: root.status === "speaking" && root.pillSticky
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: root.eqLevels
                                    delegate: Rectangle {
                                        required property real modelData
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3
                                        height: Math.max(4, Math.round(modelData * 18))
                                        radius: 2
                                        color: root.pillTone
                                        Behavior on height { NumberAnimation { duration: 60 } }
                                    }
                                }
                            }

                            Text {
                                visible: !(root.status === "speaking" && root.pillSticky)
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.pillGlyph
                                color: root.pillTone
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 14
                                font.bold: true
                                opacity: root.isActiveState ? (0.65 + root.breath * 0.35) : 1.0
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.pillTitle
                                color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                                font.bold: true
                            }

                            Rectangle {
                                visible: root.pillSub.length > 0 && !root.isMaterial
                                anchors.verticalCenter: parent.verticalCenter
                                width: 1; height: 14
                                color: "#28ffffff"
                            }

                            Text {
                                visible: root.pillSub.length > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.pillSub
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                width: Math.min(implicitWidth, 210)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AppState.openNitraChat()
                        }
                    }

                    // Бейдж подключённых мостов (когда показана другая активность, а мост подключён)
                    Rectangle {
                        visible: root.bridgeCount > 0 && !root.pillIsBridgeOnly
                        anchors.verticalCenter: parent.verticalCenter
                        width: brLbl.implicitWidth + 14
                        height: 22
                        radius: (root.isFlux || root.isMaterial) ? 11 : 6
                        color: root.isMaterial ? root.m3BtnBg : "#224de8ff"
                        border.width: root.isMaterial ? 0 : 1
                        border.color: "#554de8ff"

                        Text {
                            id: brLbl
                            anchors.centerIn: parent
                            text: "󰊗 " + root.bridgeSummary
                            color: "#4de8ff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AppState.openNitraChat()
                        }
                    }

                    // Разделитель перед кнопками управления
                    Rectangle {
                        visible: !root.isMaterial
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 18
                        color: "#28ffffff"
                    }

                    // Интерактивные кнопки: Чат | Live Audio | Пауза облака
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        PillActionBtn {
                            glyph: "󰍡"
                            active: false
                            onClicked: AppState.openNitraChat()
                        }

                        PillActionBtn {
                            glyph: "󰍬"
                            active: root.isLive
                            activeCol: "#50fa7b"
                            onClicked: AppState.toggleNitraLive()
                        }

                        PillActionBtn {
                            glyph: root.isPaused ? "󰐊" : "󰏤"
                            active: root.isPaused
                            activeCol: "#ffcc66"
                            onClicked: AppState.toggleNitraPause()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2b. РАЗДЕЛЬНАЯ КАПСУЛА ДЛЯ ПРОФИЛЕЙ С ЦЕНТРАЛЬНЫМ ВЕРХНИМ ХАБОМ (flux-dial)
    //     Слева: статус + индикатор · Центр: чистый «пляжик» · Справа: кнопки ИИ
    // =========================================================================
    PanelWindow {
        id: splitPillWin
        visible: AppState.aiEnabled && root.pillMapped && !AppState.inFullscreen && root.isSplitTopPill
        anchors.top: true
        margins.top: 4
        implicitWidth: 1360
        implicitHeight: 50

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-nitra-pill"
        color: "transparent"

        Item {
            id: splitLeftHitProxy
            x: splitLeftCard.x
            y: splitLeftCard.y
            width: root.pillOpen ? splitLeftCard.width : 0
            height: root.pillOpen ? splitLeftCard.height : 0
        }
        Item {
            id: splitRightHitProxy
            x: splitRightCard.x
            y: splitRightCard.y
            width: root.pillOpen ? splitRightCard.width : 0
            height: root.pillOpen ? splitRightCard.height : 0
        }
        mask: Region {
            regions: [
                Region { item: splitLeftHitProxy },
                Region { item: splitRightHitProxy }
            ]
        }

        Item {
            anchors.fill: parent
            clip: true

            // ЛЕВОЕ КРЫЛО: индикатор + название действия + бейдж моста
            Rectangle {
                id: splitLeftCard
                readonly property real maxW: Math.max(120, parent.width * 0.5 - root.splitCenterGap * 0.5 - 12)
                width: Math.min(maxW, splitLeftRow.implicitWidth + 24)
                height: 38
                x: Math.max(8, Math.round(parent.width * 0.5 - root.splitCenterGap * 0.5 - width))
                y: root.pillOpen ? 4 : (-height - 14)
                radius: 19
                color: Qt.rgba(0.035, 0.042, 0.072, 0.88)
                border.width: 1.5
                border.color: Qt.rgba(root.pillTone.r, root.pillTone.g, root.pillTone.b, 0.72)

                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                HoverHandler {
                    id: splitLeftHover
                    onHoveredChanged: {
                        if (!hovered && !splitRightHover.hovered && !root.pillSticky && root.pillOpen && !pillHideTimer.running) {
                            pillHideTimer.interval = 900
                            pillHideTimer.restart()
                        }
                    }
                }

                Row {
                    id: splitLeftRow
                    anchors.centerIn: parent
                    spacing: 8

                    Row {
                        visible: root.status === "speaking" && root.pillSticky
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Repeater {
                            model: root.eqLevels
                            delegate: Rectangle {
                                required property real modelData
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: Math.max(4, Math.round(modelData * 18))
                                radius: 2
                                color: root.pillTone
                                Behavior on height { NumberAnimation { duration: 60 } }
                            }
                        }
                    }

                    Text {
                        visible: !(root.status === "speaking" && root.pillSticky)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.pillGlyph
                        color: root.pillTone
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14
                        font.bold: true
                        opacity: root.isActiveState ? (0.65 + root.breath * 0.35) : 1.0
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.pillTitle
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        font.bold: true
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 170)
                    }

                    Rectangle {
                        visible: root.pillSub.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 14
                        color: "#28ffffff"
                    }

                    Text {
                        visible: root.pillSub.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.pillSub
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 145)
                    }

                    Rectangle {
                        visible: root.bridgeCount > 0 && !root.pillIsBridgeOnly
                        anchors.verticalCenter: parent.verticalCenter
                        width: splitBrLbl.implicitWidth + 12
                        height: 20
                        radius: 10
                        color: "#224de8ff"
                        border.width: 1
                        border.color: "#554de8ff"
                        Text {
                            id: splitBrLbl
                            anchors.centerIn: parent
                            text: "󰊗 " + root.bridgeSummary
                            color: "#4de8ff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: AppState.openNitraChat()
                }
            }

            // ПРАВОЕ КРЫЛО: быстрые кнопки взаимодействия с ИИ (Чат | Live Audio | Пауза)
            Rectangle {
                id: splitRightCard
                width: splitRightRow.implicitWidth + 16
                height: 38
                x: Math.min(parent.width - width - 8, Math.round(parent.width * 0.5 + root.splitCenterGap * 0.5))
                y: root.pillOpen ? 4 : (-height - 14)
                radius: 19
                color: Qt.rgba(0.035, 0.042, 0.072, 0.88)
                border.width: 1.5
                border.color: Qt.rgba(root.pillTone.r, root.pillTone.g, root.pillTone.b, 0.72)

                Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                HoverHandler {
                    id: splitRightHover
                    onHoveredChanged: {
                        if (!hovered && !splitLeftHover.hovered && !root.pillSticky && root.pillOpen && !pillHideTimer.running) {
                            pillHideTimer.interval = 900
                            pillHideTimer.restart()
                        }
                    }
                }

                Row {
                    id: splitRightRow
                    anchors.centerIn: parent
                    spacing: 6

                    PillActionBtn {
                        glyph: "󰍡"
                        active: false
                        onClicked: AppState.openNitraChat()
                    }

                    PillActionBtn {
                        glyph: "󰍬"
                        active: root.isLive
                        activeCol: "#50fa7b"
                        onClicked: AppState.toggleNitraLive()
                    }

                    PillActionBtn {
                        glyph: root.isPaused ? "󰐊" : "󰏤"
                        active: root.isPaused
                        activeCol: "#ffcc66"
                        onClicked: AppState.toggleNitraPause()
                    }
                }
            }
        }
    }
}
