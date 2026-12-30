import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Shapes
import "."
import qs.core

Scope {
    id: root

    // Компонент одного крыла батареи (по умолчанию правое; левое поворачивается на 180°)
    component BatteryWing: Item {
        id: wingRoot
        required property real valuePct
        required property color fillCol
        required property bool charging
        required property real glintPos
        required property real pulseAlpha

        readonly property real wingW: 70
        readonly property real wingH: 15
        readonly property real stubW: 3.4

        function fmt(v) {
            return v.toFixed(2)
        }

        function buildWingSvg(L, H, sw, sr, wh, rf) {
            const cy = H * 0.5
            const topY = cy - wh
            const botY = cy + wh
            return [
                "M 0 " + fmt(sr),
                "A " + fmt(sr) + " " + fmt(sr) + " 0 0 1 " + fmt(sr) + " 0",
                "L " + fmt(sw - sr) + " 0",
                "A " + fmt(sr) + " " + fmt(sr) + " 0 0 1 " + fmt(sw) + " " + fmt(sr),
                "L " + fmt(sw) + " " + fmt(topY - rf),
                "A " + fmt(rf) + " " + fmt(rf) + " 0 0 0 " + fmt(sw + rf) + " " + fmt(topY),
                "L " + fmt(L - wh) + " " + fmt(topY),
                "A " + fmt(wh) + " " + fmt(wh) + " 0 0 1 " + fmt(L - wh) + " " + fmt(botY),
                "L " + fmt(sw + rf) + " " + fmt(botY),
                "A " + fmt(rf) + " " + fmt(rf) + " 0 0 0 " + fmt(sw) + " " + fmt(botY + rf),
                "L " + fmt(sw) + " " + fmt(H - sr),
                "A " + fmt(sr) + " " + fmt(sr) + " 0 0 1 " + fmt(sw - sr) + " " + fmt(H),
                "L " + fmt(sr) + " " + fmt(H),
                "A " + fmt(sr) + " " + fmt(sr) + " 0 0 1 0 " + fmt(H - sr),
                "Z"
            ].join(" ")
        }

        readonly property string wingSvg: buildWingSvg(wingW, wingH, stubW, 1.6, 3.8, 1.6)
        readonly property real clipW: {
            if (valuePct <= 0.1) return 0
            if (valuePct <= 5.0) return stubW
            return stubW + Math.min(1.0, (valuePct - 5.0) / 95.0) * (wingW - stubW)
        }

        width: wingW
        height: wingH

        // Тёмная подложка полой трубки
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "#66070910"
                strokeColor: "transparent"
                strokeWidth: 0
                PathSvg { path: wingRoot.wingSvg }
            }
        }

        // Заливка + бегущий от центра к краю блик зарядки (обрезается строго по текущему % заряда)
        Item {
            x: 0
            y: 0
            width: wingRoot.clipW
            height: wingRoot.wingH
            clip: true
            opacity: wingRoot.pulseAlpha

            Shape {
                width: wingRoot.wingW
                height: wingRoot.wingH
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: wingRoot.fillCol
                    strokeColor: "transparent"
                    strokeWidth: 0
                    PathSvg { path: wingRoot.wingSvg }
                }
            }

            Shape {
                visible: wingRoot.charging
                width: wingRoot.wingW
                height: wingRoot.wingH
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: "transparent"
                    strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: (wingRoot.glintPos - 0.24) * wingRoot.wingW
                        y1: 0
                        x2: (wingRoot.glintPos + 0.24) * wingRoot.wingW
                        y2: 0
                        GradientStop { position: 0.0; color: "#00ffffff" }
                        GradientStop { position: 0.5; color: "#ccffffff" }
                        GradientStop { position: 1.0; color: "#00ffffff" }
                    }
                    PathSvg { path: wingRoot.wingSvg }
                }
            }
        }

        // Тонкий стеклянный контур поверх
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: "#52ffffff"
                strokeWidth: 1.0
                PathSvg { path: wingRoot.wingSvg }
            }
        }
    }

    // Плоские аудио-индикаторы: тонкая палка '|' + 4px полоса в стиле столов сверху (поворот 180° = микрофон)
    component AudioBracket: Item {
        id: brRoot
        required property real valuePct
        required property color fillCol

        readonly property int stickW: 2
        readonly property int barY: 2
        readonly property int barH: 4
        readonly property int trackW: Math.max(0, width - stickW - 8)
        readonly property bool isActive: valuePct > 0.1
        readonly property real fillW: {
            if (valuePct <= 3.0) return 0
            return Math.min(1.0, (valuePct - 3.0) / 97.0) * trackW
        }

        width: 160
        height: 15

        // Вертикальная палка '|' (загорается уже с 1%)
        Rectangle {
            x: 0
            y: 0
            width: brRoot.stickW
            height: brRoot.height
            radius: 1
            color: brRoot.isActive ? brRoot.fillCol : "#38ffffff"
            Behavior on color { ColorAnimation { duration: 150 } }
        }

        // Активная часть горизонтальной полосы
        Rectangle {
            visible: brRoot.fillW > 0.5
            x: brRoot.stickW
            y: brRoot.barY
            width: brRoot.fillW
            height: brRoot.barH
            topLeftRadius: 0
            bottomLeftRadius: 0
            topRightRadius: brRoot.fillW >= brRoot.trackW - 1 ? 2 : 0
            bottomRightRadius: brRoot.fillW >= brRoot.trackW - 1 ? 2 : 0
            color: brRoot.fillCol
            Behavior on color { ColorAnimation { duration: 150 } }
        }

        // Неактивный остаток полосы (без перекрытия альфы)
        Rectangle {
            visible: brRoot.trackW - brRoot.fillW > 0.5
            x: brRoot.stickW + brRoot.fillW
            y: brRoot.barY
            width: Math.max(0, brRoot.trackW - brRoot.fillW)
            height: brRoot.barH
            topLeftRadius: 0
            bottomLeftRadius: 0
            topRightRadius: 2
            bottomRightRadius: 2
            color: "#38ffffff"
        }
    }

    // 1. Единый GPU-монолит рамы, 4 углов (которые вытягиваются в хабы) и склейки
    PanelWindow {
        id: frameWin
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        readonly property bool hubVisualActive: AppState.anyHubOpen
            || AppState.hubTLW > AppState.cornerSize + 1 || AppState.hubTLH > AppState.cornerSize + 1
            || AppState.hubTRW > AppState.cornerSize + 1 || AppState.hubTRH > AppState.cornerSize + 1
            || AppState.hubBLW > AppState.cornerSize + 1 || AppState.hubBLH > AppState.cornerSize + 1
            || AppState.hubBRW > AppState.cornerSize + 1 || AppState.hubBRH > AppState.cornerSize + 1

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: hubVisualActive ? WlrLayer.Top : WlrLayer.Bottom
        WlrLayershell.namespace: "qs-quad-frame"
        color: "transparent"
        mask: Region {}

        function publishPerches() {
            if (AppState.profileName !== "quad-frame") return
            const W = frameWin.width
            const H = frameWin.height
            if (W < 300 || H < 200) {
                AppState.shellPerches = []
                return
            }

            const barH = AppState.frameT
            const seatY = H - barH
            const blW = AppState.hubBLOpen ? AppState.hubBLTargetW : AppState.cornerSize
            const brW = AppState.hubBROpen ? AppState.hubBRTargetW : AppState.cornerSize
            const halfW = W * 0.5
            const centerGap = (AppState.wsMode === "grid") ? 28 : 6

            const out = []
            function pushSeg(id, x0, x1) {
                const a = Math.round(x0)
                const b = Math.round(x1)
                if (b - a >= 56) {
                    out.push({ id: id, xStart: a, xEnd: b, y: Math.round(seatY), barH: barH, isGlass: true })
                }
            }

            const leftStart = blW + AppState.filletR + 4
            const leftEnd = halfW - centerGap
            const blZoneW = halfW - blW - 40
            if (blZoneW >= 210) {
                const audioCx = (blW + 12) + blZoneW * 0.5
                pushSeg("qf-bl-outer", leftStart, audioCx - 114)
                pushSeg("qf-bl-inner", audioCx + 114, leftEnd)
            } else {
                pushSeg("qf-bl-full", leftStart, leftEnd)
            }

            const rightStart = halfW + centerGap
            const rightEnd = W - brW - AppState.filletR - 4
            const brZoneW = halfW - brW - 40
            if (brZoneW >= 180) {
                const batCx = (halfW + 28) + brZoneW * 0.5
                pushSeg("qf-br-inner", rightStart, batCx - 98)
                pushSeg("qf-br-outer", batCx + 98, rightEnd)
            } else {
                pushSeg("qf-br-full", rightStart, rightEnd)
            }

            AppState.shellPerches = out
        }

        onWidthChanged: publishPerches()
        onHeightChanged: publishPerches()
        Component.onCompleted: Qt.callLater(publishPerches)

        Connections {
            target: AppState
            function onHubBLOpenChanged() { frameWin.publishPerches() }
            function onHubBROpenChanged() { frameWin.publishPerches() }
            function onWsModeChanged() { frameWin.publishPerches() }
            function onProfileNameChanged() { frameWin.publishPerches() }
        }

        // Склейка активируется только когда соответствующий угол полностью закрыт (60x60)
        property real gTL: (AppState.cornerGlueEnabled && AppState.glueTL && !AppState.hubTLOpen && !AppState.wsTransitioning) ? 1.0 : 0.0
        property real gTR: (AppState.cornerGlueEnabled && AppState.glueTR && !AppState.hubTROpen && !AppState.wsTransitioning) ? 1.0 : 0.0
        property real gBL: (AppState.cornerGlueEnabled && AppState.glueBL && !AppState.hubBLOpen && !AppState.wsTransitioning) ? 1.0 : 0.0
        property real gBR: (AppState.cornerGlueEnabled && AppState.glueBR && !AppState.hubBROpen && !AppState.wsTransitioning) ? 1.0 : 0.0

        Behavior on gTL { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on gTR { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on gBL { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on gBR { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        function cornerPhase(a, R, rG) {
            if (a <= 0.5) return { rC: R * (1.0 - a * 2.0), rGlue: 0.0 }
            const t = (a - 0.5) * 2.0
            return { rC: 0.0, rGlue: rG * t }
        }

        function n(v) {
            return v.toFixed(2)
        }

        // Динамический HSV-градиент батареи: 100% = акцент Matugen -> <=10% = алый красный
        function batteryColor(pct, accentCol) {
            const t = Math.max(0.0, Math.min(1.0, (pct - 10.0) / 90.0))
            const h1 = accentCol.hsvHue
            const s1 = accentCol.hsvSaturation
            const v1 = Math.max(0.68, accentCol.hsvValue)
            const s0 = 0.88
            const v0 = 0.96

            if (h1 < 0 || s1 < 0.05) {
                return Qt.hsva(0.0, s0 + (s1 - s0) * t, v0 + (v1 - v0) * t, 1.0)
            }
            const h0 = (h1 > 0.5) ? 1.0 : 0.0
            let h = h0 + (h1 - h0) * t
            if (h >= 1.0) h -= 1.0
            if (h < 0.0) h += 1.0
            return Qt.hsva(h, s0 + (s1 - s0) * t, v0 + (v1 - v0) * t, 1.0)
        }

        function buildPaths(W, H, wTL, hTL, wTR, hTR, wBL, hBL, wBR, hBR, aTL, aTR, aBL, aBR) {
            if (W < 240 || H < 240) return { fill: "", bevel: "" }

            const F = AppState.frameT
            const R = AppState.cornerR
            const rF = AppState.filletR
            const rG = AppState.glueR

            const C = AppState.cornerSize
            const pTL = cornerPhase(wTL <= C + 2 && hTL <= C + 2 ? aTL : 0, R, rG)
            const pTR = cornerPhase(wTR <= C + 2 && hTR <= C + 2 ? aTR : 0, R, rG)
            const pBL = cornerPhase(wBL <= C + 2 && hBL <= C + 2 ? aBL : 0, R, rG)
            const pBR = cornerPhase(wBR <= C + 2 && hBR <= C + 2 ? aBR : 0, R, rG)

            // Защитный кламп филлетов, чтобы дуги никогда не пересеклись при 2 открытых соседних хабах
            const lenTop = Math.max(0, (W - wTR) - wTL)
            const lenBot = Math.max(0, (W - wBR) - wBL)
            const lenLeft = Math.max(0, (H - hBL) - hTL)
            const lenRight = Math.max(0, (H - hBR) - hTR)

            const rTL_t = Math.min(rF, lenTop * 0.45, Math.max(0, hTL - F) * 0.45)
            const rTR_t = Math.min(rF, lenTop * 0.45, Math.max(0, hTR - F) * 0.45)
            const rTR_r = Math.min(rF, lenRight * 0.45, Math.max(0, wTR - F) * 0.45)
            const rBR_r = Math.min(rF, lenRight * 0.45, Math.max(0, wBR - F) * 0.45)
            const rBR_b = Math.min(rF, lenBot * 0.45, Math.max(0, hBR - F) * 0.45)
            const rBL_b = Math.min(rF, lenBot * 0.45, Math.max(0, hBL - F) * 0.45)
            const rBL_l = Math.min(rF, lenLeft * 0.45, Math.max(0, wBL - F) * 0.45)
            const rTL_l = Math.min(rF, lenLeft * 0.45, Math.max(0, wTL - F) * 0.45)

            const xTR = W - wTR, yTR = hTR
            const xBR = W - wBR, yBR = H - hBR
            const xBL = wBL,     yBL = H - hBL
            const xTL = wTL,     yTL = hTL

            const f = []
            const b = []
            function both(cmd) { f.push(cmd); b.push(cmd) }

            // Внешний прямоугольник экрана (для OddEvenFill)
            f.push("M 0 0 H " + n(W) + " V " + n(H) + " H 0 Z")

            // 1. Верхняя грань -> филлет TR
            both("M " + n(wTL + rTL_t) + " " + n(F))
            both("L " + n(xTR - rTR_t) + " " + n(F))
            if (rTR_t > 0.2) both("A " + n(rTR_t) + " " + n(rTR_t) + " 0 0 1 " + n(xTR) + " " + n(F + rTR_t))
            else both("L " + n(xTR) + " " + n(F))

            // 2. Внутренний угол TR
            if (pTR.rGlue > 0.2) {
                const g = pTR.rGlue
                both("L " + n(xTR) + " " + n(yTR - g))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTR - g) + " " + n(yTR))
                f.push("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTR) + " " + n(yTR + g))
                b.push("M " + n(xTR) + " " + n(yTR + g))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTR + g) + " " + n(yTR))
            } else if (pTR.rC > 0.2) {
                const r = pTR.rC
                both("L " + n(xTR) + " " + n(yTR - r))
                both("A " + n(r) + " " + n(r) + " 0 0 0 " + n(xTR + r) + " " + n(yTR))
            } else {
                both("L " + n(xTR) + " " + n(yTR))
            }

            // 3. Нижняя стенка TR -> правая грань -> филлет BR
            both("L " + n(W - F - rTR_r) + " " + n(yTR))
            if (rTR_r > 0.2) both("A " + n(rTR_r) + " " + n(rTR_r) + " 0 0 1 " + n(W - F) + " " + n(yTR + rTR_r))
            else both("L " + n(W - F) + " " + n(yTR))

            both("L " + n(W - F) + " " + n(yBR - rBR_r))
            if (rBR_r > 0.2) both("A " + n(rBR_r) + " " + n(rBR_r) + " 0 0 1 " + n(W - F - rBR_r) + " " + n(yBR))
            else both("L " + n(W - F) + " " + n(yBR))

            // 4. Внутренний угол BR
            if (pBR.rGlue > 0.2) {
                const g = pBR.rGlue
                both("L " + n(xBR + g) + " " + n(yBR))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBR) + " " + n(yBR - g))
                f.push("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBR - g) + " " + n(yBR))
                b.push("M " + n(xBR - g) + " " + n(yBR))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBR) + " " + n(yBR + g))
            } else if (pBR.rC > 0.2) {
                const r = pBR.rC
                both("L " + n(xBR + r) + " " + n(yBR))
                both("A " + n(r) + " " + n(r) + " 0 0 0 " + n(xBR) + " " + n(yBR + r))
            } else {
                both("L " + n(xBR) + " " + n(yBR))
            }

            // 5. Левая стенка BR -> нижняя грань -> филлет BL
            both("L " + n(xBR) + " " + n(H - F - rBR_b))
            if (rBR_b > 0.2) both("A " + n(rBR_b) + " " + n(rBR_b) + " 0 0 1 " + n(xBR - rBR_b) + " " + n(H - F))
            else both("L " + n(xBR) + " " + n(H - F))

            both("L " + n(xBL + rBL_b) + " " + n(H - F))
            if (rBL_b > 0.2) both("A " + n(rBL_b) + " " + n(rBL_b) + " 0 0 1 " + n(xBL) + " " + n(H - F - rBL_b))
            else both("L " + n(xBL) + " " + n(H - F))

            // 6. Внутренний угол BL
            if (pBL.rGlue > 0.2) {
                const g = pBL.rGlue
                both("L " + n(xBL) + " " + n(yBL + g))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBL + g) + " " + n(yBL))
                f.push("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBL) + " " + n(yBL - g))
                b.push("M " + n(xBL) + " " + n(yBL - g))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xBL - g) + " " + n(yBL))
            } else if (pBL.rC > 0.2) {
                const r = pBL.rC
                both("L " + n(xBL) + " " + n(yBL + r))
                both("A " + n(r) + " " + n(r) + " 0 0 0 " + n(xBL - r) + " " + n(yBL))
            } else {
                both("L " + n(xBL) + " " + n(yBL))
            }

            // 7. Верхняя стенка BL -> левая грань -> филлет TL
            both("L " + n(F + rBL_l) + " " + n(yBL))
            if (rBL_l > 0.2) both("A " + n(rBL_l) + " " + n(rBL_l) + " 0 0 1 " + n(F) + " " + n(yBL - rBL_l))
            else both("L " + n(F) + " " + n(yBL))

            both("L " + n(F) + " " + n(yTL + rTL_l))
            if (rTL_l > 0.2) both("A " + n(rTL_l) + " " + n(rTL_l) + " 0 0 1 " + n(F + rTL_l) + " " + n(yTL))
            else both("L " + n(F) + " " + n(yTL))

            // 8. Внутренний угол TL
            if (pTL.rGlue > 0.2) {
                const g = pTL.rGlue
                both("L " + n(xTL - g) + " " + n(yTL))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTL) + " " + n(yTL + g))
                f.push("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTL + g) + " " + n(yTL))
                b.push("M " + n(xTL + g) + " " + n(yTL))
                both("A " + n(g) + " " + n(g) + " 0 0 1 " + n(xTL) + " " + n(yTL - g))
            } else if (pTL.rC > 0.2) {
                const r = pTL.rC
                both("L " + n(xTL - r) + " " + n(yTL))
                both("A " + n(r) + " " + n(r) + " 0 0 0 " + n(xTL) + " " + n(yTL - r))
            } else {
                both("L " + n(xTL) + " " + n(yTL))
            }

            // 9. Правая стенка TL -> замыкаем обратно в верхнюю грань
            both("L " + n(xTL) + " " + n(F + rTL_t))
            if (rTL_t > 0.2) both("A " + n(rTL_t) + " " + n(rTL_t) + " 0 0 1 " + n(wTL + rTL_t) + " " + n(F))
            else both("L " + n(wTL) + " " + n(F))

            f.push("Z")
            return { fill: f.join(" "), bevel: b.join(" ") }
        }

        readonly property var geom: buildPaths(
            width, height,
            AppState.hubTLW, AppState.hubTLH,
            AppState.hubTRW, AppState.hubTRH,
            AppState.hubBLW, AppState.hubBLH,
            AppState.hubBRW, AppState.hubBRH,
            gTL, gTR, gBL, gBR
        )

        Shape {
            id: glassShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // 1. Однородное тело стекла по всему периметру + раскрытым хабам
            ShapePath {
                fillRule: ShapePath.OddEvenFill
                fillColor: AppState.glassTint(AppState.effectiveGlassAlpha)
                strokeColor: "transparent"
                strokeWidth: 0
                PathSvg { path: frameWin.geom.fill }
            }

            // 2. Мягкий акцентный рефлекс вдоль кромки стекла
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 0.22)
                strokeWidth: 2.2
                capStyle: ShapePath.FlatCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: frameWin.geom.bevel }
            }

            // 3. Чёткая зеркальная фаска по всему контуру (включая вытянутые хабы)
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.rgba(1, 1, 1, 0.38)
                strokeWidth: 1.2
                capStyle: ShapePath.FlatCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: frameWin.geom.bevel }
            }
        }

        // Лёгкий внешний блик по краю монитора
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: "#22ffffff"
        }

        // =====================================================================
        // ВЕРХНЯЯ ГРАНЬ: СТОЛЫ (СЛЕВА) И ЧАСЫ (СПРАВА)
        // =====================================================================
        Item {
            id: topLeftZone
            x: AppState.hubTLW + 12
            y: 0
            width: Math.max(0, frameWin.width * 0.5 - AppState.hubTLW - 40)
            height: AppState.frameT
            opacity: width >= 170 ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 130 } }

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

        Item {
            id: topRightZone
            x: frameWin.width * 0.5 + 28
            y: 0
            width: Math.max(0, frameWin.width * 0.5 - AppState.hubTRW - 40)
            height: AppState.frameT
            opacity: width >= 160 ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 130 } }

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

        // =====================================================================
        // НИЖНЯЯ ГРАНЬ: СЦЕПЛЕННЫЕ АУДИО-СКОБКИ (СЛЕВА) И БАТАРЕЯ (СПРАВА)
        // =====================================================================
        Item {
            id: bottomLeftZone
            x: AppState.hubBLW + 12
            y: frameWin.height - AppState.frameT
            width: Math.max(0, frameWin.width * 0.5 - AppState.hubBLW - 40)
            height: AppState.frameT
            opacity: width >= 210 ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 130 } }

            property real animVol: Math.max(0, Math.min(100, AppState.volPct))
            property real animMic: Math.max(0, Math.min(100, AppState.micPct))
            Behavior on animVol { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on animMic { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Row {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                spacing: 7

                // Иконка динамиков
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: AppState.volMuted ? "󰝟" : "󰕾"
                    color: AppState.volMuted ? "#88c5c6d0" : "#e6ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                // Пара сцепленных аудио-скобок в стиле BatteryWing
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 160
                    height: 15

                    AudioBracket {
                        anchors.fill: parent
                        valuePct: bottomLeftZone.animVol
                        fillCol: AppState.volMuted ? "#7a949bad" : (AppState.volPct > 100 ? "#ff6b4a" : AppState.accent)
                    }

                    AudioBracket {
                        anchors.fill: parent
                        rotation: 180
                        valuePct: bottomLeftZone.animMic
                        fillCol: AppState.micMuted ? "#7a949bad" : AppState.accent
                    }
                }

                // Иконка микрофона
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: AppState.micMuted ? "󰍭" : "󰍬"
                    color: AppState.micMuted ? "#88c5c6d0" : "#e6ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
            }
        }

        // Правый низ: симметричная батарея вокруг режима питания (на десктопах без АКБ: CPU | иконка | RAM)
        Item {
            id: bottomRightZone
            x: frameWin.width * 0.5 + 28
            y: frameWin.height - AppState.frameT
            width: Math.max(0, frameWin.width * 0.5 - AppState.hubBRW - 40)
            height: AppState.frameT
            opacity: width >= 180 ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 130 } }

            property real animBat: Math.max(0, Math.min(100, AppState.batPct))
            property real animCpu: Math.max(0, Math.min(100, AppState.cpuPct))
            property real animRam: Math.max(0, Math.min(100, AppState.ramPct))
            Behavior on animBat { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on animCpu { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on animRam { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            readonly property bool showBat: !AppState.showSysLoad
            readonly property color dynBatCol: frameWin.batteryColor(animBat, AppState.accent)
            readonly property bool lowCrit: showBat && !AppState.batCharging && AppState.batPct <= 15

            property real glintPos: -0.35
            NumberAnimation on glintPos {
                from: -0.35
                to: 1.35
                duration: 1650
                loops: Animation.Infinite
                running: bottomRightZone.showBat && AppState.batCharging && AppState.batPct > 0
                onRunningChanged: if (!running) bottomRightZone.glintPos = -0.35
            }

            property real critPulse: 1.0
            SequentialAnimation on critPulse {
                loops: Animation.Infinite
                running: bottomRightZone.lowCrit
                NumberAnimation { to: 0.52; duration: 650; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1.0; duration: 650; easing.type: Easing.InOutSine }
                onRunningChanged: if (!running) bottomRightZone.critPulse = 1.0
            }

            Row {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                spacing: 5

                // Левое крыло (зеркальное, растёт от центра влево)
                BatteryWing {
                    anchors.verticalCenter: parent.verticalCenter
                    rotation: 180
                    valuePct: bottomRightZone.showBat ? bottomRightZone.animBat : bottomRightZone.animCpu
                    fillCol: bottomRightZone.showBat
                        ? bottomRightZone.dynBatCol
                        : frameWin.batteryColor(100 - bottomRightZone.animCpu, AppState.accent)
                    charging: bottomRightZone.showBat && AppState.batCharging
                    glintPos: bottomRightZone.glintPos
                    pulseAlpha: bottomRightZone.showBat ? bottomRightZone.critPulse : 1.0
                }

                // Центральная иконка профиля питания (Эко / Баланс / Макс)
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 16

                    Text {
                        anchors.centerIn: parent
                        text: AppState.powerProfile === "power-saver"
                            ? "󰌪"
                            : (AppState.powerProfile === "performance" ? "󰓅" : "󰾅")
                        color: bottomRightZone.showBat ? bottomRightZone.dynBatCol : AppState.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 13
                        Behavior on color { ColorAnimation { duration: 180 } }
                    }
                }

                // Правое крыло (растёт от центра вправо)
                BatteryWing {
                    anchors.verticalCenter: parent.verticalCenter
                    valuePct: bottomRightZone.showBat ? bottomRightZone.animBat : bottomRightZone.animRam
                    fillCol: bottomRightZone.showBat
                        ? bottomRightZone.dynBatCol
                        : frameWin.batteryColor(100 - bottomRightZone.animRam, AppState.accent)
                    charging: bottomRightZone.showBat && AppState.batCharging
                    glintPos: bottomRightZone.glintPos
                    pulseAlpha: bottomRightZone.showBat ? bottomRightZone.critPulse : 1.0
                }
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
