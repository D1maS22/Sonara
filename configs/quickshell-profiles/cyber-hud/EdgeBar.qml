import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "."

Scope {
    id: root

    // Состояние календаря (месяц и год для перелистывания)
    property int calYear: new Date().getFullYear()
    property int calMonth: new Date().getMonth()

    readonly property var monthNames: [
        "Январь", "Февраль", "Март", "Апрель", "Май", "Июнь",
        "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"
    ]
    readonly property var weekDays: ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    function shiftMonth(delta) {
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

    Connections {
        target: AppState
        function onCloseAllPopups() {
            for (let i = 0; i < root.popups.length; i++) {
                root.popups[i].forceClose()
            }
        }
    }

    component DropdownPopup: PanelWindow {
        id: popWin
        required property int modIndex
        required property bool isLeft
        property bool isCenter: false
        required property int offset
        required property int modW
        default property alias bodyContent: bodyCol.data

        readonly property bool isOnDrawerSide: !isCenter && (
            (isLeft && AppState.drawerSide === "left") ||
            (!isLeft && AppState.drawerSide === "right")
        )

        anchors.bottom: AppState.barPos === "bottom"
        anchors.top: AppState.barPos === "top"
        anchors.left: isCenter ? false : isLeft
        anchors.right: isCenter ? false : !isLeft
        margins.left: (!isCenter && isLeft) ? offset : 0
        margins.right: (!isCenter && !isLeft) ? offset : 0

        implicitWidth: modW
        implicitHeight: AppState.barH + Math.max(10, matrixRect.implicitHeight)

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-popup"
        color: "transparent"

        property bool open: false
        property bool mapped: false
        property bool pinned: false
        property bool suppress: false
        property bool barHovered: false
        property bool countedRight: false
        property bool countedDrawerSide: false
        property alias popHovered: popHover.hovered

        visible: mapped && !AppState.layoutSwitching

        onBarHoveredChanged: checkHover()
        onPopHoveredChanged: checkHover()

        function forceClose() {
            leaveTimer.stop()
            openTimer.stop()
            unmapTimer.stop()
            suppressTimer.stop()
            pinned = false
            open = false
            mapped = false
            barHovered = false
            countedRight = false
            countedDrawerSide = false
        }

        function checkHover() {
            if (barHovered || popHovered) {
                if (!suppress) show()
            } else {
                suppress = false
                hideSoon()
            }
        }

        function show() {
            if (AppState.layoutSwitching) return
            if (isOnDrawerSide && AppState.isDrawerActive) return
            leaveTimer.stop()
            unmapTimer.stop()
            if (modIndex === 11 && !mapped) root.resetCalendar()
            if (!mapped) {
                mapped = true
                AppState.setModMapped(modIndex, true)
                if (!isLeft && !isCenter) {
                    countedRight = true
                    AppState.activeRightMods++
                }
                if (isOnDrawerSide) {
                    countedDrawerSide = true
                    AppState.activeDrawerSideMods++
                }
                openTimer.restart()
            } else {
                open = true
            }
        }

        function hide() {
            leaveTimer.stop()
            openTimer.stop()
            unmapTimer.stop()
            pinned = false
            open = false
            unmapTimer.restart()
        }

        function hideSoon() {
            if (pinned || barHovered || popHovered) return
            leaveTimer.restart()
        }

        function toggle() {
            if (AppState.layoutSwitching) return
            if (isOnDrawerSide && AppState.isDrawerActive) return
            if (pinned) {
                suppress = true
                suppressTimer.restart()
                hide()
            } else {
                pinned = true
                show()
            }
        }

        Timer { id: openTimer; interval: 20; onTriggered: popWin.open = true }
        Timer {
            id: leaveTimer; interval: 250
            onTriggered: if (!popWin.barHovered && !popWin.popHovered && !popWin.pinned) popWin.hide()
        }
        Timer { id: suppressTimer; interval: 600; onTriggered: popWin.suppress = false }
        Timer {
            id: unmapTimer; interval: 200
            onTriggered: {
                if (popWin.mapped) {
                    popWin.mapped = false
                    AppState.setModHeight(popWin.modIndex, 0)
                    AppState.setModMapped(popWin.modIndex, false)
                    if (popWin.countedRight) {
                        popWin.countedRight = false
                        AppState.activeRightMods = Math.max(0, AppState.activeRightMods - 1)
                    }
                    if (popWin.countedDrawerSide) {
                        popWin.countedDrawerSide = false
                        AppState.activeDrawerSideMods = Math.max(0, AppState.activeDrawerSideMods - 1)
                    }
                }
            }
        }

        Item {
            id: hoverRoot
            y: AppState.barPos === "bottom" ? (parent.height - height) : 0
            width: popWin.modW
            height: AppState.barH + clipBox.height

            HoverHandler {
                id: popHover
            }

            // Выпадающее тело (вверх от нижнего бара или вниз от верхнего бара)
            Item {
                id: clipBox
                y: AppState.barPos === "bottom" ? (barClickZone.y - height) : AppState.barH
                width: popWin.modW
                height: popWin.open ? matrixRect.implicitHeight : 0
                clip: true
                onHeightChanged: AppState.setModHeight(popWin.modIndex, height)
                Behavior on height {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }

                Item {
                    id: matrixRect
                    y: AppState.barPos === "bottom" ? 0 : (clipBox.height - height)
                    width: popWin.modW
                    implicitHeight: bodyCol.implicitHeight + 14
                    height: implicitHeight

                    Column {
                        id: bodyCol
                        x: 6
                        y: AppState.barPos === "bottom" ? 8 : 6
                        width: parent.width - 12
                        spacing: 4
                    }
                }
            }

            // Прозрачная зона клика поверх бара
            Item {
                id: barClickZone
                y: AppState.barPos === "bottom" ? (parent.height - height) : 0
                width: popWin.modW
                height: AppState.barH
                MouseArea {
                    anchors.fill: parent
                    onClicked: mouse => {
                        if (popWin.modIndex === 0 && AppState.wsMode === "strip") {
                            const idx = Math.floor((mouse.x - 6) / 23)
                            if (idx >= 0 && idx < 9) {
                                AppState.gotoWs(idx + 1)
                                return
                            }
                        }
                        popWin.toggle()
                    }
                }
            }
        }
    }

    component OptBtn: Rectangle {
        property string text: ""
        property bool active: false
        signal clicked()
        width: parent ? parent.width : 80
        height: 30
        radius: 8
        color: active ? AppState.accent : (ma.containsMouse ? AppState.accentDim : "#0dffffff")
        Behavior on color { ColorAnimation { duration: 150 } }

        Text {
            anchors.centerIn: parent
            text: parent.text
            color: parent.active ? "#0f0f14" : (ma.containsMouse ? "#ffffff" : AppState.dim)
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.bold: true
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            onClicked: parent.clicked()
        }
    }

    // Виджет рабочих столов в баре: 9 полосок (сетка 3x3) или лента 1..9
    Component {
        id: wsHeaderComp
        Item {
            width: 204
            height: AppState.barH

            // Режим 1: Сетка 3x3 (9 полосок)
            Column {
                visible: AppState.wsMode === "grid"
                anchors.centerIn: parent
                spacing: 4
                Repeater {
                    model: 3
                    Row {
                        required property int index
                        property var rowArr: AppState.matrix[index]
                        spacing: 8
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                property int cellId: parent.rowArr[index]
                                property bool isAct: AppState.focusedId === cellId
                                width: 60
                                height: 4
                                radius: 99
                                color: isAct ? AppState.accent : "#26ffffff"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }
                }
            }

            // Режим 2: Лента 1..9
            Row {
                visible: AppState.wsMode === "strip"
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: 9
                    Rectangle {
                        id: stripPill
                        required property int index
                        readonly property int wsId: index + 1
                        readonly property bool isAct: AppState.focusedId === wsId
                        width: 20
                        height: 20
                        radius: 6
                        color: isAct ? AppState.accent : (spMa.containsMouse ? AppState.accentDim : "#14ffffff")
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Text {
                            anchors.centerIn: parent
                            text: String(stripPill.wsId)
                            color: stripPill.isAct ? "#0f0f14" : (spMa.containsMouse ? "#ffffff" : AppState.dim)
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: spMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: AppState.gotoWs(stripPill.wsId)
                        }
                    }
                }
            }
        }
    }

    // ----- 4 ЛЕВЫХ ПОПАПА (0..3) -----
    DropdownPopup {
        id: pop0; modIndex: 0; isLeft: true; offset: AppState.leftModX[0]; modW: AppState.leftModW[0]

        // Переключатель режима: Сетка 3x3 <-> Лента 1..9
        Row {
            id: wsModeTabs
            width: parent.width
            spacing: 4
            Repeater {
                model: [
                    { id: "grid",  label: "\uf009 Сетка" },
                    { id: "strip", label: "\uf0c9 Лента" }
                ]
                Rectangle {
                    id: wmBtn
                    required property var modelData
                    readonly property bool isAct: AppState.wsMode === modelData.id
                    width: Math.floor((wsModeTabs.width - 4) / 2)
                    height: 26
                    radius: 8
                    color: isAct ? AppState.accent : (wmMa.containsMouse ? AppState.accentDim : "#0dffffff")
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: wmBtn.modelData.label
                        color: wmBtn.isAct ? "#0f0f14" : (wmMa.containsMouse ? "#ffffff" : AppState.dim)
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        id: wmMa
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: AppState.setWsMode(wmBtn.modelData.id)
                    }
                }
            }
        }

        // Вариант 1: Матрица 3x3 с координатами
        Column {
            visible: AppState.wsMode === "grid"
            width: parent.width
            spacing: 4
            Repeater {
                model: 3
                Row {
                    required property int index
                    property var rowArr: AppState.matrix[index]
                    spacing: 4
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            property int cellId: parent.rowArr[index]
                            property bool isAct: AppState.focusedId === cellId
                            width: 64; height: 44; radius: 8
                            color: isAct ? AppState.accent : (cma.containsMouse ? AppState.accentDim : "#0dffffff")
                            Column {
                                anchors.centerIn: parent
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: AppState.coords(cellId)
                                    color: isAct ? "#0f0f14" : (cma.containsMouse ? "#ffffff" : AppState.dim)
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 15; font.bold: true
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: String(cellId)
                                    color: isAct ? "#0f0f14" : AppState.dim
                                    opacity: 0.7
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9; font.bold: true
                                }
                            }
                            MouseArea {
                                id: cma; anchors.fill: parent; hoverEnabled: true
                                onClicked: AppState.gotoWs(cellId)
                            }
                        }
                    }
                }
            }
        }

        // Вариант 2: Последовательная лента 1..9
        Grid {
            visible: AppState.wsMode === "strip"
            columns: 3
            spacing: 4
            width: parent.width
            Repeater {
                model: 9
                Rectangle {
                    id: stripTile
                    required property int index
                    readonly property int wsId: index + 1
                    readonly property bool isAct: AppState.focusedId === wsId
                    width: 64; height: 38; radius: 8
                    color: isAct ? AppState.accent : (stMa.containsMouse ? AppState.accentDim : "#0dffffff")
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: String(stripTile.wsId)
                        color: stripTile.isAct ? "#0f0f14" : (stMa.containsMouse ? "#ffffff" : AppState.dim)
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 15; font.bold: true
                    }
                    MouseArea {
                        id: stMa; anchors.fill: parent; hoverEnabled: true
                        onClicked: AppState.gotoWs(stripTile.wsId)
                    }
                }
            }
        }
    }

    DropdownPopup {
        id: pop1; modIndex: 1; isLeft: true; offset: AppState.leftModX[1]; modW: AppState.leftModW[1]
        Repeater {
            model: AppState.kbLayouts
            OptBtn {
                required property int index
                required property string modelData
                text: "\uf0ac " + modelData
                onClicked: AppState.sh("hyprctl switchxkblayout all " + index)
            }
        }
    }

    DropdownPopup {
        id: pop2; modIndex: 2; isLeft: true; offset: AppState.leftModX[2]; modW: AppState.leftModW[2]

        Row {
            id: wallTabsRow
            width: parent.width
            spacing: 4

            Repeater {
                model: [
                    { id: "img", label: "\uf03e Фото" },
                    { id: "vid", label: "\uf03d Видео" }
                ]
                Rectangle {
                    id: wtBtn
                    required property var modelData
                    property bool isAct: AppState.wallTab === modelData.id
                    width: Math.floor((wallTabsRow.width - 4) / 2)
                    height: 28
                    radius: 8
                    color: isAct ? AppState.accent : (wtMa.containsMouse ? AppState.accentDim : "#0dffffff")
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: wtBtn.modelData.label
                        color: wtBtn.isAct ? "#0f0f14" : (wtMa.containsMouse ? "#ffffff" : AppState.dim)
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11; font.bold: true
                    }
                    MouseArea {
                        id: wtMa; anchors.fill: parent; hoverEnabled: true
                        onClicked: {
                            AppState.wallTab = wtBtn.modelData.id
                            if (wtBtn.modelData.id === "vid") AppState.refreshVideoWallpapers()
                        }
                    }
                }
            }
        }

        Row {
            id: wallActionRow
            width: parent.width
            spacing: 4

            OptBtn {
                width: wallActionRow.width - 68
                text: "\uf074 Рандом"
                onClicked: {
                    AppState.wpPaused = false
                    if (AppState.wallTab === "vid") {
                        AppState.sh('d="${SONARA_VIDEO_WALL_DIR:-$HOME/Videos/Wallpapers}"; f=$(find "$d" -maxdepth 1 -type f \\( -iname "*.mp4" -o -iname "*.mkv" -o -iname "*.webm" -o -iname "*.mov" \\) 2>/dev/null | shuf -n1); [ -n "$f" ] && { if command -v sonara-wallpaper >/dev/null 2>&1; then sonara-wallpaper "$f"; else WP="$f" fish -c \'set_wallpaper "$WP"\'; fi; }')
                    } else {
                        AppState.sh('d="${SONARA_WALL_DIR:-$HOME/Pictures/Wallpapers}"; f=$(find "$d" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.png" -o -iname "*.webp" \\) 2>/dev/null | shuf -n1); [ -n "$f" ] && { if command -v sonara-wallpaper >/dev/null 2>&1; then sonara-wallpaper "$f"; else WP="$f" fish -c \'set_wallpaper "$WP"\'; fi; }')
                    }
                }
            }

            OptBtn {
                width: 30
                text: AppState.wpPaused ? "\uf04b" : "\uf04c"
                active: AppState.wpPaused
                onClicked: AppState.toggleWpPause()
            }

            OptBtn {
                width: 30
                text: AppState.wpMuted ? "\uf026" : "\uf028"
                active: AppState.wpMuted
                onClicked: AppState.toggleWpMute()
            }
        }

        Row {
            id: wallAutoRow
            width: parent.width
            spacing: 4

            OptBtn {
                width: AppState.wallTab === "vid" ? wallAutoRow.width : 64
                height: 28
                text: AppState.wallTab === "vid" ? "\uf021 Автосмена" : "\uf021 Авто"
                active: AppState.wpAuto
                onClicked: AppState.toggleWpAuto()
            }

            Rectangle {
                visible: AppState.wallTab !== "vid"
                width: wallAutoRow.width - 68
                height: 28
                radius: 8
                color: "#0dffffff"
                border.width: 1
                border.color: AppState.wpAuto ? AppState.accentDim : "#14ffffff"
                opacity: AppState.wpAuto ? 1.0 : 0.7

                WheelHandler {
                    onWheel: event => {
                        AppState.stepWpInterval(event.angleDelta.y > 0 ? 1 : -1)
                    }
                }

                Row {
                    anchors.fill: parent

                    Rectangle {
                        width: 24; height: parent.height; radius: 8
                        color: minusMa.containsMouse ? AppState.accentDim : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "−"
                            color: minusMa.containsMouse ? "#ffffff" : AppState.dim
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                        }
                        MouseArea {
                            id: minusMa; anchors.fill: parent; hoverEnabled: true
                            onClicked: AppState.stepWpInterval(-1)
                        }
                    }

                    Text {
                        width: parent.width - 48
                        height: parent.height
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: AppState.formatWpInterval(AppState.wpImgIntervalSec)
                        color: AppState.wpAuto ? AppState.accent : "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                    }

                    Rectangle {
                        width: 24; height: parent.height; radius: 8
                        color: plusMa.containsMouse ? AppState.accentDim : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            color: plusMa.containsMouse ? "#ffffff" : AppState.dim
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                        }
                        MouseArea {
                            id: plusMa; anchors.fill: parent; hoverEnabled: true
                            onClicked: AppState.stepWpInterval(1)
                        }
                    }
                }
            }
        }

        ListView {
            id: wallList
            visible: count > 0
            width: parent.width
            height: Math.min(216, contentHeight)
            spacing: 4
            clip: true
            model: AppState.wallTab === "vid" ? AppState.videoWallpapers : AppState.wallpapers
            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width
                height: 34
                radius: 8
                color: wma.containsMouse ? AppState.accent : "#0dffffff"

                Row {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 8
                    Rectangle {
                        width: 44; height: 26; radius: 4
                        color: "#1affffff"
                        border.width: 1; border.color: "#24ffffff"
                        clip: true
                        Image {
                            anchors.fill: parent
                            property string imgSrc: modelData.thumb || (AppState.wallTab === "img" ? modelData.path : "")
                            source: imgSrc ? ("file://" + imgSrc) : ""
                            sourceSize: Qt.size(44, 26)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Text {
                            visible: AppState.wallTab === "vid" && !modelData.thumb
                            anchors.centerIn: parent
                            text: "\uf03d"
                            color: AppState.dim
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 56
                        text: modelData.name
                        elide: Text.ElideRight
                        color: wma.containsMouse ? "#0f0f14" : AppState.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12; font.bold: true
                    }
                }
                MouseArea {
                    id: wma; anchors.fill: parent; hoverEnabled: true
                    onClicked: AppState.applyWallpaper(modelData.path)
                }
            }
        }

        Text {
            visible: wallList.count === 0
            width: parent.width
            height: 34
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: AppState.wallTab === "vid" ? "Видео не найдены" : "Обои не найдены"
            color: AppState.dim
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
        }
    }

    // ----- ЦЕНТРАЛЬНЫЙ ПОПАП УПРАВЛЕНИЯ ПИТАНИЕМ (ТОЛЬКО ИКОНКИ) -----
    DropdownPopup {
        id: pop3; modIndex: 3; isLeft: false; isCenter: true; offset: 0; modW: AppState.centerModW

        Item {
            width: parent.width
            height: 36

            Row {
                anchors.centerIn: parent
                spacing: 4
                Repeater {
                    model: AppState.powerItems
                    Rectangle {
                        required property var modelData
                        width: 40; height: 36; radius: 8
                        color: pwrMa.containsMouse ? AppState.accent : "#0dffffff"
                        Behavior on color { ColorAnimation { duration: 140 } }

                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData.icon
                            color: pwrMa.containsMouse ? "#0f0f14" : "#ffffff"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 16
                            font.bold: true
                        }

                        MouseArea {
                            id: pwrMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                pop3.hide()
                                AppState.triggerToast(parent.modelData.icon, parent.modelData.title, false, false)
                                AppState.sh("sleep 0.3; " + parent.modelData.cmd)
                            }
                        }
                    }
                }
            }
        }
    }

    // ----- 8 ПРАВЫХ ПОПАПОВ (5..11 СИСТЕМНЫЕ + 12 КАЛЕНДАРЬ) -----
    DropdownPopup {
        id: pop4; modIndex: 4; isLeft: false; offset: AppState.rightModMargin[0]; modW: AppState.rightModW[0]
        OptBtn { text: "\uf1eb Вкл"; onClicked: AppState.sh("nmcli radio wifi on") }
        OptBtn { text: "\uf00d Выкл"; onClicked: AppState.sh("nmcli radio wifi off") }
        OptBtn { text: "\uf013 Сети"; onClicked: AppState.sh("kitty -e nmtui") }
    }

    DropdownPopup {
        id: pop5; modIndex: 5; isLeft: false; offset: AppState.rightModMargin[1]; modW: AppState.rightModW[1]
        OptBtn { text: "\uf294 Вкл"; onClicked: AppState.sh("bluetoothctl power on") }
        OptBtn { text: "\uf00d Выкл"; onClicked: AppState.sh("bluetoothctl power off") }
        OptBtn { text: "\uf013 Устр."; onClicked: AppState.sh("blueman-manager") }
    }

    DropdownPopup {
        id: pop6; modIndex: 6; isLeft: false; offset: AppState.rightModMargin[2]; modW: AppState.rightModW[2]
        OptBtn { text: "\uf185 +10%"; onClicked: AppState.sh("brightnessctl s +10%; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf185 -10%"; onClicked: AppState.sh("brightnessctl s 10%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop7; modIndex: 7; isLeft: false; offset: AppState.rightModMargin[3]; modW: AppState.rightModW[3]
        OptBtn { text: "\uf028 +5%"; onClicked: AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf027 -5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf026 Mute"; onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop8; modIndex: 8; isLeft: false; offset: AppState.rightModMargin[4]; modW: AppState.rightModW[4]
        OptBtn { text: "\uf131 Mute"; onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf1de Микшер"; onClicked: AppState.sh("pavucontrol") }
    }

    DropdownPopup {
        id: pop9; modIndex: 9; isLeft: false; offset: AppState.rightModMargin[5]; modW: AppState.rightModW[5]
        OptBtn { text: "\uf1f8 Сброс"; onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.1; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf0e2 Вернуть"; onClicked: AppState.sh("makoctl restore; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop10; modIndex: 10; isLeft: false; offset: AppState.rightModMargin[6]; modW: AppState.rightModW[6]
        OptBtn {
            text: "\uf06c Эко"
            active: AppState.powerProfile === "power-saver"
            onClicked: AppState.setPowerProfile("power-saver", "Эко (Энергосбережение)")
        }
        OptBtn {
            text: "\uf24e Баланс"
            active: AppState.powerProfile === "balanced"
            onClicked: AppState.setPowerProfile("balanced", "Баланс")
        }
        OptBtn {
            text: "\uf0e7 Макс"
            active: AppState.powerProfile === "performance"
            onClicked: AppState.setPowerProfile("performance", "Макс (Производительность)")
        }
    }

    // Попап 12: Календарь
    DropdownPopup {
        id: pop11; modIndex: 11; isLeft: false; offset: AppState.rightModMargin[7]; modW: AppState.rightModW[7]

        Item {
            width: parent.width
            height: 26

            Rectangle {
                anchors.left: parent.left
                width: 26; height: 26; radius: 6
                color: prevMa.containsMouse ? AppState.accentDim : "#0dffffff"
                Text {
                    anchors.centerIn: parent
                    text: "\uf053"
                    color: prevMa.containsMouse ? "#ffffff" : AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                }
                MouseArea {
                    id: prevMa; anchors.fill: parent; hoverEnabled: true
                    onClicked: root.shiftMonth(-1)
                }
            }

            Text {
                anchors.centerIn: parent
                text: root.monthNames[root.calMonth] + " " + root.calYear
                color: AppState.accent
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.resetCalendar()
                }
            }

            Rectangle {
                anchors.right: parent.right
                width: 26; height: 26; radius: 6
                color: nextMa.containsMouse ? AppState.accentDim : "#0dffffff"
                Text {
                    anchors.centerIn: parent
                    text: "\uf054"
                    color: nextMa.containsMouse ? "#ffffff" : AppState.dim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                }
                MouseArea {
                    id: nextMa; anchors.fill: parent; hoverEnabled: true
                    onClicked: root.shiftMonth(1)
                }
            }
        }

        Grid {
            columns: 7
            spacing: 2
            width: parent.width
            Repeater {
                model: root.weekDays
                Item {
                    required property string modelData
                    width: parent ? Math.floor((parent.width - 12) / 7) : 26; height: 20
                    Text {
                        anchors.centerIn: parent
                        text: parent.modelData
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                    }
                }
            }
        }

        Grid {
            columns: 7
            spacing: 2
            width: parent.width
            Repeater {
                model: root.buildCalendarCells(root.calYear, root.calMonth)
                Rectangle {
                    required property var modelData
                    width: parent ? Math.floor((parent.width - 12) / 7) : 26; height: 24; radius: 6
                    color: modelData.isToday
                    ? AppState.accent
                    : (dayMa.containsMouse ? AppState.accentDim : (modelData.inMonth ? "#0dffffff" : "transparent"))

                    Text {
                        anchors.centerIn: parent
                        text: String(parent.modelData.day)
                        color: parent.modelData.isToday
                        ? "#0f0f14"
                        : (parent.modelData.inMonth ? "#ffffff" : "#55c5c6d0")
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        font.bold: parent.modelData.isToday
                    }
                    MouseArea {
                        id: dayMa; anchors.fill: parent; hoverEnabled: true
                    }
                }
            }
        }
    }

    readonly property var popups: [pop0, pop1, pop2, pop3, pop4, pop5, pop6, pop7, pop8, pop9, pop10, pop11]

    // Зона модуля на баре
    component BarZone: Item {
        required property int idx
        required property int w
        property bool handleClick: true
        default property alias content: holder.data
        width: w
        height: AppState.barH
        clip: true

        MouseArea {
            enabled: parent.handleClick
            anchors.fill: parent
            onClicked: root.popups[parent.idx].toggle()
        }

        Item {
            id: holder
            anchors.centerIn: parent
            width: childrenRect.width
            height: childrenRect.height
        }

        HoverHandler {
            id: zHover
            onHoveredChanged: root.popups[parent.idx].barHovered = hovered
        }
    }

    // Невидимый резерв места для Hyprland (чтобы тайловые окна не залезали под бар)
    PanelWindow {
        id: barExclusiveWin
        visible: !AppState.layoutSwitching
        anchors.bottom: AppState.barPos === "bottom"
        anchors.top: AppState.barPos === "top"
        anchors.left: true
        anchors.right: true
        implicitHeight: 1
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: AppState.barH
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-bar-reserve"
        color: "transparent"
        mask: Region {}
    }

    // Сам инфо-бар (всегда на полную ширину экрана, не сжимается при открытии шторки)
    PanelWindow {
        id: barWin
        visible: !AppState.layoutSwitching
        anchors.bottom: AppState.barPos === "bottom"
        anchors.top: AppState.barPos === "top"
        anchors.left: true
        anchors.right: true
        implicitHeight: AppState.barH
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "qs-bar"
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: AppState.bg

            // Кнопка перекидывания бара Верх <-> Низ (в свободном углу, не двигает попапы)
            Rectangle {
                id: barFlipBtn
                width: 22
                height: 22
                radius: 6
                x: AppState.drawerSide === "right" ? 6 : (parent.width - width - 6)
                anchors.verticalCenter: parent.verticalCenter
                color: barFlipMa.containsMouse ? AppState.accent : "#0dffffff"
                border.width: 1
                border.color: barFlipMa.containsMouse ? AppState.accent : "#18ffffff"
                Behavior on color { ColorAnimation { duration: 140 } }

                Text {
                    anchors.centerIn: parent
                    text: AppState.barPos === "bottom" ? "\uf077" : "\uf078"
                    color: barFlipMa.containsMouse ? "#0f0f14" : AppState.dim
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 10
                    font.bold: true
                }
                MouseArea {
                    id: barFlipMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: AppState.toggleBarPos()
                }
            }

            // Левая группа (столы, подсветка, язык, обои)
            Row {
                id: leftRow
                anchors.left: parent.left
                anchors.leftMargin: AppState.leftOffset
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                spacing: 0

                BarZone {
                    idx: 0; w: AppState.leftModW[0]
                    handleClick: AppState.wsMode === "grid"
                    Loader { sourceComponent: wsHeaderComp }
                }
                BarZone { idx: 1; w: AppState.leftModW[1]; Text { text: AppState.langText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone {
                    idx: 2
                    w: AppState.leftModW[2]
                    Text {
                        width: Math.min(implicitWidth, AppState.leftModW[2] - 16)
                        text: AppState.wallText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 13
                        font.bold: true
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }

            // Заголовок активного окна (между обоями и центральным питанием)
            Text {
                anchors.left: leftRow.right
                anchors.leftMargin: 12
                anchors.right: centerPowerZone.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                text: AppState.activeWin
                color: AppState.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 13
                elide: Text.ElideRight
            }

            // Центральная кнопка управления питанием (строго по оси pop3)
            BarZone {
                id: centerPowerZone
                idx: 3
                w: AppState.centerModW
                x: Math.round((parent.width - width) / 2)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    width: 44
                    height: 22
                    radius: 8
                    color: (pop3.barHovered || pop3.open) ? AppState.accent : "#14ffffff"
                    border.width: 1
                    border.color: AppState.accentDim
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf011"
                        color: (pop3.barHovered || pop3.open) ? "#0f0f14" : AppState.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14
                        font.bold: true
                    }
                }
            }

            // Правая группа
            Row {
                id: rightRow
                anchors.right: parent.right
                anchors.rightMargin: AppState.rightOffset
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                spacing: 0

                BarZone {
                    idx: 4; w: AppState.rightModW[0]
                    Text {
                        width: Math.min(implicitWidth, AppState.rightModW[0] - 10)
                        text: AppState.wifiText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 13; font.bold: true
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
                BarZone { idx: 5; w: AppState.rightModW[1]; Text { text: AppState.btText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 6; w: AppState.rightModW[2]; Text { text: AppState.briText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 7; w: AppState.rightModW[3]; Text { text: AppState.volText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 8; w: AppState.rightModW[4]; Text { text: AppState.micText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 9; w: AppState.rightModW[5]; Text { text: AppState.notifText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 10; w: AppState.rightModW[6]; Text { text: AppState.batText; color: AppState.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
                BarZone { idx: 11; w: AppState.rightModW[7]; Text { text: AppState.timeStr; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true } }
            }
        }
    }
}
