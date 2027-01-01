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
    property string publishMode: "local" // "local" | "git"

    property string resultZip: ""
    property string resultSha: ""
    property string resultInfo: ""
    property string resultError: ""
    property string resultPublishNote: ""
    property var resultCatalogEntry: null

    property string repoPath: ""
    property string repoBranch: "workshop"
    property string repoRemote: "origin"
    property bool autoPush: true
    property string githubRepo: "D1maS22/Sonara"
    property bool repoReady: false
    property string repoStatusText: ""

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
    signal publishSubmitted(var meta)
    signal pickRepoRequested()
    signal repoConfigChanged(var cfg)
    signal openFolderRequested(string path)
    signal copyJsonRequested(var entry)
    signal submitGithubRequested(var info)

    function loadFromManifest(cid, man, caps) {
        canvasId = cid || ""
        resultZip = ""
        resultSha = ""
        resultInfo = ""
        resultError = ""
        resultPublishNote = ""
        resultCatalogEntry = null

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

    function applyPublishConfig(cfg, st) {
        if (cfg) {
            repoPath = cfg.repoPath !== undefined ? String(cfg.repoPath) : repoPath
            repoBranch = cfg.branch ? String(cfg.branch) : "workshop"
            repoRemote = cfg.remote ? String(cfg.remote) : "origin"
            autoPush = cfg.autoPush !== undefined ? !!cfg.autoPush : true
            if (cfg.githubRepo) githubRepo = String(cfg.githubRepo)
            if (repoField.text !== repoPath) repoField.text = repoPath
            if (branchField.text !== repoBranch) branchField.text = repoBranch
            if (remoteField.text !== repoRemote) remoteField.text = repoRemote
        }
        if (st) {
            repoReady = !!st.ready
            repoStatusText = String(st.detail || "")
        }
    }

    function buildPayload() {
        return {
            title: titleField.text.trim(),
            version: verField.text.trim() || "1.0.0",
            author: authorField.text.trim() || "Local",
            description: descField.text.trim(),
            tags: tagsField.text.trim(),
            autoCapturePreview: expModal.autoCapturePreview,
            includeStudioJson: expModal.includeStudioJson,
            repoPath: repoField.text.trim(),
            branch: branchField.text.trim() || "workshop",
            remote: remoteField.text.trim() || "origin",
            autoPush: expModal.autoPush
        }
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
        width: Math.min(parent.width - 40, 580)
        height: Math.min(parent.height - 40, expCol.implicitHeight + 28)
        radius: cardRadius
        color: "#f50d101b"
        border.width: 1.5
        border.color: expModal.accent
        clip: true
        MouseArea { anchors.fill: parent }

        Flickable {
            anchors.fill: parent
            anchors.margins: 14
            contentWidth: width
            contentHeight: expCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: expCol
                width: parent.width
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: "󰏗  " + tr("studio_export_title", "Export Workshop Package") + " · " + expModal.canvasId
                        color: expModal.textMain
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 13
                        font.bold: true
                        elide: Text.ElideRight
                    }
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
                        Layout.preferredWidth: 155; spacing: 3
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

                Rectangle { Layout.fillWidth: true; height: 1; color: "#22ffffff"; Layout.topMargin: 2 }

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Text {
                        text: tr("studio_pub_target", "Publish Target:")
                        color: expModal.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                    }
                    ExpBtn {
                        btnH: 24
                        text: "󰏗 " + tr("studio_pub_tab_local", "Local .zip + GitHub")
                        active: expModal.publishMode === "local"
                        onClicked: expModal.publishMode = "local"
                    }
                    ExpBtn {
                        btnH: 24
                        text: "󰊢 " + tr("studio_pub_tab_git", "Direct Git Workshop")
                        active: expModal.publishMode === "git"
                        onClicked: expModal.publishMode = "git"
                    }
                    Item { Layout.fillWidth: true }
                }

                Rectangle {
                    visible: expModal.publishMode === "git"
                    Layout.fillWidth: true
                    implicitHeight: gitCol.implicitHeight + 16
                    radius: 8
                    color: "#14ffffff"
                    border.width: 1
                    border.color: expModal.repoReady ? "#5522c55e" : expModal.borderColor

                    ColumnLayout {
                        id: gitCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: tr("studio_pub_repo", "Local Workshop Git Folder"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    TextField {
                                        id: repoField
                                        Layout.fillWidth: true; implicitHeight: 26
                                        placeholderText: "~/Projects/sonara-workshop"
                                        color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                        background: Rectangle { radius: 6; color: "#18ffffff"; border.width: 1; border.color: repoField.activeFocus ? expModal.accent : expModal.borderColor }
                                        onEditingFinished: expModal.repoConfigChanged({
                                            repoPath: repoField.text.trim(),
                                            branch: branchField.text.trim() || "workshop",
                                            remote: remoteField.text.trim() || "origin",
                                            autoPush: expModal.autoPush
                                        })
                                    }
                                    ExpBtn {
                                        btnH: 26
                                        text: "󰉋 " + tr("studio_pub_browse", "Browse")
                                        enabledBtn: !expModal.busy
                                        onClicked: expModal.pickRepoRequested()
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            ColumnLayout {
                                Layout.preferredWidth: 115; spacing: 2
                                Text { text: tr("studio_pub_branch", "Branch"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                TextField {
                                    id: branchField; Layout.fillWidth: true; implicitHeight: 25
                                    text: "workshop"
                                    color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                    background: Rectangle { radius: 6; color: "#18ffffff"; border.width: 1; border.color: branchField.activeFocus ? expModal.accent : expModal.borderColor }
                                    onEditingFinished: expModal.repoConfigChanged({
                                        repoPath: repoField.text.trim(),
                                        branch: branchField.text.trim() || "workshop",
                                        remote: remoteField.text.trim() || "origin",
                                        autoPush: expModal.autoPush
                                    })
                                }
                            }
                            ColumnLayout {
                                Layout.preferredWidth: 95; spacing: 2
                                Text { text: tr("studio_pub_remote", "Remote"); color: expModal.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                TextField {
                                    id: remoteField; Layout.fillWidth: true; implicitHeight: 25
                                    text: "origin"
                                    color: expModal.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                    background: Rectangle { radius: 6; color: "#18ffffff"; border.width: 1; border.color: remoteField.activeFocus ? expModal.accent : expModal.borderColor }
                                    onEditingFinished: expModal.repoConfigChanged({
                                        repoPath: repoField.text.trim(),
                                        branch: branchField.text.trim() || "workshop",
                                        remote: remoteField.text.trim() || "origin",
                                        autoPush: expModal.autoPush
                                    })
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: " "; font.pixelSize: 9 }
                                ExpBtn {
                                    btnH: 25
                                    text: (expModal.autoPush ? "✓ " : "○ ") + tr("studio_pub_autopush", "Auto-push to remote")
                                    active: expModal.autoPush
                                    onClicked: {
                                        expModal.autoPush = !expModal.autoPush
                                        expModal.repoConfigChanged({
                                            repoPath: repoField.text.trim(),
                                            branch: branchField.text.trim() || "workshop",
                                            remote: remoteField.text.trim() || "origin",
                                            autoPush: expModal.autoPush
                                        })
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: (expModal.repoReady ? "✓ " : "⚠ ") + (expModal.repoStatusText || tr("studio_pub_repo_empty", "Select local workshop git directory"))
                            color: expModal.repoReady ? "#86efac" : "#fde68a"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Rectangle {
                    visible: expModal.resultZip !== "" || expModal.resultError !== ""
                    Layout.fillWidth: true
                    implicitHeight: resCol.implicitHeight + 12
                    radius: 8
                    color: expModal.resultError !== "" ? "#38ff4d6d" : "#2222c55e"
                    border.width: 1
                    border.color: expModal.resultError !== "" ? "#ccff4d6d" : "#8822c55e"

                    ColumnLayout {
                        id: resCol
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 6

                        TextEdit {
                            id: resTxt
                            Layout.fillWidth: true
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.WrapAnywhere
                            color: expModal.resultError !== "" ? "#ffe4e6" : "#dcfce7"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            text: expModal.resultError !== ""
                                ? ("⚠ " + expModal.resultError)
                                : ((expModal.resultPublishNote !== "" ? ("✓ " + expModal.resultPublishNote + "\n") : "")
                                   + "✓ Exported: " + expModal.resultZip + "\n" + expModal.resultInfo + "\nSHA-256: " + expModal.resultSha)
                        }

                        Flow {
                            visible: expModal.resultZip !== "" && expModal.resultError === ""
                            Layout.fillWidth: true
                            spacing: 6

                            ExpBtn {
                                btnH: 24
                                text: "󰉋 " + tr("studio_pub_btn_open_dir", "Open Folder")
                                onClicked: expModal.openFolderRequested(expModal.resultZip)
                            }
                            ExpBtn {
                                btnH: 24
                                visible: expModal.resultCatalogEntry !== null
                                text: "󰆏 " + tr("studio_pub_btn_copy_json", "Copy JSON")
                                onClicked: expModal.copyJsonRequested(expModal.resultCatalogEntry)
                            }
                            ExpBtn {
                                btnH: 24
                                visible: expModal.resultCatalogEntry !== null
                                text: "󰊤 " + tr("studio_pub_btn_submit_gh", "Submit to GitHub")
                                onClicked: expModal.submitGithubRequested({
                                    zipPath: expModal.resultZip,
                                    catalogEntry: expModal.resultCatalogEntry,
                                    githubRepo: expModal.githubRepo
                                })
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Item { Layout.fillWidth: true }
                    ExpBtn { text: tr("studio_btn_close", "Close"); enabledBtn: !expModal.busy; onClicked: expModal.closeRequested() }
                    ExpBtn {
                        visible: expModal.publishMode === "local"
                        text: expModal.busy ? tr("studio_export_packing", "Packing...") : "󰏗  " + tr("studio_export_build", "Build & Export .zip")
                        active: true
                        enabledBtn: !expModal.busy && expModal.sandboxSafe
                        onClicked: expModal.exportSubmitted(expModal.buildPayload())
                    }
                    ExpBtn {
                        visible: expModal.publishMode === "git"
                        text: expModal.busy
                            ? tr("studio_pub_publishing", "Publishing...")
                            : (expModal.autoPush
                                ? ("󰐊  " + tr("studio_pub_btn_publish", "Build & Publish"))
                                : ("󰜘  " + tr("studio_pub_btn_commit", "Build & Commit")))
                        active: true
                        enabledBtn: !expModal.busy && expModal.sandboxSafe && expModal.repoReady
                        onClicked: expModal.publishSubmitted(expModal.buildPayload())
                    }
                }
            }
        }
    }
}
