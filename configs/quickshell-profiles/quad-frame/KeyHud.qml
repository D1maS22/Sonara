import Quickshell
import Quickshell.Wayland
import QtQuick
import "."

Scope {
    id: root

    // 1. Центральное окно субмапов
    PanelWindow {
        visible: AppState.submapMapped
        implicitWidth: 840
        implicitHeight: 480
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-quad-hud-submap"
        color: "transparent"
        mask: Region {}

        Rectangle {
            anchors.centerIn: parent
            width: cardCol.implicitWidth + 32
            height: cardCol.implicitHeight + 28
            radius: 14
            color: AppState.glassTint(0.80)
            border.width: 1
            border.color: "#33ffffff"
            opacity: AppState.submapVisible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 180 } }

            Column {
                id: cardCol
                anchors.centerIn: parent
                spacing: 8

                readonly property int bodyW: AppState.submapMode === "sys_power" ? 520 : 488

                Item {
                    width: cardCol.bodyW
                    height: 22
                    Text {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: AppState.submapMode === "sys_power"
                            ? "󰐥  ПИТАНИЕ СИСТЕМЫ"
                            : ("󰚩  ГОЛОСОВАЯ СВЯЗЬ " + AppState.assistantName.toUpperCase())
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    }
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: "[Esc] Отмена"
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                    }
                }

                Rectangle { width: cardCol.bodyW; height: 1; color: "#1cffffff" }

                Row {
                    visible: AppState.submapMode === "sys_power"
                    spacing: 8
                    Repeater {
                        model: AppState.powerItems
                        Rectangle {
                            id: pCard
                            required property var modelData
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            width: 124; height: 64; radius: 8
                            color: ignited ? AppState.accent : "#12ffffff"
                            border.width: 1
                            border.color: ignited ? "#ffffff" : "#1cffffff"
                            Column {
                                anchors.centerIn: parent; spacing: 6
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.max(26, pkLbl.implicitWidth + 14); height: 22; radius: 6
                                    color: pCard.ignited ? "#0f0f14" : "#18ffffff"
                                    Text {
                                        id: pkLbl; anchors.centerIn: parent
                                        text: pCard.modelData.key; color: AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: pCard.modelData.label
                                    color: pCard.ignited ? "#0f0f14" : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: pCard.ignited
                                }
                            }
                        }
                    }
                }

                Row {
                    visible: AppState.submapMode === "sonara_voice"
                    spacing: 8
                    Repeater {
                        model: AppState.voiceItems
                        Rectangle {
                            id: vCard
                            required property var modelData
                            readonly property bool ignited: AppState.pickedKey === modelData.key
                            width: 240; height: 64; radius: 8
                            color: ignited ? AppState.accent : "#12ffffff"
                            border.width: 1; border.color: ignited ? "#ffffff" : "#1cffffff"
                            Column {
                                anchors.centerIn: parent; spacing: 6
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.max(28, vkLbl.implicitWidth + 14); height: 22; radius: 6
                                    color: vCard.ignited ? "#0f0f14" : "#18ffffff"
                                    Text {
                                        id: vkLbl; anchors.centerIn: parent
                                        text: vCard.modelData.key; color: AppState.accent
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: vCard.modelData.label
                                    color: vCard.ignited ? "#0f0f14" : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: vCard.ignited
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 2. Нижний островок хоткеев поверх 30px нижней рамы
    PanelWindow {
        visible: AppState.toastMapped
        anchors.bottom: true
        margins.bottom: AppState.frameT + 14
        implicitWidth: 520
        implicitHeight: 64
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-quad-hud-toast"
        color: "transparent"
        mask: Region {}

        Item {
            anchors.fill: parent
            clip: true

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: AppState.toastOpen ? parent.height - height - 4 : parent.height + 10
                width: toastRow.implicitWidth + 28
                height: 40
                radius: 12
                color: AppState.glassTint(0.80)
                border.width: 1
                border.color: "#38ffffff"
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
                                radius: 6
                                color: "#18ffffff"
                                border.width: 1
                                border.color: AppState.accentDim
                                Text {
                                    id: kbTextLbl
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: AppState.accent
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: AppState.desc.length > 0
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
