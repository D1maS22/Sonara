import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.core

Item {
    id: cnRoot

    property string mode: "clip"        // "clip" | "notes"
    property bool activeView: true
    readonly property bool inputFocused: clipSearchField.activeFocus || noteAddField.activeFocus

    readonly property bool isCyber: AppState.profileName === "cyber-hud"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isMaterial: AppState.profileName === "chroma-stack"

    function mixOp(scaleBase, accMix) {
        const b = AppState.themeBg
        const a = AppState.accent
        return Qt.rgba(
            Math.max(0, Math.min(1, b.r * scaleBase * (1 - accMix) + a.r * accMix)),
            Math.max(0, Math.min(1, b.g * scaleBase * (1 - accMix) + a.g * accMix)),
            Math.max(0, Math.min(1, b.b * scaleBase * (1 - accMix) + a.b * accMix)),
            1.0
        )
    }

    readonly property color cardBg: isMaterial ? mixOp(0.96, 0.24) : (isCyber ? "#0dffffff" : "#380a0c12")
    readonly property color cardHover: isMaterial ? mixOp(0.96, 0.34) : AppState.accentDim
    readonly property color inputBg: isMaterial ? mixOp(0.58, 0.14) : (isCyber ? "#0dffffff" : "#440a0c12")
    readonly property color cardBorder: isMaterial ? "transparent" : (isCyber ? "#1affffff" : "#26ffffff")
    readonly property color inkMain: "#f5f5fa"
    readonly property color inkOnAcc: ((0.299 * AppState.accent.r + 0.587 * AppState.accent.g + 0.114 * AppState.accent.b) > 0.54) ? "#0f0f14" : "#fafaff"
    readonly property int cardRad: isFlux ? 18 : (isMaterial ? 14 : 8)
    readonly property int ctrlRad: isFlux ? 16 : (isMaterial ? 12 : 8)

    readonly property string toolPath: AppState.scriptsDir + "/clip_notes_tool.py"

    property bool hasCliphist: true
    property var clipItems: []
    property string clipFilter: ""
    property bool wipeConfirm: false

    property var noteItems: []
    property string pendingNotePayload: ""

    readonly property bool hasDoneNotes: {
        for (let i = 0; i < noteItems.length; i++) {
            if (noteItems[i].done) return true
        }
        return false
    }

    readonly property var filteredClips: {
        const q = clipFilter.trim().toLowerCase()
        if (!q) return clipItems
        return clipItems.filter(it => (it.preview || "").toLowerCase().indexOf(q) !== -1)
    }

    function refreshClip() {
        if (clipListProc.running) clipListProc.running = false
        clipListProc.running = true
    }

    function refreshNotes() {
        if (notesListProc.running) notesListProc.running = false
        notesListProc.running = true
    }

    function copyClip(cid) {
        if (clipActProc.running) clipActProc.running = false
        clipActProc.kind = "copy"
        clipActProc.command = ["python3", toolPath, "clip-copy", String(cid)]
        clipActProc.running = true
    }

    function deleteClip(cid) {
        if (clipActProc.running) clipActProc.running = false
        clipActProc.kind = "del"
        clipActProc.command = ["python3", toolPath, "clip-del", String(cid)]
        clipActProc.running = true
    }

    function requestWipeClip() {
        if (!wipeConfirm) {
            wipeConfirm = true
            wipeConfirmTimer.restart()
            return
        }
        wipeConfirm = false
        wipeConfirmTimer.stop()
        if (clipActProc.running) clipActProc.running = false
        clipActProc.kind = "wipe"
        clipActProc.command = ["python3", toolPath, "clip-wipe"]
        clipActProc.running = true
    }

    function addNote(rawText) {
        const txt = String(rawText || "").trim()
        if (!txt) return
        noteAddField.text = ""
        pendingNotePayload = JSON.stringify({ text: txt })
        if (noteAddProc.running) noteAddProc.running = false
        noteAddProc.running = true
    }

    function mutateNote(cmd, nid) {
        if (noteMutProc.running) noteMutProc.running = false
        const args = ["python3", toolPath, cmd]
        if (nid) args.push(String(nid))
        noteMutProc.command = args
        noteMutProc.running = true
    }

    Component.onCompleted: {
        if (activeView) {
            if (mode === "clip") refreshClip()
            else refreshNotes()
        }
    }

    onActiveViewChanged: {
        if (activeView) {
            if (mode === "clip") refreshClip()
            else refreshNotes()
        }
    }

    onModeChanged: {
        if (activeView) {
            if (mode === "clip") refreshClip()
            else refreshNotes()
        }
    }

    Timer { id: wipeConfirmTimer; interval: 2800; onTriggered: cnRoot.wipeConfirm = false }

    Process {
        id: clipListProc
        command: ["python3", cnRoot.toolPath, "clip-list"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    cnRoot.hasCliphist = d.hasCliphist !== false
                    cnRoot.clipItems = d.items || []
                } catch (e) {}
            }
        }
    }

    Process {
        id: clipActProc
        property string kind: ""
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok && clipActProc.kind === "copy") {
                        AppState.triggerToast("󰅌", AppState.tr("clip_copied", "Скопировано в буфер"), false, false)
                    }
                } catch (e) {}
            }
        }
        onExited: if (kind === "del" || kind === "wipe") cnRoot.refreshClip()
    }

    Process {
        id: notesListProc
        command: ["python3", cnRoot.toolPath, "notes-list"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    cnRoot.noteItems = d.items || []
                } catch (e) {}
            }
        }
    }

    Process {
        id: noteAddProc
        command: ["python3", cnRoot.toolPath, "notes-add"]
        stdinEnabled: true
        onStarted: {
            if (cnRoot.pendingNotePayload.length > 0) {
                noteAddProc.write(cnRoot.pendingNotePayload + "\n")
                cnRoot.pendingNotePayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.items) cnRoot.noteItems = d.items
                } catch (e) {}
            }
        }
    }

    Process {
        id: noteMutProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.items) cnRoot.noteItems = d.items
                } catch (e) {}
            }
        }
    }

    component MiniBtn: Rectangle {
        id: mbtn
        property string text: ""
        property bool active: false
        property bool danger: false
        signal clicked()
        implicitHeight: 30
        implicitWidth: Math.max(30, mbtnLbl.implicitWidth + 16)
        radius: cnRoot.ctrlRad
        color: danger
            ? (mbMa.containsMouse ? "#ccff4d6d" : "#44ff4d6d")
            : (active ? AppState.accent : (mbMa.containsMouse ? cnRoot.cardHover : cnRoot.cardBg))
        border.width: cnRoot.isMaterial ? 0 : 1
        border.color: danger ? "#ff4d6d" : (active ? AppState.accent : cnRoot.cardBorder)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            id: mbtnLbl
            anchors.centerIn: parent
            text: mbtn.text
            color: (mbtn.active && !mbtn.danger) ? cnRoot.inkOnAcc : cnRoot.inkMain
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11; font.bold: true
        }
        MouseArea { id: mbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mbtn.clicked() }
    }

    // =========================================================================
    // РЕЖИМ 1: БУФЕР ОБМЕНА (CLIPHIST)
    // =========================================================================
    ColumnLayout {
        visible: cnRoot.mode === "clip"
        anchors.fill: parent
        spacing: 7

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            TextField {
                id: clipSearchField
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                placeholderText: AppState.tr("clip_search", "Поиск в буфере...")
                placeholderTextColor: AppState.dim
                color: cnRoot.inkMain
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                leftPadding: 12; rightPadding: 12
                text: cnRoot.clipFilter
                onTextChanged: cnRoot.clipFilter = text
                background: Rectangle {
                    radius: cnRoot.ctrlRad
                    color: cnRoot.inputBg
                    border.width: cnRoot.isMaterial ? 0 : 1
                    border.color: clipSearchField.activeFocus ? AppState.accent : cnRoot.cardBorder
                }
            }

            MiniBtn {
                implicitHeight: 32; implicitWidth: 32
                text: "󰑓"
                onClicked: cnRoot.refreshClip()
            }

            MiniBtn {
                visible: cnRoot.clipItems.length > 0
                implicitHeight: 32
                danger: cnRoot.wipeConfirm
                text: cnRoot.wipeConfirm ? AppState.tr("common_sure", "Точно?") : "󰆴"
                onClicked: cnRoot.requestWipeClip()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                visible: !cnRoot.hasCliphist
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: AppState.tr("clip_no_cliphist", "cliphist не установлен\n(pacman -S cliphist)")
                color: AppState.dim
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
            }

            Text {
                visible: cnRoot.hasCliphist && cnRoot.filteredClips.length === 0
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: cnRoot.clipFilter.trim().length > 0
                    ? AppState.tr("pkg_not_found", "Ничего не найдено")
                    : AppState.tr("clip_empty", "История буфера пуста")
                color: AppState.dim
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
            }

            ListView {
                visible: cnRoot.hasCliphist && cnRoot.filteredClips.length > 0
                anchors.fill: parent
                clip: true
                spacing: 6
                model: cnRoot.filteredClips

                delegate: Rectangle {
                    id: clipCard
                    required property var modelData
                    width: ListView.view.width
                    height: Math.max(40, clipTxt.implicitHeight + 16)
                    radius: cnRoot.cardRad
                    color: cMa.containsMouse ? cnRoot.cardHover : cnRoot.cardBg
                    border.width: cnRoot.isMaterial ? 0 : 1
                    border.color: cMa.containsMouse ? AppState.accent : cnRoot.cardBorder
                    Behavior on color { ColorAnimation { duration: 110 } }

                    MouseArea {
                        id: cMa
                        anchors.fill: parent
                        anchors.rightMargin: 30
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cnRoot.copyClip(clipCard.modelData.id)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 6
                        spacing: 8

                        Text {
                            text: clipCard.modelData.isImage ? "󰋩" : "󰅌"
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13
                        }

                        Text {
                            id: clipTxt
                            Layout.fillWidth: true
                            text: clipCard.modelData.preview || ""
                            color: cnRoot.inkMain
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24
                            radius: cnRoot.isFlux ? 12 : 6
                            color: cDelMa.containsMouse ? "#44ff4d6d" : "transparent"
                            Text {
                                anchors.centerIn: parent; text: "󰅖"
                                color: cDelMa.containsMouse ? "#ff6b81" : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            }
                            MouseArea {
                                id: cDelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: cnRoot.deleteClip(clipCard.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // РЕЖИМ 2: БЫСТРЫЕ ЗАМЕТКИ И ЧЕК-ЛИСТ
    // =========================================================================
    ColumnLayout {
        visible: cnRoot.mode === "notes"
        anchors.fill: parent
        spacing: 7

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            TextField {
                id: noteAddField
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                placeholderText: AppState.tr("notes_placeholder", "Новая заметка или задача...")
                placeholderTextColor: AppState.dim
                color: cnRoot.inkMain
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                leftPadding: 12; rightPadding: 12
                background: Rectangle {
                    radius: cnRoot.ctrlRad
                    color: cnRoot.inputBg
                    border.width: cnRoot.isMaterial ? 0 : 1
                    border.color: noteAddField.activeFocus ? AppState.accent : cnRoot.cardBorder
                }
                onAccepted: cnRoot.addNote(text)
            }

            MiniBtn {
                implicitHeight: 34; implicitWidth: 34
                active: true
                text: "󰐕"
                onClicked: cnRoot.addNote(noteAddField.text)
            }
        }

        RowLayout {
            visible: cnRoot.hasDoneNotes
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            MiniBtn {
                implicitHeight: 24
                text: "󰆴 " + AppState.tr("notes_clear_done", "Очистить выполненные")
                onClicked: cnRoot.mutateNote("notes-clear-done", "")
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Text {
                visible: cnRoot.noteItems.length === 0
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                text: AppState.tr("notes_empty", "Заметок пока нет.\nНапиши сверху и нажми Enter.")
                color: AppState.dim
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
            }

            ListView {
                visible: cnRoot.noteItems.length > 0
                anchors.fill: parent
                clip: true
                spacing: 6
                model: cnRoot.noteItems

                delegate: Rectangle {
                    id: noteCard
                    required property var modelData
                    readonly property bool isDone: !!modelData.done
                    readonly property bool isPinned: !!modelData.pinned
                    width: ListView.view.width
                    height: Math.max(44, noteCol.implicitHeight + 16)
                    radius: cnRoot.cardRad
                    color: isPinned ? cnRoot.cardHover : cnRoot.cardBg
                    opacity: isDone ? 0.62 : 1.0
                    border.width: cnRoot.isMaterial ? 0 : 1
                    border.color: isPinned ? AppState.accent : cnRoot.cardBorder

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 6
                        spacing: 8

                        Text {
                            text: noteCard.isDone ? "󰄲" : "󰄱"
                            color: noteCard.isDone ? "#50fa7b" : AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 16
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                onClicked: cnRoot.mutateNote("notes-toggle", noteCard.modelData.id)
                            }
                        }

                        Column {
                            id: noteCol
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                width: parent.width
                                text: noteCard.modelData.text || ""
                                color: cnRoot.inkMain
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                font.strikeout: noteCard.isDone
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                visible: !!(noteCard.modelData.ts && noteCard.modelData.ts.length > 0)
                                text: noteCard.modelData.ts || ""
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24
                            radius: cnRoot.isFlux ? 12 : 6
                            color: noteCard.isPinned ? AppState.accentDim : (nPinMa.containsMouse ? "#1affffff" : "transparent")
                            Text {
                                anchors.centerIn: parent; text: "󰐃"
                                color: noteCard.isPinned ? AppState.accent : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            }
                            MouseArea {
                                id: nPinMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: cnRoot.mutateNote("notes-pin", noteCard.modelData.id)
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 24; Layout.preferredHeight: 24
                            radius: cnRoot.isFlux ? 12 : 6
                            color: nDelMa.containsMouse ? "#44ff4d6d" : "transparent"
                            Text {
                                anchors.centerIn: parent; text: "󰅖"
                                color: nDelMa.containsMouse ? "#ff6b81" : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            }
                            MouseArea {
                                id: nDelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: cnRoot.mutateNote("notes-del", noteCard.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
