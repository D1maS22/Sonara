import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.core

Scope {
    id: root

    readonly property bool isNeon: AppState.profileName === "cyber-hud" || AppState.hudStyle === "neon"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isChroma: AppState.profileName === "chroma-stack" || AppState.hudStyle === "chroma-stack"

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
        : (isChroma ? m3Deep : (isFlux ? AppState.glassTint(0.76) : AppState.glassTint(0.80)))
    readonly property real hudBorderW: isChroma ? 0 : (isNeon ? AppState.bd : (isFlux ? 1.4 : 1.0))
    readonly property color hudBorderCol: isNeon
        ? AppState.accent
        : (isFlux ? Qt.rgba(accA.r, accA.g, accA.b, 0.58) : "#38ffffff")
    readonly property color tileFill: isChroma ? m3Tonal : (isNeon ? "#0affffff" : (isFlux ? "#38090c16" : "#12ffffff"))
    readonly property int tileRad: isChroma ? 14 : (isFlux ? 16 : 8)

    // 1. Центральное окно субмапов
    PanelWindow {
        visible: AppState.submapMapped
        implicitWidth: 860
        implicitHeight: 500
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: root.isNeon ? "qs-hud-submap" : (root.isChroma ? "qs-chroma-submap" : "qs-quad-hud-submap")
        color: "transparent"
        mask: Region {}

        Rectangle {
            id: submapCard
            anchors.centerIn: parent
            width: cardCol.implicitWidth + 34
            height: cardCol.implicitHeight + 30
            radius: root.isChroma ? 22 : (root.isFlux ? 24 : (root.isNeon ? 10 : 14))
            color: root.hudBg
            border.width: root.hudBorderW
            border.color: root.hudBorderCol
            opacity: AppState.submapVisible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 180 } }

            Column {
                id: cardCol
                anchors.centerIn: parent
                spacing: 8

                readonly property int bodyW: AppState.submapMode === "kb_rgb"
                    ? 726
                    : (AppState.submapMode === "sys_power" ? 520 : 488)

                Item {
                    width: cardCol.bodyW
                    height: 22

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: AppState.submapMode === "sys_power"
                            ? ((root.isNeon ? "\uf011  " : "󰐥  ") + AppState.tr("power_system", "System power").toUpperCase())
                            : (AppState.submapMode === "kb_rgb"
                                ? ((root.isNeon ? "\uf11c  " : "󰌌  ") + AppState.tr("kb_title", "Keyboard RGB").toUpperCase())
                                : ((root.isNeon ? "\uf130  " : "󰚩  ") + AppState.tr("nitra_voice_title", "Nitra Voice").toUpperCase()))
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "[Esc] " + AppState.tr("common_cancel", "Cancel")
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                    }
                }

                Rectangle {
                    visible: !root.isChroma
                    width: cardCol.bodyW
                    height: 1
                    color: root.isNeon ? "#14ffffff" : "#1cffffff"
                }

                // Режим 1: Питание системы
                Row {
                    visible: AppState.submapMode === "sys_power"
                    spacing: 8
                    Repeater {
                        model: AppState.powerItems
                        Rectangle {
                            id: pCard
                            required property var modelData
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            width: 124; height: 64; radius: root.tileRad
                            color: ignited ? AppState.accent : root.tileFill
                            border.width: root.isChroma ? 0 : ((root.isNeon && ignited) ? 2 : 1)
                            border.color: ignited ? "#ffffff" : (root.isNeon ? "#12ffffff" : "#1cffffff")

                            Rectangle {
                                visible: root.isNeon && pCard.ignited
                                anchors.fill: parent; anchors.margins: -3; radius: 10
                                color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                            }

                            Column {
                                anchors.centerIn: parent; spacing: 6
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.max(26, pkLbl.implicitWidth + 14); height: 22
                                    radius: (root.isChroma || root.isFlux) ? 11 : 6
                                    color: pCard.ignited ? "#0f0f14" : (root.isChroma ? root.m3Deep : "#18ffffff")
                                    border.width: root.isNeon ? 1 : 0
                                    border.color: pCard.ignited ? "#0f0f14" : AppState.accentDim
                                    Text {
                                        id: pkLbl; anchors.centerIn: parent
                                        text: pCard.modelData.key; color: AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: pCard.modelData.label
                                    color: pCard.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: pCard.ignited
                                }
                            }
                        }
                    }
                }

                // Режим 2: Подсветка клавиатуры
                Column {
                    visible: AppState.submapMode === "kb_rgb"
                    spacing: 6

                    Grid {
                        columns: 2; spacing: 6
                        Repeater {
                            model: AppState.kbItems.slice(0, 14)
                            Rectangle {
                                id: kbCard1
                                required property var modelData
                                readonly property bool ignited: AppState.pickedKey === modelData.key
                                width: 360; height: 34; radius: root.tileRad
                                color: ignited ? AppState.accent : root.tileFill
                                border.width: root.isChroma ? 0 : ((root.isNeon && ignited) ? 2 : 1)
                                border.color: ignited ? "#ffffff" : (root.isNeon ? "#12ffffff" : "#1cffffff")

                                Rectangle {
                                    visible: root.isNeon && kbCard1.ignited
                                    anchors.fill: parent; anchors.margins: -3; radius: 10
                                    color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                                }

                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(24, k1Lbl.implicitWidth + 14); height: 22
                                        radius: (root.isChroma || root.isFlux) ? 11 : 6
                                        color: kbCard1.ignited ? "#0f0f14" : (root.isChroma ? root.m3Deep : "#18ffffff")
                                        border.width: root.isNeon ? 1 : 0
                                        border.color: kbCard1.ignited ? "#0f0f14" : AppState.accentDim
                                        Text {
                                            id: k1Lbl; anchors.centerIn: parent
                                            text: kbCard1.modelData.key; color: AppState.accent
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                        }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: kbCard1.modelData.label
                                        color: kbCard1.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: kbCard1.ignited
                                    }
                                }
                            }
                        }
                    }

                    Row {
                        spacing: 6
                        Repeater {
                            model: AppState.kbItems.slice(14)
                            Rectangle {
                                id: kbCard2
                                required property var modelData
                                readonly property bool ignited: AppState.pickedKey === modelData.key
                                width: 177; height: 34; radius: root.tileRad
                                color: ignited ? AppState.accent : root.tileFill
                                border.width: root.isChroma ? 0 : ((root.isNeon && ignited) ? 2 : 1)
                                border.color: ignited ? "#ffffff" : (root.isNeon ? "#12ffffff" : "#1cffffff")

                                Rectangle {
                                    visible: root.isNeon && kbCard2.ignited
                                    anchors.fill: parent; anchors.margins: -3; radius: 10
                                    color: "transparent"; border.width: 2; border.color: AppState.accent; opacity: 0.7
                                }

                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(24, k2Lbl.implicitWidth + 12); height: 22
                                        radius: (root.isChroma || root.isFlux) ? 11 : 6
                                        color: kbCard2.ignited ? "#0f0f14" : (root.isChroma ? root.m3Deep : "#18ffffff")
                                        border.width: root.isNeon ? 1 : 0
                                        border.color: kbCard2.ignited ? "#0f0f14" : AppState.accentDim
                                        Text {
                                            id: k2Lbl; anchors.centerIn: parent
                                            text: kbCard2.modelData.key; color: AppState.accent
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                        }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: kbCard2.modelData.label
                                        color: kbCard2.ignited ? (root.isChroma ? root.m3OnAcc : "#0f0f14") : "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: kbCard2.ignited
                                    }
                                }
                            }
                        }
                    }
                }

                // Режим 3: Голосовая связь Nitra
                Row {
                    visible: AppState.submapMode === "nitra_voice"
                    spacing: 8
                    Repeater {
                        model: AppState.nitraVoiceItems
                        Rectangle {
                            id: vCard
                            required property var modelData
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            width: 240; height: 64; radius: root.tileRad
                            color: ignited ? AppState.accent : root.tileFill
                            border.width: root.isChroma ? 0 : ((root.isNeon && ignited) ? 2 : 1)
                            border.color: ignited ? "#ffffff" : (root.isNeon ? "#12ffffff" : "#1cffffff")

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
                                    radius: (root.isChroma || root.isFlux) ? 11 : 6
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
                radius: (root.isChroma || root.isFlux) ? 20 : (root.isNeon ? 10 : 12)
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
                                radius: (root.isChroma || root.isFlux) ? 12 : 6
                                color: toastBox.isWarnToast ? (root.isChroma ? "#ffb703" : "#38ffb703") : (root.isChroma ? root.m3Tonal : (root.isNeon ? "#14ffffff" : "#18ffffff"))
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
