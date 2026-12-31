import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Rectangle {
    id: expModal
    anchors.fill: parent
    color: "#9904060c"

    property string canvasId: ""
    property bool sandboxSafe: true
    property var sandboxIssues: []
    property bool busy: false
    property bool autoCapturePreview: true
    property bool includeStudioJson: true
    property string resultZip: ""
    property string resultSha: ""
    property string resultInfo: ""
    property string resultError: ""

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
    property color accentDim: "#40d8a6ff"
    property color dim: "#c5c6d0"
    property color textMain: "#f5f5fa"
    property color textOnAccent: "#0d0f16"
    property color borderColor: "#28ffffff"

    signal closeRequested()
    signal exportSubmitted(var meta)

    function loadFromManifest(cid, man, caps) {
        canvasId = cid || ""
        resultZip = ""
        resultSha = ""
        resultInfo = ""
        resultError = ""

        let t = cid || ""
        if (man && man.title) {
            t = (typeof man.title === "object") ? (man.title.en || man.title.ru || cid) : String(man.title)
        }
        let d = ""
        if (man && man.description) {
            d = (typeof man.description === "object") ? (man.description.en || man.description.ru || "") : String(man.description)
        }
        const tagSet = {}
        const tagsArr = (man && Array.isArray(man.tags)) ? man.tags : []
        for (let i = 0; i < tagsArr.length; i++) tagSet[String(tagsArr[i]).toLowerCase()] = true
        if (caps && caps.clickSeq) tagSet["clicks"] = true
        if (caps && caps.bars) tagSet["audio"] = true
        if (caps && caps.cursorX) tagSet["interactive"] = true

        titleField.text = t
        verField.text = (man && man.version) ? String(man.version) : "1.0.0"
        authorField.text = (man && man.author) ? String(man.author) : "Local"
        descField.text = d
        tagsField.text = Object.keys(tagSet).join(", ")
    }

    component ExpBtn: Rectangle {
        id: eb
        property string text: ""
        property bool active: false
        property bool enabledBtn: true
        property int btnH: 28
        signal clicked()
        implicitHeight: btnH
        implicitWidth: Math.max(btnH, ebLbl.implicitWidth + 16)
        radius: 7
        opacity: enabledBtn ? 1.0 : 0.45
        color: active ? expModal.accent : (ebMa.containsMouse ? "#28ffffff" : "#16ffffff")
        border.width: active ? 0 : 1
        border.color: expModal.borderColor
        Text {
            id: ebLbl
            anchors.centerIn: parent
            text: eb.text
            color: eb.active ? expModal.textOnAccent : expModal.textMain
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
            font.bold: eb.active
        }
        MouseArea { id: ebMa; anchors.fill: parent; enabled: eb.enabledBtn; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: eb.clicked() }
    }

    MouseArea { anchors.fill: parent; onClicked: if (!expModal.busy) expModal.closeRequested() }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 520)
        height: Math.min(parent.height - 48, expCol.implicitHeight + 28)
        radius: cardRadius
        color: "#f50d101b"
        border.width: 1.5
        border.color: expModal.accent
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: expCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text { Layout.fillWidth: true; text: "󰏗  " + tr("studio_export_title", "Export Workshop Package") + " · " + expModal.canvasId; color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                Rectangle {
                    radius: 999
                    color: expModal.sandboxSafe ? "#2822c55e" : "#38ff4d6d"
                    border.width: 1
                    border.color: expModal.sandboxSafe ? "#8822c55e" : "#ccff4d6d"
                    implicitHeight: 20
                    implicitWidth: sBadge.implicitWidth + 12
                    Text {
                        id: sBadge
                        anchors.centerIn: parent
                        text: expModal.sandboxSafe ? "✓ " + tr("studio_export_sandbox_ok", "Sandbox OK") : "⚠ " + tr("studio_export_sandbox_blocked", "Sandbox Blocked")
                        color: expModal.sandboxSafe ? "#86efac" : "#fda4af"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: tr("studio_export_field_title", "Title"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                    TextField {
                        id: titleField; Layout.fillWidth: true; implicitHeight: 28
                        color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                        background: Rectangle { radius: 7; color: "#18ffffff"; border.width: 1; border.color: titleField.activeFocus ? expModal.accent : expModal.borderColor }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 100; spacing: 3
                    Text { text: tr("studio_export_field_version", "Version"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                    TextField {
                        id: verField; Layout.fillWidth: true; implicitHeight: 28
                        color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                        background: Rectangle { radius: 7; color: "#18ffffff"; border.width: 1; border.color: verField.activeFocus ? expModal.accent : expModal.borderColor }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                ColumnLayout {
                    Layout.preferredWidth: 150; spacing: 3
                    Text { text: tr("studio_export_field_author", "Author"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                    TextField {
                        id: authorField; Layout.fillWidth: true; implicitHeight: 28
                        color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                        background: Rectangle { radius: 7; color: "#18ffffff"; border.width: 1; border.color: authorField.activeFocus ? expModal.accent : expModal.borderColor }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 3
                    Text { text: tr("studio_export_field_tags", "Tags (comma-separated, auto-detects clicks/audio)"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                    TextField {
                        id: tagsField; Layout.fillWidth: true; implicitHeight: 28
                        color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                        background: Rectangle { radius: 7; color: "#18ffffff"; border.width: 1; border.color: tagsField.activeFocus ? expModal.accent : expModal.borderColor }
                    }
                }
            }

            Text { text: tr("studio_export_field_desc", "Description"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
            TextField {
                id: descField; Layout.fillWidth: true; implicitHeight: 30
                color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                placeholderText: tr("studio_export_desc_ph", "Short description for Sonara Workshop...")
                background: Rectangle { radius: 7; color: "#18ffffff"; border.width: 1; border.color: descField.activeFocus ? expModal.accent : expModal.borderColor }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 6
                ExpBtn {
                    btnH: 24
                    text: (expModal.autoCapturePreview ? "✓ " : "○ ") + tr("studio_export_autosnap", "Auto-snap preview.png (640×360)")
                    active: expModal.autoCapturePreview
                    onClicked: expModal.autoCapturePreview = !expModal.autoCapturePreview
                }
                ExpBtn {
                    btnH: 24
                    text: (expModal.includeStudioJson ? "✓ " : "○ ") + tr("studio_export_include_json", "Include studio.json")
                    active: expModal.includeStudioJson
                    onClicked: expModal.includeStudioJson = !expModal.includeStudioJson
                }
            }

            Rectangle {
                visible: expModal.resultZip !== "" || expModal.resultError !== ""
                Layout.fillWidth: true
                implicitHeight: resTxt.implicitHeight + 12
                radius: 8
                color: expModal.resultError !== "" ? "#38ff4d6d" : "#2222c55e"
                border.width: 1
                border.color: expModal.resultError !== "" ? "#ccff4d6d" : "#8822c55e"
                TextEdit {
                    id: resTxt
                    anchors.fill: parent
                    anchors.margins: 6
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    color: expModal.resultError !== "" ? "#ffe4e6" : "#dcfce7"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 9
                    text: expModal.resultError !== ""
                        ? ("⚠ " + expModal.resultError)
                        : ("✓ Exported: " + expModal.resultZip + "\n" + expModal.resultInfo + "\nSHA-256: " + expModal.resultSha)
                }
            }

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Item { Layout.fillWidth: true }
                ExpBtn { text: tr("studio_btn_close", "Close"); enabledBtn: !expModal.busy; onClicked: expModal.closeRequested() }
                ExpBtn {
                    text: expModal.busy ? tr("studio_export_packing", "Packing...") : "󰏗  " + tr("studio_export_build", "Build & Export .zip")
                    active: true
                    enabledBtn: !expModal.busy && expModal.sandboxSafe
                    onClicked: {
                        expModal.exportSubmitted({
                            title: titleField.text.trim(),
                            version: verField.text.trim() || "1.0.0",
                            author: authorField.text.trim() || "Local",
                            description: descField.text.trim(),
                            tags: tagsField.text.trim(),
                            autoCapturePreview: expModal.autoCapturePreview,
                            includeStudioJson: expModal.includeStudioJson
                        })
                    }
                }
            }
        }
    }
}
