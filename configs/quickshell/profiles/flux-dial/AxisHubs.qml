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
    property string rightSubTab: "ai"
    readonly property string effRightTab: (!AppState.aiEnabled && rightSubTab === "ai") ? "clip" : rightSubTab
    property bool wasTyping: false

    // Календарь в левом овале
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
        calMonth = m
        calYear = y
    }

    function resetCalendar() {
        const now = new Date()
        calYear = now.getFullYear()
        calMonth = now.getMonth()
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
        for (let i = startOffset - 1; i >= 0; i--) {
            cells.push({ day: daysInPrev - i, inMonth: false, isToday: false })
        }
        for (let d = 1; d <= daysInMonth; d++) {
            cells.push({ day: d, inMonth: true, isToday: isCurrentMonth && (d === todayDate) })
        }
        while (cells.length < 42) {
            cells.push({ day: cells.length - (startOffset + daysInMonth) + 1, inMonth: false, isToday: false })
        }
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

    function openPwdDialog(pkg, withUpgrade) {
        if (pkgInstalling) {
            AppState.triggerToast("\uf019", AppState.tr("pkg_already_installing", "Already installing {name}", { name: installingPkgName }), false)
            return
        }
        errorLogOpen = false
        selectedPkg = pkg
        lastAttemptPkg = pkg
        installWithUpgrade = !!withUpgrade
        pwdError = ""
        pwdChecking = false
        pwdDialogOpen = true
        pwdInput.text = ""
        Qt.callLater(() => pwdInput.forceActiveFocus())
    }

    function cancelPwdDialog() {
        if (pwdChecking) {
            pkgInstallProc.running = false
            pwdChecking = false
        }
        pwdDialogOpen = false
        installWithUpgrade = false
        pwdError = ""
        pendingPassword = ""
        pwdInput.text = ""
        selectedPkg = null
    }

    function submitInstall() {
        if (!selectedPkg || pwdChecking || pkgInstalling) return
        const pw = pwdInput.text
        if (!pw) {
            pwdError = AppState.tr("pkg_err_enter_pwd", "Enter password")
            return
        }
        pwdError = ""
        pwdChecking = true
        pendingPassword = pw
        installingPkgName = selectedPkg.name
        installIsError = false
        installLogText = ""
        errorLogOpen = false
        let cmd = ["python3", scriptsDir + "/pkg_tool.py", "install", selectedPkg.repo, selectedPkg.name]
        if (installWithUpgrade) cmd.push("--upgrade")
        pkgInstallProc.command = cmd
        pkgInstallProc.running = true
    }

    function copyInstallLog() {
        if (!installLogText) return
        Quickshell.execDetached([
            "python3", "-c",
            "import subprocess, sys; subprocess.run(['wl-copy'], input=sys.argv[1], text=True)",
            installLogText
        ])
        AppState.triggerToast("\uf0c5", AppState.tr("pkg_log_copied", "Log copied to clipboard"), false)
    }

    function startPkgSearch(q) {
        const clean = q.trim()
        if (clean.length < 2) {
            pendingPkgQuery = ""
            if (pkgSearchProc.running) pkgSearchProc.running = false
            pkgSearching = false
            pkgResults = []
            return
        }
        if (pkgSearchProc.running) {
            pendingPkgQuery = clean
            pkgSearchProc.running = false
            return
        }
        pendingPkgQuery = ""
        pkgSearching = true
        pkgSearchProc.command = ["python3", scriptsDir + "/pkg_tool.py", "search", clean]
        pkgSearchProc.running = true
    }

    function markPkgInstalled(pkgName) {
        if (!pkgResults || pkgResults.length === 0) return
        let copy = []
        for (let i = 0; i < pkgResults.length; i++) {
            const it = pkgResults[i]
            if (it.name === pkgName) {
                copy.push({ name: it.name, repo: it.repo, version: it.version, desc: it.desc, installed: true })
            } else {
                copy.push(it)
            }
        }
        pkgResults = copy
    }

    Timer {
        id: pkgSearchDebounce
        interval: 350
        onTriggered: root.startPkgSearch(root.pkgQuery)
    }

    Process {
        id: pkgSearchProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const arr = JSON.parse(line)
                    if (Array.isArray(arr)) root.pkgResults = arr
                } catch (e) {}
            }
        }
        onExited: {
            root.pkgSearching = false
            if (root.pendingPkgQuery !== "") {
                const nextQ = root.pendingPkgQuery
                root.pendingPkgQuery = ""
                root.startPkgSearch(nextQ)
            }
        }
    }

    Process {
        id: pkgInstallProc
        stdinEnabled: true
        onStarted: {
            pkgInstallProc.write(root.pendingPassword + "\n")
            root.pendingPassword = ""
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (msg.stage === "auth_error") {
                        root.pwdChecking = false
                        root.pwdError = msg.msg || AppState.tr("pkg_err_wrong_pwd", "Wrong password")
                        pwdInput.text = ""
                        Qt.callLater(() => pwdInput.forceActiveFocus())
                    } else if (msg.stage === "authed") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        root.installWithUpgrade = false
                        pwdInput.text = ""
                        root.pkgInstalling = true
                        root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installing", "Installing {name}...", { name: root.installingPkgName })
                    } else if (msg.stage === "log") {
                        const ln = msg.msg || ""
                        if (ln) {
                            root.installStatusText = ln
                            const nextLog = root.installLogText ? (root.installLogText + "\n" + ln) : ln
                            root.installLogText = nextLog.length > 8000 ? nextLog.slice(nextLog.length - 8000) : nextLog
                        }
                    } else if (msg.stage === "done") {
                        root.pkgInstalling = false
                        root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installed_msg", "Installed: {name}", { name: root.installingPkgName })
                        root.markPkgInstalled(msg.pkg || root.installingPkgName)
                        AppState.sendBridgeCmd("refresh_apps_force")
                        AppState.triggerToast("\uf019", root.installStatusText, false)
                    } else if (msg.stage === "error") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        root.pkgInstalling = false
                        root.installIsError = true
                        root.installStatusText = msg.msg || AppState.tr("pkg_install_error", "Installation failed")
                        root.installLogText = (msg.details && msg.details.length > 0)
                            ? msg.details
                            : (root.installLogText || root.installStatusText)
                        if (AppState.activeHub === "bottom") root.errorLogOpen = true
                        AppState.triggerToast("\uf071", root.installStatusText, false)
                    }
                } catch (e) {}
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.pendingPassword = ""
            if (root.pwdChecking) {
                root.pwdChecking = false
                if (exitCode !== 0 && root.pwdError === "") {
                    root.pwdError = AppState.tr("pkg_err_wrong_pwd", "Wrong password")
                    pwdInput.text = ""
                }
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

    component GlassBtn: Rectangle {
        id: gBtn
        property string text: ""
        property bool active: false
        signal clicked()
        implicitHeight: 30
        height: 30
        radius: height * 0.5
        color: active
            ? AppState.accent
            : (ma.containsMouse
                ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22)
                : Qt.rgba(0.075, 0.088, 0.145, 0.86))
        border.width: (active || ma.containsMouse) ? 1.4 : 1.0
        border.color: active
            ? "#ffffff"
            : (ma.containsMouse
                ? AppState.accent
                : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.28))
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on border.color { ColorAnimation { duration: 120 } }

        Text {
            anchors.centerIn: parent
            width: parent.width - 14
            text: gBtn.text
            color: gBtn.active ? "#0f0f14" : "#ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: gBtn.clicked()
        }
    }

    // =========================================================================
    // ОВАЛЬНЫЙ ОСТРОВОК (строго вписанный контент, закрытие в краевую подсказку)
    // =========================================================================
    component AxisPanel: PanelWindow {
        id: panel
        required property string axis
        required property string idleIcon
        required property string hubTitle
        required property int panelW
        required property int panelH
        property bool needsKeyboard: false
        property bool lockOpen: false
        default property alias bodyContent: bodyHost.data

        readonly property bool isOpen: AppState.activeHub === axis
        readonly property bool horiz: axis === "top" || axis === "bottom"
        // При открытых окнах якоримся на грань экрана (чтобы вырастать из краевой подсказки и сворачиваться обратно в неё)
        readonly property bool fromEdge: AppState.fluxHasWindows

        property bool mapped: false
        property real openProgress: 0.0

        onIsOpenChanged: {
            if (isOpen) {
                unmapTimer.stop()
                mapped = true
                openKickTimer.restart()
            } else {
                openKickTimer.stop()
                openProgress = 0.0
                unmapTimer.restart()
            }
        }

        Timer {
            id: openKickTimer
            interval: 16
            onTriggered: if (panel.isOpen) panel.openProgress = 1.0
        }

        Timer {
            id: unmapTimer
            interval: 250
            onTriggered: if (!panel.isOpen) panel.mapped = false
        }

        Behavior on openProgress {
            NumberAnimation {
                duration: panel.isOpen ? 300 : 210
                easing.type: panel.isOpen ? Easing.OutCubic : Easing.InCubic
            }
        }

        anchors.top: axis === "top"
        anchors.bottom: axis === "bottom"
        anchors.left: axis === "left"
        anchors.right: axis === "right"
        margins.top: axis === "top" ? (fromEdge ? 6 : 20) : 0
        margins.bottom: axis === "bottom" ? (fromEdge ? 6 : 20) : 0
        margins.left: axis === "left" ? (fromEdge ? 6 : 20) : 0
        margins.right: axis === "right" ? (fromEdge ? 6 : 20) : 0

        implicitWidth: panelW
        implicitHeight: panelH
        visible: mapped && !AppState.inFullscreen

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-flux-hub"
        WlrLayershell.keyboardFocus: isOpen
            ? (lockOpen ? WlrKeyboardFocus.Exclusive : (needsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None))
            : WlrKeyboardFocus.None
        color: "transparent"

        Item {
            anchors.fill: parent
            focus: panel.isOpen && !panel.lockOpen
            Keys.onEscapePressed: AppState.closeHub()

            // Клик по прозрачным углам вне эллипса закрывает островок
            MouseArea {
                anchors.fill: parent
                onClicked: mouse => {
                    const rx = ovalBody.width * 0.5
                    const ry = ovalBody.height * 0.5
                    const dx = mouse.x - (ovalBody.x + rx)
                    const dy = mouse.y - (ovalBody.y + ry)
                    if (rx <= 1 || ry <= 1 || ((dx * dx) / (rx * rx) + (dy * dy) / (ry * ry)) > 1.0) {
                        AppState.closeHub()
                    }
                }
            }

            // Якорь роста/сворачивания:
            // - fromEdge (есть окна): привязан к грани экрана (сворачивается ровно в краевую дугу-подсказку!)
            // - !fromEdge (пустой стол): привязан к внутренней стороне (растёт от дуги шестерни и возвращается в неё)
            Item {
                id: ovalBody
                readonly property real p: panel.openProgress
                width: panel.horiz
                    ? Math.max(220, panel.panelW * (0.36 + 0.64 * p))
                    : Math.max(36, panel.panelW * (0.06 + 0.94 * p))
                height: panel.horiz
                    ? Math.max(36, panel.panelH * (0.06 + 0.94 * p))
                    : Math.max(220, panel.panelH * (0.36 + 0.64 * p))
                x: {
                    if (panel.axis === "left") return panel.fromEdge ? 0 : (parent.width - width)
                    if (panel.axis === "right") return panel.fromEdge ? (parent.width - width) : 0
                    return (parent.width - width) * 0.5
                }
                y: {
                    if (panel.axis === "top") return panel.fromEdge ? 0 : (parent.height - height)
                    if (panel.axis === "bottom") return panel.fromEdge ? (parent.height - height) : 0
                    return (parent.height - height) * 0.5
                }
                opacity: Math.min(1.0, p * 2.5)

                // Обсидианово-орбитальный эллипс в стиле KeyHud (двойной контур + глубокое ядро)
                Canvas {
                    id: ovalCanvas
                    anchors.fill: parent
                    antialiasing: true

                    property color rimCol: AppState.accent
                    property real prog: ovalBody.p

                    onRimColChanged: requestPaint()
                    onProgChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onAvailableChanged: if (available) requestPaint()

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        ctx.clearRect(0, 0, width, height)
                        const pad = 8.5
                        const rx = Math.max(4, width * 0.5 - pad)
                        const ry = Math.max(4, height * 0.5 - pad)
                        const cx = width * 0.5
                        const cy = height * 0.5

                        function traceEllipse(erx, ery) {
                            ctx.save()
                            ctx.beginPath()
                            ctx.translate(cx, cy)
                            ctx.scale(Math.max(1, erx), Math.max(1, ery))
                            ctx.arc(0, 0, 1.0, 0, Math.PI * 2)
                            ctx.restore()
                        }

                        // 1. Внешнее орбитальное кольцо-ореол (+5.5px)
                        traceEllipse(rx + 5.5, ry + 5.5)
                        ctx.lineWidth = 1.0
                        ctx.strokeStyle = Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.34)
                        ctx.stroke()

                        // 2. Глубокое обсидиановое ядро с тонким радиальным рефлексом акцента
                        traceEllipse(rx, ry)
                        const rg = ctx.createRadialGradient(
                            cx, cy - ry * 0.22, Math.min(rx, ry) * 0.08,
                            cx, cy, Math.max(rx, ry)
                        )
                        rg.addColorStop(0.0, Qt.rgba(
                            0.045 + rimCol.r * 0.045,
                            0.052 + rimCol.g * 0.045,
                            0.092 + rimCol.b * 0.055,
                            0.91
                        ))
                        rg.addColorStop(0.58, Qt.rgba(0.032, 0.038, 0.068, 0.92))
                        rg.addColorStop(1.0, Qt.rgba(0.022, 0.026, 0.048, 0.95))
                        ctx.fillStyle = rg
                        ctx.fill()

                        // 3. Мягкое свечение кромки + чёткий 2px акцентный обод
                        ctx.lineWidth = 4.6
                        ctx.strokeStyle = Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.20)
                        ctx.stroke()

                        ctx.lineWidth = 2.0
                        ctx.strokeStyle = Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.80)
                        ctx.stroke()

                        // 4. Внутренний деликатный орбитальный контур
                        if (rx > 16 && ry > 16) {
                            traceEllipse(rx - 4.5, ry - 4.5)
                            ctx.lineWidth = 0.9
                            ctx.strokeStyle = Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.14)
                            ctx.stroke()
                        }
                    }
                }

                // Орбитальный узел-иконка на кромке овала со стороны якоря
                Rectangle {
                    id: edgeBadgeIcon
                    width: 28; height: 28; radius: 14
                    z: 4
                    color: edgeIcoMa.containsMouse
                        ? AppState.accent
                        : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.16)
                    border.width: 1
                    border.color: edgeIcoMa.containsMouse
                        ? AppState.accent
                        : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.55)
                    Behavior on color { ColorAnimation { duration: 120 } }
                    x: {
                        if (panel.axis === "left") return panel.fromEdge ? 16 : (parent.width - width - 16)
                        if (panel.axis === "right") return panel.fromEdge ? (parent.width - width - 16) : 16
                        return (parent.width - width) * 0.5
                    }
                    y: {
                        if (panel.axis === "top") return panel.fromEdge ? 14 : (parent.height - height - 14)
                        if (panel.axis === "bottom") return panel.fromEdge ? (parent.height - height - 14) : 14
                        return (parent.height - height) * 0.5
                    }

                    Text {
                        anchors.centerIn: parent
                        text: panel.idleIcon
                        color: edgeIcoMa.containsMouse ? "#0f0f14" : AppState.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: panel.idleIcon.length > 1 ? 11 : 14
                        font.bold: true
                    }

                    MouseArea {
                        id: edgeIcoMa
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: AppState.closeHub()
                    }
                }

                // Кнопка закрытия строго на противоположной от зоны открытия кромке эллипса
                Rectangle {
                    id: oppositeCloseBtn
                    width: 28; height: 28; radius: 14
                    z: 5
                    opacity: Math.max(0.0, Math.min(1.0, (panel.openProgress - 0.35) / 0.65))
                    visible: panel.openProgress > 0.35
                    x: {
                        if (panel.axis === "left") return panel.fromEdge ? (parent.width - width - 16) : 16
                        if (panel.axis === "right") return panel.fromEdge ? 16 : (parent.width - width - 16)
                        return (parent.width - width) * 0.5
                    }
                    y: {
                        if (panel.axis === "top") return panel.fromEdge ? (parent.height - height - 14) : 14
                        if (panel.axis === "bottom") return panel.fromEdge ? 14 : (parent.height - height - 14)
                        return (parent.height - height) * 0.5
                    }
                    color: oppClsMa.containsMouse ? AppState.accent : Qt.rgba(0.075, 0.088, 0.145, 0.90)
                    border.width: 1
                    border.color: oppClsMa.containsMouse
                        ? AppState.accent
                        : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.45)
                    Behavior on color { ColorAnimation { duration: 120 } }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf00d"
                        color: oppClsMa.containsMouse ? "#0f0f14" : "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11; font.bold: true
                    }
                    MouseArea {
                        id: oppClsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: AppState.closeHub()
                    }
                }

                // Строго вписанная безопасная область:
                // marginX = 0.178*W (hx = 0.644*rx), marginY = 0.168*H (hy = 0.664*ry)
                // -> (0.644)^2 + (0.664)^2 = 0.856 < 1.0 (запас ~22px на каждом углу!) + жёсткий clip: true
                Item {
                    id: safeContentBox
                    anchors.fill: parent
                    anchors.leftMargin: Math.ceil(panel.panelW * 0.178)
                    anchors.rightMargin: Math.ceil(panel.panelW * 0.178)
                    anchors.topMargin: Math.ceil(panel.panelH * 0.168)
                    anchors.bottomMargin: Math.ceil(panel.panelH * 0.168)
                    clip: true
                    opacity: Math.max(0.0, Math.min(1.0, (panel.openProgress - 0.38) / 0.62))
                    visible: panel.openProgress > 0.35

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 7

                        // Орбитальная пилюля-заголовок с градиентными лучами (как в KeyHud)
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 26

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: hubTitlePill.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                height: 1
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.55) }
                                }
                            }

                            Rectangle {
                                id: hubTitlePill
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 28, hubTitleLbl.implicitWidth + 24)
                                height: 24
                                radius: 12
                                color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.14)
                                border.width: 1
                                border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.50)

                                Text {
                                    id: hubTitleLbl
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, parent.width - 16)
                                    text: panel.hubTitle.toUpperCase()
                                    color: AppState.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                anchors.left: hubTitlePill.right
                                anchors.leftMargin: 10
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 1
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.55) }
                                    GradientStop { position: 1.0; color: "transparent" }
                                }
                            }
                        }

                        Item {
                            id: bodyHost
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 1. СЕВЕР (ВВЕРХ): СИСТЕМА
    // =========================================================================
    AxisPanel {
        id: hubTop
        axis: "top"
        idleIcon: "󰒓"
        hubTitle: AppState.tr("common_system", "System")
        panelW: 700
        panelH: 560

        Flickable {
            anchors.fill: parent
            contentHeight: sysCol.implicitHeight
            clip: true

            ColumnLayout {
                id: sysCol
                width: parent.width
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.wifiText
                        onClicked: { AppState.closeHub(); AppState.openNetModal("wifi") }
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.btText
                        onClicked: { AppState.closeHub(); AppState.openNetModal("bt") }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰤨 " + AppState.tr("sys_wifi_toggle", "Wi-Fi On/Off")
                        onClicked: AppState.sh("nmcli radio wifi | grep -q enabled && nmcli radio wifi off || nmcli radio wifi on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰂯 " + AppState.tr("sys_bt_toggle", "BT On/Off")
                        onClicked: AppState.sh("bluetoothctl show | grep -q 'Powered: yes' && bluetoothctl power off || bluetoothctl power on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: AppState.briText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "-10%"; onClicked: AppState.sh("brightnessctl s 10%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "+10%"; onClicked: AppState.sh("brightnessctl s +10%; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: AppState.volText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "-5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "+5%"; onClicked: AppState.sh("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.preferredWidth: 56; text: AppState.tr("sys_mute_btn", "Mute"); onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: AppState.micText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "-5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "+5%"; onClicked: AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SOURCE@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: AppState.tr("sys_mute_btn", "Mute"); onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "󰒓 " + AppState.tr("sys_mixer", "Mixer"); onClicked: AppState.sh("setsid -f pavucontrol >/dev/null 2>&1") }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: AppState.langText
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 72
                    }
                    GlassBtn { Layout.fillWidth: true; text: "EN"; onClicked: AppState.sh("hyprctl switchxkblayout all 0") }
                    GlassBtn { Layout.fillWidth: true; text: "UA"; onClicked: AppState.sh("hyprctl switchxkblayout all 1") }
                    GlassBtn { Layout.fillWidth: true; text: "RU"; onClicked: AppState.sh("hyprctl switchxkblayout all 2") }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 5
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰍹 " + (AppState.frameAmbi ? AppState.tr("sys_wave_ambi", "Wave Ambi") : AppState.tr("sys_wave_matugen", "Wave Matugen"))
                        active: AppState.frameAmbi
                        onClicked: { AppState.frameAmbi = !AppState.frameAmbi; AppState.saveQuadPrefs() }
                    }
                    GlassBtn {
                        visible: AppState.hasBattery
                        Layout.fillWidth: true
                        text: AppState.showSysLoad ? "󰍛 CPU / RAM" : "󰁹 " + AppState.tr("meter_battery_short", "Батарея")
                        active: AppState.showSysLoad
                        onClicked: AppState.toggleMeterMode()
                    }
                }

                Text {
                    text: AppState.tr("power_title", "Power") + (AppState.hasBattery ? (" · " + AppState.batText) : "") + " · CPU " + AppState.cpuPct + "% · RAM " + AppState.ramPct + "%"
                    color: AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                    Layout.alignment: Qt.AlignHCenter
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰌪 " + AppState.tr("power_eco", "Eco")
                        active: AppState.powerProfile === "power-saver"
                        onClicked: AppState.setPowerProfile("power-saver", AppState.tr("power_eco_desc", "Eco (Power saver)"))
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰾅 " + AppState.tr("power_balanced", "Balance")
                        active: AppState.powerProfile === "balanced"
                        onClicked: AppState.setPowerProfile("balanced", AppState.tr("power_balanced", "Balance"))
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰓅 " + AppState.tr("power_perf", "Perf")
                        active: AppState.powerProfile === "performance"
                        onClicked: AppState.setPowerProfile("performance", AppState.tr("power_perf_desc", "Perf (Performance)"))
                    }
                }

                GlassBtn {
                    Layout.fillWidth: true
                    text: "󰒓  " + AppState.tr("settings_title", "Sonara Settings")
                    onClicked: { AppState.closeHub(); AppState.openSettings("visual") }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    GlassBtn { Layout.fillWidth: true; text: "󰌾 " + AppState.tr("power_lock_short", "Lock"); onClicked: { AppState.closeHub(); AppState.sh("~/.config/hypr/scripts/sonara-lock-info lock") } }
                    GlassBtn { Layout.fillWidth: true; text: "󰤄 " + AppState.tr("power_sleep", "Sleep"); onClicked: { AppState.closeHub(); AppState.sh("systemctl suspend") } }
                    GlassBtn { Layout.fillWidth: true; text: "󰜉 " + AppState.tr("power_reboot_short", "Reboot"); onClicked: AppState.sh("systemctl reboot") }
                    GlassBtn { Layout.fillWidth: true; text: "󰐥 " + AppState.tr("power_off_short", "Off"); onClicked: AppState.sh("systemctl poweroff") }
                }
            }
        }
    }

    // =========================================================================
    // 2. ЮГ (ВНИЗ): ПРОГРАММЫ (УСТАНОВЛЕННЫЕ + PACMAN/AUR) И ОБОИ/КАНВАС/ТЕМЫ
    // =========================================================================
    AxisPanel {
        id: hubBottom
        axis: "bottom"
        idleIcon: "󰀻"
        hubTitle: AppState.tr("hub_apps_env", "Apps & Environment")
        panelW: 780
        panelH: 580
        needsKeyboard: true
        lockOpen: root.pwdDialogOpen || root.errorLogOpen
        property string tab: "apps"

        onIsOpenChanged: {
            if (!isOpen) {
                if (root.pwdDialogOpen) root.cancelPwdDialog()
                root.errorLogOpen = false
            }
        }

        Item {
            anchors.fill: parent

            ColumnLayout {
                anchors.fill: parent
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰀻 " + AppState.tr("drawer_apps", "Apps")
                        active: hubBottom.tab === "apps"
                        onClicked: hubBottom.tab = "apps"
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰸉 " + AppState.tr("wall_title", "Wallpaper")
                        active: hubBottom.tab === "walls"
                        onClicked: {
                            hubBottom.tab = "walls"
                            if (AppState.wallTab === "vid") AppState.refreshVideoWallpapers()
                            else if (AppState.wallTab === "canvas") AppState.sendBridgeCmd("refresh_canvases")
                            else if (AppState.wallTab === "themes") AppState.sendBridgeCmd("refresh_themes")
                        }
                    }
                }

                // Вкладка: Программы
                ColumnLayout {
                    visible: hubBottom.tab === "apps"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        GlassBtn {
                            Layout.fillWidth: true
                            height: 28
                            text: "\uf00c " + AppState.tr("pkg_sub_installed", "Installed")
                            active: root.appsSubTab === "installed"
                            onClicked: root.appsSubTab = "installed"
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            height: 28
                            text: "\uf019 " + AppState.tr("pkg_sub_search", "Search (AUR)")
                            active: root.appsSubTab === "search"
                            onClicked: root.appsSubTab = "search"
                        }
                    }

                    // Установленные
                    ColumnLayout {
                        visible: root.appsSubTab === "installed"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        TextField {
                            id: searchField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            placeholderText: AppState.tr("apps_search_placeholder", "Search apps...")
                            placeholderTextColor: AppState.dim
                            color: "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                            leftPadding: 14; rightPadding: 14
                            text: root.appSearch
                            onTextChanged: root.appSearch = text
                            background: Rectangle {
                                radius: 17
                                color: Qt.rgba(0.045, 0.054, 0.092, 0.92)
                                border.width: 1
                                border.color: searchField.activeFocus ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 5
                            model: {
                                const q = root.appSearch.trim().toLowerCase()
                                if (!q) return AppState.apps
                                return AppState.apps.filter(a => (a.name || "").toLowerCase().indexOf(q) !== -1)
                            }
                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width
                                height: 36
                                radius: 18
                                color: appMa.containsMouse ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22) : Qt.rgba(0.072, 0.084, 0.140, 0.86)
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12; anchors.rightMargin: 12
                                    spacing: 8
                                    Image {
                                        visible: modelData.iconPath && modelData.iconPath.length > 0
                                        source: modelData.iconPath || ""
                                        Layout.preferredWidth: 20; Layout.preferredHeight: 20
                                        sourceSize: Qt.size(20, 20)
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                    }
                                    Text {
                                        text: modelData.name || ""
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                                MouseArea {
                                    id: appMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        AppState.sh("setsid -f " + modelData.cmd + " >/dev/null 2>&1")
                                        AppState.closeHub()
                                    }
                                }
                            }
                        }
                    }

                    // Поиск Pacman + AUR
                    ColumnLayout {
                        visible: root.appsSubTab === "search"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TextField {
                                id: pkgSearchField
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                placeholderText: AppState.tr("pkg_input_placeholder", "Package (pacman / AUR)...")
                                placeholderTextColor: AppState.dim
                                color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12; font.bold: true
                                leftPadding: 14; rightPadding: 14
                                background: Rectangle {
                                    radius: 17
                                    color: Qt.rgba(0.045, 0.054, 0.092, 0.92)
                                    border.width: 1
                                    border.color: pkgSearchField.activeFocus ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                                }
                                onTextChanged: {
                                    root.pkgQuery = text
                                    pkgSearchDebounce.restart()
                                }
                                onAccepted: {
                                    pkgSearchDebounce.stop()
                                    root.startPkgSearch(text)
                                }
                            }

                            GlassBtn {
                                Layout.preferredWidth: 82
                                height: 34
                                text: "\uf0b0 " + (root.hideInstalled ? AppState.tr("pkg_filter_new", "New") : AppState.tr("pkg_filter_all", "All"))
                                active: root.hideInstalled
                                onClicked: root.hideInstalled = !root.hideInstalled
                            }
                        }

                        Rectangle {
                            visible: root.pkgInstalling || root.installStatusText.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: 17
                            color: root.installIsError
                                ? (statusMa.containsMouse ? "#77ff4d6d" : "#55ff4d6d")
                                : (statusMa.containsMouse ? "#550a0c12" : "#440a0c12")
                            border.width: 1
                            border.color: root.installIsError ? "#ff4d6d" : AppState.accentDim

                            MouseArea {
                                id: statusMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: root.installLogText.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (root.installLogText.length > 0) root.errorLogOpen = true
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12; anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    text: (root.pkgInstalling ? "\uf021 " : (root.installIsError ? "\uf071 " : "\uf00c ")) + root.installStatusText
                                    elide: Text.ElideRight
                                    color: root.installIsError ? "#ffd6de" : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11; font.bold: true
                                }

                                Rectangle {
                                    visible: root.installLogText.length > 0
                                    Layout.preferredWidth: logBtnLbl.implicitWidth + 12
                                    Layout.preferredHeight: 20
                                    radius: 10
                                    color: root.installIsError ? "#44ffffff" : "#22ffffff"
                                    Text {
                                        id: logBtnLbl
                                        anchors.centerIn: parent
                                        text: AppState.tr("pkg_log_btn", "Log")
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10; font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.errorLogOpen = true
                                    }
                                }

                                Rectangle {
                                    visible: !root.pkgInstalling
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                    radius: 10
                                    color: clrStMa.containsMouse ? "#28ffffff" : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uf00d"
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                    }
                                    MouseArea {
                                        id: clrStMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.installStatusText = ""
                                            root.installLogText = ""
                                            root.installIsError = false
                                            root.errorLogOpen = false
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            readonly property var filteredPkgs: root.pkgResults.filter(p => !root.hideInstalled || !p.installed)

                            Text {
                                visible: root.pkgSearching && parent.filteredPkgs.length === 0
                                anchors.centerIn: parent
                                text: "\uf021 " + AppState.tr("pkg_searching", "Searching Pacman & AUR...")
                                color: AppState.accent
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12; font.bold: true
                            }

                            Text {
                                visible: !root.pkgSearching && parent.filteredPkgs.length === 0
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                text: root.pkgQuery.trim().length < 2
                                    ? AppState.tr("pkg_hint_min2", "Enter at least 2 chars\nto search packages")
                                    : (root.hideInstalled && root.pkgResults.length > 0
                                        ? AppState.tr("pkg_all_installed", "All found packages\nare already installed")
                                        : AppState.tr("pkg_not_found", "Nothing found"))
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                            }

                            ListView {
                                visible: parent.filteredPkgs.length > 0
                                anchors.fill: parent
                                clip: true
                                spacing: 5
                                model: parent.filteredPkgs

                                delegate: Rectangle {
                                    id: pkgCard
                                    required property var modelData
                                    readonly property bool isAur: modelData.repo === "aur"
                                    width: ListView.view.width
                                    height: 54
                                    radius: 24
                                    color: pma.containsMouse ? AppState.accent : Qt.rgba(0.072, 0.084, 0.140, 0.86)
                                    border.width: 1
                                    border.color: pma.containsMouse ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Column {
                                        anchors.fill: parent
                                        anchors.leftMargin: 16; anchors.rightMargin: 16
                                        anchors.topMargin: 7; anchors.bottomMargin: 7
                                        spacing: 3

                                        RowLayout {
                                            width: parent.width
                                            spacing: 6

                                            Text {
                                                Layout.fillWidth: true
                                                text: pkgCard.modelData.name
                                                elide: Text.ElideRight
                                                color: pma.containsMouse ? "#0f0f14" : "#ffffff"
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 12; font.bold: true
                                            }

                                            Rectangle {
                                                Layout.preferredWidth: repoLbl.implicitWidth + 12
                                                Layout.preferredHeight: 16
                                                radius: 8
                                                color: pma.containsMouse
                                                    ? "#260f0f14"
                                                    : (pkgCard.isAur ? AppState.accentDim : "#24ffffff")
                                                Text {
                                                    id: repoLbl
                                                    anchors.centerIn: parent
                                                    text: pkgCard.modelData.repo.toUpperCase()
                                                    color: pma.containsMouse
                                                        ? "#0f0f14"
                                                        : (pkgCard.isAur ? AppState.accent : AppState.dim)
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 9; font.bold: true
                                                }
                                            }

                                            Text {
                                                text: pkgCard.modelData.installed ? "\uf00c" : "\uf019"
                                                color: pma.containsMouse
                                                    ? "#0f0f14"
                                                    : (pkgCard.modelData.installed ? "#6ee7b7" : AppState.accent)
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 11; font.bold: true
                                            }
                                        }

                                        Text {
                                            width: parent.width
                                            text: (pkgCard.modelData.desc || pkgCard.modelData.version || "")
                                            elide: Text.ElideRight
                                            color: pma.containsMouse ? "#cc0f0f14" : AppState.dim
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 10
                                        }
                                    }

                                    MouseArea {
                                        id: pma
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openPwdDialog(pkgCard.modelData, false)
                                    }
                                }
                            }
                        }
                    }
                }

                // Вкладка: Обои, канвасы и темы
                ColumnLayout {
                    visible: hubBottom.tab === "walls"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.tr("wall_tab_img", "Images")
                            active: AppState.wallTab === "img"
                            onClicked: AppState.wallTab = "img"
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.tr("wall_tab_vid", "Video")
                            active: AppState.wallTab === "vid"
                            onClicked: {
                                AppState.wallTab = "vid"
                                AppState.refreshVideoWallpapers()
                            }
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.tr("wall_tab_canvas", "Canvas")
                            active: AppState.wallTab === "canvas"
                            onClicked: {
                                AppState.wallTab = "canvas"
                                AppState.sendBridgeCmd("refresh_canvases")
                            }
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.tr("wall_tab_themes", "Themes")
                            active: AppState.wallTab === "themes"
                            onClicked: {
                                AppState.wallTab = "themes"
                                AppState.sendBridgeCmd("refresh_themes")
                            }
                        }
                    }

                    RowLayout {
                        visible: AppState.wallTab === "img" || AppState.wallTab === "vid"
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: "󰒝 " + (AppState.wallTab === "vid" ? AppState.tr("wall_random_vid", "Rand. video") : AppState.tr("wall_random_img", "Random"))
                            onClicked: {
                                AppState.wpPaused = false
                                if (AppState.activeCanvas !== "") {
                                    AppState.activeCanvas = ""
                                    AppState.sh("rm -f ~/.cache/qs_canvas_wp")
                                }
                                if (AppState.wallTab === "vid") {
                                    AppState.sh('f=$(find "$HOME/Videos/WP_Videos" -maxdepth 1 -type f \\( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.webm" -o -iname "*.mov" \\) | shuf -n1); [ -n "$f" ] && WP="$f" $HOME/.local/bin/sonara-wallpaper "$WP"')
                                } else {
                                    AppState.sh('f=$(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.png" -o -iname "*.webp" \\) | shuf -n1); [ -n "$f" ] && WP="$f" $HOME/.local/bin/sonara-wallpaper "$WP"')
                                }
                            }
                        }
                        GlassBtn {
                            Layout.preferredWidth: 34
                            text: AppState.wpPaused ? "\uf04b" : "\uf04c"
                            active: AppState.wpPaused
                            onClicked: AppState.toggleWpPause()
                        }
                        GlassBtn {
                            Layout.preferredWidth: 34
                            text: AppState.wpMuted ? "󰝟" : "󰕾"
                            active: AppState.wpMuted
                            onClicked: AppState.toggleWpMute()
                        }
                    }

                    RowLayout {
                        visible: AppState.wallTab === "img" || AppState.wallTab === "vid"
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: "󰑓 " + (AppState.wallTab === "vid"
                                ? (AppState.wpAuto ? AppState.tr("wall_autoswitch_on", "Auto-next: ON") : AppState.tr("wall_autoswitch", "Auto-next"))
                                : (AppState.wpAuto ? AppState.tr("wall_auto_on", "Auto: ON") : AppState.tr("wall_auto", "Auto")))
                            active: AppState.wpAuto
                            onClicked: AppState.toggleWpAuto()
                        }

                        Rectangle {
                            visible: AppState.wallTab === "img"
                            Layout.preferredWidth: 112
                            Layout.preferredHeight: 30
                            radius: 15
                            color: Qt.rgba(0.072, 0.084, 0.140, 0.86)
                            border.width: 1
                            border.color: AppState.wpAuto ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                            opacity: AppState.wpAuto ? 1.0 : 0.8

                            WheelHandler {
                                onWheel: event => AppState.stepWpInterval(event.angleDelta.y > 0 ? 1 : -1)
                            }

                            Row {
                                anchors.fill: parent
                                Rectangle {
                                    width: 28; height: parent.height; radius: 14
                                    color: wpMinusMa.containsMouse ? AppState.accentDim : "transparent"
                                    Text {
                                        anchors.centerIn: parent; text: "−"; color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                    }
                                    MouseArea {
                                        id: wpMinusMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: AppState.stepWpInterval(-1)
                                    }
                                }
                                Text {
                                    width: parent.width - 56; height: parent.height
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    text: AppState.formatWpInterval(AppState.wpImgIntervalSec)
                                    color: AppState.wpAuto ? AppState.accent : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                }
                                Rectangle {
                                    width: 28; height: parent.height; radius: 14
                                    color: wpPlusMa.containsMouse ? AppState.accentDim : "transparent"
                                    Text {
                                        anchors.centerIn: parent; text: "+"; color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                    }
                                    MouseArea {
                                        id: wpPlusMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: AppState.stepWpInterval(1)
                                    }
                                }
                            }
                        }
                    }

                    GridView {
                        visible: AppState.wallTab === "img" || AppState.wallTab === "vid"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: width / 3
                        cellHeight: 92
                        model: AppState.wallTab === "vid" ? AppState.videoWallpapers : AppState.wallpapers
                        delegate: Item {
                            required property var modelData
                            width: GridView.view.cellWidth
                            height: GridView.view.cellHeight
                            Rectangle {
                                anchors.fill: parent; anchors.margins: 3
                                radius: 22; color: Qt.rgba(0.072, 0.084, 0.140, 0.86)
                                border.width: 1
                                border.color: wpMa.containsMouse ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: {
                                        const p = AppState.wallTab === "vid" ? (modelData.thumb || "") : (modelData.path || "")
                                        return p ? ("file://" + p) : ""
                                    }
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize: Qt.size(180, 108)
                                }
                                Rectangle {
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                    height: 22; color: "#b8000000"
                                    Text {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                        text: modelData.shortName || modelData.name || ""
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                        elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                                        horizontalAlignment: Text.AlignHCenter
                                    }
                                }
                                MouseArea {
                                    id: wpMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: AppState.applyWallpaper(modelData.path)
                                }
                            }
                        }
                    }

                    // Канвасы
                    ColumnLayout {
                        visible: AppState.wallTab === "canvas"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            GlassBtn {
                                Layout.fillWidth: true
                                active: true
                                text: "󰏗 " + AppState.tr("canvas_open_workshop", "Workshop & Settings")
                                onClicked: { AppState.closeHub(); AppState.openSettings("canvas") }
                            }
                            GlassBtn {
                                visible: AppState.activeCanvas !== ""
                                Layout.preferredWidth: 34
                                text: "󰅖"
                                onClicked: AppState.clearCanvas()
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Text {
                                visible: AppState.canvases.length === 0
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                text: AppState.tr("canvas_empty_dir", "No scenes found in\n~/.config/quickshell-canvas")
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            }

                            GridView {
                                visible: AppState.canvases.length > 0
                                anchors.fill: parent
                                clip: true
                                cellWidth: width / 3
                                cellHeight: 92
                                model: AppState.canvases
                                delegate: Item {
                                    id: canvasTile
                                    required property var modelData
                                    readonly property bool isAct: modelData.id === AppState.activeCanvas
                                    width: GridView.view.cellWidth
                                    height: GridView.view.cellHeight

                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 3
                                        radius: 22; color: Qt.rgba(0.072, 0.084, 0.140, 0.86)
                                        border.width: canvasTile.isAct ? 2 : 1
                                        border.color: (canvasTile.isAct || cvMa.containsMouse) ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                                        clip: true

                                        Image {
                                            anchors.fill: parent; anchors.margins: canvasTile.isAct ? 2 : 1
                                            source: canvasTile.modelData.thumb ? ("file://" + canvasTile.modelData.thumb) : ""
                                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                                            sourceSize: Qt.size(180, 108)
                                        }
                                        Text {
                                            visible: !canvasTile.modelData.thumb
                                            anchors.centerIn: parent; anchors.verticalCenterOffset: -8
                                            text: "󰘦"; color: canvasTile.isAct ? AppState.accent : AppState.dim
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 22
                                        }
                                        Rectangle {
                                            visible: canvasTile.isAct
                                            anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 6
                                            width: 18; height: 18; radius: 9; color: AppState.accent
                                            Text {
                                                anchors.centerIn: parent; text: "\uf00c"; color: "#0f0f14"
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                            }
                                        }
                                        Rectangle {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            height: 22; color: canvasTile.isAct ? AppState.accent : "#b8000000"
                                            Text {
                                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                text: canvasTile.modelData.name
                                                color: canvasTile.isAct ? "#0f0f14" : "#ffffff"
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                                font.bold: canvasTile.isAct; elide: Text.ElideRight
                                                verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
                                            }
                                        }
                                        MouseArea {
                                            id: cvMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (canvasTile.isAct) AppState.clearCanvas()
                                                else AppState.applyCanvas(canvasTile.modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Профили Quickshell
                    Item {
                        visible: AppState.wallTab === "themes"
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Text {
                            visible: AppState.themes.length === 0
                            anchors.centerIn: parent
                            text: AppState.tr("themes_empty", "No themes found")
                            color: AppState.dim
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                        }

                        GridView {
                            visible: AppState.themes.length > 0
                            anchors.fill: parent
                            clip: true
                            cellWidth: width / 3
                            cellHeight: 92
                            model: AppState.themes
                            delegate: Item {
                                id: themeTile
                                required property var modelData
                                readonly property bool isAct: modelData.active || modelData.name === AppState.currentTheme
                                width: GridView.view.cellWidth
                                height: GridView.view.cellHeight

                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 3
                                    radius: 22; color: Qt.rgba(0.072, 0.084, 0.140, 0.86)
                                    border.width: themeTile.isAct ? 2 : 1
                                    border.color: (themeTile.isAct || thMa.containsMouse) ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)
                                    clip: true

                                    Image {
                                        anchors.fill: parent; anchors.margins: themeTile.isAct ? 2 : 1
                                        source: themeTile.modelData.thumb ? ("file://" + themeTile.modelData.thumb) : ""
                                        fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                                        sourceSize: Qt.size(180, 108)
                                    }
                                    Text {
                                        visible: !themeTile.modelData.thumb
                                        anchors.centerIn: parent; anchors.verticalCenterOffset: -8
                                        text: "󰏘"; color: themeTile.isAct ? AppState.accent : AppState.dim
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 22
                                    }
                                    Rectangle {
                                        visible: themeTile.isAct
                                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 6
                                        width: 18; height: 18; radius: 9; color: AppState.accent
                                        Text {
                                            anchors.centerIn: parent; text: "\uf00c"; color: "#0f0f14"
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                        }
                                    }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        height: 22; color: themeTile.isAct ? AppState.accent : "#b8000000"
                                        Text {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                            text: themeTile.modelData.name
                                            color: themeTile.isAct ? "#0f0f14" : "#ffffff"
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                            font.bold: themeTile.isAct; elide: Text.ElideRight
                                            verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
                                        }
                                    }
                                    MouseArea {
                                        id: thMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: themeTile.isAct ? Qt.ArrowCursor : Qt.PointingHandCursor
                                        onClicked: if (!themeTile.isAct) AppState.applyTheme(themeTile.modelData.name)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Модалка пароля sudo
            Rectangle {
                id: pwdOverlay
                visible: root.pwdDialogOpen
                anchors.fill: parent
                z: 50
                radius: 26
                color: "#e608090e"
                focus: root.pwdDialogOpen
                Keys.onEscapePressed: root.cancelPwdDialog()

                MouseArea { anchors.fill: parent; onClicked: root.cancelPwdDialog() }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 16, 360)
                    height: pwdCol.implicitHeight + 28
                    radius: 24
                    color: Qt.rgba(0.032, 0.038, 0.068, 0.96)
                    border.width: 1.5
                    border.color: AppState.accent

                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: pwdCol
                        anchors.fill: parent; anchors.margins: 16; spacing: 10

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Text {
                                Layout.fillWidth: true
                                text: root.selectedPkg
                                    ? ((root.installWithUpgrade
                                        ? ("\uf021 " + AppState.tr("pkg_upgrade_syu", "Upgrade (-Syu):") + " ")
                                        : (root.selectedPkg.installed
                                            ? ("\uf021 " + AppState.tr("pkg_reinstall", "Reinstall:") + " ")
                                            : ("\uf019 " + AppState.tr("pkg_install_colon", "Install:") + " ")))
                                        + root.selectedPkg.name)
                                    : ""
                                elide: Text.ElideRight; color: AppState.accent
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                            Rectangle {
                                visible: root.selectedPkg !== null
                                Layout.preferredWidth: mRepoLbl.implicitWidth + 12
                                Layout.preferredHeight: 18; radius: 9; color: AppState.accentDim
                                Text {
                                    id: mRepoLbl; anchors.centerIn: parent
                                    text: root.selectedPkg ? root.selectedPkg.repo.toUpperCase() : ""
                                    color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true
                                }
                            }
                        }

                        Text {
                            visible: root.selectedPkg && (root.selectedPkg.desc || "").length > 0
                            Layout.fillWidth: true
                            text: root.selectedPkg ? (root.selectedPkg.desc || "") : ""
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                            color: AppState.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                        }

                        TextField {
                            id: pwdInput
                            Layout.fillWidth: true; Layout.preferredHeight: 34
                            echoMode: TextInput.Password
                            placeholderText: AppState.tr("pkg_sudo_placeholder", "Sudo password...")
                            placeholderTextColor: AppState.dim; color: "#ffffff"
                            enabled: !root.pwdChecking
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                            leftPadding: 14; rightPadding: 14
                            background: Rectangle {
                                radius: 17; color: "#16ffffff"; border.width: 1
                                border.color: root.pwdError.length > 0 ? "#ff4d6d"
                                    : (pwdInput.activeFocus ? AppState.accent : AppState.accentDim)
                            }
                            Keys.onEscapePressed: root.cancelPwdDialog()
                            onAccepted: root.submitInstall()
                        }

                        Text {
                            visible: root.pwdError.length > 0 || root.pwdChecking
                            Layout.fillWidth: true
                            text: root.pwdChecking
                                ? ("\uf021 " + AppState.tr("pkg_checking_pwd", "Checking password..."))
                                : ("\uf071 " + root.pwdError)
                            color: root.pwdChecking ? AppState.accent : "#ff6b81"
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            GlassBtn {
                                Layout.fillWidth: true; height: 32
                                text: AppState.tr("common_cancel_esc", "Cancel [Esc]")
                                onClicked: root.cancelPwdDialog()
                            }
                            Rectangle {
                                Layout.fillWidth: true; height: 32; radius: 16
                                opacity: root.pwdChecking ? 0.5 : 1.0
                                color: okMa.containsMouse ? "#ffffff" : AppState.accent
                                Text {
                                    anchors.centerIn: parent
                                    text: "\uf019 " + AppState.tr("pkg_install_btn", "Install")
                                    color: "#0f0f14"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                }
                                MouseArea {
                                    id: okMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; enabled: !root.pwdChecking
                                    onClicked: root.submitInstall()
                                }
                            }
                        }
                    }
                }
            }

            // Модалка лога установки / ошибки
            Rectangle {
                id: errorOverlay
                visible: root.errorLogOpen
                anchors.fill: parent
                z: 55
                radius: 26
                color: "#eb08090e"
                focus: root.errorLogOpen
                Keys.onEscapePressed: root.errorLogOpen = false

                MouseArea { anchors.fill: parent; onClicked: root.errorLogOpen = false }

                Rectangle {
                    anchors.fill: parent; anchors.margins: 4; radius: 24
                    color: Qt.rgba(0.032, 0.038, 0.068, 0.96)
                    border.width: 1.5
                    border.color: root.installIsError ? "#ff4d6d" : AppState.accent

                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 8

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Text {
                                Layout.fillWidth: true
                                text: (root.installIsError
                                    ? ("\uf071 " + AppState.tr("pkg_log_err_prefix", "Error:") + " ")
                                    : ("\uf120 " + AppState.tr("pkg_log_prefix", "Log:") + " ")) + root.installingPkgName
                                elide: Text.ElideRight
                                color: root.installIsError ? "#ff6b81" : AppState.accent
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                            Rectangle {
                                Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                                color: errClsMa.containsMouse ? "#30ffffff" : "#18ffffff"
                                Text {
                                    anchors.centerIn: parent; text: "\uf00d"; color: "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                }
                                MouseArea {
                                    id: errClsMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.errorLogOpen = false
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
                            color: "#b006070c"; border.width: 1; border.color: "#22ffffff"; clip: true

                            Flickable {
                                id: logFlick
                                anchors.fill: parent; anchors.margins: 8
                                contentWidth: width; contentHeight: logArea.implicitHeight; clip: true
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                TextArea {
                                    id: logArea
                                    width: logFlick.width
                                    text: root.installLogText
                                    readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                                    color: "#e8ebf4"; selectionColor: AppState.accent; selectedTextColor: "#0f0f14"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                    padding: 2; background: null
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            GlassBtn {
                                Layout.fillWidth: true; height: 30
                                text: "\uf0c5 " + AppState.tr("common_copy", "Copy")
                                onClicked: root.copyInstallLog()
                            }
                            GlassBtn {
                                visible: root.installIsError && root.lastAttemptPkg !== null && !root.pkgInstalling
                                Layout.fillWidth: true; height: 30
                                text: "\uf021 " + AppState.tr("pkg_retry_syu_btn", "With -Syu")
                                active: true
                                onClicked: root.openPwdDialog(root.lastAttemptPkg, true)
                            }
                            GlassBtn {
                                Layout.preferredWidth: 74; height: 30
                                text: AppState.tr("common_close", "Close")
                                onClicked: root.errorLogOpen = false
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 3. ЗАПАД (ВЛЕВО): ПРОСТРАНСТВО, ЧАСЫ, КАЛЕНДАРЬ И УВЕДОМЛЕНИЯ
    // =========================================================================
    AxisPanel {
        id: hubLeft
        axis: "left"
        idleIcon: "󰂚"
        hubTitle: AppState.tr("hub_events_ws", "Events & Spaces")
        panelW: 590
        panelH: 640

        onIsOpenChanged: {
            if (isOpen && root.calMode) root.resetCalendar()
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 7

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: AppState.timeStr || "--:--"
                    color: "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12; font.bold: true
                    Layout.fillWidth: true
                }
                GlassBtn {
                    Layout.preferredWidth: 108
                    text: AppState.wsMode === "grid"
                        ? ("󰕰 " + AppState.tr("ws_grid_short", "Grid 3×3"))
                        : ("󰮫 " + AppState.tr("ws_strip_word", "Strip"))
                    active: true
                    onClicked: AppState.toggleWsMode()
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: AppState.wsMode === "grid" ? 3 : 9
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                    model: AppState.wsMode === "grid"
                        ? [5, 4, 6, 2, 1, 3, 8, 7, 9]
                        : [1, 2, 3, 4, 5, 6, 7, 8, 9]
                    GlassBtn {
                        required property int modelData
                        Layout.fillWidth: true
                        text: AppState.wsMode === "grid"
                            ? (modelData + " [" + AppState.coords(modelData) + "]")
                            : ("" + modelData)
                        active: AppState.focusedId === modelData
                        onClicked: AppState.gotoWs(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 5
                Text {
                    text: root.calMode
                        ? AppState.tr("cal_title", "Calendar")
                        : (AppState.tr("drawer_notifs", "Notifications") + " (" + AppState.notifs.length + ")")
                    color: AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                GlassBtn {
                    visible: !root.calMode
                    Layout.preferredWidth: 32
                    text: "󰃭"
                    onClicked: {
                        root.resetCalendar()
                        root.calMode = true
                    }
                }
                GlassBtn {
                    visible: !root.calMode
                    Layout.preferredWidth: 78
                    text: "󰂚 " + AppState.tr("notif_restore", "Restore")
                    onClicked: AppState.sh("makoctl restore; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                }
                GlassBtn {
                    visible: !root.calMode
                    Layout.preferredWidth: 76
                    text: "󰂛 " + AppState.tr("notif_clear", "Clear")
                    onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.25; makoctl mode -a flux-dial >/dev/null 2>&1; makoctl mode -a qs-hide >/dev/null 2>&1; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                }
                GlassBtn {
                    visible: root.calMode
                    Layout.preferredWidth: 140
                    active: true
                    text: "󰂚 " + AppState.tr("drawer_notifs", "Notifications")
                    onClicked: {
                        root.calMode = false
                        AppState.sendBridgeCmd("refresh_notifs")
                    }
                }
            }

            // Календарь
            ColumnLayout {
                visible: root.calMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    GlassBtn {
                        Layout.preferredWidth: 30; height: 26; text: "󰅁"
                        onClicked: root.shiftCalMonth(-1)
                    }
                    Text {
                        Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                        text: root.monthNames[root.calMonth] + " " + root.calYear
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: root.resetCalendar()
                        }
                    }
                    GlassBtn {
                        Layout.preferredWidth: 30; height: 26; text: "󰅂"
                        onClicked: root.shiftCalMonth(1)
                    }
                }

                GridLayout {
                    Layout.fillWidth: true; columns: 7; columnSpacing: 3
                    Repeater {
                        model: root.weekDays
                        Text {
                            required property string modelData
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                            text: modelData; color: AppState.dim
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    columns: 7; columnSpacing: 4; rowSpacing: 4
                    Repeater {
                        model: root.buildCalendarCells(root.calYear, root.calMonth)
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: Math.min(width, height) * 0.5
                            color: modelData.isToday
                                ? AppState.accent
                                : (cDayMa.containsMouse ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22) : (modelData.inMonth ? Qt.rgba(0.072, 0.084, 0.140, 0.86) : "transparent"))
                            border.width: modelData.isToday ? 0 : (modelData.inMonth ? 1 : 0)
                            border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)

                            Text {
                                anchors.centerIn: parent
                                text: String(parent.modelData.day)
                                color: parent.modelData.isToday
                                    ? "#0f0f14"
                                    : (parent.modelData.inMonth ? "#ffffff" : "#55c5c6d0")
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11; font.bold: parent.modelData.isToday
                            }
                            MouseArea { id: cDayMa; anchors.fill: parent; hoverEnabled: true }
                        }
                    }
                }
            }

            // Уведомления
            ListView {
                visible: !root.calMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: AppState.notifs
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: nCol.implicitHeight + 18
                    radius: 22
                    color: Qt.rgba(0.072, 0.084, 0.140, 0.86)
                    border.width: 1
                    border.color: modelData.state === AppState.tr("notif_active", "Active") ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)

                    Column {
                        id: nCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 14; anchors.rightMargin: 14
                        spacing: 2
                        Text {
                            text: (modelData.app || AppState.tr("common_system", "System")) + " · " + (modelData.state || "")
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                        }
                        Text {
                            width: parent.width
                            text: modelData.summary || ""
                            color: "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 4. ВОСТОК (ВПРАВО): NITRA AI / БУФЕР ОБМЕНА / ЗАМЕТКИ
    // =========================================================================
    AxisPanel {
        id: hubRight
        axis: "right"
        idleIcon: AppState.aiEnabled ? AppState.aiBadge : "󰅌"
        hubTitle: AppState.aiEnabled ? (AppState.aiName + " AI") : AppState.tr("clip_notes_title", "Буфер и заметки")
        panelW: 590
        panelH: 640
        needsKeyboard: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 7

            RowLayout {
                Layout.fillWidth: true
                spacing: 5
                GlassBtn { visible: AppState.aiEnabled; Layout.fillWidth: true; height: 28; text: AppState.aiBadge + " AI"; active: root.effRightTab === "ai"; onClicked: root.rightSubTab = "ai" }
                GlassBtn { Layout.fillWidth: true; height: 28; text: "󰅌 " + AppState.tr("clip_short", "Буфер"); active: root.effRightTab === "clip"; onClicked: root.rightSubTab = "clip" }
                GlassBtn { Layout.fillWidth: true; height: 28; text: "󰠮 " + AppState.tr("notes_short", "Заметки"); active: root.effRightTab === "notes"; onClicked: root.rightSubTab = "notes" }
            }

            ColumnLayout {
                visible: root.effRightTab === "ai"
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 7

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "🎙 " + AppState.tr("nitra_live_short", "Live chat")
                        onClicked: AppState.sh("if [ -f /tmp/nitra_live_active ]; then " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " stop_live; else " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " start_live; fi")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰔊 " + AppState.tr("nitra_ptt_short", "Walkie (PTT)")
                        onClicked: AppState.sh("if [ -f /tmp/nitra_voice.pid ]; then " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " ptt_stop; else " + JSON.stringify(root.scriptsDir + "/nitra_voice.sh") + " ptt_start; fi")
                    }
                }

                ListView {
                    id: chatList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    verticalLayoutDirection: ListView.BottomToTop
                    model: AppState.chatMsgs ? AppState.chatMsgs.slice().reverse() : []

                    delegate: Item {
                        id: chatItem
                        required property var modelData
                        readonly property bool isCmd: modelData.role === "cmd"
                        readonly property bool isUser: modelData.role === "user"
                        width: ListView.view.width
                        height: isCmd ? (cmdBadge.height + 4) : msgCard.height

                        Rectangle {
                            id: cmdBadge; visible: chatItem.isCmd
                            width: Math.min(parent.width, cmdLbl.implicitWidth + 20); height: 24; radius: 12
                            color: "#18ffffff"; border.width: 1; border.color: "#26ffffff"
                            Text { id: cmdLbl; anchors.verticalCenter: parent.verticalCenter; x: 10; width: parent.width - 20; text: " " + AppState.tr("chat_cmd_done", "Executed:") + " " + (chatItem.modelData.content || ""); elide: Text.ElideRight; color: "#a0ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        }

                        Rectangle {
                            id: msgCard; visible: !chatItem.isCmd
                            width: parent.width; height: msgCol.implicitHeight + 18; radius: 22
                            color: chatItem.isUser ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22) : Qt.rgba(0.072, 0.084, 0.140, 0.86)
                            border.width: 1; border.color: chatItem.isUser ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26)

                            Column {
                                id: msgCol; anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 3
                                RowLayout {
                                    width: parent.width
                                    Text { text: chatItem.isUser ? AppState.tr("chat_you", "You") : (AppState.aiBadge + " " + AppState.aiName); color: chatItem.isUser ? "#ffffff" : AppState.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.fillWidth: true }
                                    Rectangle {
                                        visible: !!(chatItem.modelData.scope && chatItem.modelData.scope.length > 0)
                                        readonly property bool isLoc: chatItem.modelData.scope === "local"
                                        Layout.preferredWidth: fScLbl.implicitWidth + 10; Layout.preferredHeight: 15; radius: 7.5
                                        color: isLoc ? "#38ffb703" : "#1affffff"; border.width: 1; border.color: isLoc ? "#ffb703" : "#24ffffff"
                                        Text { id: fScLbl; anchors.centerIn: parent; text: parent.isLoc ? "󰌾 " + AppState.tr("scope_local", "local") : "󰅟 " + AppState.tr("scope_shared", "shared"); color: parent.isLoc ? "#ffd166" : AppState.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: parent.isLoc }
                                    }
                                    Text { text: chatItem.modelData.time || ""; color: AppState.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                }
                                Text { width: parent.width; text: chatItem.modelData.content || ""; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; wrapMode: Text.WordWrap }
                            }
                        }
                    }
                }

                TextField {
                    id: nitraInput
                    Layout.fillWidth: true; Layout.preferredHeight: 36
                    placeholderText: AppState.tr("chat_placeholder", "Message {name}...", { name: AppState.aiName })
                    placeholderTextColor: AppState.dim; color: "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    leftPadding: 14; rightPadding: 14
                    background: Rectangle { radius: 18; color: Qt.rgba(0.045, 0.054, 0.092, 0.92); border.width: 1; border.color: nitraInput.activeFocus ? AppState.accent : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.26) }
                    onTextChanged: {
                        const isTyp = text.trim().length > 0
                        if (isTyp !== root.wasTyping) { root.wasTyping = isTyp; AppState.sendNitra("[TYPING:" + (isTyp ? "1" : "0") + "]") }
                    }
                    onAccepted: {
                        const txt = text.trim(); if (!txt) return
                        root.wasTyping = false; text = ""
                        AppState.appendLocalUserMsg(txt); chatList.positionViewAtBeginning(); AppState.sendNitra(txt)
                    }
                }
            }

            ClipNotesView {
                visible: root.effRightTab !== "ai"
                Layout.fillWidth: true
                Layout.fillHeight: true
                mode: root.effRightTab
                activeView: hubRight.isOpen && root.effRightTab !== "ai"
            }
        }
    }
}
