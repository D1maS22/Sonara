pragma Singleton
import Quickshell
import QtQuick
import qs.core

Scope {
    id: mt

    property bool blOpen: false
    property bool blPinned: false
    property bool blSuppress: false
    property bool trOpen: false
    property bool trPinned: false
    property bool trSuppress: false

    Timer { id: blSupTimer; interval: 550; onTriggered: mt.blSuppress = false }
    Timer { id: trSupTimer; interval: 550; onTriggered: mt.trSuppress = false }

    // BL: 0 = Программы, 1 = Обои/Канвас/Темы, 2 = Столы + Медиа + CPU/RAM
    // TR: 0 = Система,   1 = События/Календарь, 2 = Nitra AI
    property int blTabIdx: 0
    property int trTabIdx: 0

    function setBLTab(idx) {
        blTabIdx = Math.max(0, Math.min(2, idx))
        if (blTabIdx === 1) {
            if (AppState.wallTab === "vid") AppState.refreshVideoWallpapers()
            else if (AppState.wallTab === "canvas") AppState.sendBridgeCmd("refresh_canvases")
            else if (AppState.wallTab === "themes") AppState.sendBridgeCmd("refresh_themes")
        }
    }

    function setTRTab(idx) {
        trTabIdx = Math.max(0, Math.min(2, idx))
        if (trTabIdx === 0) AppState.sendBridgeCmd("refresh_fast")
        else if (trTabIdx === 1) AppState.sendBridgeCmd("refresh_notifs")
        else if (trTabIdx === 2) AppState.sendBridgeCmd("refresh_drawer")
    }

    function openBL(pin) {
        if (!pin && blSuppress) return
        if (pin) { blSuppress = false; blSupTimer.stop(); blPinned = true }
        blOpen = true
        if (blTabIdx === 1) setBLTab(1)
    }
    function closeBL() { blPinned = false; blOpen = false; blSuppress = true; blSupTimer.restart() }
    function toggleBL() { if (blOpen && blPinned) closeBL(); else openBL(true) }

    function openTR(pin) {
        if (!pin && trSuppress) return
        if (pin) { trSuppress = false; trSupTimer.stop(); trPinned = true }
        trOpen = true
        AppState.sendBridgeCmd("refresh_fast")
        AppState.sendBridgeCmd("refresh_drawer")
    }
    function closeTR() { trPinned = false; trOpen = false; trSuppress = true; trSupTimer.restart() }
    function toggleTR() { if (trOpen && trPinned) closeTR(); else openTR(true) }

    function closeAll() { closeBL(); closeTR() }

    // Текст индикатора рабочего стола: координаты (0 0, -1 -1) в сетке, 1..9 в ленте
    function wsDisplay(id) {
        return AppState.wsMode === "grid" ? AppState.coords(id) : String(id)
    }

    // -------------------------------------------------------------------------
    // СОЧНАЯ 100% НЕПРОЗРАЧНАЯ ПАЛИТРА MATERIAL 3 EXPRESSIVE ИЗ MATUGEN
    // -------------------------------------------------------------------------
    function clamp01(v) { return Math.max(0.0, Math.min(1.0, v)) }

    function mixOpaque(c1, c2, t) {
        const k = clamp01(t)
        return Qt.rgba(
            clamp01(c1.r + (c2.r - c1.r) * k),
            clamp01(c1.g + (c2.g - c1.g) * k),
            clamp01(c1.b + (c2.b - c1.b) * k),
            1.0
        )
    }

    function scaleOpaque(c, f) {
        return Qt.rgba(clamp01(c.r * f), clamp01(c.g * f), clamp01(c.b * f), 1.0)
    }

    function shiftHue(c, deg, satMul, valMul) {
        const r = c.r, g = c.g, b = c.b
        const max = Math.max(r, g, b)
        const min = Math.min(r, g, b)
        const d = max - min
        let h = 0.0
        if (d > 1e-5) {
            if (max === r) h = ((g - b) / d) % 6.0
            else if (max === g) h = (b - r) / d + 2.0
            else h = (r - g) / d + 4.0
            h *= 60.0
            if (h < 0.0) h += 360.0
        }
        let s = max > 1e-5 ? (d / max) : 0.0
        let v = max
        if (s < 0.08) {
            const mv = clamp01(deg > 0 ? v * 0.80 : v * 0.64)
            return Qt.rgba(mv, mv, mv, 1.0)
        }

        h = (h + deg + 360.0) % 360.0
        s = clamp01(Math.max(0.42, s * (satMul !== undefined ? satMul : 1.18)))
        v = clamp01(Math.max(0.58, Math.min(0.96, v * (valMul !== undefined ? valMul : 0.98))))

        const k = v * s
        const x = k * (1.0 - Math.abs(((h / 60.0) % 2.0) - 1.0))
        const m = v - k
        let rr = 0, gg = 0, bb = 0
        if (h < 60) { rr = k; gg = x; bb = 0 }
        else if (h < 120) { rr = x; gg = k; bb = 0 }
        else if (h < 180) { rr = 0; gg = k; bb = x }
        else if (h < 240) { rr = 0; gg = x; bb = k }
        else if (h < 300) { rr = x; gg = 0; bb = k }
        else { rr = k; gg = 0; bb = x }
        return Qt.rgba(clamp01(rr + m), clamp01(gg + m), clamp01(bb + m), 1.0)
    }

    function cssRgba(c, a) {
        const rr = Math.round(clamp01(c.r) * 255)
        const gg = Math.round(clamp01(c.g) * 255)
        const bb = Math.round(clamp01(c.b) * 255)
        const aa = clamp01(a !== undefined ? a : 1.0)
        return "rgba(" + rr + "," + gg + "," + bb + "," + aa.toFixed(3) + ")"
    }

    readonly property color rawBase: Qt.rgba(AppState.themeBg.r, AppState.themeBg.g, AppState.themeBg.b, 1.0)
    readonly property color accentA: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 1.0)
    readonly property color accentB: shiftHue(accentA, 38.0, 1.20, 0.96)
    readonly property color accentC: shiftHue(accentA, -36.0, 1.15, 0.93)

    // Тональные уровни (100% непрозрачность)
    readonly property color surfaceDeep: mixOpaque(scaleOpaque(rawBase, 0.66), accentA, 0.10)
    readonly property color surfaceBase: mixOpaque(scaleOpaque(rawBase, 0.86), accentA, 0.16)
    readonly property color surfaceBase2: mixOpaque(scaleOpaque(rawBase, 0.88), accentC, 0.21)
    readonly property color surfaceAlt: mixOpaque(scaleOpaque(rawBase, 0.88), accentB, 0.20)
    readonly property color surfaceRecessed: mixOpaque(scaleOpaque(rawBase, 0.54), accentA, 0.09)

    readonly property color tonalContainer: mixOpaque(rawBase, accentA, 0.25)
    readonly property color tonalContainerAlt: mixOpaque(rawBase, accentB, 0.24)
    readonly property color tonalContainerCool: mixOpaque(rawBase, accentC, 0.23)
    readonly property color tonalHover: mixOpaque(rawBase, accentA, 0.36)
    readonly property color surfaceInput: mixOpaque(scaleOpaque(rawBase, 0.56), accentA, 0.12)
    readonly property color surfaceInputFocus: mixOpaque(scaleOpaque(rawBase, 0.64), accentA, 0.22)

    readonly property color ink: Qt.rgba(0.97, 0.97, 0.99, 1.0)
    readonly property color inkDim: mixOpaque(surfaceBase, Qt.rgba(0.90, 0.90, 0.96, 1.0), 0.72)
    readonly property color onAccent: ((0.299 * accentA.r + 0.587 * accentA.g + 0.114 * accentA.b) > 0.54)
        ? Qt.rgba(0.06, 0.07, 0.11, 1.0)
        : Qt.rgba(0.98, 0.98, 1.00, 1.0)

    readonly property color batColor: {
        if (AppState.batCharging) return Qt.color("#4ade80")
        if (AppState.batPct <= 15) return Qt.color("#ff4d6d")
        if (AppState.batPct <= 35) return Qt.color("#ffb703")
        return accentA
    }

    readonly property string powerGlyph: {
        if (AppState.powerProfile === "power-saver") return "󰌪"
        if (AppState.powerProfile === "performance") return "󰓅"
        return "󰾅"
    }

    readonly property color powerColor: {
        if (AppState.powerProfile === "power-saver") return Qt.color("#52e59f")
        if (AppState.powerProfile === "performance") return Qt.color("#ff7a59")
        return accentA
    }

    // -------------------------------------------------------------------------
    // ГЕОМЕТРИЯ ГЛАДКОЙ БУКВЫ L (┗ для BL, ┓ для TR) + ТАЮЩИЕ ТЕНИ
    // -------------------------------------------------------------------------
    function traceLShape(ctx, isBL, ox, oy, w, h, armT, rOut, rIn) {
        const t = armT
        const rCap = t * 0.5
        const x0 = ox, y0 = oy, x1 = ox + w, y1 = oy + h
        ctx.beginPath()
        if (isBL) {
            ctx.moveTo(x0, y0 + rCap)
            ctx.arc(x0 + rCap, y0 + rCap, rCap, Math.PI, 0, false)
            ctx.lineTo(x0 + t, y1 - t - rIn)
            ctx.quadraticCurveTo(x0 + t, y1 - t, x0 + t + rIn, y1 - t)
            ctx.lineTo(x1 - rCap, y1 - t)
            ctx.arc(x1 - rCap, y1 - rCap, rCap, -Math.PI * 0.5, Math.PI * 0.5, false)
            ctx.lineTo(x0 + rOut, y1)
            ctx.quadraticCurveTo(x0, y1, x0, y1 - rOut)
        } else {
            ctx.moveTo(x0 + rCap, y0)
            ctx.lineTo(x1 - rOut, y0)
            ctx.quadraticCurveTo(x1, y0, x1, y0 + rOut)
            ctx.lineTo(x1, y1 - rCap)
            ctx.arc(x1 - rCap, y1 - rCap, rCap, 0, Math.PI, false)
            ctx.lineTo(x1 - t, y0 + t + rIn)
            ctx.quadraticCurveTo(x1 - t, y0 + t, x1 - t - rIn, y0 + t)
            ctx.lineTo(x0 + rCap, y0 + t)
            ctx.arc(x0 + rCap, y0 + rCap, rCap, Math.PI * 0.5, Math.PI * 1.5, false)
        }
        ctx.closePath()
    }

    function drawLShadow(ctx, isBL, ox, oy, w, h, armT, rOut, rIn, dx, dy, maxSpread, peakAlpha, layers) {
        const n = layers || 9
        ctx.save()
        ctx.lineJoin = "round"
        for (let i = n; i >= 1; i--) {
            const u = (i - 0.5) / n
            const a = peakAlpha * Math.pow(1.0 - u, 1.85)
            traceLShape(ctx, isBL, ox + dx, oy + dy, w, h, armT, rOut, rIn)
            ctx.strokeStyle = "rgba(0,0,0," + a.toFixed(4) + ")"
            ctx.lineWidth = u * maxSpread * 2.0
            ctx.stroke()
            if (i === n) {
                ctx.fillStyle = "rgba(0,0,0," + (peakAlpha * 0.40).toFixed(4) + ")"
                ctx.fill()
            }
        }
        ctx.restore()
    }

    function tracePoly(ctx, pts) {
        const n = pts.length
        if (n < 3) return
        ctx.beginPath()
        for (let i = 0; i < n; i++) {
            const prev = pts[(i - 1 + n) % n]
            const cur = pts[i]
            const next = pts[(i + 1) % n]
            const dx1 = prev[0] - cur[0], dy1 = prev[1] - cur[1]
            const dx2 = next[0] - cur[0], dy2 = next[1] - cur[1]
            const l1 = Math.sqrt(dx1 * dx1 + dy1 * dy1) || 1.0
            const l2 = Math.sqrt(dx2 * dx2 + dy2 * dy2) || 1.0
            const r = Math.min(cur[2] || 0, l1 * 0.45, l2 * 0.45)
            const p1x = cur[0] + (dx1 / l1) * r
            const p1y = cur[1] + (dy1 / l1) * r
            const p2x = cur[0] + (dx2 / l2) * r
            const p2y = cur[1] + (dy2 / l2) * r
            if (i === 0) ctx.moveTo(p1x, p1y)
            else ctx.lineTo(p1x, p1y)
            if (r > 0.2) ctx.quadraticCurveTo(cur[0], cur[1], p2x, p2y)
        }
        ctx.closePath()
    }

    function traceCornerSlab(ctx, corner, ox, oy, w, h, armT, rOut, rIn, cut) {
        const t = armT
        const c = Math.max(4, Math.min(cut || 12, t * 0.65))
        const x0 = ox, y0 = oy, x1 = ox + w, y1 = oy + h
        let pts
        if (corner === "tl") {
            pts = [
                [x0, y0, rOut],
                [x1, y0, 3],
                [x1 - c, y0 + t, 4],
                [x0 + t, y0 + t, rIn],
                [x0 + t, y1 - c, 4],
                [x0, y1, 3]
            ]
        } else if (corner === "br") {
            pts = [
                [x1, y1, rOut],
                [x0, y1, 3],
                [x0 + c, y1 - t, 4],
                [x1 - t, y1 - t, rIn],
                [x1 - t, y0 + c, 4],
                [x1, y0, 3]
            ]
        } else if (corner === "bl") {
            pts = [
                [x0, y1, rOut],
                [x0, y0, 3],
                [x0 + t, y0 + c, 4],
                [x0 + t, y1 - t, rIn],
                [x1 - c, y1 - t, 4],
                [x1, y1, 3]
            ]
        } else {
            pts = [
                [x1, y0, rOut],
                [x1, y1, 3],
                [x1 - t, y1 - c, 4],
                [x1 - t, y0 + t, rIn],
                [x0 + c, y0 + t, 4],
                [x0, y0, 3]
            ]
        }
        tracePoly(ctx, pts)
    }

    function drawCornerSlabShadow(ctx, corner, ox, oy, w, h, armT, rOut, rIn, cut, dx, dy, maxSpread, peakAlpha, layers) {
        const n = layers || 7
        ctx.save()
        ctx.lineJoin = "round"
        for (let k = n; k >= 1; k--) {
            const u = (k - 0.5) / n
            const a = peakAlpha * Math.pow(1.0 - u, 1.85)
            traceCornerSlab(ctx, corner, ox + dx, oy + dy, w, h, armT, rOut, rIn, cut)
            ctx.strokeStyle = "rgba(0,0,0," + a.toFixed(4) + ")"
            ctx.lineWidth = u * maxSpread * 2.0
            ctx.stroke()
            if (k === n) {
                ctx.fillStyle = "rgba(0,0,0," + (peakAlpha * 0.42).toFixed(4) + ")"
                ctx.fill()
            }
        }
        ctx.restore()
    }

    function traceDecoSlab(ctx, isTL, ox, oy, w, h, armT, rOut, rIn, cut) {
        traceCornerSlab(ctx, isTL ? "tl" : "br", ox, oy, w, h, armT, rOut, rIn, cut)
    }

    function drawDecoSlabShadow(ctx, isTL, ox, oy, w, h, armT, rOut, rIn, cut, dx, dy, maxSpread, peakAlpha, layers) {
        drawCornerSlabShadow(ctx, isTL ? "tl" : "br", ox, oy, w, h, armT, rOut, rIn, cut, dx, dy, maxSpread, peakAlpha, layers)
    }

    function traceChamferBox(ctx, x, y, w, h, cTL, cTR, cBR, cBL, rSoft) {
        const rs = rSoft !== undefined ? rSoft : 4
        const pts = []
        if (cTL > 0) { pts.push([x, y + cTL, rs]); pts.push([x + cTL, y, rs]) }
        else pts.push([x, y, 0])
        if (cTR > 0) { pts.push([x + w - cTR, y, rs]); pts.push([x + w, y + cTR, rs]) }
        else pts.push([x + w, y, 0])
        if (cBR > 0) { pts.push([x + w, y + h - cBR, rs]); pts.push([x + w - cBR, y + h, rs]) }
        else pts.push([x + w, y + h, 0])
        if (cBL > 0) { pts.push([x + cBL, y + h, rs]); pts.push([x, y + h - cBL, rs]) }
        else pts.push([x, y + h, 0])
        tracePoly(ctx, pts)
    }

    function drawChamferBoxShadow(ctx, x, y, w, h, cTL, cTR, cBR, cBL, dx, dy, maxSpread, peakAlpha, layers) {
        const n = layers || 9
        ctx.save()
        ctx.lineJoin = "round"
        for (let k = n; k >= 1; k--) {
            const u = (k - 0.5) / n
            const a = peakAlpha * Math.pow(1.0 - u, 1.9)
            traceChamferBox(ctx, x + dx, y + dy, w, h, cTL, cTR, cBR, cBL, 5)
            ctx.strokeStyle = "rgba(0,0,0," + a.toFixed(4) + ")"
            ctx.lineWidth = u * maxSpread * 2.0
            ctx.stroke()
            if (k === n) {
                ctx.fillStyle = "rgba(0,0,0," + (peakAlpha * 0.42).toFixed(4) + ")"
                ctx.fill()
            }
        }
        ctx.restore()
    }

    function traceRoundedRect(ctx, x, y, w, h, rTL, rTR, rBR, rBL) {
        const mr = Math.min(w * 0.5, h * 0.5)
        const tl = Math.min(mr, Math.max(0, rTL))
        const tr = Math.min(mr, Math.max(0, rTR))
        const br = Math.min(mr, Math.max(0, rBR))
        const bl = Math.min(mr, Math.max(0, rBL))
        ctx.beginPath()
        ctx.moveTo(x + tl, y)
        ctx.lineTo(x + w - tr, y)
        if (tr > 0) ctx.quadraticCurveTo(x + w, y, x + w, y + tr)
        ctx.lineTo(x + w, y + h - br)
        if (br > 0) ctx.quadraticCurveTo(x + w, y + h, x + w - br, y + h)
        ctx.lineTo(x + bl, y + h)
        if (bl > 0) ctx.quadraticCurveTo(x, y + h, x, y + h - bl)
        ctx.lineTo(x, y + tl)
        if (tl > 0) ctx.quadraticCurveTo(x, y, x + tl, y)
        ctx.closePath()
    }

    function drawRoundedShadow(ctx, x, y, w, h, rTL, rTR, rBR, rBL, dx, dy, maxSpread, peakAlpha, layers) {
        const n = layers || 11
        ctx.save()
        for (let i = n; i >= 1; i--) {
            const u = (i - 0.5) / n
            const s = u * maxSpread
            const a = peakAlpha * Math.pow(1.0 - u, 2.0)
            traceRoundedRect(ctx, x + dx - s, y + dy - s, w + s * 2, h + s * 2,
                             rTL + s * 0.55, rTR + s * 0.55, rBR + s * 0.55, rBL + s * 0.55)
            ctx.fillStyle = "rgba(0,0,0," + a.toFixed(4) + ")"
            ctx.fill()
        }
        ctx.restore()
    }

    readonly property string shortClock: {
        const s = String(AppState.timeStr || "")
        const m = s.match(/(\d{1,2}:\d{2})/)
        return m ? m[1] : "--:--"
    }
}
