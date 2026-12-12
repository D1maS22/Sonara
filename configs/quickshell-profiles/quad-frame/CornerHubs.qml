import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "."

Scope {
    id: root

    property string appSearch: ""
    property bool wasTyping: false

    // Состояние подвкладки поиска и установки пакетов (Pacman + AUR)
    property string appsSubTab: "installed"   // "installed" | "search"
    property string pkgQuery: ""
    property string pendingPkgQuery: ""
    property var pkgResults: []
    property bool pkgSearching: false
    property bool hideInstalled: false

    // Модальное окно ввода пароля и статус установки
    property bool pwdDialogOpen: false
    property var selectedPkg: null
    property string pwdError: ""
    property bool pwdChecking: false
    property string pendingPassword: ""

    property bool pkgInstalling: false
    property string installingPkgName: ""
    property string installStatusText: ""
    property bool installIsError: false

    function openPwdDialog(pkg) {
        if (pkgInstalling) {
            AppState.triggerToast("\uf019", "Уже идёт установка " + installingPkgName, false)
            return
        }
        selectedPkg = pkg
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
        pwdError = ""
        pendingPassword = ""
        pwdInput.text = ""
        selectedPkg = null
    }

    function submitInstall() {
        if (!selectedPkg || pwdChecking || pkgInstalling) return
        const pw = pwdInput.text
        if (!pw) {
            pwdError = "Введите пароль"
            return
        }
        pwdError = ""
        pwdChecking = true
        pendingPassword = pw
        installingPkgName = selectedPkg.name
        installIsError = false
        pkgInstallProc.command = [
            "python3",
            AppState.bridgeDir + "/pkg_tool.py",
            "install",
            selectedPkg.repo,
            selectedPkg.name
        ]
        pkgInstallProc.running = true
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
        pkgSearchProc.command = [
            "python3",
            AppState.bridgeDir + "/pkg_tool.py",
            "search",
            clean
        ]
        pkgSearchProc.running = true
    }

    function markPkgInstalled(pkgName) {
        if (!pkgResults || pkgResults.length === 0) return
        let copy = []
        for (let i = 0; i < pkgResults.length; i++) {
            const it = pkgResults[i]
            if (it.name === pkgName) {
                copy.push({
                    name: it.name,
                    repo: it.repo,
                    version: it.version,
                    desc: it.desc,
                    installed: true
                })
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
                        root.pwdError = msg.msg || "Неверный пароль"
                        pwdInput.text = ""
                        Qt.callLater(() => pwdInput.forceActiveFocus())
                    } else if (msg.stage === "authed") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        pwdInput.text = ""
                        root.pkgInstalling = true
                        root.installIsError = false
                        root.installStatusText = msg.msg || ("Установка " + root.installingPkgName + "...")
                    } else if (msg.stage === "log") {
                        root.installStatusText = msg.msg || root.installStatusText
                    } else if (msg.stage === "done") {
                        root.pkgInstalling = false
                        root.installIsError = false
                        root.installStatusText = msg.msg || ("Установлено: " + root.installingPkgName)
                        root.markPkgInstalled(msg.pkg || root.installingPkgName)
                        AppState.sendBridgeCmd("refresh_apps")
                        AppState.triggerToast("\uf019", root.installStatusText, false)
                    } else if (msg.stage === "error") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        root.pkgInstalling = false
                        root.installIsError = true
                        root.installStatusText = msg.msg || "Ошибка установки"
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
                    root.pwdError = "Неверный пароль"
                    pwdInput.text = ""
                }
            }
            if (root.pkgInstalling) {
                root.pkgInstalling = false
                if (exitCode !== 0 && !root.installIsError) {
                    root.installIsError = true
                    root.installStatusText = "Установка прервана (код " + exitCode + ")"
                }
            }
        }
    }

    // Общая кнопка-таблетка в стиле жидкого стекла
    component GlassBtn: Rectangle {
        property string text: ""
        property bool active: false
        signal clicked()
        implicitHeight: 30
        height: 30
        radius: 8
        color: active ? AppState.accent : (ma.containsMouse ? AppState.accentDim : "#14ffffff")
        border.width: 1
        border.color: active ? AppState.accent : "#18ffffff"
        Behavior on color { ColorAnimation { duration: 140 } }

        Text {
            anchors.centerIn: parent
            width: parent.width - 10
            text: parent.text
            color: parent.active ? "#0f0f14" : "#ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.bold: true
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    // Базовый компонент углового хаба (отдельный 60x60 триггер без блюра + окно хаба только при открытии)
    component CornerHub: Scope {
        id: hubScope
        required property bool isLeft
        required property bool isTop
        required property string idleIcon
        required property string hubTitle
        required property int expandedW
        required property int expandedH
        property bool needsKeyboard: false
        property bool lockOpen: false
        default property alias bodyContent: bodyHost.data

        signal opened()

        property bool mapped: false
        property bool open: false
        property bool pinned: false
        property bool suppress: false

        function doOpen() {
            if (suppress) return
            leaveTimer.stop()
            unmapTimer.stop()
            if (!mapped) {
                mapped = true
                openTimer.restart()
            } else if (!open) {
                open = true
                opened()
            }
        }

        function doClose() {
            leaveTimer.stop()
            openTimer.stop()
            pinned = false
            open = false
            unmapTimer.restart()
        }

        function togglePin() {
            if (pinned) {
                suppress = true
                suppressTimer.restart()
                doClose()
            } else {
                pinned = true
                doOpen()
            }
        }

        Timer {
            id: openTimer
            interval: 15
            onTriggered: {
                if (!hubScope.open) {
                    hubScope.open = true
                    hubScope.opened()
                }
            }
        }

        Timer {
            id: leaveTimer
            interval: 220
            onTriggered: {
                if (!hubScope.pinned && !hubScope.lockOpen && !trigHover.hovered && !hubHover.hovered) {
                    hubScope.open = false
                    unmapTimer.restart()
                }
            }
        }

        Timer {
            id: unmapTimer
            interval: 220
            onTriggered: if (!hubScope.open) hubScope.mapped = false
        }

        Timer {
            id: suppressTimer
            interval: 550
            onTriggered: hubScope.suppress = false
        }

        // 1. Маленькая 60x60 кнопка-иконка (НЕ попадает под blur-правило Hyprland)
        PanelWindow {
            id: triggerWin
            visible: !AppState.inFullscreen
            anchors.left: hubScope.isLeft
            anchors.right: !hubScope.isLeft
            anchors.top: hubScope.isTop
            anchors.bottom: !hubScope.isTop

            implicitWidth: AppState.cornerSize
            implicitHeight: AppState.cornerSize

            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "qs-quad-corner-icon"
            color: "transparent"

            Item {
                anchors.fill: parent
                opacity: hubScope.open ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: 120 } }

                HoverHandler {
                    id: trigHover
                    onHoveredChanged: {
                        if (hovered) hubScope.doOpen()
                        else if (!hubScope.pinned && !hubScope.lockOpen) leaveTimer.restart()
                    }
                }

                Text {
                    anchors.centerIn: parent
                    text: hubScope.idleIcon
                    color: trigHover.hovered ? AppState.accent : "#d9ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 18
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: hubScope.togglePin()
                }
            }
        }

        // 2. Раскрывающееся окно хаба (существует в Wayland ТОЛЬКО пока открыто)
        PanelWindow {
            id: hubWin
            visible: hubScope.mapped && !AppState.inFullscreen
            anchors.left: hubScope.isLeft
            anchors.right: !hubScope.isLeft
            anchors.top: hubScope.isTop
            anchors.bottom: !hubScope.isTop

            implicitWidth: hubScope.expandedW
            implicitHeight: hubScope.expandedH

            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "qs-quad-hub"
            WlrLayershell.keyboardFocus: hubScope.open
                ? (hubScope.lockOpen ? WlrKeyboardFocus.Exclusive : (hubScope.needsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None))
                : WlrKeyboardFocus.None
            color: "transparent"

            mask: Region { item: hubCard }

            Rectangle {
                id: hubCard
                anchors.left: hubScope.isLeft ? parent.left : undefined
                anchors.right: !hubScope.isLeft ? parent.right : undefined
                anchors.top: hubScope.isTop ? parent.top : undefined
                anchors.bottom: !hubScope.isTop ? parent.bottom : undefined

                width: hubScope.open ? hubScope.expandedW : AppState.cornerSize
                height: hubScope.open ? hubScope.expandedH : AppState.cornerSize
                Behavior on width { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }

                radius: AppState.cornerR
                color: hubScope.open ? AppState.glassTint(AppState.hubGlassAlpha) : "transparent"
                border.width: hubScope.open ? 1 : 0
                border.color: hubScope.pinned ? AppState.accent : "#66ffffff"
                clip: true

                Behavior on color { ColorAnimation { duration: 180 } }

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    visible: hubScope.open
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: "#2effffff" }
                        GradientStop { position: 0.22; color: "#08ffffff" }
                        GradientStop { position: 0.85; color: "#00ffffff" }
                        GradientStop { position: 1.0; color: "#18ffffff" }
                    }
                }

                HoverHandler {
                    id: hubHover
                    onHoveredChanged: {
                        if (hovered) hubScope.doOpen()
                        else if (!hubScope.pinned && !hubScope.lockOpen) leaveTimer.restart()
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    opacity: hubScope.open ? 1.0 : 0.0
                    visible: hubScope.open || opacity > 0.05
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: hubScope.idleIcon + "  " + hubScope.hubTitle
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                            font.bold: true
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            width: 26; height: 24; radius: 6
                            color: hubScope.pinned ? AppState.accent : "#18ffffff"
                            Text {
                                anchors.centerIn: parent
                                text: hubScope.pinned ? "󰐃" : "󰐄"
                                color: hubScope.pinned ? "#0f0f14" : "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: hubScope.togglePin()
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: "#1cffffff" }

                    Item {
                        id: bodyHost
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                    }
                }
            }
        }
    }

    // =========================================================================
    // 1. ВЕРХНИЙ ЛЕВЫЙ УГОЛ: ПРОГРАММЫ (УСТАНОВЛЕННЫЕ + ПОИСК AUR) И ОБОИ
    // =========================================================================
    CornerHub {
        id: hubTL
        isLeft: true; isTop: true
        idleIcon: "󰀻"
        hubTitle: "Программы и среда"
        expandedW: 360
        expandedH: 480
        needsKeyboard: true
        lockOpen: root.pwdDialogOpen
        property string tab: "apps"

        onOpenChanged: {
            AppState.hubTLOpen = open
            if (!open && root.pwdDialogOpen) root.cancelPwdDialog()
        }
        onOpened: {
            AppState.sendBridgeCmd("refresh_apps")
            if (tab === "walls" && AppState.wallTab === "vid") AppState.refreshVideoWallpapers()
        }

        Item {
            anchors.fill: parent

            ColumnLayout {
                anchors.fill: parent
                spacing: 8

                // Переключатель Программы / Обои
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰀻 Программы"
                        active: hubTL.tab === "apps"
                        onClicked: {
                            hubTL.tab = "apps"
                            AppState.sendBridgeCmd("refresh_apps")
                        }
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰸉 Обои"
                        active: hubTL.tab === "walls"
                        onClicked: {
                            hubTL.tab = "walls"
                            if (AppState.wallTab === "vid") AppState.refreshVideoWallpapers()
                        }
                    }
                }

                // Вкладка: Программы (Установленные / Поиск Pacman + AUR)
                ColumnLayout {
                    visible: hubTL.tab === "apps"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    // Подвкладки: Установленные <-> Поиск (AUR)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        GlassBtn {
                            Layout.fillWidth: true
                            height: 28
                            text: "\uf00c Установленные"
                            active: root.appsSubTab === "installed"
                            onClicked: {
                                root.appsSubTab = "installed"
                                AppState.sendBridgeCmd("refresh_apps")
                            }
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            height: 28
                            text: "\uf019 Поиск (AUR)"
                            active: root.appsSubTab === "search"
                            onClicked: root.appsSubTab = "search"
                        }
                    }

                    // Подвкладка 1.1: Установленные приложения
                    ColumnLayout {
                        visible: root.appsSubTab === "installed"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 6

                        TextField {
                            id: searchField
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            placeholderText: "Поиск приложений..."
                            placeholderTextColor: AppState.dim
                            color: "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                            leftPadding: 10; rightPadding: 10
                            text: root.appSearch
                            onTextChanged: root.appSearch = text
                            background: Rectangle {
                                radius: 8
                                color: "#16ffffff"
                                border.width: 1
                                border.color: searchField.activeFocus ? AppState.accent : "#20ffffff"
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: {
                                const q = root.appSearch.trim().toLowerCase()
                                if (!q) return AppState.apps
                                return AppState.apps.filter(a => (a.name || "").toLowerCase().indexOf(q) !== -1)
                            }
                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width
                                height: 36
                                radius: 8
                                color: appMa.containsMouse ? AppState.accentDim : "#0dffffff"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8; anchors.rightMargin: 8
                                    spacing: 8
                                    Image {
                                        visible: modelData.iconPath && modelData.iconPath.length > 0
                                        source: modelData.iconPath || ""
                                        Layout.preferredWidth: 22; Layout.preferredHeight: 22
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
                                        hubTL.doClose()
                                    }
                                }
                            }
                        }
                    }

                    // Подвкладка 1.2: Поиск и установка пакетов (Pacman + AUR)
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
                                placeholderText: "Пакет (pacman / AUR)..."
                                placeholderTextColor: AppState.dim
                                color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12; font.bold: true
                                leftPadding: 10; rightPadding: 10
                                background: Rectangle {
                                    radius: 8
                                    color: "#16ffffff"
                                    border.width: 1
                                    border.color: pkgSearchField.activeFocus ? AppState.accent : "#20ffffff"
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
                                text: root.hideInstalled ? "\uf0b0 Новые" : "\uf0b0 Все"
                                active: root.hideInstalled
                                onClicked: root.hideInstalled = !root.hideInstalled
                            }
                        }

                        // Плашка статуса текущей / последней установки
                        Rectangle {
                            visible: root.pkgInstalling || root.installStatusText.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: 8
                            color: root.installIsError ? "#40ff4d6d" : "#1cffffff"
                            border.width: 1
                            border.color: root.installIsError ? "#ff4d6d" : AppState.accentDim

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10; anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    text: (root.pkgInstalling ? "\uf021 " : (root.installIsError ? "\uf071 " : "\uf00c ")) + root.installStatusText
                                    elide: Text.ElideRight
                                    color: root.installIsError ? "#ff8fa3" : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11; font.bold: true
                                }

                                Rectangle {
                                    visible: !root.pkgInstalling
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                    radius: 5
                                    color: clrStMa.containsMouse ? "#28ffffff" : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uf00d"
                                        color: AppState.dim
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
                                            root.installIsError = false
                                        }
                                    }
                                }
                            }
                        }

                        // Список найденных пакетов
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            readonly property var filteredPkgs: root.pkgResults.filter(p => !root.hideInstalled || !p.installed)

                            Text {
                                visible: root.pkgSearching && parent.filteredPkgs.length === 0
                                anchors.centerIn: parent
                                text: "\uf021 Поиск в Pacman и AUR..."
                                color: AppState.accent
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12; font.bold: true
                            }

                            Text {
                                visible: !root.pkgSearching && parent.filteredPkgs.length === 0
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                text: root.pkgQuery.trim().length < 2
                                    ? "Введи от 2 символов\nдля поиска пакетов"
                                    : (root.hideInstalled && root.pkgResults.length > 0
                                        ? "Все найденные пакеты\nуже установлены"
                                        : "Ничего не найдено")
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
                                    radius: 8
                                    color: pma.containsMouse ? AppState.accent : "#12ffffff"
                                    border.width: 1
                                    border.color: pma.containsMouse ? AppState.accent : "#1cffffff"
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Column {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10; anchors.rightMargin: 10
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
                                                Layout.preferredWidth: repoLbl.implicitWidth + 10
                                                Layout.preferredHeight: 16
                                                radius: 4
                                                color: pma.containsMouse
                                                    ? "#260f0f14"
                                                    : (pkgCard.isAur ? AppState.accentDim : "#1affffff")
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
                                        onClicked: root.openPwdDialog(pkgCard.modelData)
                                    }
                                }
                            }
                        }
                    }
                }

                // Вкладка: Обои (Фото + Видео + Пауза + Мут + Автосмена)
                ColumnLayout {
                    visible: hubTL.tab === "walls"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: "󰋩 Фото"
                            active: AppState.wallTab === "img"
                            onClicked: AppState.wallTab = "img"
                        }
                        GlassBtn {
                            Layout.fillWidth: true
                            text: "󰕧 Видео"
                            active: AppState.wallTab === "vid"
                            onClicked: {
                                AppState.wallTab = "vid"
                                AppState.refreshVideoWallpapers()
                            }
                        }
                    }

                    // Действия: Случайные + Пауза + Мут
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.wallTab === "vid" ? "󰒝 Случ. видео" : "󰒝 Случайные"
                            onClicked: {
                                AppState.wpPaused = false
                                if (AppState.wallTab === "vid") {
                                    AppState.sh('d="${SONARA_VIDEO_WALL_DIR:-$HOME/Videos/Wallpapers}"; f=$(find "$d" -maxdepth 1 -type f \\( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.webm" -o -iname "*.mov" \\) 2>/dev/null | shuf -n1); [ -n "$f" ] && { if command -v sonara-wallpaper >/dev/null 2>&1; then sonara-wallpaper "$f"; else WP="$f" fish -c \'set_wallpaper "$WP"\'; fi; }')
                                } else {
                                    AppState.sh('d="${SONARA_WALL_DIR:-$HOME/Pictures/Wallpapers}"; f=$(find "$d" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.png" -o -iname "*.webp" \\) 2>/dev/null | shuf -n1); [ -n "$f" ] && { if command -v sonara-wallpaper >/dev/null 2>&1; then sonara-wallpaper "$f"; else WP="$f" fish -c \'set_wallpaper "$WP"\'; fi; }')
                                }
                            }
                        }
                        GlassBtn {
                            Layout.preferredWidth: 36
                            text: AppState.wpPaused ? "\uf04b" : "\uf04c"
                            active: AppState.wpPaused
                            onClicked: AppState.toggleWpPause()
                        }
                        GlassBtn {
                            Layout.preferredWidth: 36
                            text: AppState.wpMuted ? "󰝟" : "󰕾"
                            active: AppState.wpMuted
                            onClicked: AppState.toggleWpMute()
                        }
                    }

                    // Автосмена (таймер скрывается на вкладке "Видео", как в cyber-hud)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        GlassBtn {
                            Layout.fillWidth: true
                            text: AppState.wallTab === "vid"
                                ? (AppState.wpAuto ? "󰑓 Автосмена: ВКЛ" : "󰑓 Автосмена")
                                : (AppState.wpAuto ? "󰑓 Авто: ВКЛ" : "󰑓 Авто")
                            active: AppState.wpAuto
                            onClicked: AppState.toggleWpAuto()
                        }

                        Rectangle {
                            visible: AppState.wallTab !== "vid"
                            Layout.preferredWidth: 112
                            Layout.preferredHeight: 30
                            radius: 8
                            color: "#14ffffff"
                            border.width: 1
                            border.color: AppState.wpAuto ? AppState.accentDim : "#18ffffff"
                            opacity: AppState.wpAuto ? 1.0 : 0.75

                            WheelHandler {
                                onWheel: event => {
                                    AppState.stepWpInterval(event.angleDelta.y > 0 ? 1 : -1)
                                }
                            }

                            Row {
                                anchors.fill: parent

                                Rectangle {
                                    width: 28; height: parent.height; radius: 8
                                    color: wpMinusMa.containsMouse ? AppState.accentDim : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                    }
                                    MouseArea {
                                        id: wpMinusMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: AppState.stepWpInterval(-1)
                                    }
                                }

                                Text {
                                    width: parent.width - 56
                                    height: parent.height
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: AppState.formatWpInterval(AppState.wpImgIntervalSec)
                                    color: AppState.wpAuto ? AppState.accent : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                }

                                Rectangle {
                                    width: 28; height: parent.height; radius: 8
                                    color: wpPlusMa.containsMouse ? AppState.accentDim : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: "#ffffff"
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
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: width / 2
                        cellHeight: 96
                        model: AppState.wallTab === "vid" ? AppState.videoWallpapers : AppState.wallpapers
                        delegate: Item {
                            required property var modelData
                            width: GridView.view.cellWidth
                            height: GridView.view.cellHeight
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 3
                                radius: 8
                                color: "#14ffffff"
                                border.width: 1
                                border.color: wpMa.containsMouse ? AppState.accent : "#18ffffff"
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: {
                                        const p = AppState.wallTab === "vid" ? (modelData.thumb || "") : (modelData.path || "")
                                        return p ? ("file://" + p) : ""
                                    }
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize.width: 180
                                }
                                Rectangle {
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                    height: 22
                                    color: "#a6000000"
                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6; anchors.rightMargin: 6
                                        text: modelData.shortName || modelData.name || ""
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }
                                MouseArea {
                                    id: wpMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: AppState.applyWallpaper(modelData.path)
                                }
                            }
                        }
                    }
                }
            }

            // Модальное окно ввода пароля sudo для установки пакетов
            Rectangle {
                id: pwdOverlay
                visible: root.pwdDialogOpen
                anchors.fill: parent
                z: 50
                radius: 10
                color: "#d908090e"
                focus: root.pwdDialogOpen
                Keys.onEscapePressed: root.cancelPwdDialog()

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.cancelPwdDialog()
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width - 16
                    height: pwdCol.implicitHeight + 28
                    radius: 12
                    color: AppState.glassTint(0.92)
                    border.width: 1.5
                    border.color: AppState.accent

                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: pwdCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: root.selectedPkg
                                    ? ((root.selectedPkg.installed ? "\uf021 Переустановить: " : "\uf019 Установить: ") + root.selectedPkg.name)
                                    : ""
                                elide: Text.ElideRight
                                color: AppState.accent
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12; font.bold: true
                            }

                            Rectangle {
                                visible: root.selectedPkg !== null
                                Layout.preferredWidth: mRepoLbl.implicitWidth + 10
                                Layout.preferredHeight: 18
                                radius: 5
                                color: AppState.accentDim
                                Text {
                                    id: mRepoLbl
                                    anchors.centerIn: parent
                                    text: root.selectedPkg ? root.selectedPkg.repo.toUpperCase() : ""
                                    color: "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9; font.bold: true
                                }
                            }
                        }

                        Text {
                            visible: root.selectedPkg && (root.selectedPkg.desc || "").length > 0
                            Layout.fillWidth: true
                            text: root.selectedPkg ? (root.selectedPkg.desc || "") : ""
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: AppState.dim
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                        }

                        TextField {
                            id: pwdInput
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            echoMode: TextInput.Password
                            placeholderText: "Пароль sudo..."
                            placeholderTextColor: AppState.dim
                            color: "#ffffff"
                            enabled: !root.pwdChecking
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13; font.bold: true
                            leftPadding: 10; rightPadding: 10
                            background: Rectangle {
                                radius: 8
                                color: "#16ffffff"
                                border.width: 1
                                border.color: root.pwdError.length > 0
                                    ? "#ff4d6d"
                                    : (pwdInput.activeFocus ? AppState.accent : AppState.accentDim)
                            }
                            Keys.onEscapePressed: root.cancelPwdDialog()
                            onAccepted: root.submitInstall()
                        }

                        Text {
                            visible: root.pwdError.length > 0 || root.pwdChecking
                            Layout.fillWidth: true
                            text: root.pwdChecking ? "\uf021 Проверка пароля..." : ("\uf071 " + root.pwdError)
                            color: root.pwdChecking ? AppState.accent : "#ff6b81"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11; font.bold: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            GlassBtn {
                                Layout.fillWidth: true
                                height: 32
                                text: "Отмена [Esc]"
                                onClicked: root.cancelPwdDialog()
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 32
                                radius: 8
                                opacity: root.pwdChecking ? 0.5 : 1.0
                                color: okMa.containsMouse ? "#ffffff" : AppState.accent
                                Text {
                                    anchors.centerIn: parent
                                    text: "\uf019 Поставить"
                                    color: "#0f0f14"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 12; font.bold: true
                                }
                                MouseArea {
                                    id: okMa; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !root.pwdChecking
                                    onClicked: root.submitInstall()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 2. ВЕРХНИЙ ПРАВЫЙ УГОЛ: СИСТЕМА (CONTROL CENTER)
    // =========================================================================
    CornerHub {
        id: hubTR
        isLeft: false; isTop: true
        idleIcon: "󰒓"
        hubTitle: "Система"
        expandedW: 350
        expandedH: 480

        onOpenChanged: AppState.hubTROpen = open
        onOpened: AppState.sendBridgeCmd("refresh_fast")

        Flickable {
            anchors.fill: parent
            contentHeight: sysCol.implicitHeight
            clip: true

            ColumnLayout {
                id: sysCol
                width: parent.width
                spacing: 8

                // Строка состояния батареи и сети
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.wifiText
                        onClicked: AppState.sh("setsid -f nm-connection-editor >/dev/null 2>&1 || setsid -f kitty -e nmtui >/dev/null 2>&1")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.btText
                        onClicked: AppState.sh("setsid -f blueman-manager >/dev/null 2>&1")
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰤨 Wi-Fi Вкл/Выкл"
                        onClicked: AppState.sh("nmcli radio wifi | grep -q enabled && nmcli radio wifi off || nmcli radio wifi on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰂯 BT Вкл/Выкл"
                        onClicked: AppState.sh("bluetoothctl show | grep -q 'Powered: yes' && bluetoothctl power off || bluetoothctl power on; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    }
                }

                // Яркость
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: AppState.briText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "-10%"; onClicked: AppState.sh("brightnessctl s 10%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "+10%"; onClicked: AppState.sh("brightnessctl s +10%; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                }

                // Звук
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: AppState.volText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "-5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "+5%"; onClicked: AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.preferredWidth: 58; text: "Mute"; onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                }

                // Микрофон
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: AppState.micText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 92
                    }
                    GlassBtn { Layout.fillWidth: true; text: "󰍭 Mute"; onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
                    GlassBtn { Layout.fillWidth: true; text: "󰒓 Микшер"; onClicked: AppState.sh("setsid -f pavucontrol >/dev/null 2>&1") }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1cffffff" }

                // Раскладка клавиатуры
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: AppState.langText
                        color: AppState.accent
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                        Layout.preferredWidth: 74
                    }
                    Repeater {
                        model: AppState.kbLayouts
                        GlassBtn {
                            required property int index
                            required property string modelData
                            Layout.fillWidth: true
                            text: modelData
                            onClicked: AppState.sh("hyprctl switchxkblayout all " + index)
                        }
                    }
                }

                // Подсветка и оптика quad-frame
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.frameAmbi ? "󰍹 Волна Ambi" : "󰍹 Волна Matugen"
                        active: AppState.frameAmbi
                        onClicked: { AppState.frameAmbi = !AppState.frameAmbi; AppState.saveQuadPrefs() }
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: AppState.cornerGlueEnabled ? "󰕮 Склейка: ВКЛ" : "󰕮 Склейка: ВЫКЛ"
                        active: AppState.cornerGlueEnabled
                        onClicked: { AppState.cornerGlueEnabled = !AppState.cornerGlueEnabled; AppState.saveQuadPrefs() }
                    }
                }

                // Профиль питания (CPU + GPU)
                Text {
                    text: "Питание · " + AppState.batText
                    color: AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰌪 Эко"
                        active: AppState.powerProfile === "power-saver"
                        onClicked: AppState.setPowerProfile("power-saver", "Эко (Энергосбережение)")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰾅 Баланс"
                        active: AppState.powerProfile === "balanced"
                        onClicked: AppState.setPowerProfile("balanced", "Баланс")
                    }
                    GlassBtn {
                        Layout.fillWidth: true
                        text: "󰓅 Макс"
                        active: AppState.powerProfile === "performance"
                        onClicked: AppState.setPowerProfile("performance", "Макс (Производительность)")
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#1cffffff" }

                // Действия питания
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    GlassBtn { Layout.fillWidth: true; text: "󰌾 Лок"; onClicked: AppState.sh("hyprlock") }
                    GlassBtn { Layout.fillWidth: true; text: "󰤄 Сон"; onClicked: AppState.sh("systemctl suspend") }
                    GlassBtn { Layout.fillWidth: true; text: "󰜉 Ребут"; onClicked: AppState.sh("systemctl reboot") }
                    GlassBtn { Layout.fillWidth: true; text: "󰐥 Выкл"; onClicked: AppState.sh("systemctl poweroff") }
                }
            }
        }
    }

    // =========================================================================
    // 3. НИЖНИЙ ЛЕВЫЙ УГОЛ: ПРОСТРАНСТВО, ЧАСЫ И УВЕДОМЛЕНИЯ
    // =========================================================================
    CornerHub {
        id: hubBL
        isLeft: true; isTop: false
        idleIcon: "󰂚"
        hubTitle: "События и столы"
        expandedW: 350
        expandedH: 470

        onOpenChanged: AppState.hubBLOpen = open
        onOpened: AppState.sendBridgeCmd("refresh_notifs")

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            // Часы и режим столов
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: AppState.timeStr || "--:--"
                    color: "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13; font.bold: true
                    Layout.fillWidth: true
                }
                GlassBtn {
                    Layout.preferredWidth: 104
                    text: AppState.wsMode === "grid" ? "󰕰 Сетка 3×3" : "󰮫 Лента"
                    active: true
                    onClicked: AppState.toggleWsMode()
                }
            }

            // Кликабельная карта рабочих столов (3x3 или лента)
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

            Rectangle { Layout.fillWidth: true; height: 1; color: "#1cffffff" }

            // Управление уведомлениями mako
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: "Уведомления (" + AppState.notifs.length + ")"
                    color: AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                    Layout.fillWidth: true
                }
                GlassBtn {
                    Layout.preferredWidth: 84
                    text: "󰂚 Вернуть"
                    onClicked: AppState.sh("makoctl restore; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                }
                GlassBtn {
                    Layout.preferredWidth: 80
                    text: "󰂛 Сброс"
                    onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.1; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                }
            }

            // Список уведомлений
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 5
                model: AppState.notifs
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: nCol.implicitHeight + 14
                    radius: 8
                    color: "#12ffffff"
                    border.width: 1
                    border.color: modelData.state === "Активно" ? AppState.accentDim : "#16ffffff"

                    Column {
                        id: nCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 8
                        spacing: 2
                        Text {
                            text: (modelData.app || "Система") + " · " + (modelData.state || "")
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                        }
                        Text {
                            width: parent.width
                            text: modelData.summary || ""
                            color: "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 4. НИЖНИЙ ПРАВЫЙ УГОЛ: ЧАТ АССИСТЕНТА + ГОЛОС
    // =========================================================================
    CornerHub {
        id: hubBR
        isLeft: false; isTop: false
        idleIcon: AppState.assistantBadge
        hubTitle: AppState.assistantName + " AI"
        expandedW: 370
        expandedH: 490
        needsKeyboard: true

        onOpenChanged: AppState.hubBROpen = open
        onOpened: AppState.sendBridgeCmd("refresh_drawer")

        ColumnLayout {
            anchors.fill: parent
            spacing: 8

            // Быстрые голосовые режимы
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                GlassBtn {
                    Layout.fillWidth: true
                    text: "🎙 Живой диалог"
                    onClicked: AppState.sh("f=\"${XDG_RUNTIME_DIR:-/tmp}/sonara_live_active\"; if [ -f \"$f\" ]; then \"$HOME/.config/hypr/scripts/sonara_voice.sh\" stop_live; else \"$HOME/.config/hypr/scripts/sonara_voice.sh\" start_live; fi")
                }
                GlassBtn {
                    Layout.fillWidth: true
                    text: "󰔊 Рация (PTT)"
                    onClicked: AppState.sh("\"$HOME/.config/hypr/scripts/sonara_voice.sh\" ptt_start")
                }
            }

            // Лента чата (BottomToTop — нулевая точка всегда снизу без прыжков)
            ListView {
                id: chatList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                verticalLayoutDirection: ListView.BottomToTop
                model: AppState.chatMsgs ? AppState.chatMsgs.slice().reverse() : []

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isUser: modelData.role === "user"
                    width: ListView.view.width
                    height: msgCol.implicitHeight + 14
                    radius: 9
                    color: isUser ? AppState.accentDim : "#14ffffff"
                    border.width: 1
                    border.color: isUser ? AppState.accent : "#18ffffff"

                    Column {
                        id: msgCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 8
                        spacing: 3
                        RowLayout {
                            width: parent.width
                            Text {
                                text: isUser ? AppState.userName : (AppState.assistantBadge + " " + AppState.assistantName)
                                color: isUser ? "#ffffff" : AppState.accent
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                Layout.fillWidth: true
                            }
                            Text {
                                text: modelData.time || ""
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                            }
                        }
                        Text {
                            width: parent.width
                            text: modelData.content || ""
                            color: "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }

            // Поле ввода сообщения
            TextField {
                id: chatInput
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: "Написать " + AppState.assistantName + "..."
                placeholderTextColor: AppState.dim
                color: "#ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 13; font.bold: true
                leftPadding: 10; rightPadding: 10
                background: Rectangle {
                    radius: 8
                    color: "#16ffffff"
                    border.width: 1
                    border.color: chatInput.activeFocus ? AppState.accent : "#22ffffff"
                }
                onTextChanged: {
                    const isTyp = text.trim().length > 0
                    if (isTyp !== root.wasTyping) {
                        root.wasTyping = isTyp
                        AppState.sh("printf '[TYPING:" + (isTyp ? "1" : "0") + "]' | nc -U '" + AppState.daemonSock + "' >/dev/null 2>&1")
                    }
                }
                onAccepted: {
                    const txt = text.trim()
                    if (!txt) return
                    root.wasTyping = false
                    text = ""
                    AppState.appendLocalUserMsg(txt)
                    chatList.positionViewAtBeginning()
                    AppState.sh("printf '%s' " + JSON.stringify(txt) + " | nc -U '" + AppState.daemonSock + "'")
                }
            }
        }
    }
}
