import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "."
import qs.core

Scope {
    id: root

    // Состояние календаря (месяц и год для перелистывания)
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

    // Защита от наложения попапов cyber-hud (особенно на узких экранах / в VM)
    function popupBounds(p) {
        if (!p || p.modW <= 0) return { x1: 0, x2: 0 }
        const sw = Math.max(320, AppState.barScreenW || 1920)
        if (p.isCenter) {
            const x1 = Math.round((sw - p.modW) * 0.5)
            return { x1: x1, x2: x1 + p.modW }
        }
        if (p.isLeft) {
            return { x1: p.offset, x2: p.offset + p.modW }
        }
        const x1 = sw - p.offset - p.modW
        return { x1: x1, x2: x1 + p.modW }
    }

    function closeConflictingPopups(opening) {
        if (!opening || !root.popups) return
        const bNew = popupBounds(opening)
        const pad = 14
        for (let i = 0; i < root.popups.length; i++) {
            const p = root.popups[i]
            if (!p || p === opening) continue
            if (!p.mapped && !p.open) continue
            const bOld = popupBounds(p)
            const overlaps = (bOld.x1 < bNew.x2 + pad) && (bNew.x1 < bOld.x2 + pad)
            if (overlaps) {
                p.closeImmediate()
            } else if (!p.pinned) {
                p.hide()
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

        implicitWidth: Math.max(1, modW)
        implicitHeight: AppState.barH + Math.max(10, matrixRect.implicitHeight)

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-popup"
        color: "transparent"

        readonly property int barZoneW: {
            if (isCenter) return Math.min(modW, AppState.centerBarW || modW)
            if (isLeft) return Math.min(modW, (AppState.leftBarW[modIndex] || 0))
            const ri = modIndex - 5
            return Math.min(modW, (AppState.rightBarW[ri] || 0))
        }
        readonly property int barZoneX: {
            if (barZoneW <= 0) return 0
            if (isCenter) return Math.max(0, Math.round((modW - barZoneW) * 0.5))
            if (isLeft) {
                let x = AppState.leftOffset
                for (let i = 0; i < modIndex; i++) x += (AppState.leftBarW[i] || 0)
                return Math.max(0, Math.min(modW - barZoneW, Math.round(x - offset)))
            }
            const ri = modIndex - 5
            let rDist = AppState.rightOffset
            for (let j = ri + 1; j < AppState.rightBarW.length; j++) rDist += (AppState.rightBarW[j] || 0)
            const sw = Math.max(320, AppState.barScreenW || 1920)
            const barStart = sw - rDist - barZoneW
            const popStart = sw - offset - modW
            return Math.max(0, Math.min(modW - barZoneW, Math.round(barStart - popStart)))
        }

        // Маска строго по телу попапа и его кнопке на баре (не перекрывает соседей)
        mask: Region {
            regions: [
                Region { item: clipBox },
                Region { item: barClickZone }
            ]
        }

        property bool open: false
        property bool mapped: false
        property bool pinned: false
        property bool suppress: false
        property bool barHovered: false
        property bool countedRight: false
        property bool countedDrawerSide: false
        readonly property bool popHovered: popBodyHover.hovered || barClickHover.hovered

        visible: mapped && !AppState.layoutSwitching

        onBarHoveredChanged: checkHover()
        onPopHoveredChanged: checkHover()

        function closeImmediate() {
            leaveTimer.stop()
            openTimer.stop()
            unmapTimer.stop()
            pinned = false
            open = false
            if (mapped) {
                mapped = false
                AppState.setModHeight(modIndex, 0)
                AppState.setModMapped(modIndex, false)
                if (countedRight) {
                    countedRight = false
                    AppState.activeRightMods = Math.max(0, AppState.activeRightMods - 1)
                }
                if (countedDrawerSide) {
                    countedDrawerSide = false
                    AppState.activeDrawerSideMods = Math.max(0, AppState.activeDrawerSideMods - 1)
                }
            }
        }

        function forceClose() {
            suppressTimer.stop()
            barHovered = false
            closeImmediate()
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
            if (AppState.layoutSwitching || modW <= 0) return
            if (isOnDrawerSide && AppState.isDrawerActive) return
            root.closeConflictingPopups(popWin)
            leaveTimer.stop()
            unmapTimer.stop()
            if (modIndex === 12 && !mapped) root.resetCalendar()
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

            // Выпадающее тело (вверх от нижнего бара или вниз от верхнего бара)
            Item {
                id: clipBox
                HoverHandler { id: popBodyHover }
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
                    implicitHeight: bodyCol.implicitHeight + 34
                    height: implicitHeight

                    // Кнопка закрытия строго напротив бара (сверху при нижнем баре, снизу при верхнем)
                    Rectangle {
                        x: 6
                        y: AppState.barPos === "bottom" ? 6 : (parent.height - height - 6)
                        width: parent.width - 12
                        height: 18
                        radius: 6
                        color: popClsMa.containsMouse ? AppState.accent : "#0dffffff"
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: "\uf00d"
                            color: popClsMa.containsMouse ? "#0f0f14" : AppState.dim
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10; font.bold: true
                        }
                        MouseArea {
                            id: popClsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                popWin.suppress = true
                                suppressTimer.restart()
                                popWin.hide()
                            }
                        }
                    }

                    Column {
                        id: bodyCol
                        x: 6
                        y: AppState.barPos === "bottom" ? 28 : 6
                        width: parent.width - 12
                        spacing: 4
                    }
                }
            }

            // Прозрачная зона клика поверх бара
            Item {
                id: barClickZone
                x: popWin.barZoneX
                y: AppState.barPos === "bottom" ? (parent.height - height) : 0
                width: Math.max(0, popWin.barZoneW)
                height: AppState.barH
                HoverHandler { id: barClickHover }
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
        property int px: 12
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
            font.pixelSize: parent.px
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
                    { id: "grid",  label: "\uf009 " + AppState.tr("ws_grid_word", "Grid") },
                    { id: "strip", label: "\uf0c9 " + AppState.tr("ws_strip_word", "Strip") }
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
    }

    DropdownPopup {
        id: pop2; modIndex: 2; isLeft: true; offset: AppState.leftModX[2]; modW: AppState.leftModW[2]
        OptBtn { text: "\uf0ac EN (US)"; onClicked: AppState.sh("hyprctl switchxkblayout all 0") }
        OptBtn { text: "\uf0ac UA (UKR)"; onClicked: AppState.sh("hyprctl switchxkblayout all 1") }
        OptBtn { text: "\uf0ac RU (RUS)"; onClicked: AppState.sh("hyprctl switchxkblayout all 2") }
    }

    DropdownPopup {
        id: pop3; modIndex: 3; isLeft: true; offset: AppState.leftModX[3]; modW: AppState.leftModW[3]

        Grid {
            id: wallTabsGrid
            width: parent.width
            columns: 2
            spacing: 3

            Repeater {
                model: [
                    { id: "img",    label: AppState.tr("wall_tab_img", "Images") },
                    { id: "vid",    label: AppState.tr("wall_tab_vid", "Video") },
                    { id: "canvas", label: AppState.tr("wall_tab_canvas", "Canvas") },
                    { id: "themes", label: AppState.tr("wall_tab_themes", "Themes") }
                ]
                Rectangle {
                    id: wtBtn
                    required property var modelData
                    property bool isAct: AppState.wallTab === modelData.id
                    width: Math.floor((wallTabsGrid.width - 3) / 2)
                    height: 26
                    radius: 7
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
                            else if (wtBtn.modelData.id === "canvas") AppState.sendBridgeCmd("refresh_canvases")
                            else if (wtBtn.modelData.id === "themes") AppState.sendBridgeCmd("refresh_themes")
                        }
                    }
                }
            }
        }

        Row {
            id: wallActionRow
            visible: (AppState.wallTab === "img" || AppState.wallTab === "vid")
            width: parent.width
            spacing: 4

            OptBtn {
                width: wallActionRow.width - 68
                text: "\uf074 " + AppState.tr("wall_random_short", "Random")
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
            visible: (AppState.wallTab === "img" || AppState.wallTab === "vid")
            width: parent.width
            spacing: 4

            OptBtn {
                width: AppState.wallTab === "vid" ? wallAutoRow.width : 64
                height: 28
                text: "\uf021 " + (AppState.wallTab === "vid" ? AppState.tr("wall_autoswitch", "Auto-next") : AppState.tr("wall_auto", "Auto"))
                active: AppState.wpAuto
                onClicked: AppState.toggleWpAuto()
            }

            Rectangle {
                visible: AppState.wallTab === "img"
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

        // Список тем оформления Quickshell
        ListView {
            id: wallList
            visible: (AppState.wallTab === "img" || AppState.wallTab === "vid") && count > 0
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
            visible: (AppState.wallTab === "img" || AppState.wallTab === "vid") && wallList.count === 0
            width: parent.width
            height: 34
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: AppState.wallTab === "vid" ? AppState.tr("wall_vid_empty", "No videos found") : AppState.tr("wall_img_empty", "No wallpapers found")
            color: AppState.dim
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
        }

        OptBtn {
            visible: AppState.wallTab === "canvas"
            width: parent.width
            height: 28
            active: true
            text: "\uf013 " + AppState.tr("settings_tab_workshop", "Workshop")
            onClicked: { pop3.hide(); AppState.openSettings("canvas") }
        }

        OptBtn {
            visible: AppState.wallTab === "canvas" && AppState.activeCanvas !== ""
            width: parent.width
            height: 26
            text: "\uf00d " + AppState.tr("kb_off", "Turn off")
            onClicked: AppState.clearCanvas()
        }

        ListView {
            id: canvasList
            visible: AppState.wallTab === "canvas" && count > 0
            width: parent.width
            height: Math.min(216, contentHeight)
            spacing: 4
            clip: true
            model: AppState.canvases
            delegate: Rectangle {
                id: cCanvasCard
                required property var modelData
                readonly property bool isAct: modelData.id === AppState.activeCanvas
                width: ListView.view.width
                height: 34
                radius: 8
                color: isAct ? AppState.accent : (ccMa.containsMouse ? AppState.accentDim : "#0dffffff")
                Behavior on color { ColorAnimation { duration: 140 } }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 8

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 26
                        radius: 4
                        color: "#1affffff"
                        border.width: 1
                        border.color: cCanvasCard.isAct ? "#440f0f14" : "#24ffffff"
                        clip: true

                        Image {
                            anchors.fill: parent
                            anchors.margins: 1
                            source: cCanvasCard.modelData.thumb ? ("file://" + cCanvasCard.modelData.thumb) : ""
                            sourceSize: Qt.size(44, 26)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }

                        Text {
                            visible: !cCanvasCard.modelData.thumb
                            anchors.centerIn: parent
                            text: "\uf1fc"
                            color: cCanvasCard.isAct ? "#0f0f14" : AppState.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: cCanvasCard.modelData.name
                        elide: Text.ElideRight
                        color: cCanvasCard.isAct ? "#0f0f14" : (ccMa.containsMouse ? "#ffffff" : AppState.dim)
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12; font.bold: true
                    }

                    Text {
                        visible: cCanvasCard.isAct
                        Layout.rightMargin: 4
                        text: "\uf00c"
                        color: "#0f0f14"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11; font.bold: true
                    }
                }

                MouseArea {
                    id: ccMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        if (cCanvasCard.isAct) AppState.clearCanvas()
                        else AppState.applyCanvas(cCanvasCard.modelData.id)
                    }
                }
            }
        }

        Text {
            visible: AppState.wallTab === "canvas" && canvasList.count === 0
            width: parent.width
            height: 34
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: AppState.tr("canvas_empty", "No scenes found")
            color: AppState.dim
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
        }

        // Список тем оформления Quickshell
        ListView {
            id: themeList
            visible: AppState.wallTab === "themes" && count > 0
            width: parent.width
            height: Math.min(216, contentHeight)
            spacing: 4
            clip: true
            model: AppState.themes
            delegate: Rectangle {
                id: cThemeCard
                required property var modelData
                readonly property bool isAct: modelData.active || modelData.name === AppState.currentTheme
                width: ListView.view.width
                height: 34
                radius: 8
                color: isAct ? AppState.accent : (ctMa.containsMouse ? AppState.accentDim : "#0dffffff")
                Behavior on color { ColorAnimation { duration: 140 } }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 8

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 26
                        radius: 4
                        color: "#1affffff"
                        border.width: 1
                        border.color: cThemeCard.isAct ? "#440f0f14" : "#24ffffff"
                        clip: true

                        Image {
                            anchors.fill: parent
                            anchors.margins: 1
                            source: cThemeCard.modelData.thumb ? ("file://" + cThemeCard.modelData.thumb) : ""
                            sourceSize: Qt.size(44, 26)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                        }

                        Text {
                            visible: !cThemeCard.modelData.thumb
                            anchors.centerIn: parent
                            text: "\uf1fc"
                            color: cThemeCard.isAct ? "#0f0f14" : AppState.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: cThemeCard.modelData.name
                        elide: Text.ElideRight
                        color: cThemeCard.isAct ? "#0f0f14" : (ctMa.containsMouse ? "#ffffff" : AppState.dim)
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        font.bold: true
                    }

                    Text {
                        visible: cThemeCard.isAct
                        Layout.rightMargin: 4
                        text: "\uf00c"
                        color: "#0f0f14"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        font.bold: true
                    }
                }

                MouseArea {
                    id: ctMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: if (!cThemeCard.isAct) AppState.applyTheme(cThemeCard.modelData.name)
                }
            }
        }

        Text {
            visible: AppState.wallTab === "themes" && themeList.count === 0
            width: parent.width
            height: 34
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: AppState.tr("themes_empty", "No themes found")
            color: AppState.dim
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
        }
    }

    // ----- ЦЕНТРАЛЬНЫЙ ПОПАП УПРАВЛЕНИЯ ПИТАНИЕМ (ТОЛЬКО ИКОНКИ) -----
    DropdownPopup {
        id: pop4; modIndex: 4; isLeft: false; isCenter: true; offset: 0; modW: AppState.centerModW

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
                                pop4.hide()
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
        id: pop5; modIndex: 5; isLeft: false; offset: AppState.rightModMargin[0]; modW: AppState.rightModW[0]
        OptBtn { text: "\uf1eb " + AppState.tr("net_on_short", "On"); onClicked: AppState.sh("nmcli radio wifi on; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf00d " + AppState.tr("power_off_short", "Off"); onClicked: AppState.sh("nmcli radio wifi off; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf013 " + AppState.tr("net_networks_short", "Nets"); onClicked: { pop5.hide(); AppState.openNetModal("wifi") } }
    }

    DropdownPopup {
        id: pop6; modIndex: 6; isLeft: false; offset: AppState.rightModMargin[1]; modW: AppState.rightModW[1]
        OptBtn { text: "\uf294 " + AppState.tr("net_on_short", "On"); onClicked: AppState.sh("bluetoothctl power on; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf00d " + AppState.tr("power_off_short", "Off"); onClicked: AppState.sh("bluetoothctl power off; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf013 " + AppState.tr("net_devices_short", "Devs"); onClicked: { pop6.hide(); AppState.openNetModal("bt") } }
    }

    DropdownPopup {
        id: pop7; modIndex: 7; isLeft: false; offset: AppState.rightModMargin[2]; modW: AppState.rightModW[2]
        OptBtn { text: "\uf185 +10%"; onClicked: AppState.sh("brightnessctl s +10%; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf185 -10%"; onClicked: AppState.sh("brightnessctl s 10%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop8; modIndex: 8; isLeft: false; offset: AppState.rightModMargin[3]; modW: AppState.rightModW[3]
        OptBtn { text: "\uf028 +5%"; onClicked: AppState.sh("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf027 -5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf026 " + AppState.tr("sys_mute_btn", "Mute"); onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop9; modIndex: 9; isLeft: false; offset: AppState.rightModMargin[4]; modW: AppState.rightModW[4]
        OptBtn { text: "\uf028 +5%"; onClicked: AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SOURCE@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf027 -5%"; onClicked: AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf131 " + AppState.tr("sys_mute_btn", "Mute"); onClicked: AppState.sh("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf1de " + AppState.tr("sys_mixer", "Mixer"); onClicked: AppState.sh("pavucontrol") }
    }

    DropdownPopup {
        id: pop10; modIndex: 10; isLeft: false; offset: AppState.rightModMargin[5]; modW: AppState.rightModW[5]
        OptBtn { text: "\uf1f8 " + AppState.tr("notif_clear", "Clear"); onClicked: AppState.sh("makoctl dismiss -a; pkill mako; setsid -f mako >/dev/null 2>&1; sleep 0.25; makoctl mode -a qs-hide >/dev/null 2>&1; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
        OptBtn { text: "\uf0e2 " + AppState.tr("notif_restore", "Restore"); onClicked: AppState.sh("makoctl restore; printf 'refresh_fast' > /tmp/qs_bridge_cmd") }
    }

    DropdownPopup {
        id: pop11; modIndex: 11; isLeft: false; offset: AppState.rightModMargin[6]; modW: AppState.rightModW[6]
        Rectangle {
            width: parent.width; height: 32; radius: 7; color: "#10ffffff"
            Column {
                anchors.centerIn: parent; spacing: 0
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "CPU " + AppState.cpuPct + "%"
                    color: AppState.cpuPct >= 80 ? "#ff5c7a" : AppState.accent
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "RAM " + AppState.ramPct + "%"
                    color: AppState.ramPct >= 85 ? "#ff5c7a" : "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                }
            }
        }
        OptBtn {
            text: "\uf06c " + AppState.tr("power_eco", "Eco")
            active: AppState.powerProfile === "power-saver"
            onClicked: AppState.setPowerProfile("power-saver", AppState.tr("power_eco_desc", "Eco (Power saver)"))
        }
        OptBtn {
            text: "\uf24e " + AppState.tr("power_balanced", "Balance")
            active: AppState.powerProfile === "balanced"
            onClicked: AppState.setPowerProfile("balanced", AppState.tr("power_balanced", "Balance"))
        }
        OptBtn {
            text: "\uf0e7 " + AppState.tr("power_perf", "Perf")
            active: AppState.powerProfile === "performance"
            onClicked: AppState.setPowerProfile("performance", AppState.tr("power_perf_desc", "Perf (Performance)"))
        }
        OptBtn {
            visible: AppState.hasBattery
            px: 10
            active: AppState.showSysLoad
            text: AppState.showSysLoad ? ("\uf240 " + AppState.tr("meter_bat_short", "АКБ")) : "\uf2db CPU/RAM"
            onClicked: AppState.toggleMeterMode()
        }
    }

    // Попап 12: Календарь
    DropdownPopup {
        id: pop12; modIndex: 12; isLeft: false; offset: AppState.rightModMargin[7]; modW: AppState.rightModW[7]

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

    readonly property var popups: [pop0, pop1, pop2, pop3, pop4, pop5, pop6, pop7, pop8, pop9, pop10, pop11, pop12]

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
        onWidthChanged: if (width > 0) AppState.barScreenW = width
        Component.onCompleted: if (width > 0) AppState.barScreenW = width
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

            // Кнопка быстрого вызова sonara-settings рядом с переворотом бара
            Rectangle {
                id: barSettingsBtn
                width: 22
                height: 22
                radius: 6
                x: AppState.drawerSide === "right" ? (parent.width - width - 4) : 4
                anchors.verticalCenter: parent.verticalCenter
                color: barSetMa.containsMouse ? AppState.accent : "#0dffffff"
                border.width: 1
                border.color: barSetMa.containsMouse ? AppState.accent : "#18ffffff"
                Behavior on color { ColorAnimation { duration: 140 } }

                Text {
                    anchors.centerIn: parent
                    text: "\uf013"
                    color: barSetMa.containsMouse ? "#0f0f14" : AppState.dim
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    id: barSetMa
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: AppState.openSettings("visual")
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
                    idx: 0; w: AppState.leftBarW[0]
                    handleClick: AppState.wsMode === "grid"
                    Loader { sourceComponent: wsHeaderComp }
                }
                BarZone { idx: 1; visible: AppState.leftBarW[1] > 0; w: AppState.leftBarW[1]; Text { text: AppState.kbText; color: AppState.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone { idx: 2; w: AppState.leftBarW[2]; Text { text: AppState.langText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone {
                    idx: 3
                    w: AppState.leftBarW[3]
                    Text {
                        width: Math.min(implicitWidth, Math.max(20, AppState.leftBarW[3] - 12))
                        text: AppState.wallText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: AppState.barCompact ? 11 : 13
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
                visible: width > 36
                text: AppState.activeWin
                color: AppState.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 13
                elide: Text.ElideRight
            }

            // Центральная кнопка управления питанием (строго по оси pop4)
            BarZone {
                id: centerPowerZone
                idx: 4
                w: AppState.centerBarW
                x: Math.round((parent.width - width) / 2)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    width: 44
                    height: 22
                    radius: 8
                    color: (pop4.barHovered || pop4.open) ? AppState.accent : "#14ffffff"
                    border.width: 1
                    border.color: AppState.accentDim
                    Behavior on color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf011"
                        color: (pop4.barHovered || pop4.open) ? "#0f0f14" : AppState.accent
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
                    idx: 5; w: AppState.rightBarW[0]
                    Text {
                        width: Math.min(implicitWidth, Math.max(20, AppState.rightBarW[0] - 8))
                        text: AppState.wifiText
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
                BarZone { idx: 6; w: AppState.rightBarW[1]; Text { text: AppState.btText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone { idx: 7; visible: AppState.rightBarW[2] > 0; w: AppState.rightBarW[2]; Text { text: AppState.briText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone { idx: 8; w: AppState.rightBarW[3]; Text { text: AppState.volText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone { idx: 9; w: AppState.rightBarW[4]; Text { text: AppState.micText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone { idx: 10; w: AppState.rightBarW[5]; Text { text: AppState.notifText; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
                BarZone {
                    idx: 11; w: AppState.rightBarW[6]
                    Item {
                        width: Math.max(20, AppState.rightBarW[6] - 6)
                        height: AppState.barH

                        Text {
                            visible: !AppState.showSysLoad
                            anchors.centerIn: parent
                            text: AppState.batText
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true
                        }

                        Column {
                            visible: AppState.showSysLoad
                            anchors.centerIn: parent
                            spacing: -1
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "CPU " + AppState.cpuPct + "%"
                                color: AppState.cpuPct >= 80 ? "#ff5c7a" : AppState.accent
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "RAM " + AppState.ramPct + "%"
                                color: AppState.ramPct >= 85 ? "#ff5c7a" : "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                            }
                        }
                    }
                }
                BarZone { idx: 12; w: AppState.rightBarW[7]; Text { text: AppState.barCompact ? AppState.timeStr.split("|").map(function(s){ return s.trim().slice(0, 5) }).join(" | ") : AppState.timeStr; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.barCompact ? 11 : 13; font.bold: true } }
            }
        }
    }
}
