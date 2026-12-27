import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.core

PanelWindow {
    id: transWin

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    exclusionMode: ExclusionMode.Ignore
    // Background -> строго выше CanvasWallpaper и строго ниже GlassFrame / NeonFrame / окон
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "qs-ws-transition"
    color: "transparent"
    mask: Region {}

    property bool active: false
    property bool _remounting: false
    property var cells: []
    property bool hasAnyRects: false
    property int transitionSeed: 1

    property real camX: 0
    property real camY: 0
    property real startCamX: 0
    property real startCamY: 0
    property real targetCamX: 0
    property real targetCamY: 0
    property real layerAlpha: 0
    property int animDuration: 460

    property int _origFromId: 1
    property int _lastToId: 0
    property int _curDx: 0
    property int _curDy: 0
    property double _animStartMs: 0

    readonly property real monW: (transWin.width >= 300)
        ? transWin.width
        : ((transWin.screen && transWin.screen.width >= 300) ? transWin.screen.width : 1920)
    readonly property real monH: (transWin.height >= 300)
        ? transWin.height
        : ((transWin.screen && transWin.screen.height >= 300) ? transWin.screen.height : 1080)

    // Поверхность всегда прогрета (0 мс лага на старте, при stage.visible=false не грузит GPU)
    visible: !AppState.inFullscreen && !_remounting

    Timer {
        id: remountTimer
        interval: 60
        onTriggered: transWin._remounting = false
    }

    // Если включается/меняется канвас-обои, переподнимаемся выше него в слое Background
    Connections {
        target: AppState
        function onActiveCanvasPathChanged() {
            if (AppState.activeCanvasPath !== "" && !transWin.active) {
                transWin._remounting = true
                remountTimer.restart()
            }
        }
    }

    readonly property bool isCyber: AppState.profileName === "cyber-hud"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isMaterial: AppState.profileName === "chroma-stack"
    readonly property bool isQuad: !isCyber && !isFlux && !isMaterial

    readonly property var revGrid: ({
        1: [0, 0], 2: [-1, 0], 3: [1, 0],
        4: [0, 1], 5: [-1, 1], 6: [1, 1],
        7: [0, -1], 8: [-1, -1], 9: [1, -1]
    })
    readonly property var gridByCoord: ({
        "0,0": 1, "-1,0": 2, "1,0": 3,
        "0,1": 4, "-1,1": 5, "1,1": 6,
        "0,-1": 7, "-1,-1": 8, "1,-1": 9
    })

    function wrapCoord(v) {
        if (v < -1) return v + 3
        if (v > 1) return v - 3
        return v
    }

    function gridIdAt(gx, gy) {
        return gridByCoord[wrapCoord(gx) + "," + wrapCoord(gy)] || 1
    }

    function rectsFor(wsId) {
        const all = AppState.allWinRects
        if (!all) return []
        const list = all[String(wsId)]
        return Array.isArray(list) ? list : []
    }

    // Синхронный генератор неонового узора (чистые GPU-прямоугольники, видны с 0-го кадра)
    function buildCyberDecor(seedVal, W, H, isFocused, isTransit) {
        if (W < 48 || H < 48) return []
        let s = (seedVal || 12345) >>> 0
        function rnd() {
            s = (s + 0x6D2B79F5) >>> 0
            let t = Math.imul(s ^ (s >>> 15), 1 | s)
            t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296.0
        }

        const gain = isTransit ? 0.55 : (isFocused ? 1.0 : 0.78)
        const out = []
        function pushRect(x, y, w, h, rot, fa, ba, bw, rad) {
            out.push({
                x: x, y: y, w: Math.max(1, w), h: Math.max(1, h),
                rot: rot || 0,
                fa: Math.min(1, (fa || 0) * gain),
                ba: Math.min(1, (ba || 0) * gain),
                bw: bw || 0,
                rad: rad || 0
            })
        }
        function pushSeg(x1, y1, x2, y2, thick, a) {
            const dx = x2 - x1
            const dy = y2 - y1
            const len = Math.sqrt(dx * dx + dy * dy)
            if (len < 2) return
            const ang = Math.atan2(dy, dx) * 180.0 / Math.PI
            const mx = (x1 + x2) * 0.5
            const my = (y1 + y2) * 0.5
            pushRect(mx - len * 0.5, my - thick * 0.5, len, thick, ang, a, 0, 0, thick * 0.5)
        }

        const style = Math.floor(rnd() * 4)

        if (style === 0) {
            // 0: Колонки неоновых полос данных
            const cols = W > 900 ? 3 : 2
            const pad = 28
            const colW = (W - pad * (cols + 1)) / cols
            const maxRows = 14
            const stepY = Math.max(22, (H - 56) / maxRows)
            for (let c = 0; c < cols; c++) {
                const x0 = pad + c * (colW + pad)
                for (let r = 0; r < maxRows; r++) {
                    if (rnd() < 0.24) continue
                    const y = 28 + r * stepY
                    const segs = 1 + Math.floor(rnd() * 2)
                    let sx = x0
                    for (let k = 0; k < segs; k++) {
                        const avail = (x0 + colW) - sx
                        if (avail < 26) break
                        const segW = Math.min(avail, 28 + rnd() * colW * 0.62)
                        const hot = rnd() > 0.72
                        pushRect(sx, y, segW, hot ? 4 : 3, 0, hot ? 0.42 : 0.16, 0, 0, 2)
                        sx += segW + 12 + rnd() * 18
                    }
                }
            }
        } else if (style === 1) {
            // 1: Печатная плата (PCB дорожки под 90°/45° + контактные точки)
            const traces = 7 + Math.floor(rnd() * 5)
            for (let i = 0; i < traces; i++) {
                let px = 28 + rnd() * (W - 56)
                let py = 28 + rnd() * (H - 56)
                const hot = rnd() > 0.55
                const aLine = hot ? 0.40 : 0.20
                const aDot = hot ? 0.65 : 0.34
                const thick = hot ? 2.0 : 1.3
                const dSize = hot ? 6 : 4
                pushRect(px - dSize * 0.5, py - dSize * 0.5, dSize, dSize, 0, aDot, 0, 0, 99)
                const segs = 2 + Math.floor(rnd() * 3)
                for (let k = 0; k < segs; k++) {
                    const dir = Math.floor(rnd() * 8)
                    const len = 40 + rnd() * Math.min(W, H) * 0.25
                    const dx = (dir === 0 || dir === 1 || dir === 7) ? 1 : ((dir === 3 || dir === 4 || dir === 5) ? -1 : 0)
                    const dy = (dir === 1 || dir === 2 || dir === 3) ? 1 : ((dir === 5 || dir === 6 || dir === 7) ? -1 : 0)
                    const norm = (dx !== 0 && dy !== 0) ? 0.707 : 1.0
                    const nx = Math.max(18, Math.min(W - 18, px + dx * len * norm))
                    const ny = Math.max(18, Math.min(H - 18, py + dy * len * norm))
                    pushSeg(px, py, nx, ny, thick, aLine)
                    px = nx; py = ny
                }
                pushRect(px - dSize * 0.5, py - dSize * 0.5, dSize, dSize, 0, aDot, 0, 0, 99)
            }
        } else if (style === 2) {
            // 2: Геометрический узел (оси + вложенные повёрнутые контуры + отводы)
            const cx = W * (0.32 + rnd() * 0.36)
            const cy = H * (0.32 + rnd() * 0.36)
            const baseR = Math.min(W, H) * (0.14 + rnd() * 0.12)
            pushRect(18, cy - 0.5, W - 36, 1, 0, 0.16, 0, 0, 0)
            pushRect(cx - 0.5, 18, 1, H - 36, 0, 0.16, 0, 0, 0)

            const rot0 = rnd() * 45
            for (let ring = 0; ring < 3; ring++) {
                const sz = baseR * (1.1 + ring * 0.78)
                const isCircle = (ring === 2 && rnd() > 0.45)
                pushRect(
                    cx - sz * 0.5, cy - sz * 0.5, sz, sz,
                    isCircle ? 0 : (rot0 + ring * 22.5),
                    ring === 0 ? 0.05 : 0,
                    ring === 1 ? 0.44 : 0.22,
                    ring === 1 ? 1.8 : 1.2,
                    isCircle ? sz * 0.5 : 8
                )
            }
            const rays = 6
            for (let r = 0; r < rays; r++) {
                const ang = (rot0 * Math.PI / 180) + (r / rays) * Math.PI * 2
                const r1 = baseR * 1.45
                const r2 = r1 + 45 + rnd() * 90
                pushSeg(cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1,
                        cx + Math.cos(ang) * r2, cy + Math.sin(ang) * r2, 1.5, 0.30)
            }
        } else {
            // 3: Диагональные неоновые росчерки + акцентные блоки
            const slope = rnd() > 0.5 ? 1 : -1
            const count = 8 + Math.floor(rnd() * 6)
            for (let i = 0; i < count; i++) {
                const x0 = 24 + rnd() * (W - 48)
                const y0 = 24 + rnd() * (H - 48)
                const len = 70 + rnd() * Math.min(W, H) * 0.38
                const hot = rnd() > 0.58
                const x1 = Math.max(16, Math.min(W - 16, x0 + len * 0.707 * slope))
                const y1 = Math.max(16, Math.min(H - 16, y0 + len * 0.707))
                pushSeg(x0, y0, x1, y1, hot ? 2.0 : 1.2, hot ? 0.44 : 0.20)
                if (hot) pushRect(x0 - 3, y0 - 3, 6, 6, 0, 0.65, 0, 0, 99)
            }
            for (let b = 0; b < 3; b++) {
                const bw = 54 + rnd() * Math.min(180, W * 0.25)
                const bh = 30 + rnd() * Math.min(110, H * 0.20)
                const bx = 24 + rnd() * Math.max(10, W - bw - 48)
                const by = 24 + rnd() * Math.max(10, H - bh - 48)
                pushRect(bx, by, bw, bh, 0, 0.08, 0.30, 1.2, 4)
            }
        }

        // Внутренние L-уголки на всех 4 углах карточки
        const m = 10
        const L = Math.min(22, Math.min(W, H) * 0.14)
        const ba = 0.62
        pushRect(m, m, L, 1.6, 0, ba, 0, 0, 0)
        pushRect(m, m, 1.6, L, 0, ba, 0, 0, 0)
        pushRect(W - m - L, m, L, 1.6, 0, ba, 0, 0, 0)
        pushRect(W - m - 1.6, m, 1.6, L, 0, ba, 0, 0, 0)
        pushRect(m, H - m - 1.6, L, 1.6, 0, ba, 0, 0, 0)
        pushRect(m, H - m - L, 1.6, L, 0, ba, 0, 0, 0)
        pushRect(W - m - L, H - m - 1.6, L, 1.6, 0, ba, 0, 0, 0)
        pushRect(W - m - 1.6, H - m - L, 1.6, L, 0, ba, 0, 0, 0)

        return out
    }

    function buildGridCells(fromId, toId, dx, dy) {
        const list = []
        const fPos = revGrid[fromId] || [0, 0]
        list.push({ col: 0, row: 0, transit: false, rects: rectsFor(fromId) })
        list.push({ col: dx, row: -dy, transit: false, rects: rectsFor(toId) })

        if (dx !== 0 && dy !== 0) {
            const sideH = gridIdAt(fPos[0] + dx, fPos[1])
            const sideV = gridIdAt(fPos[0], fPos[1] + dy)
            list.push({ col: dx, row: 0, transit: true, rects: rectsFor(sideH) })
            list.push({ col: 0, row: -dy, transit: true, rects: rectsFor(sideV) })
        }
        return list
    }

    function buildStripCells(fromId, toId, dx) {
        const list = []
        const dir = dx >= 0 ? 1 : -1
        const span = Math.max(1, Math.min(2, Math.abs(dx)))
        list.push({ col: 0, row: 0, transit: false, rects: rectsFor(fromId) })
        if (span === 2) {
            const midId = Math.max(1, Math.min(9, Math.round((fromId + toId) / 2)))
            list.push({ col: dir, row: 0, transit: true, rects: rectsFor(midId) })
        }
        list.push({ col: dir * span, row: 0, transit: false, rects: rectsFor(toId) })
        return list
    }

    function countRects(cellList) {
        let total = 0
        for (let i = 0; i < cellList.length; i++) {
            total += (cellList[i].rects ? cellList[i].rects.length : 0)
        }
        return total
    }

    function startTransition(fromId, toId, dx, dy) {
        if (AppState.inFullscreen || AppState.powerProfile === "power-saver") return
        if (dx === 0 && dy === 0) return

        const W = transWin.monW
        const H = transWin.monH
        const now = Date.now()

        const canFoldDiagonal = AppState.wsMode === "grid"
            && (now - _animStartMs) < 300
            && (_lastToId === fromId)
            && ((_curDx !== 0 && _curDy === 0 && dx === 0 && dy !== 0)
                || (_curDy !== 0 && _curDx === 0 && dy === 0 && dx !== 0))

        let useFrom = fromId
        let useDx = dx
        let useDy = dy

        if (canFoldDiagonal) {
            useFrom = _origFromId
            useDx = _curDx + dx
            useDy = _curDy + dy
            const wasActive = active
            flightAnim.stop()
            if (wasActive) {
                startCamX = camX
                startCamY = camY
            } else {
                startCamX = 0
                startCamY = 0
                camX = 0
                camY = 0
                transitionSeed = Math.floor(Math.random() * 2147483000) + 1
            }
        } else {
            flightAnim.stop()
            startCamX = 0
            startCamY = 0
            camX = 0
            camY = 0
            _origFromId = fromId
            _animStartMs = now
            transitionSeed = Math.floor(Math.random() * 2147483000) + 1
        }

        _curDx = useDx
        _curDy = useDy
        _lastToId = toId

        const built = (AppState.wsMode === "grid")
            ? buildGridCells(useFrom, toId, useDx, useDy)
            : buildStripCells(useFrom, toId, useDx)

        hasAnyRects = countRects(built) > 0
        if (!hasAnyRects) {
            AppState.wsTransitioning = false
            active = false
            cells = []
            return
        }
        cells = built

        const spanX = (AppState.wsMode === "grid") ? useDx : Math.max(-2, Math.min(2, useDx))
        const spanY = (AppState.wsMode === "grid") ? useDy : 0
        targetCamX = -spanX * W
        targetCamY = spanY * H

        const isDiag = (spanX !== 0 && spanY !== 0)
        animDuration = isDiag ? 490 : (Math.abs(spanX) > 1 ? 490 : 460)

        AppState.wsTransitioning = true
        layerAlpha = 1.0
        active = true
        flightAnim.restart()
    }

    Connections {
        target: AppState
        function onWsTransition(fromId, toId, dx, dy) {
            transWin.startTransition(fromId, toId, dx, dy)
        }
    }

    ParallelAnimation {
        id: flightAnim

        // 1. Плавный разгон (под растворяющимся окном) и плавная посадка (под проявляющимся окном)
        NumberAnimation {
            target: transWin
            property: "camX"
            from: transWin.startCamX
            to: transWin.targetCamX
            duration: transWin.animDuration
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: transWin
            property: "camY"
            from: transWin.startCamY
            to: transWin.targetCamY
            duration: transWin.animDuration
            easing.type: Easing.InOutQuad
        }

        // 2. Обратная склейка углов GlassFrame синхронно с проявлением нового окна
        SequentialAnimation {
            PauseAnimation { duration: Math.max(200, transWin.animDuration + 30) }
            ScriptAction { script: AppState.wsTransitioning = false }
        }

        // 3. Мягкое исчезновение слоя карточек после того как реальное окно уже проявилось
        SequentialAnimation {
            PauseAnimation { duration: transWin.animDuration + 270 }
            NumberAnimation {
                target: transWin
                property: "layerAlpha"
                from: 1.0
                to: 0.0
                duration: 110
                easing.type: Easing.OutQuad
            }
        }

        onFinished: {
            AppState.wsTransitioning = false
            transWin.active = false
            transWin.cells = []
            transWin.camX = 0
            transWin.camY = 0
            transWin.startCamX = 0
            transWin.startCamY = 0
            transWin._curDx = 0
            transWin._curDy = 0
            transWin._lastToId = 0
        }
    }

    Item {
        id: stage
        anchors.fill: parent
        visible: transWin.active
        opacity: transWin.layerAlpha

        Item {
            id: world
            x: transWin.camX
            y: transWin.camY
            width: transWin.monW
            height: transWin.monH

            Repeater {
                model: transWin.cells
                delegate: Item {
                    id: cellItem
                    required property int index
                    required property var modelData
                    readonly property int cellIdx: index
                    readonly property bool isTransit: !!modelData.transit
                    x: (modelData.col || 0) * transWin.monW
                    y: (modelData.row || 0) * transWin.monH
                    width: transWin.monW
                    height: transWin.monH
                    opacity: isTransit ? 0.62 : 1.0

                    Repeater {
                        model: cellItem.modelData.rects || []
                        delegate: Rectangle {
                            id: proxyCard
                            required property int index
                            required property var modelData
                            readonly property bool isFocused: !!modelData.focused
                            readonly property int cardSeed: ((transWin.transitionSeed + cellItem.cellIdx * 7919 + index * 104729) & 0x7fffffff)
                            x: modelData.x || 0
                            y: modelData.y || 0
                            width: Math.max(12, modelData.w || 0)
                            height: Math.max(12, modelData.h || 0)
                            radius: transWin.isMaterial ? 18 : (transWin.isFlux ? 26 : 12)
                            clip: true

                            readonly property var cyberDecor: transWin.isCyber
                                ? transWin.buildCyberDecor(cardSeed, width, height, isFocused, cellItem.isTransit)
                                : []

                            color: {
                                if (transWin.isCyber) {
                                    return cellItem.isTransit ? "#6604060c" : "#de04060c"
                                }
                                if (transWin.isMaterial) {
                                    const m = cellItem.isTransit ? 0.08 : 0.16
                                    return Qt.rgba(
                                        Math.min(1.0, AppState.themeBg.r * (1.0 - m) + AppState.accent.r * m),
                                        Math.min(1.0, AppState.themeBg.g * (1.0 - m) + AppState.accent.g * m),
                                        Math.min(1.0, AppState.themeBg.b * (1.0 - m) + AppState.accent.b * m),
                                        1.0
                                    )
                                }
                                if (transWin.isFlux) {
                                    return cellItem.isTransit ? "#9e080a12" : "#eb080a12"
                                }
                                const baseA = Math.max(0.18, AppState.glassAlpha + 0.02)
                                return AppState.glassTint(cellItem.isTransit ? (baseA * 0.70) : baseA)
                            }

                            border.width: (transWin.isCyber || transWin.isFlux) ? (isFocused ? 2.0 : 1.4) : (transWin.isMaterial ? 0 : 1.2)
                            border.color: {
                                if (transWin.isCyber) {
                                    return (!cellItem.isTransit && isFocused) ? AppState.accent : AppState.accentDim
                                }
                                if (transWin.isMaterial) {
                                    return isFocused
                                        ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 1.0)
                                        : Qt.rgba(AppState.themeBg.r * 0.7 + 0.3, AppState.themeBg.g * 0.7 + 0.3, AppState.themeBg.b * 0.7 + 0.3, 1.0)
                                }
                                if (transWin.isFlux) {
                                    return (!cellItem.isTransit && isFocused)
                                        ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.88)
                                        : Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.46)
                                }
                                return isFocused ? "#68ffffff" : "#44ffffff"
                            }

                            // Синхронный неоновый узор cyber-hud (без задержки Canvas)
                            Repeater {
                                model: proxyCard.cyberDecor
                                delegate: Rectangle {
                                    required property var modelData
                                    x: modelData.x
                                    y: modelData.y
                                    width: modelData.w
                                    height: modelData.h
                                    rotation: modelData.rot
                                    transformOrigin: Item.Center
                                    radius: modelData.rad
                                    color: modelData.fa > 0
                                        ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, modelData.fa)
                                        : "transparent"
                                    border.width: modelData.bw
                                    border.color: modelData.ba > 0
                                        ? Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, modelData.ba)
                                        : "transparent"
                                }
                            }
                            // Непрозрачное Material 3 Expressive оформление карточки перелёта
                            Item {
                                id: materialBentoDecor
                                visible: transWin.isMaterial
                                anchors.fill: parent

                                Rectangle {
                                    anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                    height: proxyCard.isFocused ? 10 : 6
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 1.0) }
                                        GradientStop { position: 1.0; color: Qt.rgba(Math.min(1, AppState.accent.b * 0.8 + 0.2), Math.min(1, AppState.accent.r * 0.8 + 0.2), Math.min(1, AppState.accent.g * 0.9 + 0.1), 1.0) }
                                    }
                                }

                                Rectangle {
                                    visible: parent.width > 220 && parent.height > 160
                                    x: 18; y: 24
                                    width: Math.min(parent.width * 0.34, 220)
                                    height: parent.height - 42
                                    radius: 14
                                    color: Qt.rgba(
                                        Math.min(1.0, AppState.themeBg.r * 0.85 + AppState.accent.r * 0.08),
                                        Math.min(1.0, AppState.themeBg.g * 0.85 + AppState.accent.g * 0.08),
                                        Math.min(1.0, AppState.themeBg.b * 0.85 + AppState.accent.b * 0.08),
                                        1.0
                                    )
                                }

                                Rectangle {
                                    visible: parent.width > 340 && parent.height > 160
                                    x: Math.min(parent.width * 0.34, 220) + 32; y: 24
                                    width: Math.max(20, parent.width - x - 18)
                                    height: Math.min(64, parent.height * 0.22)
                                    radius: 14
                                    color: Qt.rgba(
                                        Math.min(1.0, AppState.themeBg.r * 0.78 + AppState.accent.r * 0.18),
                                        Math.min(1.0, AppState.themeBg.g * 0.78 + AppState.accent.g * 0.18),
                                        Math.min(1.0, AppState.themeBg.b * 0.78 + AppState.accent.b * 0.18),
                                        1.0
                                    )
                                }
                            }

                            // Обсидианово-орбитальное оформление карточки перелёта (flux-dial)
                            Item {
                                id: fluxOrbitalDecor
                                visible: transWin.isFlux
                                anchors.fill: parent
                                readonly property real minDim: Math.min(width, height)
                                readonly property real rOuter: Math.max(44, minDim * 0.62)
                                readonly property real rMid: Math.max(28, minDim * 0.38)
                                readonly property real rCore: Math.max(12, Math.min(22, minDim * 0.08))
                                readonly property real angA: ((proxyCard.cardSeed % 360) * Math.PI) / 180.0
                                readonly property real angB: (((proxyCard.cardSeed * 7 + 135) % 360) * Math.PI) / 180.0
                                readonly property real gain: cellItem.isTransit ? 0.55 : (proxyCard.isFocused ? 1.0 : 0.72)

                                // Мягкий вертикальный акцентный рефлекс обсидианового ядра
                                Rectangle {
                                    anchors.fill: parent
                                    radius: proxyCard.radius
                                    gradient: Gradient {
                                        orientation: Gradient.Vertical
                                        GradientStop { position: 0.0;  color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.14 * fluxOrbitalDecor.gain) }
                                        GradientStop { position: 0.28; color: "#00000000" }
                                        GradientStop { position: 0.72; color: "#00000000" }
                                        GradientStop { position: 1.0;  color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.11 * fluxOrbitalDecor.gain) }
                                    }
                                }

                                // Внутренняя орбитальная рамка по периметру
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    radius: Math.max(4, proxyCard.radius - 6)
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.24 * fluxOrbitalDecor.gain)
                                }

                                // Горизонтальный орбитальный луч через центр (в стиле KeyHud / AxisHubs)
                                Rectangle {
                                    visible: parent.width > 120
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    height: 1.2
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0;  color: "transparent" }
                                        GradientStop { position: 0.28; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.28 * fluxOrbitalDecor.gain) }
                                        GradientStop { position: 0.50; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.55 * fluxOrbitalDecor.gain) }
                                        GradientStop { position: 0.72; color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.28 * fluxOrbitalDecor.gain) }
                                        GradientStop { position: 1.0;  color: "transparent" }
                                    }
                                }

                                // Внешняя концентрическая орбита
                                Rectangle {
                                    visible: fluxOrbitalDecor.minDim > 90
                                    anchors.centerIn: parent
                                    width: fluxOrbitalDecor.rOuter
                                    height: fluxOrbitalDecor.rOuter
                                    radius: width * 0.5
                                    color: "transparent"
                                    border.width: 1.2
                                    border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22 * fluxOrbitalDecor.gain)
                                }

                                // Средняя орбита с мягким ореолом
                                Rectangle {
                                    visible: fluxOrbitalDecor.minDim > 70
                                    anchors.centerIn: parent
                                    width: fluxOrbitalDecor.rMid
                                    height: fluxOrbitalDecor.rMid
                                    radius: width * 0.5
                                    color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.04 * fluxOrbitalDecor.gain)
                                    border.width: 1.5
                                    border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.42 * fluxOrbitalDecor.gain)
                                }

                                // Центральный обсидиановый узел-ядро
                                Rectangle {
                                    visible: fluxOrbitalDecor.minDim > 56
                                    anchors.centerIn: parent
                                    width: fluxOrbitalDecor.rCore * 2
                                    height: fluxOrbitalDecor.rCore * 2
                                    radius: width * 0.5
                                    color: "#f2080a12"
                                    border.width: 1.8
                                    border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.78 * fluxOrbitalDecor.gain)

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: Math.max(4, parent.width * 0.34)
                                        height: width
                                        radius: width * 0.5
                                        color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.92 * fluxOrbitalDecor.gain)
                                    }
                                }

                                // Спутник 1 на внешней орбите
                                Rectangle {
                                    visible: fluxOrbitalDecor.minDim > 90
                                    width: 8; height: 8; radius: 4
                                    x: parent.width * 0.5 + Math.cos(fluxOrbitalDecor.angA) * (fluxOrbitalDecor.rOuter * 0.5) - 4
                                    y: parent.height * 0.5 + Math.sin(fluxOrbitalDecor.angA) * (fluxOrbitalDecor.rOuter * 0.5) - 4
                                    color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.92 * fluxOrbitalDecor.gain)
                                }

                                // Спутник 2 на средней орбите
                                Rectangle {
                                    visible: fluxOrbitalDecor.minDim > 70
                                    width: 6; height: 6; radius: 3
                                    x: parent.width * 0.5 + Math.cos(fluxOrbitalDecor.angB) * (fluxOrbitalDecor.rMid * 0.5) - 3
                                    y: parent.height * 0.5 + Math.sin(fluxOrbitalDecor.angB) * (fluxOrbitalDecor.rMid * 0.5) - 3
                                    color: "#ffffff"
                                    opacity: 0.80 * fluxOrbitalDecor.gain
                                }
                            }

                            // Оптический блик жидкого стекла (quad-frame)
                            Rectangle {
                                visible: transWin.isQuad
                                anchors.fill: parent
                                radius: parent.radius
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0;  color: "#28ffffff" }
                                    GradientStop { position: 0.20; color: "#08ffffff" }
                                    GradientStop { position: 0.84; color: "#00ffffff" }
                                    GradientStop { position: 1.0;  color: "#16ffffff" }
                                }
                            }

                            // Акцентный рефлекс кромки (quad-frame)
                            Rectangle {
                                visible: transWin.isQuad
                                anchors.fill: parent
                                anchors.margins: 1.5
                                radius: Math.max(2, parent.radius - 1.5)
                                color: "transparent"
                                border.width: 2.0
                                border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, proxyCard.isFocused ? 0.26 : 0.15)
                            }
                        }
                    }
                }
            }
        }
    }
}
