import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    id: aiPane

    property string aiName: "Sonara AI"
    property string aiBadge: "AI"
    property var providers: []
    property string selectedProvider: "auto"
    property string assistMode: "guide"   // "guide" | "preset" | "raw"
    property bool presetMerge: false
    property bool busy: false
    property bool autoFix: true
    property int fixAttempt: 0
    property int maxFixAttempts: 3
    property bool canRevert: false
    property bool hasError: false
    property string contextSummary: "Canvas ready"
    property string logText: tr("studio_ai_intro", "Ask how anything works in Guide mode, build an editable Underlayer Preset, or generate Raw QML.")
    property var suggestedActions: []     // [{ label, cmd }]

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
    property color cardBg: "#20ffffff"

    signal assistRequested(string mode, string prompt, string provider, bool mergePreset)
    signal uiActionRequested(string cmdJson)
    signal generateRequested(string prompt, string provider)
    signal fixErrorRequested(string provider)
    signal revertRequested()
    signal refreshProvidersRequested()

    component AiBtn: Rectangle {
        id: ab
        property string text: ""
        property bool active: false
        property bool danger: false
        property bool enabledBtn: true
        property int btnH: 24
        signal clicked()
        implicitHeight: btnH
        implicitWidth: Math.max(btnH, abLbl.implicitWidth + 12)
        radius: 6
        opacity: enabledBtn ? 1.0 : 0.45
        color: danger ? "#28ff4d6d" : (active ? aiPane.accent : (abMa.containsMouse ? "#28ffffff" : "#14ffffff"))
        border.width: active ? 0 : 1
        border.color: danger ? "#aaff4d6d" : aiPane.borderColor
        Text {
            id: abLbl
            anchors.centerIn: parent
            text: ab.text
            color: ab.danger ? "#ffd6df" : (ab.active ? aiPane.textOnAccent : aiPane.textMain)
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 10
            font.bold: ab.active
        }
        MouseArea {
            id: abMa
            anchors.fill: parent
            enabled: ab.enabledBtn
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ab.clicked()
        }
    }

    Flickable {
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: aiCol.implicitHeight

        ColumnLayout {
            id: aiCol
            width: parent.width
            spacing: 8

            // 1. Шапка ассистента + 3 режима (Guide | Preset | Raw QML)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: hdrCol.implicitHeight + 14
                radius: 10
                color: aiPane.cardBg
                border.width: 1
                border.color: aiPane.borderColor

                ColumnLayout {
                    id: hdrCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle {
                            width: 24; height: 24; radius: 7
                            color: aiPane.accentDim
                            border.width: 1; border.color: aiPane.accent
                            Text { anchors.centerIn: parent; text: aiPane.aiBadge; color: aiPane.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 0
                            Text { text: aiPane.aiName + " Studio API"; color: aiPane.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: aiPane.providers.length > 0 ? (aiPane.providers.length + " " + tr("studio_ai_backends", "backend(s)") + " · " + aiPane.contextSummary) : (tr("studio_ai_offline", "Offline Guide/Preset") + " · " + aiPane.contextSummary)
                                color: aiPane.providers.length > 0 ? "#86efac" : "#f9e2af"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 8
                            }
                        }
                        AiBtn { btnH: 22; text: "󰑓"; onClicked: aiPane.refreshProvidersRequested() }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        AiBtn { Layout.fillWidth: true; btnH: 23; text: "󰋗 " + tr("studio_ai_tab_guide", "Guide"); active: aiPane.assistMode === "guide"; onClicked: aiPane.assistMode = "guide" }
                        AiBtn { Layout.fillWidth: true; btnH: 23; text: "󰐃 " + tr("studio_ai_tab_preset", "Preset"); active: aiPane.assistMode === "preset"; onClicked: aiPane.assistMode = "preset" }
                        AiBtn { Layout.fillWidth: true; btnH: 23; text: "󰅩 " + tr("studio_ai_tab_raw", "Raw QML"); active: aiPane.assistMode === "raw"; onClicked: aiPane.assistMode = "raw" }
                    }
                }
            }

            // 2. Провайдеры + опции режима
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: provCol.implicitHeight + 14
                radius: 10
                color: aiPane.cardBg
                border.width: 1
                border.color: aiPane.borderColor

                ColumnLayout {
                    id: provCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 5
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: tr("studio_ai_provider_hdr", "PROVIDER (BYOK / OLLAMA)"); color: aiPane.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                        AiBtn {
                            visible: aiPane.assistMode === "raw"
                            btnH: 20
                            text: aiPane.autoFix ? (tr("studio_ai_autofix_on", "Auto-Fix") + " " + aiPane.maxFixAttempts + "×") : tr("studio_ai_autofix_off", "Auto-Fix OFF")
                            active: aiPane.autoFix
                            onClicked: aiPane.autoFix = !aiPane.autoFix
                        }
                        AiBtn {
                            visible: aiPane.assistMode === "preset"
                            btnH: 20
                            text: aiPane.presetMerge ? tr("studio_ai_add_layers", "+ Add Layers") : tr("studio_ai_replace_scene", "Replace Scene")
                            active: aiPane.presetMerge
                            onClicked: aiPane.presetMerge = !aiPane.presetMerge
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        AiBtn { btnH: 22; text: "Auto"; active: aiPane.selectedProvider === "auto"; onClicked: aiPane.selectedProvider = "auto" }
                        Repeater {
                            model: aiPane.providers
                            delegate: AiBtn {
                                required property var modelData
                                btnH: 22
                                text: modelData.label
                                active: aiPane.selectedProvider === modelData.id
                                onClicked: aiPane.selectedProvider = modelData.id
                            }
                        }
                    }
                }
            }

            // 3. Поле запроса + быстрые чипсы под выбранный режим
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: prCol.implicitHeight + 14
                radius: 10
                color: aiPane.cardBg
                border.width: 1
                border.color: aiPane.borderColor

                ColumnLayout {
                    id: prCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 6
                    Text {
                        text: aiPane.assistMode === "guide"
                            ? "ASK ABOUT UI, HOTKEYS, DSL OR THREADS"
                            : (aiPane.assistMode === "preset"
                                ? "BUILD EDITABLE UNDERLAYER PRESET (studio.json)"
                                : "RAW QML CANVAS PROMPT (CANVAS_API v1.1)")
                        color: aiPane.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 8
                        font.bold: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 96
                        radius: 8
                        color: "#e6070910"
                        border.width: 1
                        border.color: promptEdit.activeFocus ? aiPane.accent : aiPane.borderColor
                        clip: true

                        Flickable {
                            id: promptFlick
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            contentWidth: width
                            contentHeight: Math.max(height, promptEdit.implicitHeight)
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            TextArea {
                                id: promptEdit
                                width: promptFlick.width
                                height: Math.max(promptFlick.height, implicitHeight)
                                wrapMode: TextEdit.Wrap
                                selectByMouse: true
                                color: "#e6e8f2"
                                selectionColor: aiPane.accentDim
                                selectedTextColor: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                leftPadding: 7
                                rightPadding: 10
                                topPadding: 6
                                bottomPadding: 6
                                placeholderText: aiPane.assistMode === "guide"
                                    ? aiPane.tr("studio_ai_ph_guide", "e.g. How to test onClick? / How to make a loop with sleep_for and loop?")
                                    : (aiPane.assistMode === "preset"
                                        ? aiPane.tr("studio_ai_ph_preset", "e.g. Build a night cyberpunk preset: LED CAVA below, rain splashing off windows, clock and click sound")
                                        : aiPane.tr("studio_ai_ph_raw", "Describe a custom raw QML shader/canvas scene..."))
                                background: Rectangle { color: "transparent" }
                                onCursorRectangleChanged: {
                                    if (!activeFocus) return
                                    const r = cursorRectangle
                                    if (r.y < promptFlick.contentY + 6) promptFlick.contentY = Math.max(0, r.y - 6)
                                    else if (r.y + r.height > promptFlick.contentY + promptFlick.height - 6) promptFlick.contentY = Math.max(0, r.y + r.height - promptFlick.height + 6)
                                }
                            }
                        }
                    }

                    Flow {
                        visible: aiPane.assistMode === "guide"
                        Layout.fillWidth: true; spacing: 4
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_scale", "Scale & Hitbox"); onClicked: promptEdit.text = tr("studio_ai_prompt_scale", "How do I scale an object along X/Y from center and how do round hitboxes work?") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_click", "onClick Test"); onClicked: promptEdit.text = tr("studio_ai_prompt_click", "How do I test onClick and sounds directly inside Underlayer?") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_threads", "Threads DSL"); onClicked: promptEdit.text = tr("studio_ai_prompt_threads", "How do sleep_for, sleep_until, wait_until, and loop work in triggers?") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_hotkeys", "All Hotkeys"); onClicked: promptEdit.text = tr("studio_ai_prompt_hotkeys", "Show the main editor hotkeys.") }
                    }

                    Flow {
                        visible: aiPane.assistMode === "preset"
                        Layout.fillWidth: true; spacing: 4
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_cyber", "Cyber HUD"); onClicked: promptEdit.text = tr("studio_ai_prompt_cyber", "Build a Cyber Audio HUD: LED CAVA at bottom, soft fireflies, neon glow, and live clock with Sparkle on click.") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_rain", "Rainy Chill"); onClicked: promptEdit.text = tr("studio_ai_prompt_rain", "Build a cozy rainy preset with window splashes (Win Splash), bottom CAVA wave, and a clock.") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_warp", "Warp Space"); onClicked: promptEdit.text = tr("studio_ai_prompt_warp", "Build a Warp Stars hyperspace preset with cursor attraction and a radial CAVA ring in the center.") }
                        AiBtn { btnH: 20; text: tr("studio_ai_chip_thread_demo", "Thread Demo"); onClicked: promptEdit.text = tr("studio_ai_prompt_thread_demo", "Build a scene with a virtual thread (orbit + sleep_for + color change + play_sound + loop).") }
                    }

                    Flow {
                        visible: aiPane.assistMode === "raw"
                        Layout.fillWidth: true; spacing: 4
                        AiBtn { btnH: 20; text: "Neon Rain"; onClicked: promptEdit.text = "Create a 60 FPS neon rain canvas with splashes on open winRects roofs, CAVA bass thunder glow, and ripples on clickSeq." }
                        AiBtn { btnH: 20; text: "Audio Plasma"; onClicked: promptEdit.text = "Create a smooth fluid audio-reactive plasma nebula synced to Matugen accent, reacting to bars[], cursorX/Y attraction, and 3x3 worldX/Y parallax." }
                        AiBtn { btnH: 20; text: "Click Fireworks"; onClicked: promptEdit.text = "Enhance the current canvas with colorful particle fireworks on LMB/RMB clicks (clickSeq) and subtle pulsing aura around winRects." }
                    }

                    AiBtn {
                        Layout.fillWidth: true
                        btnH: 28
                        active: true
                        enabledBtn: !aiPane.busy && promptEdit.text.trim().length > 0 && (aiPane.assistMode !== "raw" || aiPane.providers.length > 0)
                        text: aiPane.busy
                            ? ("󰔟 Working" + (aiPane.fixAttempt > 0 ? (" (Fix " + aiPane.fixAttempt + "/" + aiPane.maxFixAttempts + ")") : "..."))
                            : (aiPane.assistMode === "guide"
                                ? "󰋗  Ask Studio Guide"
                                : (aiPane.assistMode === "preset"
                                    ? (aiPane.presetMerge ? "󰐃  Generate & Add Layers" : "󰐃  Build Editable Preset")
                                    : "󰚩  Generate / Edit QML"))
                        onClicked: {
                            const p = promptEdit.text.trim()
                            if (aiPane.assistMode === "raw") aiPane.generateRequested(p, aiPane.selectedProvider)
                            else aiPane.assistRequested(aiPane.assistMode, p, aiPane.selectedProvider, aiPane.presetMerge)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        AiBtn {
                            visible: aiPane.assistMode === "raw"
                            Layout.fillWidth: true
                            btnH: 24
                            danger: aiPane.hasError
                            enabledBtn: !aiPane.busy && aiPane.providers.length > 0 && aiPane.hasError
                            text: "󰁨 " + tr("studio_ai_fix_qml", "Fix QML Error")
                            onClicked: aiPane.fixErrorRequested(aiPane.selectedProvider)
                        }
                        AiBtn {
                            Layout.fillWidth: aiPane.assistMode !== "raw"
                            btnH: 24
                            enabledBtn: !aiPane.busy && aiPane.canRevert
                            text: "↶ " + tr("studio_ai_revert", "Revert Last AI Change")
                            onClicked: aiPane.revertRequested()
                        }
                    }
                }
            }

            // 4. Ответ ассистента + кликабельные UI-действия
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: logCol.implicitHeight + 14
                radius: 10
                color: "#cc070910"
                border.width: 1
                border.color: aiPane.hasError ? "#aaff4d6d" : "#2689dceb"

                ColumnLayout {
                    id: logCol
                    anchors.fill: parent
                    anchors.margins: 7
                    spacing: 6
                    Text {
                        text: aiPane.assistMode === "guide" ? tr("studio_ai_log_guide", "ASSISTANT GUIDE & QUICK ACTIONS") : tr("studio_ai_log_build", "BUILD & SELF-HEAL LOG")
                        color: "#89dceb"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 8
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: aiPane.logText
                        wrapMode: Text.WordWrap
                        color: "#cdd6f4"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                    }
                    Flow {
                        visible: aiPane.suggestedActions && aiPane.suggestedActions.length > 0
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: aiPane.suggestedActions || []
                            delegate: AiBtn {
                                required property var modelData
                                btnH: 22
                                active: true
                                text: String(modelData.label || "Open")
                                onClicked: aiPane.uiActionRequested(JSON.stringify(modelData.cmd || ({})))
                            }
                        }
                    }
                }
            }

            // 5. Подсказка внешнего CLI API для системного ассистента
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: cliTxt.implicitHeight + 10
                radius: 8
                color: "#14ffffff"
                border.width: 1
                border.color: "#22ffffff"
                Text {
                    id: cliTxt
                    anchors.fill: parent
                    anchors.margins: 5
                    wrapMode: Text.WordWrap
                    color: aiPane.dim
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 8
                    text: "External AI CLI: sonara-studio-api (guide | schema | state | apply-preset | add-layer | ui)\nDocs: ~/.config/sonara-studio/STUDIO_AI_API.md"
                }
            }
        }
    }
}
