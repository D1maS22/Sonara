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

    property string searchQuery: ""
    property string fourthSubTab: "ai"
    readonly property string effFourthTab: (!AppState.aiEnabled && fourthSubTab === "ai") ? "clip" : fourthSubTab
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

    Connections {
        target: AppState
        function onCloseAllPopups() {
            root.forceCloseDrawer()
        }
        function onOpenNitraChatRequested() {
            if (!AppState.aiEnabled) return
            root.fourthSubTab = "ai"
            AppState.drawerTab = "nitra"
            root.showDrawer()
        }
    }

    function openPwdDialog(pkg) {
        if (pkgInstalling) {
            AppState.triggerToast("\uf019", AppState.tr("pkg_already_installing", "Already installing {name}", { name: installingPkgName }), false, false)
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
            pwdError = AppState.tr("pkg_err_enter_pwd", "Enter password")
            return
        }
        pwdError = ""
        pwdChecking = true
        pendingPassword = pw
        installingPkgName = selectedPkg.name
        installIsError = false
        pkgInstallProc.command = [
            "python3",
            Quickshell.env("HOME") + "/.config/hypr/scripts/pkg_tool.py",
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
            Quickshell.env("HOME") + "/.config/hypr/scripts/pkg_tool.py",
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
                        root.pwdError = msg.msg || AppState.tr("pkg_err_wrong_pwd", "Wrong password")
                        pwdInput.text = ""
                        Qt.callLater(() => pwdInput.forceActiveFocus())
                    } else if (msg.stage === "authed") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        pwdInput.text = ""
                        root.pkgInstalling = true
                        root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installing", "Installing {name}...", { name: root.installingPkgName })
                    } else if (msg.stage === "log") {
                        root.installStatusText = msg.msg || root.installStatusText
                    } else if (msg.stage === "done") {
                        root.pkgInstalling = false
                        root.installIsError = false
                        root.installStatusText = msg.msg || AppState.tr("pkg_installed_msg", "Installed: {name}", { name: root.installingPkgName })
                        root.markPkgInstalled(msg.pkg || root.installingPkgName)
                        AppState.sendBridgeCmd("refresh_apps_force")
                        AppState.triggerToast("\uf019", root.installStatusText, false, false)
                    } else if (msg.stage === "error") {
                        root.pwdChecking = false
                        root.pwdDialogOpen = false
                        root.pkgInstalling = false
                        root.installIsError = true
                        root.installStatusText = msg.msg || AppState.tr("pkg_install_error", "Installation failed")
                        AppState.triggerToast("\uf071", root.installStatusText, false, false)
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
                }
            }
        }
    }

    function forceCloseDrawer() {
        openTimer.stop()
        unmapTimer.stop()
        if (pwdDialogOpen) cancelPwdDialog()
        AppState.drawerOpen = false
        if (AppState.isDrawerActive) {
            AppState.isDrawerActive = false
            AppState.drawerMapped = false
            AppState.sh("makoctl mode -r dnd")
        }
    }

    function showDrawer() {
        if (AppState.layoutSwitching || AppState.activeDrawerSideMods > 0) return
        unmapTimer.stop()

        if (!AppState.isDrawerActive) {
            AppState.isDrawerActive = true
            AppState.drawerMapped = true
            AppState.sh("makoctl mode -a dnd; makoctl dismiss -a")
            AppState.sendBridgeCmd("refresh_drawer")
            openTimer.restart()
        } else {
            AppState.sendBridgeCmd("refresh_drawer")
            AppState.drawerOpen = true
        }
    }

    function hideDrawer() {
        openTimer.stop()
        unmapTimer.stop()
        if (pwdDialogOpen) cancelPwdDialog()
        AppState.drawerOpen = false
        unmapTimer.restart()
    }

    function toggleDrawer() {
        if (AppState.layoutSwitching || AppState.activeDrawerSideMods > 0) return
        if (AppState.drawerOpen) {
            hideDrawer()
        } else {
            showDrawer()
        }
    }

    Timer { id: openTimer; interval: 15; onTriggered: AppState.drawerOpen = true }
    Timer {
        id: unmapTimer; interval: 210
        onTriggered: {
            if (AppState.isDrawerActive) {
                AppState.isDrawerActive = false
                AppState.drawerMapped = false
                AppState.sh("makoctl mode -r dnd")
            }
        }
    }

    // Невидимый резерв места для Hyprland (30px лента / 370px открытая шторка)
    PanelWindow {
        id: drawerExclusiveWin
        visible: !AppState.layoutSwitching
        anchors.top: true
        anchors.bottom: true
        anchors.right: AppState.drawerSide === "right"
        anchors.left: AppState.drawerSide === "left"
        implicitWidth: 1
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: AppState.drawerOpen ? (AppState.barH + AppState.drawerW) : AppState.barH
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-drawer-reserve"
        color: "transparent"
        mask: Region {}
    }

    // 1. Вертикальная лента шторки (переключаемая: справа / слева)
    PanelWindow {
        id: ribbonWin
        visible: !AppState.layoutSwitching
        anchors.top: true
        anchors.bottom: true
        anchors.right: AppState.drawerSide === "right"
        anchors.left: AppState.drawerSide === "left"
        margins.bottom: AppState.barPos === "bottom" ? AppState.barH : 0
        margins.top: AppState.barPos === "top" ? AppState.barH : 0
        implicitWidth: AppState.barH

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "qs-side-bar"
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: AppState.bg

            HoverHandler {
                id: ribHover
            }

            Rectangle {
                anchors.centerIn: parent
                width: 4
                height: (ribHover.hovered || AppState.drawerOpen) ? 68 : 48
                radius: 99
                color: (ribHover.hovered || AppState.drawerOpen) ? AppState.accent : AppState.dim
                Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.toggleDrawer()
            }

            // Кнопка перекидывания шторки Право <-> Лево (на свободном конце, противоположном бару)
            Rectangle {
                id: drawerFlipBtn
                width: 22
                height: 22
                radius: 6
                anchors.horizontalCenter: parent.horizontalCenter
                y: AppState.barPos === "bottom" ? 6 : (parent.height - height - 6)
                color: drawerFlipMa.containsMouse ? AppState.accent : "#0dffffff"
                border.width: 1
                border.color: drawerFlipMa.containsMouse ? AppState.accent : "#18ffffff"
                Behavior on color { ColorAnimation { duration: 140 } }

                Text {
                    anchors.centerIn: parent
                    text: AppState.drawerSide === "right" ? "\uf053" : "\uf054"
                    color: drawerFlipMa.containsMouse ? "#0f0f14" : AppState.dim
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 10
                    font.bold: true
                }
                MouseArea {
                    id: drawerFlipMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: AppState.toggleDrawerSide()
                }
            }
        }
    }

    // 2. Выдвижная боковая панель (340px)
    PanelWindow {
        id: drawerWin
        visible: AppState.drawerMapped && !AppState.layoutSwitching
        anchors.top: true
        anchors.bottom: true
        anchors.right: AppState.drawerSide === "right"
        anchors.left: AppState.drawerSide === "left"
        margins.bottom: AppState.barPos === "bottom" ? AppState.barH : 0
        margins.top: AppState.barPos === "top" ? AppState.barH : 0
        margins.right: AppState.drawerSide === "right" ? AppState.barH : 0
        margins.left: AppState.drawerSide === "left" ? AppState.barH : 0
        implicitWidth: AppState.drawerW

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-side-drawer"
        WlrLayershell.keyboardFocus: AppState.drawerOpen
            ? (root.pwdDialogOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand)
            : WlrKeyboardFocus.None
        color: "transparent"

        Item {
            width: AppState.drawerW
            height: parent.height
            clip: true

            Rectangle {
                id: drawerBody
                width: AppState.drawerW
                height: parent.height
                x: AppState.drawerOpen ? 0 : (AppState.drawerSide === "right" ? AppState.drawerW : -AppState.drawerW)
                color: AppState.bg
                Behavior on x {
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    // Переключатель главных вкладок + крестик на стороне, противоположной ленте
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            visible: AppState.drawerSide === "right"
                            Layout.preferredWidth: 30; height: 32; radius: 8
                            color: drwClsL.containsMouse ? AppState.accent : "#0dffffff"
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent; text: "\uf00d"
                                color: drwClsL.containsMouse ? "#0f0f14" : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                            MouseArea { id: drwClsL; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.hideDrawer() }
                        }

                        Repeater {
                            model: [
                                { id: "apps", label: "\uf00a " + AppState.tr("drawer_apps", "Apps") },
                                { id: "notifs", label: "\uf0f3 " + AppState.tr("notif_history", "History") },
                                { id: "nitra", label: AppState.aiEnabled ? ("\uf0e6 " + AppState.aiName) : ("\uf0ea " + AppState.tr("clip_short", "Буфер")) }
                            ]
                            Rectangle {
                                required property var modelData
                                property bool isAct: AppState.drawerTab === modelData.id
                                Layout.fillWidth: true
                                height: 32
                                radius: 8
                                color: isAct ? AppState.accent : (tma.containsMouse ? AppState.accentDim : "#0dffffff")
                                Behavior on color { ColorAnimation { duration: 150 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.isAct ? "#0f0f14" : (tma.containsMouse ? "#ffffff" : AppState.dim)
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 13; font.bold: true
                                }
                                MouseArea {
                                    id: tma; anchors.fill: parent; hoverEnabled: true
                                    onClicked: {
                                        AppState.drawerTab = modelData.id
                                        if (modelData.id === "apps") AppState.sendBridgeCmd("refresh_apps")
                                        else AppState.sendBridgeCmd("refresh_drawer")
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: AppState.drawerSide === "left"
                            Layout.preferredWidth: 30; height: 32; radius: 8
                            color: drwClsR.containsMouse ? AppState.accent : "#0dffffff"
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent; text: "\uf00d"
                                color: drwClsR.containsMouse ? "#0f0f14" : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                            }
                            MouseArea { id: drwClsR; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.hideDrawer() }
                        }
                    }

                    // ВКЛАДКА 1: ПРОГРАММЫ (Установленные / Поиск Pacman + AUR)
                    ColumnLayout {
                        visible: AppState.drawerTab === "apps"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        // Подвкладки: Установленные <-> Поиск
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    { id: "installed", label: "\uf00c " + AppState.tr("pkg_sub_installed", "Installed") },
                                    { id: "search",    label: "\uf019 " + AppState.tr("pkg_sub_search", "Search (AUR)") }
                                ]
                                Rectangle {
                                    id: subTabBtn
                                    required property var modelData
                                    readonly property bool isAct: root.appsSubTab === modelData.id
                                    Layout.fillWidth: true
                                    height: 28
                                    radius: 8
                                    color: isAct ? AppState.accent : (subMa.containsMouse ? AppState.accentDim : "#0dffffff")
                                    Behavior on color { ColorAnimation { duration: 140 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: subTabBtn.modelData.label
                                        color: subTabBtn.isAct ? "#0f0f14" : (subMa.containsMouse ? "#ffffff" : AppState.dim)
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 12; font.bold: true
                                    }
                                    MouseArea {
                                        id: subMa; anchors.fill: parent; hoverEnabled: true
                                        onClicked: {
                                            root.appsSubTab = subTabBtn.modelData.id
                                            if (subTabBtn.modelData.id === "installed") {
                                                AppState.sendBridgeCmd("refresh_apps")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ПОДВКЛАДКА 1.1: УСТАНОВЛЕННЫЕ ПРОГРАММЫ
                        ColumnLayout {
                            visible: root.appsSubTab === "installed"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            TextField {
                                id: appSearch
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                placeholderText: AppState.tr("apps_search_placeholder", "Search apps...")
                                placeholderTextColor: AppState.dim
                                color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13; font.bold: true
                                leftPadding: 10; rightPadding: 10
                                background: Rectangle {
                                    radius: 8
                                    color: "#0dffffff"
                                    border.width: 1
                                    border.color: appSearch.activeFocus ? AppState.accent : AppState.accentDim
                                }
                                onTextChanged: root.searchQuery = text.trim().toLowerCase()
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 4
                                model: AppState.apps.filter(a => a.name.toLowerCase().includes(root.searchQuery))
                                delegate: Rectangle {
                                    required property var modelData
                                    width: ListView.view.width
                                    height: 36
                                    radius: 8
                                    color: ama.containsMouse ? AppState.accent : "#08ffffff"
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10; anchors.rightMargin: 10
                                        spacing: 10
                                        Image {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 22; height: 22
                                            source: modelData.iconPath || ""
                                            sourceSize: Qt.size(22, 22)
                                            asynchronous: true
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 36
                                            text: modelData.name
                                            elide: Text.ElideRight
                                            color: ama.containsMouse ? "#0f0f14" : "#ffffff"
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 13; font.bold: true
                                        }
                                    }
                                    MouseArea {
                                        id: ama; anchors.fill: parent; hoverEnabled: true
                                        onClicked: {
                                            AppState.sh("setsid -f " + modelData.cmd + " >/dev/null 2>&1")
                                            root.hideDrawer()
                                        }
                                    }
                                }
                            }
                        }

                        // ПОДВКЛАДКА 1.2: ПОИСК И УСТАНОВКА (PACMAN + AUR)
                        ColumnLayout {
                            visible: root.appsSubTab === "search"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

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
                                    leftPadding: 10; rightPadding: 10
                                    background: Rectangle {
                                        radius: 8
                                        color: "#0dffffff"
                                        border.width: 1
                                        border.color: pkgSearchField.activeFocus ? AppState.accent : AppState.accentDim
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

                                // Кнопка фильтрации уже установленных пакетов
                                Rectangle {
                                    id: filterBtn
                                    Layout.preferredWidth: 82
                                    Layout.preferredHeight: 34
                                    radius: 8
                                    color: root.hideInstalled
                                        ? AppState.accent
                                        : (fltMa.containsMouse ? AppState.accentDim : "#0dffffff")
                                    border.width: 1
                                    border.color: root.hideInstalled ? AppState.accent : "#18ffffff"
                                    Behavior on color { ColorAnimation { duration: 140 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uf0b0 " + (root.hideInstalled ? AppState.tr("pkg_filter_new", "New") : AppState.tr("pkg_filter_all", "All"))
                                        color: root.hideInstalled ? "#0f0f14" : (fltMa.containsMouse ? "#ffffff" : AppState.dim)
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 11; font.bold: true
                                    }
                                    MouseArea {
                                        id: fltMa; anchors.fill: parent; hoverEnabled: true
                                        onClicked: root.hideInstalled = !root.hideInstalled
                                    }
                                }
                            }

                            // Плашка статуса текущей / последней установки
                            Rectangle {
                                visible: root.pkgInstalling || root.installStatusText.length > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: 8
                                color: root.installIsError ? "#33ff4d6d" : "#18ffffff"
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
                                            id: clrStMa; anchors.fill: parent; hoverEnabled: true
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
                                        radius: 8
                                        color: pma.containsMouse ? AppState.accent : "#0bffffff"
                                        border.width: 1
                                        border.color: pma.containsMouse ? AppState.accent : "#14ffffff"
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

                                                // Бейдж репозитория (AUR / extra / core / multilib)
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

                                                // Индикатор статуса (установлен / скачать)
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
                                            onClicked: root.openPwdDialog(pkgCard.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ВКЛАДКА 2: ИСТОРИЯ УВЕДОМЛЕНИЙ
                    ColumnLayout {
                        visible: AppState.drawerTab === "notifs"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true; height: 30; radius: 8
                                color: nma1.containsMouse ? AppState.accentDim : "#0dffffff"
                                Text {
                                    anchors.centerIn: parent; text: "\uf1f8 " + AppState.tr("notif_clear_all", "Clear all")
                                    color: nma1.containsMouse ? "#ffffff" : AppState.dim
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                }
                                MouseArea {
                                    id: nma1; anchors.fill: parent; hoverEnabled: true
                                    onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.1; makoctl mode -a dnd; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true; height: 30; radius: 8
                                color: nma2.containsMouse ? AppState.accentDim : "#0dffffff"
                                Text {
                                    anchors.centerIn: parent; text: "\uf0e2 " + AppState.tr("notif_restore", "Restore")
                                    color: nma2.containsMouse ? "#ffffff" : AppState.dim
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                }
                                MouseArea {
                                    id: nma2; anchors.fill: parent; hoverEnabled: true
                                    onClicked: AppState.sh("makoctl restore; printf 'refresh_notifs' > /tmp/qs_bridge_cmd")
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            Text {
                                visible: AppState.notifs.length === 0
                                anchors.centerIn: parent
                                text: AppState.tr("notif_history_empty", "Notification history is empty")
                                color: AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13
                            }

                            ListView {
                                visible: AppState.notifs.length > 0
                                anchors.fill: parent
                                clip: true
                                spacing: 6
                                model: AppState.notifs
                                delegate: Rectangle {
                                    required property var modelData
                                    width: ListView.view.width
                                    height: nCol.implicitHeight + 16
                                    radius: 8
                                    color: "#0dffffff"

                                    Rectangle {
                                        x: 0; y: 0; width: 3; height: parent.height
                                        radius: 2; color: AppState.accent
                                    }

                                    Column {
                                        id: nCol
                                        x: 11; y: 8
                                        width: parent.width - 20
                                        spacing: 4

                                        RowLayout {
                                            width: parent.width
                                            Text {
                                                text: "\uf0f3 " + modelData.app
                                                color: AppState.accent
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: "#" + modelData.id + " · " + modelData.state
                                                color: AppState.dim
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                            }
                                        }
                                        Text {
                                            width: parent.width
                                            text: modelData.summary
                                            wrapMode: Text.Wrap
                                            color: "#ffffff"
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ВКЛАДКА 3: ЧАТ NITRA / БУФЕР ОБМЕНА / ЗАМЕТКИ
                    ColumnLayout {
                        visible: AppState.drawerTab === "nitra"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5
                            Repeater {
                                model: AppState.aiEnabled
                                    ? [
                                        { id: "ai",    label: " AI" },
                                        { id: "clip",  label: " " + AppState.tr("clip_short", "Буфер") },
                                        { id: "notes", label: " " + AppState.tr("notes_short", "Заметки") }
                                    ]
                                    : [
                                        { id: "clip",  label: " " + AppState.tr("clip_short", "Буфер") },
                                        { id: "notes", label: " " + AppState.tr("notes_short", "Заметки") }
                                    ]
                                Rectangle {
                                    id: fSubBtn
                                    required property var modelData
                                    readonly property bool isAct: root.effFourthTab === modelData.id
                                    Layout.fillWidth: true; height: 28; radius: 8
                                    color: isAct ? AppState.accent : (fSubMa.containsMouse ? AppState.accentDim : "#0dffffff")
                                    Behavior on color { ColorAnimation { duration: 130 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: fSubBtn.modelData.label
                                        color: fSubBtn.isAct ? "#0f0f14" : (fSubMa.containsMouse ? "#ffffff" : AppState.dim)
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                    }
                                    MouseArea { id: fSubMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.fourthSubTab = fSubBtn.modelData.id }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: root.effFourthTab === "ai"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Text {
                                    visible: AppState.chatMsgs.length === 0
                                    anchors.centerIn: parent
                                    text: AppState.tr("chat_empty_online", "{name} is online. Say hi...", { name: AppState.aiName })
                                    color: AppState.dim
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13
                                }

                                ListView {
                                    id: chatList
                                    visible: AppState.chatMsgs.length > 0
                                    anchors.fill: parent
                                    clip: true
                                    spacing: 6
                                    verticalLayoutDirection: ListView.BottomToTop
                                    model: AppState.chatMsgs.slice().reverse()

                                    delegate: Item {
                                        required property var modelData
                                        width: ListView.view.width
                                        height: modelData.role === "cmd" ? cmdBadge.height + 4 : msgCard.height

                                        Rectangle {
                                            id: cmdBadge
                                            visible: modelData.role === "cmd"
                                            width: Math.min(parent.width, cmdLbl.implicitWidth + 16)
                                            height: 24; radius: 6
                                            color: "#0fffffff"; border.width: 1; border.color: "#1fffffff"
                                            Text {
                                                id: cmdLbl
                                                anchors.verticalCenter: parent.verticalCenter; x: 8
                                                width: parent.width - 16
                                                text: " " + AppState.tr("chat_cmd_done", "Executed:") + " " + modelData.content
                                                elide: Text.ElideRight; color: "#8cffffff"
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                            }
                                        }

                                        Rectangle {
                                            id: msgCard
                                            visible: modelData.role !== "cmd"
                                            width: parent.width; height: mCol.implicitHeight + 16; radius: 8
                                            color: modelData.role === "user" ? "#08ffffff" : "#12ffffff"
                                            Rectangle { x: 0; y: 0; width: 3; height: parent.height; radius: 2; color: modelData.role === "user" ? AppState.dim : AppState.accent }
                                            Column {
                                                id: mCol; x: 11; y: 8; width: parent.width - 20; spacing: 4
                                                RowLayout {
                                                    width: parent.width
                                                    Text { text: modelData.role === "user" ? (" " + AppState.tr("chat_you", "You")) : " Nitra"; color: AppState.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                    Item { Layout.fillWidth: true }
                                                    Rectangle {
                                                        visible: !!(modelData.scope && modelData.scope.length > 0)
                                                        readonly property bool isLoc: modelData.scope === "local"
                                                        Layout.preferredWidth: cScLbl.implicitWidth + 10; Layout.preferredHeight: 16; radius: 4
                                                        color: isLoc ? "#38ffb703" : "#14ffffff"; border.width: 1; border.color: isLoc ? "#ffb703" : "#22ffffff"
                                                        Text { id: cScLbl; anchors.centerIn: parent; text: parent.isLoc ? " " + AppState.tr("scope_local", "local") : " " + AppState.tr("scope_shared", "shared"); color: parent.isLoc ? "#ffd166" : AppState.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: parent.isLoc }
                                                    }
                                                    Text { text: modelData.time || ""; color: AppState.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                                                }
                                                Text { width: parent.width; text: modelData.content || ""; wrapMode: Text.Wrap; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            }
                                        }
                                    }
                                }
                            }

                            TextField {
                                id: nitraInput
                                Layout.fillWidth: true; Layout.preferredHeight: 34
                                placeholderText: AppState.tr("chat_placeholder", "Message {name}...", { name: AppState.aiName })
                                placeholderTextColor: AppState.dim; color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                leftPadding: 10; rightPadding: 10
                                background: Rectangle { radius: 8; color: "#0dffffff"; border.width: 1; border.color: nitraInput.activeFocus ? AppState.accent : AppState.accentDim }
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
                            visible: root.effFourthTab !== "ai"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            mode: root.effFourthTab
                            activeView: AppState.drawerOpen && AppState.drawerTab === "nitra" && root.effFourthTab !== "ai"
                        }
                    }
                }

                // Модальное окно ввода пароля sudo (закрывается по Esc или клику мимо)
                Rectangle {
                    id: pwdOverlay
                    visible: root.pwdDialogOpen
                    anchors.fill: parent
                    z: 50
                    color: "#d9000000"
                    focus: root.pwdDialogOpen
                    Keys.onEscapePressed: root.cancelPwdDialog()

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.cancelPwdDialog()
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width - 24
                        height: pwdCol.implicitHeight + 28
                        radius: 12
                        color: AppState.bg
                        border.width: AppState.bd
                        border.color: AppState.accent

                        // Блокируем проброс клика на подложку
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
                                        ? ((root.selectedPkg.installed ? ("\uf021 " + AppState.tr("pkg_reinstall", "Reinstall:") + " ") : ("\uf019 " + AppState.tr("pkg_install_colon", "Install:") + " ")) + root.selectedPkg.name)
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
                                placeholderText: AppState.tr("pkg_sudo_placeholder", "Sudo password...")
                                placeholderTextColor: AppState.dim
                                color: "#ffffff"
                                enabled: !root.pwdChecking
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13; font.bold: true
                                leftPadding: 10; rightPadding: 10
                                background: Rectangle {
                                    radius: 8
                                    color: "#0dffffff"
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
                                text: root.pwdChecking ? ("\uf021 " + AppState.tr("pkg_checking_pwd", "Checking password...")) : ("\uf071 " + root.pwdError)
                                color: root.pwdChecking ? AppState.accent : "#ff6b81"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11; font.bold: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 32
                                    radius: 8
                                    color: cancelMa.containsMouse ? "#24ffffff" : "#0dffffff"
                                    Text {
                                        anchors.centerIn: parent
                                        text: AppState.tr("common_cancel_esc", "Cancel [Esc]")
                                        color: cancelMa.containsMouse ? "#ffffff" : AppState.dim
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 12; font.bold: true
                                    }
                                    MouseArea {
                                        id: cancelMa; anchors.fill: parent; hoverEnabled: true
                                        onClicked: root.cancelPwdDialog()
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 32
                                    radius: 8
                                    opacity: root.pwdChecking ? 0.5 : 1.0
                                    color: okMa.containsMouse ? "#ffffff" : AppState.accent
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\uf019 " + AppState.tr("pkg_install_btn", "Install")
                                        color: "#0f0f14"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 12; font.bold: true
                                    }
                                    MouseArea {
                                        id: okMa; anchors.fill: parent; hoverEnabled: true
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
    }
}
