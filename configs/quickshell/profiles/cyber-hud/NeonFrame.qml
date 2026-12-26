import Quickshell
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

PanelWindow {
    id: frameWin
    visible: !AppState.layoutSwitching
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    margins.bottom: AppState.barPos === "bottom" ? AppState.barH : 0
    margins.top: AppState.barPos === "top" ? AppState.barH : 0
    margins.right: AppState.drawerSide === "right" ? AppState.barH : 0
    margins.left: AppState.drawerSide === "left" ? AppState.barH : 0

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "qs-hud-glow"
    color: "transparent"

    mask: Region {}

    readonly property bool flipX: AppState.drawerSide === "left"
    readonly property bool flipY: AppState.barPos === "top"

    property real drawerOffset: AppState.drawerOpen ? AppState.drawerW : 0
    Behavior on drawerOffset {
        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
    }

    function makeLinearGrad(ctx, x0, y0, x1, y1, cols) {
        const g = ctx.createLinearGradient(x0, y0, x1, y1)
        const n = cols.length
        if (n === 1) {
            g.addColorStop(0, cols[0])
            g.addColorStop(1, cols[0])
            return g
        }
        for (let i = 0; i < n; i++) {
            g.addColorStop(i / (n - 1), cols[i])
        }
        return g
    }

    function lerpHex(arr, u, fallback) {
        if (!arr || arr.length === 0) return fallback
        const n = arr.length
        if (n === 1) return arr[0]
        const uu = Math.max(0, Math.min(1, u))
        const pos = uu * (n - 1)
        const i = Math.floor(pos)
        const j = Math.min(n - 1, i + 1)
        const f = pos - i
        const a = arr[i], b = arr[j]
        const r1 = parseInt(a.slice(1, 3), 16), g1 = parseInt(a.slice(3, 5), 16), b1 = parseInt(a.slice(5, 7), 16)
        const r2 = parseInt(b.slice(1, 3), 16), g2 = parseInt(b.slice(3, 5), 16), b2 = parseInt(b.slice(5, 7), 16)
        const r = Math.round(r1 + (r2 - r1) * f)
        const g = Math.round(g1 + (g2 - g1) * f)
        const bl = Math.round(b1 + (b2 - b1) * f)
        return "rgb(" + r + "," + g + "," + bl + ")"
    }

    Item {
        id: activeArea
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: frameWin.flipX ? frameWin.drawerOffset : 0
        width: parent.width - frameWin.drawerOffset

        // 1. Периметральный неоновый глоу (6 слоёв)
        Item {
            anchors.fill: parent
            opacity: AppState.glowActive ? 0.85 : 0.0
            visible: AppState.glowMapped || opacity > 0
            Behavior on opacity { NumberAnimation { duration: 180 } }

            Repeater {
                model: 6
                Rectangle {
                    required property int index
                    anchors.fill: parent
                    anchors.margins: index * 3.0
                    radius: Math.max(2, AppState.arcW - index * 2.0)
                    color: "transparent"
                    border.width: 4.0
                    border.color: AppState.accent
                    opacity: (1.0 - index / 6.0) * 0.42
                }
            }
        }

        // 2. Линия со стороны бара + жидкий контур попапов (минимальная высота буфера)
        Canvas {
            id: barLineCanvas
            x: 0
            y: frameWin.flipY ? 0 : (parent.height - height)
            width: parent.width

            property color bgCol: AppState.bg
            property color accCol: AppState.accent
            property bool ambiOn: AppState.ambiActive
            property var ambiBar: frameWin.flipY ? AppState.ambiTop : AppState.ambiBottom
            property var mappedArr: AppState.modMapped
            property var heightsArr: AppState.modHeights
            property string curBarPos: AppState.barPos
            property string curDrawerSide: AppState.drawerSide
            property real curDrawerOffset: frameWin.drawerOffset

            readonly property real maxOpenH: {
                let m = 0
                const hs = heightsArr || []
                for (let i = 0; i < hs.length; i++) {
                    if ((hs[i] || 0) > m) m = hs[i]
                }
                return m
            }

            height: maxOpenH > 0.5 ? Math.ceil(maxOpenH + 16) : AppState.bd

            onBgColChanged: requestPaint()
            onAccColChanged: requestPaint()
            onAmbiOnChanged: requestPaint()
            onAmbiBarChanged: requestPaint()
            onMappedArrChanged: requestPaint()
            onHeightsArrChanged: requestPaint()
            onCurBarPosChanged: requestPaint()
            onCurDrawerSideChanged: requestPaint()
            onCurDrawerOffsetChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width
                const ch = height
                const bd = AppState.bd
                const hb = bd / 2.0
                const rTarget = 12.0
                const startX = AppState.arcW
                const endX = w - AppState.arcW
                if (endX <= startX || ch <= 0) return

                const linePaint = (ambiOn && ambiBar && ambiBar.length > 0)
                    ? frameWin.makeLinearGrad(ctx, startX, 0, Math.max(startX + 1, endX), 0, ambiBar)
                    : accCol.toString()

                const screenW = frameWin.width + AppState.barH
                const activeScreenLeft = (curDrawerSide === "left")
                    ? (AppState.barH + curDrawerOffset)
                    : 0

                const heights = heightsArr || []
                const mods = []
                for (let i = 0; i < 4; i++) {
                    const sx1 = AppState.leftModX[i]
                    mods.push({
                        x1: sx1 - activeScreenLeft,
                        x2: sx1 + AppState.leftModW[i] - activeScreenLeft,
                        h: Math.max(0, heights[i] || 0)
                    })
                }
                const csx1 = Math.round((screenW - AppState.centerModW) / 2)
                mods.push({
                    x1: csx1 - activeScreenLeft,
                    x2: csx1 + AppState.centerModW - activeScreenLeft,
                    h: Math.max(0, heights[4] || 0)
                })
                for (let j = 0; j < 8; j++) {
                    const rsx2 = screenW - AppState.rightModMargin[j]
                    const rsx1 = rsx2 - AppState.rightModW[j]
                    mods.push({
                        x1: rsx1 - activeScreenLeft,
                        x2: rsx2 - activeScreenLeft,
                        h: Math.max(0, heights[j + 5] || 0)
                    })
                }

                // Слияние интервалов (sweep-line): гарантирует монотонность без изломов при наложении
                const activeMods = []
                const ptsX = [startX, endX]
                for (let i = 0; i < mods.length; i++) {
                    const m = mods[i]
                    if (m.h <= 1.0) continue
                    if (m.x2 <= startX || m.x1 >= endX) continue
                    const sx1 = Math.max(startX, m.x1)
                    const sx2 = Math.min(endX, m.x2)
                    if (sx2 <= sx1) continue
                    activeMods.push({ x1: sx1, x2: sx2, h: m.h })
                    ptsX.push(sx1)
                    ptsX.push(sx2)
                }
                const anyOpen = activeMods.length > 0
                const segs = []
                if (anyOpen) {
                    ptsX.sort((a, b) => a - b)
                    const uniqX = [ptsX[0]]
                    for (let i = 1; i < ptsX.length; i++) {
                        if (ptsX[i] - uniqX[uniqX.length - 1] > 0.25) uniqX.push(ptsX[i])
                    }
                    for (let i = 0; i < uniqX.length - 1; i++) {
                        const x1 = uniqX[i]
                        const x2 = uniqX[i + 1]
                        const mid = (x1 + x2) * 0.5
                        let maxH = 0
                        for (let j = 0; j < activeMods.length; j++) {
                            const am = activeMods[j]
                            if (mid >= am.x1 && mid <= am.x2 && am.h > maxH) maxH = am.h
                        }
                        const yVal = maxH > 0 ? Math.min(ch - hb, ch - maxH + hb) : (ch - hb)
                        if (segs.length > 0 && Math.abs(segs[segs.length - 1].h - maxH) < 0.1) {
                            segs[segs.length - 1].x2 = x2
                        } else {
                            segs.push({ x1: x1, x2: x2, h: maxH, y: yVal })
                        }
                    }
                }

                ctx.save()
                if (frameWin.flipY) {
                    ctx.translate(0, ch)
                    ctx.scale(1, -1)
                }

                if (!anyOpen) {
                    ctx.fillStyle = linePaint
                    ctx.fillRect(startX, ch - bd, endX - startX, bd)
                    ctx.restore()
                    return
                }

                function segAvail(idx) {
                    const s = segs[idx]
                    const len = s.x2 - s.x1
                    return (idx > 0 && idx < segs.length - 1) ? (len / 2.0) : len
                }

                function traceContour() {
                    ctx.lineTo(startX, segs[0].y)
                    for (let k = 0; k < segs.length - 1; k++) {
                        const L = segs[k]
                        const R = segs[k + 1]
                        const x = L.x2
                        const yL = L.y
                        const yR = R.y
                        const delta = Math.abs(yR - yL)
                        const availL = segAvail(k)
                        const availR = segAvail(k + 1)

                        if (L.h > 0 && R.h > 0 && delta < 6.0) {
                            const t = delta / 6.0
                            const minH = Math.min(L.h, R.h)
                            const dip = 6.0 * (1.0 - t) * Math.min(1.0, minH / 24.0)
                            const yMid = (yL + yR) / 2.0 + dip
                            const hw = Math.min(availL, availR, 11.0 * (1.0 - t) + 3.0 * t)
                            const cpx = hw * 0.5
                            const midCpx = hw * 0.5 * (1.0 - t)

                            ctx.lineTo(x - hw, yL)
                            ctx.bezierCurveTo(
                                x - cpx, yL,
                                x - midCpx, yMid + (yL - yMid) * 0.5 * t,
                                x, yMid
                            )
                            ctx.bezierCurveTo(
                                x + midCpx, yMid + (yR - yMid) * 0.5 * t,
                                x + cpx, yR,
                                x + hw, yR
                            )
                        } else if (delta > 0.01) {
                            const rMaxV = delta / 2.0
                            const r1 = Math.min(rTarget, availL, rMaxV)
                            const r2 = Math.min(rTarget, availR, rMaxV)
                            const dir = yR > yL ? 1.0 : -1.0

                            ctx.lineTo(x - r1, yL)
                            ctx.arcTo(x, yL, x, yL + dir * r1, r1)
                            ctx.lineTo(x, yR - dir * r2)
                            ctx.arcTo(x, yR, x + r2, yR, r2)
                        }
                    }
                    ctx.lineTo(endX, segs[segs.length - 1].y)
                }

                ctx.beginPath()
                ctx.moveTo(startX, ch)
                traceContour()
                ctx.lineTo(endX, ch)
                ctx.closePath()
                ctx.fillStyle = bgCol.toString()
                ctx.fill()

                ctx.beginPath()
                ctx.moveTo(startX, segs[0].y)
                traceContour()
                ctx.strokeStyle = linePaint
                ctx.lineWidth = bd
                ctx.lineCap = "butt"
                ctx.lineJoin = "round"
                ctx.stroke()

                ctx.restore()
            }
        }

        // 3. Единая упругая Г-образная аудиоволна на двух СВОБОДНЫХ гранях
        Canvas {
            id: waveFrameCanvas
            anchors.fill: parent

            readonly property real maxAmp: 24.0
            readonly property int spanBars: 0
            readonly property real peakPower: 1.45
            readonly property real cornerFlex: 1.1
            readonly property real cornerRipple: 0.9
            readonly property real edgeFadePx: 55.0
            readonly property real step: 5.0
            readonly property bool reverseFlow: false

            property color bgCol: AppState.bg
            property color accCol: AppState.accent
            property bool ambiOn: AppState.ambiActive
            property var ambiV: frameWin.flipX ? AppState.ambiRight : AppState.ambiLeft
            property var ambiH: frameWin.flipY ? AppState.ambiBottom : AppState.ambiTop
            property var bars: AppState.cavaBars
            property bool fx: frameWin.flipX
            property bool fy: frameWin.flipY

            readonly property real baseRc: AppState.arcW - AppState.bd / 2.0
            property real targetRx: baseRc
            property real targetRy: baseRc
            property real smoothRx: targetRx
            property real smoothRy: targetRy

            Behavior on smoothRx { NumberAnimation { duration: 40; easing.type: Easing.OutCubic } }
            Behavior on smoothRy { NumberAnimation { duration: 40; easing.type: Easing.OutCubic } }

            onBgColChanged: requestPaint()
            onAccColChanged: requestPaint()
            onAmbiOnChanged: requestPaint()
            onAmbiVChanged: requestPaint()
            onAmbiHChanged: requestPaint()
            onFxChanged: requestPaint()
            onFyChanged: requestPaint()
            onBarsChanged: { updateCornerTargets(); requestPaint() }
            onSmoothRxChanged: requestPaint()
            onSmoothRyChanged: requestPaint()
            onWidthChanged: { updateCornerTargets(); requestPaint() }
            onHeightChanged: { updateCornerTargets(); requestPaint() }
            onVisibleChanged: if (visible) { updateCornerTargets(); requestPaint() }
            onAvailableChanged: if (available) { updateCornerTargets(); requestPaint() }
            Component.onCompleted: { updateCornerTargets(); requestPaint() }

            function sampleSpectrum(su) {
                const total = bars ? bars.length : 0
                if (total === 0) return 0
                const n = spanBars > 0 ? Math.min(total, spanBars) : total
                if (n < 2) return 0
                const s = Math.max(0, Math.min(1, reverseFlow ? (1.0 - su) : su))

                const pos = s * (n - 1)
                const i = Math.floor(pos)
                const j = Math.min(n - 1, i + 1)
                const t = pos - i

                const y0 = Math.min(100, bars[Math.max(0, i - 1)] || 0)
                const y1 = Math.min(100, bars[i] || 0)
                const y2 = Math.min(100, bars[j] || 0)
                const y3 = Math.min(100, bars[Math.min(n - 1, j + 1)] || 0)

                const d0 = y1 - y0
                const d1 = y2 - y1
                const d2 = y3 - y2
                const m1 = (d0 * d1 > 0) ? (2.0 * d0 * d1 / (d0 + d1)) : 0.0
                const m2 = (d1 * d2 > 0) ? (2.0 * d1 * d2 / (d1 + d2)) : 0.0

                const t2 = t * t
                const t3 = t2 * t
                const raw = (2 * t3 - 3 * t2 + 1) * y1
                          + (t3 - 2 * t2 + t) * m1
                          + (-2 * t3 + 3 * t2) * y2
                          + (t3 - t2) * m2

                const norm = Math.max(0, Math.min(1, raw / 100.0))
                return Math.pow(norm, peakPower) * maxAmp
            }

            function fadeAt(distFromEnd, spanLen) {
                const fade = Math.min(edgeFadePx, spanLen * 0.4)
                if (fade <= 0 || distFromEnd >= fade) return 1.0
                if (distFromEnd <= 0) return 0.0
                return 0.5 * (1.0 - Math.cos(Math.PI * distFromEnd / fade))
            }

            function ampVert(Y, H) {
                if (H <= 0) return 0
                const yy = Math.max(0, Math.min(H, Y))
                const su = 0.5 * (1.0 - yy / H)
                return sampleSpectrum(su) * fadeAt(H - yy, H)
            }

            function ampHoriz(X, W) {
                if (W <= 0) return 0
                const xx = Math.max(0, Math.min(W, X))
                const su = 0.5 + 0.5 * (xx / W)
                return sampleSpectrum(su) * fadeAt(W - xx, W)
            }

            function updateCornerTargets() {
                const r = AppState.arcW
                const rc = baseRc
                if (width <= r * 2 || height <= r * 2) {
                    targetRx = rc
                    targetRy = rc
                    return
                }
                const eV = (sampleSpectrum(0.46) + sampleSpectrum(0.485)) * 0.5
                const eH = (sampleSpectrum(0.515) + sampleSpectrum(0.54)) * 0.5
                const eC = sampleSpectrum(0.5)

                targetRy = rc + (eV * 0.65 + eC * 0.35) * cornerFlex
                targetRx = rc + (eH * 0.65 + eC * 0.35) * cornerFlex
            }

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width
                const h = height
                const r = AppState.arcW
                const bd = AppState.bd
                const hb = bd / 2.0
                const rc = baseRc
                if (w <= r * 2 || h <= r * 2) return

                const H = h - r - hb
                const W = w - r - hb

                const Rx = Math.max(rc, smoothRx)
                const Ry = Math.max(rc, smoothRy)

                let X1 = 0, Y2 = 0
                let Y1 = Math.min(H - 1, Ry)
                let X2 = Math.min(W - 1, Rx)
                for (let iter = 0; iter < 3; iter++) {
                    X1 = ampVert(Y1, H)
                    Y2 = ampHoriz(X2, W)
                    Y1 = Math.min(H - 1, Y2 + Ry)
                    X2 = Math.min(W - 1, X1 + Rx)
                }
                X1 = ampVert(Y1, H)
                Y2 = ampHoriz(X2, W)

                const eps = 2.0
                const dXup = (ampVert(Math.max(0, Y1 - eps), H) - ampVert(Math.min(H, Y1 + eps), H)) / (2.0 * eps)
                const dYright = (ampHoriz(Math.min(W, X2 + eps), W) - ampHoriz(Math.max(0, X2 - eps), W)) / (2.0 * eps)
                const s1 = Math.max(-0.55, Math.min(0.75, dXup))
                const s2 = Math.max(-0.75, Math.min(0.55, dYright))

                const kappa = 0.55228475
                const h1 = kappa * Math.max(1, Y1 - Y2)
                const h2 = kappa * Math.max(1, X2 - X1)

                let c1x = X1 + s1 * h1
                const c1y = Y1 - h1
                if (c1x < 0) c1x = 0

                const c2x = X2 - h2
                let c2y = Y2 - s2 * h2
                if (c2y < 0) c2y = 0

                const vertSpan = Math.max(1, H - Y1)
                const horizSpan = Math.max(1, W - X2)
                const nV = Math.max(2, Math.ceil(vertSpan / step))
                const nH = Math.max(2, Math.ceil(horizSpan / step))
                const nA = 14

                const pts = []

                for (let i = 0; i <= nV; i++) {
                    const Y = H - (i / nV) * vertSpan
                    const X = ampVert(Y, H)
                    pts.push({ x: hb + X, y: hb + Y })
                }

                const su1 = 0.5 * (1.0 - Y1 / H)
                const su2 = 0.5 + 0.5 * (X2 / W)
                const maxRip = 0.35 * Math.min(Rx, Ry)

                for (let k = 1; k < nA; k++) {
                    const t = k / nA
                    const ut = 1.0 - t
                    const bx = ut * ut * ut * X1 + 3 * ut * ut * t * c1x + 3 * ut * t * t * c2x + t * t * t * X2
                    const by = ut * ut * ut * Y1 + 3 * ut * ut * t * c1y + 3 * ut * t * t * c2y + t * t * t * Y2

                    const tx = 3 * ut * ut * (c1x - X1) + 6 * ut * t * (c2x - c1x) + 3 * t * t * (X2 - c2x)
                    const ty = 3 * ut * ut * (c1y - Y1) + 6 * ut * t * (c2y - c1y) + 3 * t * t * (Y2 - c2y)
                    const tLen = Math.sqrt(tx * tx + ty * ty) || 1.0
                    const nx = -ty / tLen
                    const ny = tx / tLen

                    const aHere = sampleSpectrum(su1 + t * (su2 - su1))
                    const aLin = ut * X1 + t * Y2
                    const sWin = Math.sin(Math.PI * t)
                    const rip = Math.max(-maxRip, Math.min(maxRip, (aHere - aLin) * cornerRipple * sWin * sWin))

                    const px = Math.max(0, bx + nx * rip)
                    const py = Math.max(0, by + ny * rip)
                    pts.push({ x: hb + px, y: hb + py })
                }

                for (let i = 0; i <= nH; i++) {
                    const X = X2 + (i / nH) * horizSpan
                    const Y = ampHoriz(X, W)
                    pts.push({ x: hb + X, y: hb + Y })
                }

                ctx.save()
                ctx.translate(fx ? w : 0, fy ? h : 0)
                ctx.scale(fx ? -1 : 1, fy ? -1 : 1)

                ctx.beginPath()
                ctx.moveTo(0, h - r)
                for (let i = 0; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y)
                ctx.lineTo(w - r, 0)
                ctx.lineTo(0, 0)
                ctx.closePath()
                ctx.fillStyle = bgCol.toString()
                ctx.fill()

                ctx.lineWidth = bd
                ctx.lineJoin = "round"

                if (!ambiOn || !ambiV || !ambiH || ambiV.length === 0 || ambiH.length === 0) {
                    ctx.beginPath()
                    ctx.moveTo(pts[0].x, pts[0].y)
                    for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y)
                    ctx.strokeStyle = accCol.toString()
                    ctx.lineCap = "butt"
                    ctx.stroke()
                    ctx.restore()
                    return
                }

                const arcStart = nV
                const arcEnd = nV + nA

                ctx.beginPath()
                ctx.moveTo(pts[0].x, pts[0].y)
                for (let i = 1; i <= arcStart; i++) ctx.lineTo(pts[i].x, pts[i].y)
                ctx.strokeStyle = fy
                    ? frameWin.makeLinearGrad(ctx, 0, h - r, 0, hb, ambiV)
                    : frameWin.makeLinearGrad(ctx, 0, hb, 0, h - r, ambiV)
                ctx.lineCap = "butt"
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(pts[arcEnd].x, pts[arcEnd].y)
                for (let i = arcEnd + 1; i < pts.length; i++) ctx.lineTo(pts[i].x, pts[i].y)
                ctx.strokeStyle = fx
                    ? frameWin.makeLinearGrad(ctx, w - r, 0, hb, 0, ambiH)
                    : frameWin.makeLinearGrad(ctx, hb, 0, w - r, 0, ambiH)
                ctx.lineCap = "butt"
                ctx.stroke()

                const p1 = pts[arcStart]
                const p2 = pts[arcEnd]
                const uV = fy ? (1.0 - Y1 / Math.max(1, H)) : (Y1 / Math.max(1, H))
                const uH = fx ? (1.0 - X2 / Math.max(1, W)) : (X2 / Math.max(1, W))
                const cornerCol = fx ? ambiH[ambiH.length - 1] : ambiH[0]

                const gArc = ctx.createLinearGradient(p1.x, p1.y, p2.x, p2.y)
                gArc.addColorStop(0.0, frameWin.lerpHex(ambiV, uV, accCol.toString()))
                gArc.addColorStop(0.5, cornerCol)
                gArc.addColorStop(1.0, frameWin.lerpHex(ambiH, uH, accCol.toString()))

                ctx.beginPath()
                ctx.moveTo(p1.x, p1.y)
                for (let i = arcStart + 1; i <= arcEnd; i++) ctx.lineTo(pts[i].x, pts[i].y)
                ctx.strokeStyle = gArc
                ctx.lineCap = "round"
                ctx.stroke()

                ctx.restore()
            }
        }

        // 4. Вертикальная линия со стороны шторки
        Canvas {
            id: drawerLineCanvas
            x: frameWin.flipX ? 0 : (parent.width - AppState.bd)
            y: AppState.arcW
            width: AppState.bd
            height: Math.max(0, parent.height - AppState.arcW * 2)

            property color accCol: AppState.accent
            property bool ambiOn: AppState.ambiActive
            property var ambiSide: frameWin.flipX ? AppState.ambiLeft : AppState.ambiRight

            onAccColChanged: requestPaint()
            onAmbiOnChanged: requestPaint()
            onAmbiSideChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                if (height <= 0) return
                ctx.fillStyle = (ambiOn && ambiSide && ambiSide.length > 0)
                    ? frameWin.makeLinearGrad(ctx, 0, 0, 0, height, ambiSide)
                    : accCol.toString()
                ctx.fillRect(0, 0, width, height)
            }
        }

        // 5. Четыре скруглённых угла 90°
        component CornerArc: Canvas {
            width: AppState.arcW
            height: AppState.arcW
            property real cx: 0
            property real cy: 0
            property bool drawStroke: true
            property color bgCol: AppState.bg
            property color accCol: AppState.accent

            onBgColChanged: requestPaint()
            onAccColChanged: requestPaint()
            onDrawStrokeChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const rOut = AppState.arcW
                const rIn = AppState.arcW - AppState.bd

                ctx.fillStyle = bgCol.toString()
                ctx.fillRect(0, 0, width, height)

                ctx.globalCompositeOperation = "destination-out"
                ctx.beginPath()
                ctx.arc(cx, cy, rOut, 0, Math.PI * 2)
                ctx.fill()

                if (drawStroke) {
                    ctx.globalCompositeOperation = "source-over"
                    ctx.fillStyle = accCol.toString()
                    ctx.beginPath()
                    ctx.arc(cx, cy, rOut, 0, Math.PI * 2)
                    ctx.fill()

                    ctx.globalCompositeOperation = "destination-out"
                    ctx.beginPath()
                    ctx.arc(cx, cy, rIn, 0, Math.PI * 2)
                    ctx.fill()
                }
            }
        }

        CornerArc {
            x: 0; y: 0; cx: AppState.arcW; cy: AppState.arcW
            drawStroke: !(!frameWin.flipX && !frameWin.flipY)
            accCol: AppState.ambiActive ? AppState.ambiTop[0] : AppState.accent
        }
        CornerArc {
            x: 0; y: parent.height - AppState.arcW; cx: AppState.arcW; cy: 0
            drawStroke: !(!frameWin.flipX && frameWin.flipY)
            accCol: AppState.ambiActive ? AppState.ambiBottom[0] : AppState.accent
        }
        CornerArc {
            x: parent.width - AppState.arcW; y: 0; cx: 0; cy: AppState.arcW
            drawStroke: !(frameWin.flipX && !frameWin.flipY)
            accCol: AppState.ambiActive ? AppState.ambiTop[AppState.ambiTop.length - 1] : AppState.accent
        }
        CornerArc {
            x: parent.width - AppState.arcW; y: parent.height - AppState.arcW; cx: 0; cy: 0
            drawStroke: !(frameWin.flipX && frameWin.flipY)
            accCol: AppState.ambiActive ? AppState.ambiBottom[AppState.ambiBottom.length - 1] : AppState.accent
        }
    }
}
