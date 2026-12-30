import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

// Сводка всех горячих клавиш Sonara Studio (вызов: F1, ? или кнопка "Keys")
Rectangle {
    id: hkModal
    anchors.fill: parent
    z: 220
    color: "#bb060810"

    property color accent: "#d8a6ff"
    property var i18n: ({})
    property int i18nRev: 0
    property int cardRadius: 12
    property int ctrlRadius: 8
    property int pillRadius: 999
    property bool isCyber: false
    property bool isFlux: false
    property bool isMaterial: true
    property bool isGlass: false

    function tr(key, fallback, vars) {
        void i18nRev
        let s = (i18n && i18n[key] !== undefined && i18n[key] !== "")
            ? i18n[key]
            : (fallback !== undefined ? fallback : key)
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }
    property color accentDim: "#33d8a6ff"
    property color textMain: "#f5f5fa"
    property color dim: "#b5b7c6"
    property color borderColor: "#2dffffff"

    signal closeRequested()

    MouseArea {
        anchors.fill: parent
        onClicked: hkModal.closeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 760)
        implicitHeight: Math.min(parent.height - 48, modalCol.implicitHeight + 28)
        radius: cardRadius
        color: "#f50d101c"
        border.width: 1.4
        border.color: hkModal.accent

        MouseArea { anchors.fill: parent }

        component KeyRow: RowLayout {
            property string keys: ""
            property string desc: ""
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 118
                implicitHeight: 22
                radius: 5
                color: "#22ffffff"
                border.width: 1
                border.color: "#38ffffff"
                Text {
                    anchors.centerIn: parent
                    text: parent.parent.keys
                    color: hkModal.accent
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            Text {
                Layout.fillWidth: true
                text: parent.desc
                color: hkModal.textMain
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        ColumnLayout {
            id: modalCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: "󰌌  " + tr("studio_hk_title", "SONARA STUDIO — HOTKEYS CHEAT-SHEET")
                    color: hkModal.accent
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
                    font.bold: true
                }
                Rectangle {
                    width: 26; height: 24; radius: 6
                    color: clsMa.containsMouse ? "#44ff4d6d" : "#1cffffff"
                    border.width: 1; border.color: clsMa.containsMouse ? "#ff4d6d" : hkModal.borderColor
                    Text { anchors.centerIn: parent; text: "✕"; color: hkModal.textMain; font.pixelSize: 11; font.bold: true }
                    MouseArea { id: clsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hkModal.closeRequested() }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#22ffffff" }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 18
                rowSpacing: 12

                Rectangle {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: c1.implicitHeight + 16
                    radius: 10
                    color: "#12ffffff"
                    border.width: 1; border.color: "#22ffffff"
                    ColumnLayout {
                        id: c1
                        anchors.fill: parent; anchors.margins: 8; spacing: 5
                        Text { text: "󰩨 " + tr("studio_hk_sec_tools", "UNDERLAYER TOOLS (SCENE)"); color: "#7dd3fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        KeyRow { keys: "V"; desc: tr("studio_hk_move", "Move mode (objects, path nodes, RMB lasso)") }
                        KeyRow { keys: "S"; desc: tr("studio_hk_scale", "Scale mode (8 X/Y/corner handles + scale)") }
                        KeyRow { keys: "T"; desc: tr("studio_hk_test", "Test mode (test onClick/onCursor live here!)") }
                        KeyRow { keys: "P / Alt"; desc: tr("studio_hk_pivot", "Scale pivot: ⊕ Center ↔ ◰ Edge") }
                        KeyRow { keys: tr("studio_hk_shift_corner_key", "Shift + corner"); desc: tr("studio_hk_shift_corner", "Free X + Y scale (in Scale mode)") }
                        KeyRow { keys: "0"; desc: tr("studio_hk_reset_scale", "Reset object scale to 1:1") }
                        KeyRow { keys: "RMB Drag"; desc: tr("studio_hk_rmb_drag", "Draw lasso path / delete path node") }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: c2.implicitHeight + 16
                    radius: 10
                    color: "#12ffffff"
                    border.width: 1; border.color: "#22ffffff"
                    ColumnLayout {
                        id: c2
                        anchors.fill: parent; anchors.margins: 8; spacing: 5
                        Text { text: "󰌨 " + tr("studio_hk_sec_layers", "LAYERS & OBJECTS"); color: "#a6e3a1"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        KeyRow { keys: "Ctrl+C / V"; desc: tr("studio_hk_copy_paste", "Copy / Paste selected layer") }
                        KeyRow { keys: "Ctrl+D"; desc: tr("studio_hk_dup", "Duplicate selected layer") }
                        KeyRow { keys: "Del / Bksp"; desc: tr("studio_hk_del", "Delete selected layer") }
                        KeyRow { keys: "Ctrl+Z"; desc: tr("studio_hk_undo", "Undo last action (30 steps)") }
                        KeyRow { keys: "Ctrl+Y"; desc: tr("studio_hk_redo", "Redo action (Ctrl+Shift+Z)") }
                        KeyRow { keys: "Arrows / +Shift"; desc: tr("studio_hk_nudge", "Nudge layer by 5px / 20px") }
                        KeyRow { keys: "H  ·  [ / ]"; desc: tr("studio_hk_hide_z", "Hide layer · Move Z-order down/up") }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: c3.implicitHeight + 16
                    radius: 10
                    color: "#12ffffff"
                    border.width: 1; border.color: "#22ffffff"
                    ColumnLayout {
                        id: c3
                        anchors.fill: parent; anchors.margins: 8; spacing: 5
                        Text { text: "󰒓 " + tr("studio_hk_sec_studio", "STUDIO & WORKSPACE"); color: "#f9e2af"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        KeyRow { keys: "Shift+Tab"; desc: tr("studio_hk_switch_mode", "Switch Stage ↔ Underlayer") }
                        KeyRow { keys: "Ctrl+S"; desc: tr("studio_hk_save", "Save canvas (main.qml + studio.json)") }
                        KeyRow { keys: "Ctrl+R"; desc: tr("studio_hk_reload", "Recompile & hot-reload scene") }
                        KeyRow { keys: "F1 / ?"; desc: tr("studio_hk_toggle_help", "Open / close this hotkeys cheat-sheet") }
                        KeyRow { keys: "Esc"; desc: tr("studio_hk_esc", "Close modal / clear layer selection") }
                        KeyRow { keys: "Ctrl+Q"; desc: tr("studio_hk_quit", "Quit Sonara Studio") }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: c4.implicitHeight + 16
                    radius: 10
                    color: "#12ffffff"
                    border.width: 1; border.color: "#22ffffff"
                    ColumnLayout {
                        id: c4
                        anchors.fill: parent; anchors.margins: 8; spacing: 5
                        Text { text: "󰅩 " + tr("studio_hk_sec_code", "SPLIT CODE EDITOR"); color: "#f472b6"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        KeyRow { keys: "F12 / gd"; desc: tr("studio_hk_goto_def", "Go to Definition (Ctrl+Click)") }
                        KeyRow { keys: "Alt+F12 / K"; desc: tr("studio_hk_peek_def", "Peek Definition under cursor") }
                        KeyRow { keys: "Alt+← / Ctrl+O"; desc: tr("studio_hk_jump_back", "Jump Back") }
                        KeyRow { keys: "Ctrl+Space"; desc: tr("studio_hk_complete", "CANVAS_API autocomplete") }
                        KeyRow { keys: "Esc (Nvim)"; desc: tr("studio_hk_vim_esc", "Return to Normal mode in Vim mode") }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: tr("studio_hk_footer", "Object hotkeys are active outside text fields (click the canvas to unfocus inputs). Esc — close.")
                color: hkModal.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 9
            }
        }
    }
}
