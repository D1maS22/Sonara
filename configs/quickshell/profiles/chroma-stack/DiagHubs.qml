import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "."
import qs.core

Scope {
    id: root

    readonly property string scriptsDir: Quickshell.env("HOME") + "/.config/hypr/scripts"

    property string appSearch: ""
    property string trToolsTab: "ai"
    readonly property string effTrToolsTab: (!AppState.aiEnabled && trToolsTab === "ai") ? "clip" : trToolsTab
    property bool wasTyping: false

    Connections {
        target: AppState
        function onOpenNitraChatRequested() {
            if (!AppState.aiEnabled) return
            root.trToolsTab = "ai"
            MaterialTheme.setTRTab(2)
            MaterialTheme.openTR(true)
        }
    }
    property int focusCounter: 0
    readonly property bool anyInputFocused: focusCounter > 0

    // Календарь
    property bool calMode: false
    property int calYear: new Date().getFullYear()
    property int calMonth: new Date().getMonth()

    readonly property var monthNames: [
        AppState.tr("month_1", "January"), AppState.tr("month_2", "February"), AppState.tr("month_3", "March"),
        AppState.tr("month_4", "April"), AppState.tr("month_5", "May"), AppState.tr("month_6", "June"),
        AppState.tr("month_7", "July"), AppState.tr("month_8", "August"), AppState.tr("month_9", "September"),
        AppState.tr("month_10", "October"), AppState.tr("month_11", "November"), AppState.tr("month_12", "December")
    ]
    readonly property var weekDays: [
        AppState.tr("day_mon", "Mo"), AppState.tr("day_tue", "Tu"), AppState.tr("day_wed", "We"),
        AppState.tr("day_thu", "Th"), AppState.tr("day_fri", "Fr"), AppState.tr("day_sat", "Sa"),
        AppState.tr("day_sun", "Su")
    ]

    function shiftCalMonth(delta) {
        let m = calMonth + delta
        let y = calYear
        if (m < 0) { m = 11; y-- }
        else if (m > 11) { m = 0; y++ }
        calMonth = m; calYear = y
    }

    function resetCalendar() {
        const now = new Date()
        calYear = now.getFullYear(); calMonth = now.getMonth()
    }

    function buildCalendarCells(year, month) {
        const firstDay = new Date(year, month, 1).getDay()
        const startOffset = (firstDay + 6) % 7
        const daysInMonth = new Date(year, month + 1, 0).getDate()
        const daysInPrev = new Date(year, month, 0).getDate()
        const now = new Date()
        const isCurrentMonth = (now.getFullYear() === year && now.getMonth() === month)
        const todayDate = now.getDate()
        let cells = []
        for (let i = startOffset - 1; i >= 0; i--) cells.push({ day: daysInPrev - i, inMonth: false, isToday: false })
        for (let d = 1; d <= daysInMonth; d++) cells.push({ day: d, inMonth: true, isToday: isCurrentMonth && (d === todayDate) })
        while (cells.length < 42) cells.push({ day: cells.length - (startOffset + daysInMonth) + 1, inMonth: false, isToday: false })
        return cells
    }

    // Поиск и установка пакетов (Pacman + AUR через pkg_tool.py)
    property string appsSubTab: "installed"
    property string pkgQuery: ""
    property string pendingPkgQuery: ""
    property var pkgResults: []
    property bool pkgSearching: false
    property bool hideInstalled: false

    property bool pwdDialogOpen: false
    property string pwdDraft: ""
    property var selectedPkg: null
    property var lastAttemptPkg: null
    property bool installWithUpgrade: false
    property string pwdError: ""
    property bool pwdChecking: false
    property string pendingPassword: ""

    property bool pkgInstalling: false
    property string installingPkgName: ""
    property string installStatusText: ""
    property string installLogText: ""
    property bool installIsError: false
    property bool errorLogOpen: false

    signal focusPwdField()

    function openPwdDialog(pkg, withUpgrade) {
        if (pkgInstalling) {
            AppState.triggerToast("\uf019", AppState.tr("pkg_already_installing", "Already installing {name}", { name: installingPkgName }), false, false)
            return
        }
        errorLogOpen = false
        selectedPkg = pkg; lastAttemptPkg = pkg; installWithUpgrade = !!withUpgrade
        pwdError = ""; pwdChecking = false; pwdDraft = ""; pwdDialogOpen = true
        Qt.callLater(() => root.focusPwdField())
    }

    function cancelPwdDialog() {
        if (pwdChecking) { pkgInstallProc.running = false; pwdChecking = false }
        pwdDialogOpen = false; installWithUpgrade = false; pwdError = ""; pwdDraft = ""; pendingPassword = ""; selectedPkg = null
    }

    function submitInstall() {
        if (!selectedPkg || pwdChecking || pkgInstalling) return
        if (!pwdDraft) { pwdError = AppState.tr("pkg_err_enter_pwd", "Enter password"); return }
        pwdError = ""; pwdChecking = true; pendingPassword = pwdDraft
        installingPkgName = selectedPkg.name; installIsError = false; installLogText = ""; errorLogOpen = false
        let cmd = ["python3", scriptsDir + "/pkg_tool.py", "install", selectedPkg.repo, selectedPkg.name]
        if (installWithUpgrade) cmd.push("--upgrade")
        pkgInstallProc.command = cmd; pkgInstallProc.running = true
    }

    function copyInstallLog() {
        if (!installLogText) return
        Quickshell.execDetached([
            "python3", "-c",
            "import subprocess, sys; subprocess.run(['wl-copy'], input=sys.argv[1], text=True)",
            installLogText
        ])
        AppState.triggerToast("\uf0c5", AppState.tr("pkg_log_copied", "Log copied to clipboard"), false, false)
    }

    function startPkgSearch(q) {
        const clean = q.trim()
        if (clean.length < 2) {
            pendingPkgQuery = ""; if (pkgSearchProc.running) pkgSearchProc.running = false
            pkgSearching = false; pkgResults = []; return
        }
        if (pkgSearchProc.running) { pendingPkgQuery = clean; pkgSearchProc.running = false; return }
        pendingPkgQuery = ""; pkgSearching = true
        pkgSearchProc.command = ["python3", scriptsDir + "/pkg_tool.py", "search", clean]
        pkgSearchProc.running = true
    }

    function markPkgInstalled(pkgName) {
        if (!pkgResults || pkgResults.length === 0) return
        let copy = []
        for (let i = 0; i < pkgResults.length; i++) {
            const it = pkgResults[i]
            copy.push(it.name === pkgName ? { name: it.name, repo: it.repo, version: it.version, desc: it.desc, installed: true } : it)
        }
        pkgResults = copy
    }

    Timer { id: pkgSearchDebounce; interval: 350; onTriggered: root.startPkgSearch(root.pkgQuery) }

    Process {
        id: pkgSearchProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try { const arr = JSON.parse(line); if (Array.isArray(arr)) root.pkgResults = arr } catch (e) {}
            }
        }
        onExited: {
            root.pkgSearching = false
            if (root.pendingPkgQuery !== "") { const q = root.pendingPkgQuery; root.pendingPkgQuery = ""; root.startPkgSearch(q) }
        }
    }

    Process {
        id: pkgInstallProc
        stdinEnabled: true
        onStarted: { pkgInstallProc.write(root.pendingPassword + "\n"); root.pendingPassword = "" }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.stage === "auth_error") {
                        root.pwdChecking = false; root.pwdError = msg.msg || AppState.tr("pkg_err_wrong_pwd", "Wrong password")
                        root.pwdDraft = ""; Qt.callLater(() => root.focusPwdField())
                    } else if (msg.stage === "authed") {
                        root.pwdChecking = false; root.pwdDialogOpen = false; root.installWithUpgrade = false; root.pwdDraft = ""
                        root.pkgInstalling = true; root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installing", "Installing {name}...", { name: root.installingPkgName })
                    } else if (msg.stage === "log") {
                        const ln = msg.msg || ""
                        if (ln) {
                            root.installStatusText = ln
                            const nextLog = root.installLogText ? (root.installLogText + "\n" + ln) : ln
                            root.installLogText = nextLog.length > 8000 ? nextLog.slice(nextLog.length - 8000) : nextLog
                        }
                    } else if (msg.stage === "done") {
                        root.pkgInstalling = false; root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installed_msg", "Installed: {name}", { name: root.installingPkgName })
                        root.markPkgInstalled(msg.pkg || root.installingPkgName)
                        AppState.sendBridgeCmd("refresh_apps_force")
                        AppState.triggerToast("\uf019", root.installStatusText, false, false)
                    } else if (msg.stage === "error") {
                        root.pwdChecking = false; root.pwdDialogOpen = false; root.pkgInstalling = false; root.installIsError = true
                        root.installStatusText = msg.msg || AppState.tr("pkg_install_error", "Installation failed")
                        root.installLogText = (msg.details && msg.details.length > 0) ? msg.details : (root.installLogText || root.installStatusText)
                        if (MaterialTheme.blOpen) root.errorLogOpen = true
                        AppState.triggerToast("\uf071", root.installStatusText, false, false)
                    }
                } catch (e) {}
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.pendingPassword = ""
            if (root.pwdChecking) {
                root.pwdChecking = false
                if (exitCode !== 0 && root.pwdError === "") { root.pwdError = AppState.tr("pkg_err_wrong_pwd", "Wrong password"); root.pwdDraft = "" }
            }
            if (root.pkgInstalling) {
                root.pkgInstalling = false
                if (exitCode !== 0 && !root.installIsError) {
                    root.installIsError = true
                    root.installStatusText = AppState.tr("pkg_interrupted_code", "Install interrupted (code {rc})", { rc: exitCode })
                    if (!root.installLogText) root.installLogText = root.installStatusText
                }
            }
        }
    }

    // =========================================================================
    // ЧИСТЫЕ БЕЗРАМОЧНЫЕ MATERIAL 3 EXPRESSIVE КОНТРОЛЫ
    // =========================================================================
    component M3Btn: Rectangle {
        id: mb
        property string text: ""
        property bool active: false
        property bool pill: true
        property bool altTone: false
        property int px: 11
        signal clicked()
        implicitHeight: 34
        radius: pill ? 10 : 12
        color: active
            ? MaterialTheme.accentA
            : (ma.containsMouse ? MaterialTheme.tonalHover : (altTone ? MaterialTheme.tonalContainerAlt : MaterialTheme.tonalContainer))
        Behavior on color { ColorAnimation { duration: 120 } }

        gradient: active ? mbGrad : null
        Gradient {
            id: mbGrad; orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: MaterialTheme.accentA }
            GradientStop { position: 1.0; color: MaterialTheme.accentB }
        }

        Text {
            anchors.centerIn: parent; width: parent.width - 12
            text: mb.text; color: mb.active ? MaterialTheme.onAccent : MaterialTheme.ink
            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: mb.px; font.bold: true
            elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mb.clicked() }
    }

    component M3CircleBtn: Rectangle {
        id: cb
        property string icon: ""
        property bool active: false
        property bool accentAlt: false
        property int sz: 32; property int px: 13
        signal clicked()
        implicitWidth: sz; implicitHeight: sz; width: sz; height: sz; radius: Math.min(10, sz * 0.34)
        color: active
            ? (accentAlt ? MaterialTheme.accentB : MaterialTheme.accentA)
            : (cma.containsMouse ? MaterialTheme.tonalHover : MaterialTheme.tonalContainer)
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            anchors.centerIn: parent; text: cb.icon
            color: cb.active ? MaterialTheme.onAccent : MaterialTheme.ink
            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: cb.px; font.bold: true
        }
        MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cb.clicked() }
    }

    component M3Slider: Item {
        id: sl
        property string icon: ""
        property int value: 50
        property int maxVal: 100
        property color fillA: MaterialTheme.accentA
        property color fillB: MaterialTheme.accentB
        signal moved(int val)
        signal iconClicked()
        Layout.fillWidth: true; implicitHeight: 32

        RowLayout {
            anchors.fill: parent; spacing: 10
            Rectangle {
                Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                color: iMa.containsMouse ? MaterialTheme.tonalHover : MaterialTheme.surfaceDeep
                Text { anchors.centerIn: parent; text: sl.icon; color: sl.fillA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14; font.bold: true }
                MouseArea { id: iMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sl.iconClicked() }
            }
            Item {
                Layout.fillWidth: true; implicitHeight: 26
                Rectangle {
                    anchors.fill: parent; radius: 13; color: MaterialTheme.surfaceDeep
                    Rectangle {
                        visible: sl.maxVal > 100
                        x: Math.round(2 + (parent.width - 4) * (100.0 / Math.max(101, sl.maxVal)))
                        y: 5; width: 2; height: parent.height - 10; radius: 1; z: 3
                        color: "#55ffffff"
                    }
                    Rectangle {
                        x: 2; y: 2; height: parent.height - 4
                        width: Math.max(20, (parent.width - 4) * Math.max(0, Math.min(1, sl.value / Math.max(1, sl.maxVal))))
                        radius: 11
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: sl.fillA }
                            GradientStop { position: 1.0; color: sl.fillB }
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                            width: 3; height: 11; radius: 1.5; color: MaterialTheme.onAccent
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    function setAt(mx) { const p = Math.round(Math.max(0, Math.min(1, mx / Math.max(1, width))) * sl.maxVal); sl.value = p; sl.moved(p) }
                    onPressed: mouse => setAt(mouse.x)
                    onPositionChanged: mouse => { if (pressed) setAt(mouse.x) }
                }
            }
            Text {
                text: sl.value + "%"; color: MaterialTheme.ink
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                Layout.preferredWidth: 38; horizontalAlignment: Text.AlignRight
            }
        }
    }

    component M3Gauge: ColumnLayout {
        id: gg
        property string title: ""
        property int pct: 0
        property color colA: MaterialTheme.accentA
        property color colB: MaterialTheme.accentB
        Layout.fillWidth: true; spacing: 4
        RowLayout {
            Layout.fillWidth: true
            Text { text: gg.title; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.fillWidth: true }
            Text { text: gg.pct + "%"; color: MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
        }
        Rectangle {
            Layout.fillWidth: true; height: 10; radius: 5; color: MaterialTheme.surfaceDeep
            Rectangle {
                height: parent.height
                width: Math.max(pct > 0 ? 10 : 0, parent.width * Math.max(0, Math.min(1, gg.pct / 100.0)))
                radius: 5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: gg.colA }
                    GradientStop { position: 1.0; color: gg.colB }
                }
            }
        }
    }

    // =========================================================================
    // СКОШЕННАЯ 2-СЛОЙНАЯ ВКЛАДКА-ПЛАСТИНА (в стиле угловых выступов)
    // =========================================================================
    component ChamferTabBtn: Item {
        id: ctb
        property string text: ""
        property bool active: false
        property color colA: MaterialTheme.accentA
        property color colB: MaterialTheme.accentB
        signal clicked()
        implicitHeight: 34

        property real actAnim: active ? 1.0 : 0.0
        property real hovAnim: ctMa.containsMouse ? 1.0 : 0.0
        Behavior on actAnim { NumberAnimation { duration: 220; easing.type: Easing.OutQuart } }
        Behavior on hovAnim { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        onActAnimChanged: if (ctCvs.available) ctCvs.requestPaint()
        onHovAnimChanged: if (ctCvs.available) ctCvs.requestPaint()

        Canvas {
            id: ctCvs
            anchors.fill: parent
            antialiasing: true
            property color cA: ctb.colA
            property color cB: ctb.colB
            property color baseC: MaterialTheme.tonalContainer
            property color hovC: MaterialTheme.tonalHover
            onCAChanged: requestPaint()
            onCBChanged: requestPaint()
            onBaseCChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset(); ctx.clearRect(0, 0, width, height)
                const w = width, h = height
                if (w < 16 || h < 12) return
                const a = ctb.actAnim
                const hv = ctb.hovAnim
                const lift = 3.5 * a + 1.5 * hv * (1.0 - a)

                // Нижняя выступающая цветная ступенька
                if (a > 0.02 || hv > 0.02) {
                    MaterialTheme.traceChamferBox(ctx, 3, 4, w - 3, h - 4, 9, 9, 5, 5, 2)
                    const gu = ctx.createLinearGradient(0, 0, w, h)
                    gu.addColorStop(0.0, MaterialTheme.cssRgba(cB, 0.38 + 0.62 * a))
                    gu.addColorStop(1.0, MaterialTheme.cssRgba(cA, 0.38 + 0.62 * a))
                    ctx.fillStyle = gu
                    ctx.fill()
                }

                // Верхняя скошенная пластина самой вкладки
                const ty = Math.max(0, 4 - lift)
                const th = h - 4
                const tw = w - 3 * a
                if (a > 0.02) {
                    ctx.save()
                    MaterialTheme.traceChamferBox(ctx, 3, 4, w - 3, h - 4, 9, 9, 5, 5, 2)
                    ctx.clip()
                    MaterialTheme.drawChamferBoxShadow(ctx, 0, ty, tw, th, 9, 9, 5, 5, 2, 2, 5, 0.48 * a, 4)
                    ctx.restore()
                }
                MaterialTheme.traceChamferBox(ctx, 0, ty, tw, th, 9, 9, 5, 5, 2)
                if (a > 0.5) {
                    const gf = ctx.createLinearGradient(0, ty, tw, ty + th)
                    gf.addColorStop(0.0, MaterialTheme.cssRgba(cA, 1.0))
                    gf.addColorStop(1.0, MaterialTheme.cssRgba(cB, 1.0))
                    ctx.fillStyle = gf
                } else {
                    ctx.fillStyle = MaterialTheme.cssRgba(hv > 0.2 ? hovC : baseC, 1.0)
                }
                ctx.fill()
            }
        }

        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 2 - (ctb.actAnim * 3.5 + ctb.hovAnim * (1.0 - ctb.actAnim) * 1.5)
            anchors.horizontalCenterOffset: -1.5 * ctb.actAnim
            width: parent.width - 14
            text: ctb.text
            color: ctb.active ? MaterialTheme.onAccent : MaterialTheme.ink
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11; font.bold: true
            elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
        }

        MouseArea { id: ctMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ctb.clicked() }
    }

    // =========================================================================
    // КАСКАДНАЯ СКОШЕННАЯ ШТОРКА (45°-срезы + выступающий цветной гребень + клик)
    // =========================================================================
    component StackedSheet: Item {
        id: sh
        required property int idx
        required property int activeIdx
        required property int peekH
        required property real stageW
        required property real stageH
        required property color baseTone
        required property color peekTone
        required property color accentStart
        required property color accentEnd
        default property alias innerData: shBody.data
        signal activated()

        readonly property bool isCur: activeIdx === idx
        readonly property bool isBehind: idx < activeIdx
        readonly property bool isParked: idx > activeIdx
        readonly property int behindDepth: isBehind ? (activeIdx - idx) : 0
        readonly property real contentH: Math.max(160, stageH - 2 * peekH)

        z: idx + 1

        readonly property real insetX: isBehind ? (behindDepth * 12) : (isParked ? ((idx - activeIdx) * 4) : 0)
        x: insetX
        width: Math.max(160, stageW - insetX * 2)
        height: idx === 0 ? stageH : (idx === 1 ? (stageH - peekH) : contentH)

        y: {
            if (idx === 0) return 0
            if (idx === 1) return (activeIdx >= 1) ? peekH : contentH
            return (activeIdx >= 2) ? (2 * peekH) : (contentH + peekH)
        }

        readonly property int yAnimMs: {
            if (idx === 1) return (activeIdx >= 1) ? 310 : 390
            if (idx === 2) return (activeIdx >= 2) ? 390 : 310
            return 310
        }

        Behavior on x { NumberAnimation { duration: 310; easing.type: Easing.OutQuart } }
        Behavior on width { NumberAnimation { duration: 310; easing.type: Easing.OutQuart } }
        Behavior on y { NumberAnimation { duration: sh.yAnimMs; easing.type: Easing.OutQuart } }

        property color fillAnim: isCur
            ? baseTone
            : (isBehind
                ? MaterialTheme.mixOpaque(MaterialTheme.surfaceRecessed, peekTone, behindDepth === 1 ? 0.62 : 0.34)
                : MaterialTheme.mixOpaque(baseTone, peekTone, 0.56))
        Behavior on fillAnim { ColorAnimation { duration: 240 } }

        property real rimAlpha: isCur ? 0.85 : (isBehind ? (behindDepth === 1 ? 0.90 : 0.65) : 1.0)
        Behavior on rimAlpha { NumberAnimation { duration: 220 } }

        onFillAnimChanged: if (sheetCvs.available) sheetCvs.requestPaint()
        onRimAlphaChanged: if (sheetCvs.available) sheetCvs.requestPaint()

        Canvas {
            id: sheetCvs
            readonly property int topShadowPad: 18
            x: 0
            y: -topShadowPad
            width: parent.width
            height: parent.height + topShadowPad
            antialiasing: true

            property color accA: sh.accentStart
            property color accB: sh.accentEnd
            onAccAChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = topShadowPad
                const bw = sh.width
                const bh = sh.height
                const C = 16

                // 1. Тень вдоль скошенного верхнего гребня при накате на нижний лист
                if (sh.idx > 0) {
                    MaterialTheme.drawChamferBoxShadow(ctx, 0, P, bw, bh, C, C, 10, 10, 0, -2, 11, 0.32, 6)
                }

                // 2. Цветной выступающий верхний кант-ступенька (под телом листа)
                MaterialTheme.traceChamferBox(ctx, 0, P, bw, bh, C, C, 10, 10, 3)
                const gRim = ctx.createLinearGradient(0, P, bw, P)
                gRim.addColorStop(0.0, MaterialTheme.cssRgba(sh.accentStart, sh.rimAlpha))
                gRim.addColorStop(1.0, MaterialTheme.cssRgba(sh.accentEnd, sh.rimAlpha))
                ctx.fillStyle = gRim
                ctx.fill()

                // 3. Основное непрозрачное скошенное тело листа (со сдвигом на 4px от верхнего цветного гребня)
                const lip = sh.isCur ? 3.5 : 5.0
                MaterialTheme.traceChamferBox(ctx, 0, P + lip, bw, bh - lip, Math.max(8, C - 2), Math.max(8, C - 2), 10, 10, 3)
                ctx.fillStyle = MaterialTheme.cssRgba(sh.fillAnim, 1.0)
                ctx.fill()
            }
        }

        // Клик по выглядывающему скошенному выступу сразу переключает вкладку
        MouseArea {
            anchors.fill: parent
            enabled: !sh.isCur
            cursorShape: Qt.PointingHandCursor
            onClicked: sh.activated()
        }

        Item {
            id: shBody
            x: 12
            y: 14
            width: Math.max(40, parent.width - 24)
            height: Math.max(40, sh.contentH - 26)
            clip: true
            enabled: sh.isCur
            opacity: sh.isCur ? 1.0 : (sh.isBehind ? 0.16 : 0.0)
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        }
    }

    // =========================================================================
    // ОКНО УГЛОВОЙ ПАНЕЛИ (ровные верхние кнопки + каскадная стопка 3 шторок)
    // =========================================================================
    component LayeredDeckWin: PanelWindow {
        id: deck
        required property string corner      // "bl" | "tr"
        required property bool isOpen
        required property bool isPinned
        required property int activeIdx
        required property string deckTitle
        required property string deckGlyph
        required property string tab0Label
        required property string tab0Icon
        required property string tab1Label
        required property string tab1Icon
        required property string tab2Label
        required property string tab2Icon
        property bool hideMakoWhenOpen: false
        property bool lockExclusive: false
        property bool needsKeyboard: true

        signal selectTab(int idx)
        signal togglePin()
        signal requestClose()

        property alias sheet0Content: s0Body.data
        property alias sheet1Content: s1Body.data
        property alias sheet2Content: s2Body.data
        property alias overlayContent: overlayHost.data

        readonly property bool isBL: corner === "bl"
        readonly property int cardW: 468
        readonly property int cardH: 604
        readonly property int shPad: 26
        readonly property int stepPad: 22
        readonly property int peekH: 14

        property bool mapped: false
        property real prog: 0.0
        property bool enteredOnce: false

        onIsOpenChanged: {
            if (isOpen) {
                unmapTimer.stop(); leaveTimer.stop()
                enteredOnce = false; mapped = true
                kickTimer.restart(); graceTimer.restart()
                if (hideMakoWhenOpen) AppState.sh("makoctl mode -a qs-hide >/dev/null 2>&1")
            } else {
                kickTimer.stop(); graceTimer.stop(); leaveTimer.stop()
                prog = 0.0; unmapTimer.restart()
                if (hideMakoWhenOpen) AppState.sh("makoctl mode -r qs-hide >/dev/null 2>&1")
            }
        }

        Component.onDestruction: {
            if (hideMakoWhenOpen) AppState.sh("makoctl mode -r qs-hide >/dev/null 2>&1")
        }

        function clamp01(v) { return Math.max(0.0, Math.min(1.0, v)) }
        function easeQ(t) { const u = 1.0 - clamp01(t); return 1.0 - u * u * u * u }
        function ease5(t) { const u = 1.0 - clamp01(t); return 1.0 - u * u * u * u * u }
        readonly property real p1: easeQ(clamp01(prog / 0.62))
        readonly property real p2: easeQ(clamp01((prog - 0.14) / 0.66))
        readonly property real p3: ease5(clamp01((prog - 0.26) / 0.74))

        Timer { id: kickTimer; interval: 16; onTriggered: if (deck.isOpen) deck.prog = 1.0 }
        Timer { id: unmapTimer; interval: 240; onTriggered: if (!deck.isOpen) deck.mapped = false }
        Timer {
            id: graceTimer; interval: 720
            onTriggered: if (deck.isOpen && !deck.isPinned && !root.anyInputFocused && !root.pwdDialogOpen && !root.errorLogOpen && !deckHover.hovered && !deck.enteredOnce) deck.requestClose()
        }
        Timer {
            id: leaveTimer; interval: 340
            onTriggered: if (deck.isOpen && !deck.isPinned && !root.anyInputFocused && !root.pwdDialogOpen && !root.errorLogOpen && !deckHover.hovered) deck.requestClose()
        }

        Behavior on prog {
            NumberAnimation {
                duration: deck.isOpen ? 340 : 210
                easing.type: Easing.Linear
            }
        }

        anchors.left: isBL
        anchors.bottom: isBL
        anchors.right: !isBL
        anchors.top: !isBL

        implicitWidth: cardW + shPad + stepPad
        implicitHeight: cardH + shPad + stepPad
        visible: mapped && !AppState.inFullscreen

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: isBL ? "qs-chroma-bl" : "qs-chroma-tr"
        WlrLayershell.keyboardFocus: isOpen
            ? (lockExclusive ? WlrKeyboardFocus.Exclusive : (needsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None))
            : WlrKeyboardFocus.None
        color: "transparent"

        Item {
            anchors.fill: parent
            focus: deck.isOpen && !deck.lockExclusive
            Keys.onEscapePressed: deck.requestClose()

            HoverHandler {
                id: deckHover
                onHoveredChanged: {
                    if (hovered) { deck.enteredOnce = true; leaveTimer.stop() }
                    else if (!deck.isPinned && !root.anyInputFocused && !root.pwdDialogOpen && !root.errorLogOpen) leaveTimer.restart()
                }
            }

            Item {
                id: panelMover
                width: deck.implicitWidth
                height: deck.implicitHeight

                Canvas {
                    id: shellCvs
                    anchors.fill: parent
                    antialiasing: true
                    property real animP: deck.prog
                    property color sb: MaterialTheme.surfaceBase
                    property color sb2: MaterialTheme.surfaceBase2
                    property color sd: MaterialTheme.surfaceDeep
                    property color accA: MaterialTheme.accentA
                    property color accB: MaterialTheme.accentB
                    property color accC: MaterialTheme.accentC
                    onAnimPChanged: requestPaint()
                    onSbChanged: requestPaint()
                    onSdChanged: requestPaint()
                    onAccAChanged: requestPaint()
                    onAccBChanged: requestPaint()
                    onAccCChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onAvailableChanged: if (available) requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset(); ctx.clearRect(0, 0, width, height)
                        const isBL = deck.isBL
                        const dirX = isBL ? -1.0 : 1.0
                        const dirY = isBL ? 1.0 : -1.0

                        const cx0 = isBL ? 0 : (deck.shPad + deck.stepPad)
                        const cy0 = isBL ? (deck.shPad + deck.stepPad) : 0
                        const cw = deck.cardW, ch = deck.cardH
                        const s1 = deck.stepPad
                        const s2 = Math.round(deck.stepPad * 0.5)

                        const p1 = deck.p1, p2 = deck.p2, p3 = deck.p3
                        const dx1 = dirX * (1.0 - p1) * 96, dy1 = dirY * (1.0 - p1) * 96
                        const dx2 = dirX * (1.0 - p2) * 90, dy2 = dirY * (1.0 - p2) * 90
                        const dx3 = dirX * (1.0 - p3) * 84, dy3 = dirY * (1.0 - p3) * 84

                        const x1 = (isBL ? cx0 : (cx0 - s1)) + dx1
                        const y1 = (isBL ? (cy0 - s1) : cy0) + dy1
                        const w1 = cw + s1, h1 = ch + s1

                        const x2 = (isBL ? cx0 : (cx0 - s2)) + dx2
                        const y2 = (isBL ? (cy0 - s2) : cy0) + dy2
                        const w2 = cw + s2, h2 = ch + s2

                        const cx = cx0 + dx3
                        const cy = cy0 + dy3

                        const c1TL = isBL ? 22 : 24, c1TR = isBL ? 30 : 0,  c1BR = isBL ? 22 : 24, c1BL = isBL ? 0 : 30
                        const c2TL = isBL ? 20 : 22, c2TR = isBL ? 27 : 0,  c2BR = isBL ? 20 : 22, c2BL = isBL ? 0 : 27
                        const c3TL = isBL ? 18 : 20, c3TR = isBL ? 24 : 0,  c3BR = isBL ? 18 : 20, c3BL = isBL ? 0 : 24

                        // Слой 1 (нижняя цветовая бронепластина вылетает первой)
                        if (p1 > 0.01) {
                            ctx.save()
                            ctx.globalAlpha = Math.min(1.0, p1 * 1.8)
                            MaterialTheme.drawChamferBoxShadow(ctx, x1, y1, w1, h1, c1TL, c1TR, c1BR, c1BL, 0, 5, 20, 0.48, 10)
                            MaterialTheme.traceChamferBox(ctx, x1, y1, w1, h1, c1TL, c1TR, c1BR, c1BL, 4)
                            const g1 = isBL
                                ? ctx.createLinearGradient(x1, y1, x1 + w1, y1 + h1)
                                : ctx.createLinearGradient(x1 + w1, y1, x1, y1 + h1)
                            g1.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                            g1.addColorStop(0.55, MaterialTheme.cssRgba(accB, 1.0))
                            g1.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                            ctx.fillStyle = g1
                            ctx.fill()
                            ctx.restore()
                        }

                        // Слой 2 (средняя акцентная пластина догоняет слой 1)
                        if (p2 > 0.01) {
                            ctx.save()
                            ctx.globalAlpha = Math.min(1.0, p2 * 1.8)
                            ctx.save()
                            MaterialTheme.traceChamferBox(ctx, x1, y1, w1, h1, c1TL, c1TR, c1BR, c1BL, 4)
                            ctx.clip()
                            MaterialTheme.drawChamferBoxShadow(ctx, x2, y2, w2, h2, c2TL, c2TR, c2BR, c2BL, isBL ? 3 : -3, isBL ? -3 : 3, 12, 0.56, 8)
                            ctx.restore()

                            MaterialTheme.traceChamferBox(ctx, x2, y2, w2, h2, c2TL, c2TR, c2BR, c2BL, 4)
                            const g2 = isBL
                                ? ctx.createLinearGradient(x2, y2 + h2, x2 + w2, y2)
                                : ctx.createLinearGradient(x2 + w2, y2, x2, y2 + h2)
                            g2.addColorStop(0.0, MaterialTheme.cssRgba(isBL ? accA : accC, 1.0))
                            g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(isBL ? accB : accA, MaterialTheme.ink, 0.14), 1.0))
                            ctx.fillStyle = g2
                            ctx.fill()
                            ctx.restore()
                        }

                        // Слой 3 (верхний тёмный корпус запирает стопку)
                        if (p3 > 0.01) {
                            ctx.save()
                            ctx.globalAlpha = Math.min(1.0, p3 * 1.8)
                            ctx.save()
                            MaterialTheme.traceChamferBox(ctx, x2, y2, w2, h2, c2TL, c2TR, c2BR, c2BL, 4)
                            ctx.clip()
                            MaterialTheme.drawChamferBoxShadow(ctx, cx, cy, cw, ch, c3TL, c3TR, c3BR, c3BL, isBL ? 3 : -3, isBL ? -3 : 3, 10, 0.60, 7)
                            ctx.restore()

                            MaterialTheme.traceChamferBox(ctx, cx, cy, cw, ch, c3TL, c3TR, c3BR, c3BL, 4)
                            const g3 = ctx.createLinearGradient(cx, cy, cx + cw, cy + ch)
                            g3.addColorStop(0.0, MaterialTheme.cssRgba(sb, 1.0))
                            g3.addColorStop(0.35, MaterialTheme.cssRgba(sd, 1.0))
                            g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                            ctx.fillStyle = g3
                            ctx.fill()

                            ctx.save()
                            MaterialTheme.traceChamferBox(ctx, cx, cy, cw, ch, c3TL, c3TR, c3BR, c3BL, 4)
                            ctx.clip()
                            const gRim = ctx.createLinearGradient(cx, cy, cx + cw, cy + ch)
                            gRim.addColorStop(0.0, MaterialTheme.cssRgba(accA, 0.95))
                            gRim.addColorStop(1.0, MaterialTheme.cssRgba(accB, 0.95))
                            ctx.fillStyle = gRim
                            const bw = 4
                            if (isBL) {
                                ctx.fillRect(cx, cy + 20, bw, ch - 20)
                                ctx.fillRect(cx, cy + ch - bw, cw - 20, bw)
                            } else {
                                ctx.fillRect(cx + 20, cy, cw - 20, bw)
                                ctx.fillRect(cx + cw - bw, cy, bw, ch - 20)
                            }
                            ctx.restore()
                            ctx.restore()
                        }
                    }
                }

                Item {
                    id: cardInner
                    readonly property real dx3: (deck.isBL ? -1.0 : 1.0) * (1.0 - deck.p3) * 84
                    readonly property real dy3: (deck.isBL ? 1.0 : -1.0) * (1.0 - deck.p3) * 84
                    x: (deck.isBL ? 0 : (deck.shPad + deck.stepPad)) + 14 + dx3
                    y: (deck.isBL ? (deck.shPad + deck.stepPad) : 0) + 14 + dy3
                    width: deck.cardW - 28
                    height: deck.cardH - 28
                    opacity: Math.min(1.0, deck.p3 * 1.7)

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 9

                        // Чистая градиентная шапка
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: deck.isBL ? 46 : 56
                            radius: 12
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: deck.isBL ? MaterialTheme.tonalContainer : MaterialTheme.accentA }
                                GradientStop { position: 1.0; color: deck.isBL ? MaterialTheme.tonalContainerAlt : MaterialTheme.accentB }
                            }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 10; spacing: 8

                                Column {
                                    Layout.fillWidth: true; spacing: 1
                                    Text {
                                        width: parent.width; elide: Text.ElideRight
                                        text: deck.isBL
                                            ? (deck.deckGlyph + "  " + deck.deckTitle)
                                            : (MaterialTheme.shortClock + "  ·  " + (!AppState.showSysLoad ? ((AppState.batCharging ? "⚡ " : "🔋 ") + AppState.batPct + "%") : ("CPU " + AppState.cpuPct + "% · RAM " + AppState.ramPct + "%")))
                                        color: deck.isBL ? MaterialTheme.ink : MaterialTheme.onAccent
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: deck.isBL ? 13 : 17
                                        font.bold: true
                                    }
                                    Text {
                                        visible: !deck.isBL
                                        width: parent.width; elide: Text.ElideRight
                                        text: MaterialTheme.powerGlyph + "  " + AppState.langText + "  ·  " + AppState.wifiText
                                        color: MaterialTheme.onAccent; opacity: 0.84
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: deck.isBL
                                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                    color: blClsMa.containsMouse ? MaterialTheme.accentA : MaterialTheme.surfaceDeep
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Text {
                                        anchors.centerIn: parent; text: "\uf00d"
                                        color: blClsMa.containsMouse ? MaterialTheme.onAccent : MaterialTheme.ink
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                    }
                                    MouseArea { id: blClsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: deck.requestClose() }
                                }
                            }
                        }

                        // Скошенные 2-слойные вкладки-пластины (в тон каждой шторке)
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            Layout.minimumHeight: 36
                            Layout.preferredHeight: 36
                            Layout.maximumHeight: 36
                            spacing: 6
                            ChamferTabBtn {
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                                text: deck.tab0Icon + " " + deck.tab0Label
                                active: deck.activeIdx === 0
                                colA: MaterialTheme.accentA; colB: MaterialTheme.accentB
                                onClicked: deck.selectTab(0)
                            }
                            ChamferTabBtn {
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                                text: deck.tab1Icon + " " + deck.tab1Label
                                active: deck.activeIdx === 1
                                colA: MaterialTheme.accentC; colB: MaterialTheme.accentA
                                onClicked: deck.selectTab(1)
                            }
                            ChamferTabBtn {
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                                text: deck.tab2Icon + " " + deck.tab2Label
                                active: deck.activeIdx === 2
                                colA: MaterialTheme.accentB; colB: MaterialTheme.accentC
                                onClicked: deck.selectTab(2)
                            }
                        }

                        // Каскадная сцена 3 скошенных бронештор (клик по выступающему гребню переключает вкладку)
                        Item {
                            id: shutterStage
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.bottomMargin: deck.isBL ? 0 : 30
                            clip: true

                            StackedSheet {
                                idx: 0
                                activeIdx: deck.activeIdx; peekH: deck.peekH
                                stageW: shutterStage.width; stageH: shutterStage.height
                                baseTone: MaterialTheme.surfaceBase
                                peekTone: MaterialTheme.tonalContainer
                                accentStart: MaterialTheme.accentA; accentEnd: MaterialTheme.accentB
                                onActivated: deck.selectTab(0)
                                Item { id: s0Body; anchors.fill: parent }
                            }

                            StackedSheet {
                                idx: 1
                                activeIdx: deck.activeIdx; peekH: deck.peekH
                                stageW: shutterStage.width; stageH: shutterStage.height
                                baseTone: MaterialTheme.surfaceBase2
                                peekTone: MaterialTheme.tonalContainerCool
                                accentStart: MaterialTheme.accentC; accentEnd: MaterialTheme.accentA
                                onActivated: deck.selectTab(1)
                                Item { id: s1Body; anchors.fill: parent }
                            }

                            StackedSheet {
                                idx: 2
                                activeIdx: deck.activeIdx; peekH: deck.peekH
                                stageW: shutterStage.width; stageH: shutterStage.height
                                baseTone: MaterialTheme.surfaceAlt
                                peekTone: MaterialTheme.tonalContainerAlt
                                accentStart: MaterialTheme.accentB; accentEnd: MaterialTheme.accentC
                                onActivated: deck.selectTab(2)
                                Item { id: s2Body; anchors.fill: parent }
                            }

                            // 45° скосы нижних углов сцены (в тон бронекорпусу)
                            Canvas {
                                z: 50
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 16
                                antialiasing: true
                                property color sd: MaterialTheme.surfaceDeep
                                onSdChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                onAvailableChanged: if (available) requestPaint()
                                Component.onCompleted: requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.reset(); ctx.clearRect(0, 0, width, height)
                                    const c = 11, h = height, w = width
                                    ctx.fillStyle = MaterialTheme.cssRgba(sd, 1.0)
                                    ctx.beginPath()
                                    ctx.moveTo(0, h - c); ctx.lineTo(c, h); ctx.lineTo(0, h); ctx.closePath(); ctx.fill()
                                    ctx.beginPath()
                                    ctx.moveTo(w, h - c); ctx.lineTo(w - c, h); ctx.lineTo(w, h); ctx.closePath(); ctx.fill()
                                }
                            }
                        }
                    }

                    // Кнопка закрытия снизу-слева для TR (строго напротив зоны открытия сверху-справа)
                    RowLayout {
                        visible: !deck.isBL
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 0; anchors.leftMargin: 6
                        height: 28
                        z: 65
                        Rectangle {
                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 8
                            color: trClsMa.containsMouse ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent; text: "\uf00d"
                                color: trClsMa.containsMouse ? MaterialTheme.onAccent : MaterialTheme.ink
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                            }
                            MouseArea { id: trClsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: deck.requestClose() }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    // Зона клика в углу открытия (как в cyber-hud: клик туда закрепляет / открепляет)
                    MouseArea {
                        z: 62
                        width: 44; height: 44
                        x: deck.isBL ? -14 : (parent.width - width + 14)
                        y: deck.isBL ? (parent.height - height + 14) : -14
                        cursorShape: Qt.PointingHandCursor
                        onClicked: deck.togglePin()
                    }

                    Item { id: overlayHost; anchors.fill: parent; z: 80 }
                }
            }
        }
    }

    // =========================================================================
    // 1. НИЖНИЙ ЛЕВЫЙ ДЕК (BL): 0 Программы (+AUR), 1 Обои/Канвас/Темы, 2 Столы
    // =========================================================================
    LayeredDeckWin {
        id: deckBL
        corner: "bl"
        isOpen: MaterialTheme.blOpen
        isPinned: MaterialTheme.blPinned
        activeIdx: MaterialTheme.blTabIdx
        deckGlyph: "󰀻"
        deckTitle: AppState.tr("hub_apps_env", "Apps & Spaces")
        tab0Icon: "󰀻"; tab0Label: AppState.tr("drawer_apps", "Apps")
        tab1Icon: "󰸉"; tab1Label: AppState.tr("wall_title", "Walls")
        tab2Icon: "󰕰"; tab2Label: AppState.tr("ws_grid_short", "Spaces")
        lockExclusive: root.pwdDialogOpen || root.errorLogOpen
        needsKeyboard: MaterialTheme.blTabIdx === 0
        onSelectTab: idx => MaterialTheme.setBLTab(idx)
        onTogglePin: MaterialTheme.toggleBL()
        onRequestClose: { if (root.pwdDialogOpen) root.cancelPwdDialog(); root.errorLogOpen = false; MaterialTheme.closeBL() }

        // СЛОЙ 0: ПРОГРАММЫ + ПОИСК PACMAN/AUR
        sheet0Content: ColumnLayout {
            anchors.fill: parent; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 6
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 30; text: "\uf00c " + AppState.tr("pkg_sub_installed", "Installed"); active: root.appsSubTab === "installed"; onClicked: root.appsSubTab = "installed" }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 30; text: "\uf019 " + AppState.tr("pkg_sub_search", "Search (AUR)"); active: root.appsSubTab === "search"; onClicked: root.appsSubTab = "search" }
            }

            ColumnLayout {
                visible: root.appsSubTab === "installed"
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 7

                TextField {
                    id: appSearchFld
                    Layout.fillWidth: true; Layout.preferredHeight: 36
                    placeholderText: AppState.tr("apps_search_placeholder", "Search apps...")
                    placeholderTextColor: MaterialTheme.inkDim; color: MaterialTheme.ink
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    leftPadding: 15; rightPadding: 15
                    text: root.appSearch
                    onTextChanged: root.appSearch = text
                    onActiveFocusChanged: root.focusCounter += (activeFocus ? 1 : -1)
                    background: Rectangle {
                        radius: 18
                        color: appSearchFld.activeFocus ? MaterialTheme.surfaceInputFocus : MaterialTheme.surfaceInput
                    }
                }

                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                    model: {
                        const q = root.appSearch.trim().toLowerCase()
                        return q ? AppState.apps.filter(a => (a.name || "").toLowerCase().indexOf(q) !== -1) : AppState.apps
                    }
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width; height: 40; radius: 14
                        color: ama.containsMouse ? MaterialTheme.tonalHover : MaterialTheme.tonalContainer
                        Behavior on color { ColorAnimation { duration: 110 } }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                            Image {
                                visible: modelData.iconPath && modelData.iconPath.length > 0
                                source: modelData.iconPath || ""
                                Layout.preferredWidth: 20; Layout.preferredHeight: 20
                                sourceSize: Qt.size(20, 20); fillMode: Image.PreserveAspectFit; asynchronous: true
                            }
                            Text {
                                text: modelData.name || ""; color: MaterialTheme.ink
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: ama.containsMouse
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        MouseArea {
                            id: ama; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { AppState.sh("setsid -f " + modelData.cmd + " >/dev/null 2>&1"); MaterialTheme.closeBL() }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.appsSubTab === "search"
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 7

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    TextField {
                        id: pkgSearchFld
                        Layout.fillWidth: true; Layout.preferredHeight: 36
                        placeholderText: AppState.tr("pkg_input_placeholder", "Package (pacman / AUR)...")
                        placeholderTextColor: MaterialTheme.inkDim; color: MaterialTheme.ink
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        leftPadding: 15; rightPadding: 15
                        text: root.pkgQuery
                        onActiveFocusChanged: root.focusCounter += (activeFocus ? 1 : -1)
                        background: Rectangle {
                            radius: 18
                            color: pkgSearchFld.activeFocus ? MaterialTheme.surfaceInputFocus : MaterialTheme.surfaceInput
                        }
                        onTextChanged: { root.pkgQuery = text; pkgSearchDebounce.restart() }
                        onAccepted: { pkgSearchDebounce.stop(); root.startPkgSearch(text) }
                    }
                    M3Btn {
                        Layout.preferredWidth: 74; Layout.preferredHeight: 36
                        text: "\uf0b0 " + (root.hideInstalled ? AppState.tr("pkg_filter_new", "New") : AppState.tr("pkg_filter_all", "All"))
                        active: root.hideInstalled
                        onClicked: root.hideInstalled = !root.hideInstalled
                    }
                }

                Rectangle {
                    visible: root.pkgInstalling || root.installStatusText.length > 0
                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 14
                    color: root.installIsError ? Qt.color("#681d2b") : MaterialTheme.tonalContainerAlt
                    MouseArea {
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: root.installLogText.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: if (root.installLogText.length > 0) root.errorLogOpen = true
                    }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 6
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: (root.pkgInstalling ? "\uf021 " : (root.installIsError ? "\uf071 " : "\uf00c ")) + root.installStatusText
                            color: MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                        }
                        M3Btn { visible: root.installLogText.length > 0; Layout.preferredWidth: 44; Layout.preferredHeight: 24; text: AppState.tr("pkg_log_btn", "Log"); onClicked: root.errorLogOpen = true }
                        M3CircleBtn { visible: !root.pkgInstalling; sz: 24; px: 10; icon: "\uf00d"; onClicked: { root.installStatusText = ""; root.installLogText = ""; root.installIsError = false; root.errorLogOpen = false } }
                    }
                }

                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    readonly property var filteredPkgs: root.pkgResults.filter(p => !root.hideInstalled || !p.installed)

                    Text {
                        visible: root.pkgSearching && parent.filteredPkgs.length === 0
                        anchors.centerIn: parent
                        text: "\uf021 " + AppState.tr("pkg_searching", "Searching Pacman & AUR...")
                        color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    }
                    Text {
                        visible: !root.pkgSearching && parent.filteredPkgs.length === 0
                        anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter
                        text: root.pkgQuery.trim().length < 2
                            ? AppState.tr("pkg_hint_min2", "Enter at least 2 chars\nto search packages")
                            : (root.hideInstalled && root.pkgResults.length > 0
                                ? AppState.tr("pkg_all_installed", "All found packages\nare already installed")
                                : AppState.tr("pkg_not_found", "Nothing found"))
                        color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                    }
                    ListView {
                        visible: parent.filteredPkgs.length > 0
                        anchors.fill: parent; clip: true; spacing: 6
                        model: parent.filteredPkgs
                        delegate: Rectangle {
                            id: pkgCard; required property var modelData
                            readonly property bool isAur: modelData.repo === "aur"
                            width: ListView.view.width; height: 52; radius: 14
                            color: pma.containsMouse ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                            Column {
                                anchors.fill: parent; anchors.margins: 8; spacing: 2
                                RowLayout {
                                    width: parent.width; spacing: 6
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: pkgCard.modelData.name; color: pma.containsMouse ? MaterialTheme.onAccent : MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                    Rectangle {
                                        Layout.preferredWidth: rl.implicitWidth + 10; Layout.preferredHeight: 16; radius: 8
                                        color: pma.containsMouse ? MaterialTheme.surfaceDeep : (pkgCard.isAur ? MaterialTheme.accentB : MaterialTheme.surfaceBase)
                                        Text { id: rl; anchors.centerIn: parent; text: pkgCard.modelData.repo.toUpperCase(); color: pma.containsMouse ? MaterialTheme.ink : (pkgCard.isAur ? MaterialTheme.onAccent : MaterialTheme.inkDim); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                    }
                                    Text { text: pkgCard.modelData.installed ? "\uf00c" : "\uf019"; color: pma.containsMouse ? MaterialTheme.onAccent : (pkgCard.modelData.installed ? Qt.color("#4ade80") : MaterialTheme.accentA); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                }
                                Text { width: parent.width; elide: Text.ElideRight; text: pkgCard.modelData.desc || pkgCard.modelData.version || ""; color: pma.containsMouse ? MaterialTheme.onAccent : MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                            }
                            MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openPwdDialog(pkgCard.modelData, false) }
                        }
                    }
                }
            }
        }

        // СЛОЙ 1: ОБОИ, ВИДЕО, КАНВАС, ПРОФИЛИ
        sheet1Content: ColumnLayout {
            anchors.fill: parent; spacing: 7

            RowLayout {
                Layout.fillWidth: true; spacing: 4
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: AppState.tr("wall_tab_img", "Images"); active: AppState.wallTab === "img"; onClicked: AppState.wallTab = "img" }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: AppState.tr("wall_tab_vid", "Video"); active: AppState.wallTab === "vid"; onClicked: { AppState.wallTab = "vid"; AppState.refreshVideoWallpapers() } }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: AppState.tr("wall_tab_canvas", "Canvas"); active: AppState.wallTab === "canvas"; onClicked: { AppState.wallTab = "canvas"; AppState.sendBridgeCmd("refresh_canvases") } }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: AppState.tr("wall_tab_themes", "Themes"); active: AppState.wallTab === "themes"; onClicked: { AppState.wallTab = "themes"; AppState.sendBridgeCmd("refresh_themes") } }
            }

            RowLayout {
                visible: AppState.wallTab === "img" || AppState.wallTab === "vid"
                Layout.fillWidth: true; spacing: 4
                M3Btn {
                    Layout.fillWidth: true; Layout.preferredHeight: 28
                    text: "󰒝 " + (AppState.wallTab === "vid" ? AppState.tr("wall_random_vid", "Rand.") : AppState.tr("wall_random_img", "Random"))
                    onClicked: {
                        AppState.wpPaused = false
                        if (AppState.activeCanvas !== "") { AppState.activeCanvas = ""; AppState.sh("rm -f ~/.cache/qs_canvas_wp") }
                        if (AppState.wallTab === "vid") {
                            AppState.sh('f=$(find "$HOME/Videos/WP_Videos" -maxdepth 1 -type f \\( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.webm" -o -iname "*.mov" \\) | shuf -n1); [ -n "$f" ] && WP="$f" $HOME/.local/bin/sonara-wallpaper "$WP"')
                        } else {
                            AppState.sh('f=$(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.png" -o -iname "*.webp" \\) | shuf -n1); [ -n "$f" ] && WP="$f" $HOME/.local/bin/sonara-wallpaper "$WP"')
                        }
                    }
                }
                M3CircleBtn { sz: 28; px: 11; icon: AppState.wpPaused ? "\uf04b" : "\uf04c"; active: AppState.wpPaused; onClicked: AppState.toggleWpPause() }
                M3CircleBtn { sz: 28; px: 12; icon: AppState.wpMuted ? "󰝟" : "󰕾"; active: AppState.wpMuted; onClicked: AppState.toggleWpMute() }
                M3Btn { Layout.preferredWidth: 54; Layout.preferredHeight: 28; text: AppState.wpAuto ? "Auto:1" : "Auto"; active: AppState.wpAuto; onClicked: AppState.toggleWpAuto() }
                M3CircleBtn { visible: AppState.wallTab === "img"; sz: 24; px: 11; icon: "−"; onClicked: AppState.stepWpInterval(-1) }
                Text { visible: AppState.wallTab === "img"; text: AppState.formatWpInterval(AppState.wpImgIntervalSec); color: AppState.wpAuto ? MaterialTheme.accentA : MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                M3CircleBtn { visible: AppState.wallTab === "img"; sz: 24; px: 11; icon: "+"; onClicked: AppState.stepWpInterval(1) }
            }

            GridView {
                visible: AppState.wallTab === "img" || AppState.wallTab === "vid"
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                cellWidth: width / 2; cellHeight: 106
                model: AppState.wallTab === "vid" ? AppState.videoWallpapers : AppState.wallpapers
                delegate: Item {
                    required property var modelData
                    width: GridView.view.cellWidth; height: GridView.view.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 4; radius: 14; clip: true
                        color: wpMa.containsMouse ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                        Image {
                            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: wpBar.top
                            source: { const p = AppState.wallTab === "vid" ? (modelData.thumb || "") : (modelData.path || ""); return p ? ("file://" + p) : "" }
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize: Qt.size(200, 112)
                        }
                        Rectangle {
                            id: wpBar; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 22
                            color: wpMa.containsMouse ? MaterialTheme.accentA : MaterialTheme.surfaceDeep
                            Text { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; text: modelData.shortName || modelData.name || ""; color: wpMa.containsMouse ? MaterialTheme.onAccent : MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: wpMa.containsMouse; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
                        }
                        MouseArea { id: wpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: AppState.applyWallpaper(modelData.path) }
                    }
                }
            }

            ColumnLayout {
                visible: AppState.wallTab === "canvas"
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 7
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    M3Btn { Layout.fillWidth: true; Layout.preferredHeight: 30; active: true; text: "󰏗 " + AppState.tr("canvas_open_workshop", "Workshop"); onClicked: { MaterialTheme.closeBL(); AppState.openSettings("canvas") } }
                    M3CircleBtn { visible: AppState.activeCanvas !== ""; sz: 30; px: 12; icon: "󰅖"; onClicked: AppState.clearCanvas() }
                }
                GridView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                    cellWidth: width / 2; cellHeight: 106
                    model: AppState.canvases
                    delegate: Item {
                        id: cTile; required property var modelData
                        readonly property bool isAct: modelData.id === AppState.activeCanvas
                        width: GridView.view.cellWidth; height: GridView.view.cellHeight
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 4; radius: 14; clip: true
                            color: (cTile.isAct || cvMa.containsMouse) ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                            Image { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: cvBar.top; source: cTile.modelData.thumb ? ("file://" + cTile.modelData.thumb) : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false }
                            Rectangle {
                                id: cvBar; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 22
                                color: cTile.isAct ? MaterialTheme.accentA : MaterialTheme.surfaceDeep
                                Text { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; text: cTile.modelData.name; color: cTile.isAct ? MaterialTheme.onAccent : MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: cTile.isAct; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
                            }
                            MouseArea { id: cvMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (cTile.isAct) AppState.clearCanvas(); else AppState.applyCanvas(cTile.modelData.id) }
                        }
                    }
                }
            }

            GridView {
                visible: AppState.wallTab === "themes"
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                cellWidth: width / 2; cellHeight: 106
                model: AppState.themes
                delegate: Item {
                    id: tTile; required property var modelData
                    readonly property bool isAct: modelData.active || modelData.name === AppState.currentTheme
                    width: GridView.view.cellWidth; height: GridView.view.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 4; radius: 14; clip: true
                        color: (tTile.isAct || thMa.containsMouse) ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                        Image { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: thBar.top; source: tTile.modelData.thumb ? ("file://" + tTile.modelData.thumb) : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false }
                        Text { visible: !tTile.modelData.thumb; anchors.centerIn: parent; anchors.verticalCenterOffset: -10; text: "󰏘"; color: tTile.isAct ? MaterialTheme.onAccent : MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 22 }
                        Rectangle {
                            id: thBar; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 22
                            color: tTile.isAct ? MaterialTheme.accentA : MaterialTheme.surfaceDeep
                            Text { anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; text: tTile.modelData.name; color: tTile.isAct ? MaterialTheme.onAccent : MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: tTile.isAct; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter }
                        }
                        MouseArea { id: thMa; anchors.fill: parent; hoverEnabled: true; cursorShape: tTile.isAct ? Qt.ArrowCursor : Qt.PointingHandCursor; onClicked: if (!tTile.isAct) AppState.applyTheme(tTile.modelData.name) }
                    }
                }
            }
        }

        // СЛОЙ 2: СТОЛЫ (в сетке — координаты 0 0 / -1 -1, в ленте — 1..9) + МЕДИА + CPU / RAM
        sheet2Content: ColumnLayout {
            anchors.fill: parent; spacing: 10

            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 58; radius: 16
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: MaterialTheme.accentB }
                    GradientStop { position: 1.0; color: MaterialTheme.accentC }
                }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                    Text {
                        text: AppState.wsMode === "grid" ? AppState.coords(AppState.focusedId) : ("#" + AppState.focusedId)
                        color: MaterialTheme.onAccent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: AppState.wsMode === "grid" ? 20 : 24
                        font.bold: true
                    }
                    Column {
                        Layout.fillWidth: true; spacing: 1
                        Text { width: parent.width; text: AppState.wsMode === "grid" ? AppState.tr("ws_mode_grid", "Grid 3×3") : AppState.tr("ws_mode_strip", "Strip 1..9"); color: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                        Text { width: parent.width; elide: Text.ElideRight; text: AppState.activeWin ? AppState.activeWin : AppState.tr("ws_desktop", "Desktop"); color: MaterialTheme.onAccent; opacity: 0.82; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                    }
                    Rectangle {
                        Layout.preferredWidth: 88; Layout.preferredHeight: 30; radius: 15; color: MaterialTheme.surfaceDeep
                        Text { anchors.centerIn: parent; text: AppState.wsMode === "grid" ? "3×3 → 1..9" : "1..9 → 3×3"; color: MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AppState.toggleWsMode() }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                columns: 3; rowSpacing: 8; columnSpacing: 8
                Repeater {
                    model: AppState.wsMode === "grid" ? [5, 4, 6, 2, 1, 3, 8, 7, 9] : [1, 2, 3, 4, 5, 6, 7, 8, 9]
                    M3Btn {
                        required property int modelData
                        pill: false
                        px: 14
                        Layout.fillWidth: true; Layout.fillHeight: true
                        text: MaterialTheme.wsDisplay(modelData)
                        active: AppState.focusedId === modelData
                        onClicked: AppState.gotoWs(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true; Layout.preferredHeight: 62; spacing: 8
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 16; color: MaterialTheme.tonalContainer
                    M3Gauge {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 13; anchors.rightMargin: 13
                        title: "CPU"; pct: AppState.cpuPct
                        colA: MaterialTheme.accentA; colB: MaterialTheme.accentB
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 16; color: MaterialTheme.tonalContainerAlt
                    M3Gauge {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 13; anchors.rightMargin: 13
                        title: "RAM"; pct: AppState.ramPct
                        colA: MaterialTheme.accentC; colB: MaterialTheme.accentA
                    }
                }
            }
        }

        overlayContent: Item {
            anchors.fill: parent

            Rectangle {
                visible: root.pwdDialogOpen
                anchors.fill: parent; radius: 20; color: MaterialTheme.surfaceDeep
                focus: root.pwdDialogOpen
                Keys.onEscapePressed: root.cancelPwdDialog()
                Connections { target: root; function onFocusPwdField() { pwdField.forceActiveFocus() } }

                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 18; spacing: 10
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: root.selectedPkg ? ((root.installWithUpgrade ? "(-Syu) " : "") + root.selectedPkg.name) : ""; color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                    Text { visible: root.selectedPkg && (root.selectedPkg.desc || "").length > 0; Layout.fillWidth: true; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; text: root.selectedPkg ? (root.selectedPkg.desc || "") : ""; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                    TextField {
                        id: pwdField; Layout.fillWidth: true; Layout.preferredHeight: 38; echoMode: TextInput.Password
                        placeholderText: AppState.tr("pkg_sudo_placeholder", "Sudo password..."); placeholderTextColor: MaterialTheme.inkDim; color: MaterialTheme.ink; enabled: !root.pwdChecking
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true; leftPadding: 16; rightPadding: 16
                        text: root.pwdDraft
                        onTextChanged: root.pwdDraft = text
                        onActiveFocusChanged: root.focusCounter += (activeFocus ? 1 : -1)
                        background: Rectangle { radius: 19; color: root.pwdError.length > 0 ? Qt.color("#5e1c28") : MaterialTheme.surfaceInputFocus }
                        Keys.onEscapePressed: root.cancelPwdDialog()
                        onAccepted: root.submitInstall()
                    }
                    Text { visible: root.pwdError.length > 0 || root.pwdChecking; Layout.fillWidth: true; text: root.pwdChecking ? AppState.tr("pkg_checking_pwd", "Checking password...") : root.pwdError; color: root.pwdChecking ? MaterialTheme.accentA : Qt.color("#ff6b81"); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 8
                        M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 36; text: AppState.tr("common_cancel_esc", "Cancel"); onClicked: root.cancelPwdDialog() }
                        M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 36; active: true; text: AppState.tr("pkg_install_btn", "Install"); onClicked: root.submitInstall() }
                    }
                }
            }

            Rectangle {
                visible: root.errorLogOpen
                anchors.fill: parent; radius: 20; color: MaterialTheme.surfaceDeep
                focus: root.errorLogOpen
                Keys.onEscapePressed: root.errorLogOpen = false

                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 16; spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: (root.installIsError ? AppState.tr("pkg_log_err_prefix", "Error:") + " " : AppState.tr("pkg_log_prefix", "Log:") + " ") + root.installingPkgName; color: root.installIsError ? Qt.color("#ff6b81") : MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                        M3CircleBtn { sz: 28; px: 11; icon: "\uf00d"; onClicked: root.errorLogOpen = false }
                    }
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: 14; color: MaterialTheme.surfaceInput; clip: true
                        Flickable {
                            id: logFlick; anchors.fill: parent; anchors.margins: 8; contentWidth: width; contentHeight: logArea.implicitHeight; clip: true
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            TextArea { id: logArea; width: logFlick.width; text: root.installLogText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: MaterialTheme.ink; selectionColor: MaterialTheme.accentA; selectedTextColor: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; background: null }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        M3Btn { Layout.fillWidth: true; Layout.preferredHeight: 34; text: AppState.tr("common_copy", "Copy"); onClicked: root.copyInstallLog() }
                        M3Btn { visible: root.installIsError && root.lastAttemptPkg !== null && !root.pkgInstalling; Layout.fillWidth: true; Layout.preferredHeight: 34; active: true; text: AppState.tr("pkg_retry_syu_btn", "With -Syu"); onClicked: root.openPwdDialog(root.lastAttemptPkg, true) }
                        M3Btn { Layout.preferredWidth: 70; Layout.preferredHeight: 34; text: AppState.tr("common_close", "Close"); onClicked: root.errorLogOpen = false }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2. ВЕРХНИЙ ПРАВЫЙ ДЕК (TR): 0 Система, 1 События/Календарь, 2 Nitra AI
    // =========================================================================
    LayeredDeckWin {
        id: deckTR
        corner: "tr"
        isOpen: MaterialTheme.trOpen
        isPinned: MaterialTheme.trPinned
        activeIdx: MaterialTheme.trTabIdx
        deckGlyph: "󰒓"
        deckTitle: AppState.tr("common_system", "Control & Nitra")
        tab0Icon: "󰒓"; tab0Label: AppState.tr("common_system", "System")
        tab1Icon: "󰂚"; tab1Label: AppState.tr("drawer_notifs", "Events")
        tab2Icon: AppState.aiEnabled ? AppState.aiBadge : "󰅌"; tab2Label: AppState.aiEnabled ? (AppState.aiName + " AI") : AppState.tr("clip_short", "Буфер")
        hideMakoWhenOpen: true
        needsKeyboard: MaterialTheme.trTabIdx === 2
        onSelectTab: idx => MaterialTheme.setTRTab(idx)
        onTogglePin: MaterialTheme.toggleTR()
        onRequestClose: MaterialTheme.closeTR()

        // СЛОЙ 0: СИСТЕМА — заполненная M3 Expressive Bento-компоновка
        sheet0Content: ColumnLayout {
            anchors.fill: parent
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 62
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 18
                    color: wfCardMa.containsMouse ? MaterialTheme.tonalHover : MaterialTheme.tonalContainer
                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 13; anchors.rightMargin: 10; spacing: 8
                        Column {
                            Layout.fillWidth: true; spacing: 2
                            Text { text: "Wi-Fi"; color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: AppState.wifiText; color: MaterialTheme.ink
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                        }
                        M3CircleBtn {
                            sz: 36; px: 15; icon: "󰤨"
                            active: AppState.wifiText.indexOf("Off") < 0
                            onClicked: AppState.sh("nmcli radio wifi | grep -q enabled && nmcli radio wifi off || nmcli radio wifi on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                        }
                    }
                    MouseArea { id: wfCardMa; anchors.fill: parent; anchors.rightMargin: 48; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { MaterialTheme.closeTR(); AppState.openNetModal("wifi") } }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 18
                    color: btCardMa.containsMouse ? MaterialTheme.tonalHover : MaterialTheme.tonalContainerAlt
                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 13; anchors.rightMargin: 10; spacing: 8
                        Column {
                            Layout.fillWidth: true; spacing: 2
                            Text { text: "Bluetooth"; color: MaterialTheme.accentB; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: AppState.btText; color: MaterialTheme.ink
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                        }
                        M3CircleBtn {
                            sz: 36; px: 15; icon: "󰂯"; accentAlt: true
                            active: AppState.btText.indexOf("Off") < 0
                            onClicked: AppState.sh("bluetoothctl show | grep -q 'Powered: yes' && bluetoothctl power off || bluetoothctl power on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                        }
                    }
                    MouseArea { id: btCardMa; anchors.fill: parent; anchors.rightMargin: 48; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { MaterialTheme.closeTR(); AppState.openNetModal("bt") } }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 126
                radius: 20
                color: MaterialTheme.tonalContainer

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 11; anchors.rightMargin: 11
                    anchors.topMargin: 10; anchors.bottomMargin: 10
                    spacing: 8

                    M3Slider {
                        Layout.fillHeight: true
                        icon: "󰃠"
                        value: { const m = String(AppState.briText).match(/(\d+)/); return m ? parseInt(m[1], 10) : 100 }
                        fillA: Qt.color("#ffd166"); fillB: Qt.color("#ff9f1c")
                        onMoved: val => AppState.sh("brightnessctl s " + Math.max(5, val) + "%; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                    M3Slider {
                        Layout.fillHeight: true
                        icon: AppState.volMuted ? "󰝟" : "󰕾"
                        maxVal: 150
                        value: AppState.volMuted ? 0 : Math.min(150, AppState.volPct)
                        fillA: (!AppState.volMuted && AppState.volPct > 100) ? Qt.color("#ffb703") : MaterialTheme.accentA
                        fillB: (!AppState.volMuted && AppState.volPct > 100) ? Qt.color("#ff4d6d") : MaterialTheme.accentB
                        onMoved: val => AppState.sh("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ " + (Math.min(150, val) / 100.0).toFixed(2) + "; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                        onIconClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                    M3Slider {
                        Layout.fillHeight: true
                        icon: AppState.micMuted ? "󰍭" : "󰍬"
                        value: AppState.micMuted ? 0 : Math.min(100, AppState.micPct)
                        fillA: MaterialTheme.accentC; fillB: MaterialTheme.accentA
                        onMoved: val => AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SOURCE@ " + (val / 100.0).toFixed(2) + "; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                        onIconClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 14; color: MaterialTheme.tonalContainerCool

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 6
                        Text { text: "󰎈  " + AppState.tr("sys_media", "Media"); color: MaterialTheme.accentC; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        RowLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 5
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; px: 13; text: "󰒮"; onClicked: AppState.sh("playerctl previous") }
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; px: 13; active: true; text: "󰐎"; onClicked: AppState.sh("playerctl play-pause") }
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; px: 13; text: "󰒭"; onClicked: AppState.sh("playerctl next") }
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; px: 13; altTone: true; text: "󰕾"; onClicked: AppState.sh("setsid -f pavucontrol >/dev/null 2>&1") }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                    radius: 18; color: MaterialTheme.tonalContainerAlt

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 6
                        Text { text: AppState.langText; color: MaterialTheme.accentB; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        RowLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 5
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "EN"; active: AppState.langText.indexOf("EN") >= 0; onClicked: AppState.sh("hyprctl switchxkblayout all 0") }
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "UA"; active: AppState.langText.indexOf("UA") >= 0; onClicked: AppState.sh("hyprctl switchxkblayout all 1") }
                            M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "RU"; active: AppState.langText.indexOf("RU") >= 0; onClicked: AppState.sh("hyprctl switchxkblayout all 2") }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                radius: 18
                color: MaterialTheme.surfaceDeep

                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 9; spacing: 6
                    RowLayout {
                        Layout.fillWidth: true; spacing: 6
                        Text {
                            text: MaterialTheme.powerGlyph + "  " + AppState.tr("power_title", "Power")
                            color: MaterialTheme.powerColor
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                            Layout.fillWidth: true
                        }
                        Rectangle {
                            visible: AppState.hasBattery
                            Layout.preferredWidth: mmLbl.implicitWidth + 12; Layout.preferredHeight: 18; radius: 9
                            color: AppState.showSysLoad ? MaterialTheme.accentA : MaterialTheme.tonalContainer
                            Text {
                                id: mmLbl; anchors.centerIn: parent
                                text: AppState.showSysLoad ? "󰍛 CPU/RAM" : "󰁹 " + AppState.tr("meter_batt_abbr", "АКБ")
                                color: AppState.showSysLoad ? MaterialTheme.onAccent : MaterialTheme.ink
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AppState.toggleMeterMode() }
                        }
                        Text {
                            text: AppState.hasBattery
                                ? ((AppState.batCharging ? "⚡ " : "🔋 ") + AppState.batPct + "%")
                                : ("CPU " + AppState.cpuPct + "% · RAM " + AppState.ramPct + "%")
                            color: AppState.hasBattery ? MaterialTheme.batColor : MaterialTheme.accentA
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
                        M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "󰌪 " + AppState.tr("power_eco", "Eco"); active: AppState.powerProfile === "power-saver"; onClicked: AppState.setPowerProfile("power-saver", AppState.tr("power_eco_desc", "Eco")) }
                        M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "󰾅 " + AppState.tr("power_balanced", "Bal"); active: AppState.powerProfile === "balanced"; onClicked: AppState.setPowerProfile("balanced", AppState.tr("power_balanced", "Balance")) }
                        M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; text: "󰓅 " + AppState.tr("power_perf", "Perf"); active: AppState.powerProfile === "performance"; onClicked: AppState.setPowerProfile("performance", AppState.tr("power_perf_desc", "Perf")) }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                spacing: 7
                M3Btn { Layout.fillWidth: true; Layout.fillHeight: true; px: 12; active: true; text: "󰒓  " + AppState.tr("settings_title", "Settings"); onClicked: { MaterialTheme.closeTR(); AppState.openSettings("visual") } }
                M3CircleBtn { sz: 44; px: 15; icon: "󰌾"; onClicked: { MaterialTheme.closeTR(); AppState.sh("~/.config/hypr/scripts/sonara-lock-info lock") } }
                M3CircleBtn { sz: 44; px: 15; icon: "󰤄"; onClicked: { MaterialTheme.closeTR(); AppState.sh("systemctl suspend") } }
                M3CircleBtn { sz: 44; px: 15; icon: "󰜉"; onClicked: AppState.sh("systemctl reboot") }
                M3CircleBtn { sz: 44; px: 15; icon: "󰐥"; accentAlt: true; onClicked: AppState.sh("systemctl poweroff") }
            }
        }

        // СЛОЙ 1: СОБЫТИЯ И КАЛЕНДАРЬ
        sheet1Content: ColumnLayout {
            anchors.fill: parent; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 6
                M3Btn {
                    Layout.fillWidth: true; Layout.preferredHeight: 32; active: root.calMode
                    text: root.calMode ? ("󰂚 " + AppState.tr("drawer_notifs", "Events") + " (" + AppState.notifs.length + ")") : ("󰃭 " + AppState.tr("cal_title", "Calendar"))
                    onClicked: { root.calMode = !root.calMode; if (root.calMode) root.resetCalendar() }
                }
                M3Btn { visible: !root.calMode; Layout.preferredWidth: 84; Layout.preferredHeight: 32; text: AppState.tr("notif_restore", "Restore"); onClicked: AppState.sh("makoctl restore; printf 'refresh_notifs' > /tmp/qs_bridge_cmd") }
                M3Btn { visible: !root.calMode; Layout.preferredWidth: 74; Layout.preferredHeight: 32; altTone: true; text: AppState.tr("notif_clear", "Clear"); onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.25; makoctl mode -a qs-hide >/dev/null 2>&1; printf 'refresh_notifs' > /tmp/qs_bridge_cmd") }
            }

            ColumnLayout {
                visible: root.calMode
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    M3CircleBtn { sz: 30; px: 12; icon: "󰅁"; onClicked: root.shiftCalMonth(-1) }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: root.monthNames[root.calMonth] + " " + root.calYear; color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true; MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.resetCalendar() } }
                    M3CircleBtn { sz: 30; px: 12; icon: "󰅂"; onClicked: root.shiftCalMonth(1) }
                }
                GridLayout {
                    Layout.fillWidth: true; columns: 7; columnSpacing: 4
                    Repeater { model: root.weekDays; Text { required property string modelData; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: modelData; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true } }
                }
                GridLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; columns: 7; columnSpacing: 5; rowSpacing: 5
                    Repeater {
                        model: root.buildCalendarCells(root.calYear, root.calMonth)
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: modelData.isToday ? Math.min(width, height) * 0.5 : 12
                            color: modelData.isToday ? MaterialTheme.accentA : (modelData.inMonth ? MaterialTheme.tonalContainer : MaterialTheme.surfaceDeep)
                            Text { anchors.centerIn: parent; text: String(parent.modelData.day); color: parent.modelData.isToday ? MaterialTheme.onAccent : (parent.modelData.inMonth ? MaterialTheme.ink : MaterialTheme.inkDim); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: parent.modelData.isToday }
                        }
                    }
                }
            }

            ListView {
                visible: !root.calMode
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 7
                model: AppState.notifs
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width; height: nc.implicitHeight + 16; radius: 14
                    color: MaterialTheme.tonalContainer
                    Rectangle { x: 8; y: 9; width: 4; height: parent.height - 18; radius: 2; color: MaterialTheme.accentC }
                    Column {
                        id: nc; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 20; anchors.rightMargin: 12; spacing: 3
                        Text { text: (modelData.app || AppState.tr("common_system", "System")) + " · " + (modelData.state || ""); color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        Text { width: parent.width; text: modelData.summary || ""; color: MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; wrapMode: Text.WordWrap }
                    }
                }
            }
        }

        // СЛОЙ 2: NITRA AI / БУФЕР ОБМЕНА / ЗАМЕТКИ
        sheet2Content: ColumnLayout {
            anchors.fill: parent; spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 5
                M3Btn { visible: AppState.aiEnabled; Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: AppState.aiBadge + " AI"; active: root.effTrToolsTab === "ai"; onClicked: root.trToolsTab = "ai" }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: "󰅌 " + AppState.tr("clip_short", "Буфер"); active: root.effTrToolsTab === "clip"; onClicked: root.trToolsTab = "clip" }
                M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 28; text: "󰠮 " + AppState.tr("notes_short", "Заметки"); active: root.effTrToolsTab === "notes"; onClicked: root.trToolsTab = "notes" }
            }

            ColumnLayout {
                visible: root.effTrToolsTab === "ai"
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 32; text: "🎙 " + AppState.tr("nitra_live_short", "Live chat"); onClicked: AppState.sh("if [ -f /tmp/nitra_live_active ]; then " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " stop_live; else " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " start_live; fi") }
                    M3Btn { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 32; altTone: true; text: "󰔊 " + AppState.tr("nitra_ptt_short", "Walkie (PTT)"); onClicked: AppState.sh(JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " ptt_start") }
                }

                ListView {
                    id: chatLv
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 7
                    verticalLayoutDirection: ListView.BottomToTop
                    model: AppState.chatMsgs ? AppState.chatMsgs.slice().reverse() : []

                    delegate: Item {
                        id: ci; required property var modelData
                        readonly property bool isCmd: modelData.role === "cmd"
                        readonly property bool isUser: modelData.role === "user"
                        width: ListView.view.width
                        height: isCmd ? (cb.height + 4) : mc.height

                        Rectangle {
                            id: cb; visible: ci.isCmd
                            width: Math.min(parent.width, cl.implicitWidth + 18); height: 24; radius: 12; color: MaterialTheme.surfaceDeep
                            Text { id: cl; anchors.verticalCenter: parent.verticalCenter; x: 10; width: parent.width - 20; text: " " + AppState.tr("chat_cmd_done", "Executed:") + " " + (ci.modelData.content || ""); elide: Text.ElideRight; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        }

                        Rectangle {
                            id: mc; visible: !ci.isCmd
                            width: parent.width; height: mcol.implicitHeight + 16; radius: 14
                            color: ci.isUser ? MaterialTheme.tonalContainerAlt : MaterialTheme.tonalContainer
                            Column {
                                id: mcol; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 3
                                RowLayout {
                                    width: parent.width
                                    Text { text: ci.isUser ? AppState.tr("chat_you", "You") : (AppState.aiBadge + " " + AppState.aiName); color: ci.isUser ? MaterialTheme.accentB : MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.fillWidth: true }
                                    Rectangle {
                                        visible: !!(ci.modelData.scope && ci.modelData.scope.length > 0)
                                        readonly property bool isLoc: ci.modelData.scope === "local"
                                        Layout.preferredWidth: scLbl.implicitWidth + 10; Layout.preferredHeight: 15; radius: 7.5
                                        color: isLoc ? Qt.color("#4a3614") : MaterialTheme.surfaceDeep
                                        Text { id: scLbl; anchors.centerIn: parent; text: parent.isLoc ? "󰌾 " + AppState.tr("scope_local", "local") : "󰅟 " + AppState.tr("scope_shared", "shared"); color: parent.isLoc ? Qt.color("#ffd166") : MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: parent.isLoc }
                                    }
                                    Text { text: ci.modelData.time || ""; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                }
                                Text { width: parent.width; text: ci.modelData.content || ""; color: MaterialTheme.ink; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; wrapMode: Text.WordWrap }
                            }
                        }
                    }
                }

                TextField {
                    id: nitraFld
                    Layout.fillWidth: true; Layout.preferredHeight: 38
                    placeholderText: AppState.tr("chat_placeholder", "Message {name}...", { name: AppState.aiName })
                    placeholderTextColor: MaterialTheme.inkDim; color: MaterialTheme.ink
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    leftPadding: 15; rightPadding: 15
                    onActiveFocusChanged: root.focusCounter += (activeFocus ? 1 : -1)
                    background: Rectangle { radius: 19; color: nitraFld.activeFocus ? MaterialTheme.surfaceInputFocus : MaterialTheme.surfaceInput }
                    onTextChanged: {
                        const isTyp = text.trim().length > 0
                        if (isTyp !== root.wasTyping) { root.wasTyping = isTyp; AppState.sendNitra("[TYPING:" + (isTyp ? "1" : "0") + "]") }
                    }
                    onAccepted: {
                        const txt = text.trim(); if (!txt) return
                        root.wasTyping = false; text = ""
                        AppState.appendLocalUserMsg(txt); chatLv.positionViewAtBeginning(); AppState.sendNitra(txt)
                    }
                }
            }

            ClipNotesView {
                visible: root.effTrToolsTab !== "ai"
                Layout.fillWidth: true
                Layout.fillHeight: true
                mode: root.effTrToolsTab
                activeView: MaterialTheme.trOpen && MaterialTheme.trTabIdx === 2 && root.effTrToolsTab !== "ai"
                onInputFocusedChanged: root.focusCounter += (inputFocused ? 1 : -1)
            }
        }
    }
}
