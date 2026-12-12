import Quickshell
import Quickshell.Wayland
import QtQuick
import "."

Scope {
    id: root

    function cssRgba(c, alphaOverride) {
        const r = Math.round(c.r * 255)
        const g = Math.round(c.g * 255)
        const b = Math.round(c.b * 255)
        const a = (alphaOverride !== undefined) ? alphaOverride : c.a
        return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(4) + ")"
    }

    // 1. Единый монолитный слой рамы и углов (0 стыков, 100% однородный цвет)
    PanelWindow {
        id: frameWin
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "qs-quad-frame"
        color: "transparent"
        mask: Region {}

        // Плавная анимация склейки каждого из 4 углов (растворяется при открытии хаба)
        property real gTL: (AppState.cornerGlueEnabled && AppState.glueTL && !AppState.hubTLOpen) ? 1.0 : 0.0
        property real gTR: (AppState.cornerGlueEnabled && AppState.glueTR && !AppState.hubTROpen) ? 1.0 : 0.0
        property real gBL: (AppState.cornerGlueEnabled && AppState.glueBL && !AppState.hubBLOpen) ? 1.0 : 0.0
        property real gBR: (AppState.cornerGlueEnabled && AppState.glueBR && !AppState.hubBROpen) ? 1.0 : 0.0

        Behavior on gTL { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on gTR { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on gBL { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on gBR { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        Canvas {
            id: glassCanvas
            anchors.fill: parent

            property color baseCol: AppState.glassTint(AppState.glassAlpha)
            property color accCol: AppState.accent
            property real aTL: frameWin.gTL
            property real aTR: frameWin.gTR
            property real aBL: frameWin.gBL
            property real aBR: frameWin.gBR

            onBaseColChanged: requestPaint()
            onAccColChanged: requestPaint()
            onATLChanged: requestPaint()
            onATRChanged: requestPaint()
            onABLChanged: requestPaint()
            onABRChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            function roundedRectPath(ctx, x, y, w, h, rTL, rTR, rBR, rBL) {
                const maxR = Math.min(w, h) / 2
                rTL = Math.max(0, Math.min(rTL, maxR))
                rTR = Math.max(0, Math.min(rTR, maxR))
                rBR = Math.max(0, Math.min(rBR, maxR))
                rBL = Math.max(0, Math.min(rBL, maxR))

                ctx.beginPath()
                ctx.moveTo(x + rTL, y)
                ctx.lineTo(x + w - rTR, y)
                if (rTR > 0.1) ctx.arcTo(x + w, y, x + w, y + rTR, rTR)
                else ctx.lineTo(x + w, y)
                ctx.lineTo(x + w, y + h - rBR)
                if (rBR > 0.1) ctx.arcTo(x + w, y + h, x + w - rBR, y + h, rBR)
                else ctx.lineTo(x + w, y + h)
                ctx.lineTo(x + rBL, y + h)
                if (rBL > 0.1) ctx.arcTo(x, y + h, x, y + h - rBL, rBL)
                else ctx.lineTo(x, y + h)
                ctx.lineTo(x, y + rTL)
                if (rTL > 0.1) ctx.arcTo(x, y, x + rTL, y, rTL)
                else ctx.lineTo(x, y)
                ctx.closePath()
            }

            function cutUngluedCorner(ctx, cx, cy, sx, sy, r) {
                if (r <= 0.2) return
                ctx.beginPath()
                ctx.moveTo(cx + sx, cy + sy)
                ctx.lineTo(cx - sx * r, cy + sy)
                ctx.lineTo(cx - sx * r, cy)
                ctx.arcTo(cx, cy, cx, cy - sy * r, r)
                ctx.lineTo(cx + sx, cy - sy * r)
                ctx.closePath()
                ctx.fill()
            }

            function cornerPhase(a, R, rG, wr) {
                if (a <= 0.5) return { rC: R * (1.0 - a * 2.0), rGlue: 0.0, rWin: 0.0 }
                const t = (a - 0.5) * 2.0
                return { rC: 0.0, rGlue: rG * t, rWin: wr * t }
            }

            onPaint: {
                const ctx = getContext("2d")
                const W = width
                const H = height
                if (W < 240 || H < 240) return

                ctx.reset()
                ctx.clearRect(0, 0, W, H)

                const F = AppState.frameT       // 26
                const C = AppState.cornerSize   // 60
                const G = C - F                 // 34
                const R = AppState.cornerR      // 14
                const rF = AppState.filletR     // 12
                const rG = AppState.glueR       // 14
                const wr = 12                   // rounding в hyprland.lua

                const pTL = cornerPhase(aTL, R, rG, wr)
                const pTR = cornerPhase(aTR, R, rG, wr)
                const pBL = cornerPhase(aBL, R, rG, wr)
                const pBR = cornerPhase(aBR, R, rG, wr)

                function strokeInnerEdges() {
                    // Левый канал
                    ctx.beginPath()
                    if (pBL.rGlue > 0.2) {
                        ctx.moveTo(C, H - C - pBL.rGlue)
                        ctx.arcTo(C, H - C, C - pBL.rGlue, H - C, pBL.rGlue)
                    } else {
                        ctx.moveTo(C - pBL.rC, H - C)
                    }
                    ctx.lineTo(F + rF, H - C)
                    ctx.arcTo(F, H - C, F, H - C - rF, rF)
                    ctx.lineTo(F, C + rF)
                    ctx.arcTo(F, C, F + rF, C, rF)
                    if (pTL.rGlue > 0.2) {
                        ctx.lineTo(C - pTL.rGlue, C)
                        ctx.arcTo(C, C, C, C + pTL.rGlue, pTL.rGlue)
                    } else {
                        ctx.lineTo(C - pTL.rC, C)
                    }
                    ctx.stroke()

                    // Правый канал
                    ctx.beginPath()
                    if (pTR.rGlue > 0.2) {
                        ctx.moveTo(W - C, C + pTR.rGlue)
                        ctx.arcTo(W - C, C, W - C + pTR.rGlue, C, pTR.rGlue)
                    } else {
                        ctx.moveTo(W - C + pTR.rC, C)
                    }
                    ctx.lineTo(W - F - rF, C)
                    ctx.arcTo(W - F, C, W - F, C + rF, rF)
                    ctx.lineTo(W - F, H - C - rF)
                    ctx.arcTo(W - F, H - C, W - F - rF, H - C, rF)
                    if (pBR.rGlue > 0.2) {
                        ctx.lineTo(W - C + pBR.rGlue, H - C)
                        ctx.arcTo(W - C, H - C, W - C, H - C - pBR.rGlue, pBR.rGlue)
                    } else {
                        ctx.lineTo(W - C + pBR.rC, H - C)
                    }
                    ctx.stroke()

                    // Верхний канал
                    ctx.beginPath()
                    if (pTL.rGlue > 0.2) {
                        ctx.moveTo(C + pTL.rGlue, C)
                        ctx.arcTo(C, C, C, C - pTL.rGlue, pTL.rGlue)
                    } else {
                        ctx.moveTo(C, C - pTL.rC)
                    }
                    ctx.lineTo(C, F + rF)
                    ctx.arcTo(C, F, C + rF, F, rF)
                    ctx.lineTo(W - C - rF, F)
                    ctx.arcTo(W - C, F, W - C, F + rF, rF)
                    if (pTR.rGlue > 0.2) {
                        ctx.lineTo(W - C, C - pTR.rGlue)
                        ctx.arcTo(W - C, C, W - C - pTR.rGlue, C, pTR.rGlue)
                    } else {
                        ctx.lineTo(W - C, C - pTR.rC)
                    }
                    ctx.stroke()

                    // Нижний канал
                    ctx.beginPath()
                    if (pBR.rGlue > 0.2) {
                        ctx.moveTo(W - C - pBR.rGlue, H - C)
                        ctx.arcTo(W - C, H - C, W - C, H - C + pBR.rGlue, pBR.rGlue)
                    } else {
                        ctx.moveTo(W - C, H - C + pBR.rC)
                    }
                    ctx.lineTo(W - C, H - F - rF)
                    ctx.arcTo(W - C, H - F, W - C - rF, H - F, rF)
                    ctx.lineTo(C + rF, H - F)
                    ctx.arcTo(C, H - F, C, H - F - rF, rF)
                    if (pBL.rGlue > 0.2) {
                        ctx.lineTo(C, H - C + pBL.rGlue)
                        ctx.arcTo(C, H - C, C + pBL.rGlue, H - C, pBL.rGlue)
                    } else {
                        ctx.lineTo(C, H - C + pBL.rC)
                    }
                    ctx.stroke()

                    // Дуги несклеенных выпуклых углов
                    function strokeArc(cx, cy, sx, sy, r) {
                        if (r <= 0.2) return
                        ctx.beginPath()
                        ctx.moveTo(cx - sx * r, cy)
                        ctx.arcTo(cx, cy, cx, cy - sy * r, r)
                        ctx.stroke()
                    }
                    strokeArc(C,     C,      1,  1, pTL.rC)
                    strokeArc(W - C, C,     -1,  1, pTR.rC)
                    strokeArc(C,     H - C,  1, -1, pBL.rC)
                    strokeArc(W - C, H - C, -1, -1, pBR.rC)
                }

                // 1. Однородное тело стекла по всему периметру и углам
                ctx.fillStyle = root.cssRgba(baseCol)
                ctx.fillRect(0, 0, W, H)

                // 2. Однопроходный вырез окна + 4 каналов + склейка
                ctx.globalCompositeOperation = "destination-out"
                ctx.fillStyle = "#ffffff"

                roundedRectPath(ctx, C, C, W - 2 * C, H - 2 * C, pTL.rWin, pTR.rWin, pBR.rWin, pBL.rWin)
                ctx.fill()

                roundedRectPath(ctx, F, C, G, H - 2 * C, rF, pTL.rGlue, pBL.rGlue, rF)
                ctx.fill()
                roundedRectPath(ctx, W - C, C, G, H - 2 * C, pTR.rGlue, rF, rF, pBR.rGlue)
                ctx.fill()
                roundedRectPath(ctx, C, F, W - 2 * C, G, rF, rF, pTR.rGlue, pTL.rGlue)
                ctx.fill()
                roundedRectPath(ctx, C, H - C, W - 2 * C, G, pBL.rGlue, pBR.rGlue, rF, rF)
                ctx.fill()

                const padS = Math.max(rG, wr) + 1
                ctx.fillRect(C - 1, C + padS, 2, H - 2 * C - 2 * padS)
                ctx.fillRect(W - C - 1, C + padS, 2, H - 2 * C - 2 * padS)
                ctx.fillRect(C + padS, C - 1, W - 2 * C - 2 * padS, 2)
                ctx.fillRect(C + padS, H - C - 1, W - 2 * C - 2 * padS, 2)

                cutUngluedCorner(ctx, C,     C,      1,  1, pTL.rC)
                cutUngluedCorner(ctx, W - C, C,     -1,  1, pTR.rC)
                cutUngluedCorner(ctx, C,     H - C,  1, -1, pBL.rC)
                cutUngluedCorner(ctx, W - C, H - C, -1, -1, pBR.rC)

                // 3. Внутренние и внешние рефлексы (строго внутри стекла)
                ctx.globalCompositeOperation = "source-atop"
                ctx.lineJoin = "round"

                ctx.lineWidth = 10
                ctx.strokeStyle = "rgba(255, 255, 255, 0.12)"
                strokeInnerEdges()

                ctx.lineWidth = 4
                ctx.strokeStyle = root.cssRgba(accCol, 0.24)
                strokeInnerEdges()

                ctx.lineWidth = 6
                ctx.strokeStyle = "rgba(255, 255, 255, 0.14)"
                ctx.strokeRect(0, 0, W, H)

                // 4. Единая зеркальная фаска по всему контуру
                ctx.globalCompositeOperation = "source-over"
                ctx.lineWidth = 1.2
                ctx.strokeStyle = "rgba(255, 255, 255, 0.38)"
                strokeInnerEdges()
            }
        }

        // Верхняя грань: Левая половина — индикатор рабочих столов
        Item {
            id: topLeftZone
            x: AppState.cornerSize + 12
            y: 0
            width: Math.max(0, frameWin.width * 0.5 - AppState.cornerSize - 40)
            height: AppState.frameT
            opacity: (AppState.hubTLOpen && frameWin.width < 1440) ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: 150 } }

            Column {
                visible: AppState.wsMode === "grid"
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: 3
                    Row {
                        required property int index
                        property var rowArr: AppState.matrix[index]
                        spacing: 6
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                property int cellId: parent.rowArr[index]
                                property bool isAct: AppState.focusedId === cellId
                                width: 42
                                height: 4
                                radius: 99
                                color: isAct ? AppState.accent : "#38ffffff"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }
                }
            }

            Row {
                visible: AppState.wsMode === "strip"
                anchors.centerIn: parent
                spacing: 6
                Repeater {
                    model: 9
                    Rectangle {
                        required property int index
                        property bool isAct: AppState.focusedId === (index + 1)
                        width: isAct ? 32 : 16
                        height: 4
                        radius: 99
                        color: isAct ? AppState.accent : "#38ffffff"
                        Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                }
            }
        }

        // Верхняя грань: Правая половина — часы и дата
        Item {
            id: topRightZone
            x: frameWin.width * 0.5 + 28
            y: 0
            width: Math.max(0, frameWin.width * 0.5 - AppState.cornerSize - 40)
            height: AppState.frameT
            opacity: (AppState.hubTROpen && frameWin.width < 1440) ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: 150 } }

            Text {
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 16)
                text: AppState.timeStr
                color: "#e6ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                font.bold: true
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    // 2. Кликабельные стрелки переключения рабочих столов по центрам 4 граней
    component NavArrow: PanelWindow {
        id: arrowWin
        required property string glyph
        required property int dx
        required property int dy
        property bool horizontalBar: true

        implicitWidth: horizontalBar ? 48 : AppState.frameT
        implicitHeight: horizontalBar ? AppState.frameT : 48

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "qs-quad-arrow"
        color: "transparent"

        Rectangle {
            anchors.centerIn: parent
            width: arrowWin.horizontalBar ? 38 : 18
            height: arrowWin.horizontalBar ? 18 : 38
            radius: 6
            color: ma.containsMouse ? AppState.accent : "#14ffffff"
            border.width: 1
            border.color: ma.containsMouse ? AppState.accent : "#22ffffff"
            Behavior on color { ColorAnimation { duration: 140 } }

            Text {
                anchors.centerIn: parent
                text: arrowWin.glyph
                color: ma.containsMouse ? "#0f0f14" : "#d9ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                font.bold: true
            }

            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: AppState.navigateDirection(arrowWin.dx, arrowWin.dy)
            }
        }
    }

    NavArrow { visible: AppState.wsMode === "grid"; anchors.top: true;    horizontalBar: true;  glyph: "\uf077"; dx: 0;  dy: 1 }
    NavArrow { visible: AppState.wsMode === "grid"; anchors.bottom: true; horizontalBar: true;  glyph: "\uf078"; dx: 0;  dy: -1 }
    NavArrow {                                      anchors.left: true;   horizontalBar: false; glyph: "\uf053"; dx: -1; dy: 0 }
    NavArrow {                                      anchors.right: true;  horizontalBar: false; glyph: "\uf054"; dx: 1;  dy: 0 }
}
