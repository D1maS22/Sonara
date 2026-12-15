// @title: Кибер-горизонт
import QtQuick

Item {
    id: root
    property var bars: []
    property color accent: "#b3c5ff"
    property color bg: "#0c0e16"
    property real cursorX: -1
    property real cursorY: -1
    property bool cursorActive: false
    property bool paused: false
    property bool onBattery: false
    property var winRects: []
    property var cfg: ({})

    function cfgNum(k, d) {
        if (cfg && cfg[k] !== undefined && cfg[k] !== null) {
            const v = Number(cfg[k])
            if (!isNaN(v)) return v
        }
        return d
    }

    function cfgBool(k, d) {
        if (cfg && cfg[k] !== undefined && cfg[k] !== null) return !!cfg[k]
        return d
    }

    readonly property real cfgSunSize: cfgNum("sunSize", 0.145)
    readonly property real cfgSunLift: cfgNum("sunLift", 1.12)
    readonly property real cfgSunStripeSpeed: cfgNum("sunStripeSpeed", 1.0)
    readonly property real cfgGridSpeed: cfgNum("gridSpeed", 1.0)
    readonly property real cfgAccentMix: cfgNum("accentMix", 0.15)
    readonly property bool cfgShowPalms: cfgBool("showPalms", true)
    readonly property bool cfgShowClouds: cfgBool("showClouds", true)

    readonly property bool hasWindows: !!(winRects && winRects.length > 0)
    readonly property real horizonY: Math.round(height * 0.50)
    readonly property real sunR: Math.round(Math.min(width, height) * cfgSunSize)
    readonly property real sunLift: cfgSunLift

    property real t: 0
    property real scrollZ: 0
    property real sunPhase: 0
    property real smoothBass: 0
    property real smoothMid: 0
    property real smoothHigh: 0
    property real parX: 0
    property real parY: 0
    property var smoothSpec: []
    property bool hasAudio: false

    // Кэш палитры (обновляется только при смене accent или accentMix)
    property var neonPink: [255, 46, 147]
    property var neonCyan: [0, 240, 255]
    property var neonMix: [128, 143, 201]
    property var sunTop: [255, 228, 108]
    property var sunMid: [255, 118, 68]
    property var sunBot: [255, 36, 140]

    property var stars: []
    property var clouds: []
    property var skyline: []
    property var lanePulses: []
    property bool sceneReady: false

    Component.onCompleted: {
        updatePalette()
        initScene()
    }
    onAccentChanged: {
        updatePalette()
        repaintStatic()
    }
    onCfgAccentMixChanged: {
        updatePalette()
        repaintStatic()
    }
    onCfgSunSizeChanged: {
        if (!sceneReady) return
        skyBgCanvas.requestPaint()
        Qt.callLater(sunCanvas.requestPaint)
    }
    onCfgSunLiftChanged: {
        if (!sceneReady) return
        skyBgCanvas.requestPaint()
        sunCanvas.requestPaint()
    }
    onCfgShowCloudsChanged: if (sceneReady) skyDynCanvas.requestPaint()
    onWidthChanged: repaintStatic()
    onHeightChanged: repaintStatic()

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function mixRgb(r1, g1, b1, r2, g2, b2, k) {
        return [
            Math.round(r1 + (r2 - r1) * k),
            Math.round(g1 + (g2 - g1) * k),
            Math.round(b1 + (b2 - b1) * k)
        ]
    }

    function rgbaStr(rgb, a) {
        return "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + clamp(a, 0, 1).toFixed(2) + ")"
    }

    function updatePalette() {
        const rA = Math.round(root.accent.r * 255)
        const gA = Math.round(root.accent.g * 255)
        const bA = Math.round(root.accent.b * 255)
        const mk = clamp(root.cfgAccentMix, 0.0, 0.65)
        neonPink = mixRgb(255, 46, 147, rA, gA, bA, mk)
        neonCyan = mixRgb(0, 240, 255, rA, gA, bA, Math.min(0.7, mk * 1.08))
        neonMix = mixRgb(neonCyan[0], neonCyan[1], neonCyan[2], neonPink[0], neonPink[1], neonPink[2], 0.5)
    }

    function repaintStatic() {
        if (!sceneReady || width <= 0 || height <= 0) return
        skyBgCanvas.requestPaint()
        sunCanvas.requestPaint()
        cityCanvas.requestPaint()
        palmLeftCanvas.requestPaint()
        palmRightCanvas.requestPaint()
    }

    function initScene() {
        const st = []
        for (let i = 0; i < 85; i++) {
            st.push({
                u: Math.random(),
                v: Math.random() * 0.76,
                r: 0.6 + Math.random() * 1.35,
                a: 0.35 + Math.random() * 0.60,
                tint: Math.random()
            })
        }
        stars = st

        const cl = []
        for (let i = 0; i < 7; i++) {
            cl.push({
                u: (i / 7.0) + Math.random() * 0.12,
                v: 0.20 + (i % 4) * 0.16 + Math.random() * 0.08,
                w: 0.22 + Math.random() * 0.20,
                h: 2.2 + Math.random() * 3.0,
                spd: 0.00035 + Math.random() * 0.00055,
                a: 0.14 + Math.random() * 0.14,
                warm: (i % 2 === 0),
                subOffX: (Math.random() - 0.5) * 0.10,
                subOffY: (Math.random() < 0.5 ? -1 : 1) * (3.5 + Math.random() * 4.5)
            })
        }
        clouds = cl

        const bld = []
        let uCur = 0.0
        while (uCur < 1.0) {
            const bw = 0.015 + Math.random() * 0.025
            const centerDist = Math.abs((uCur + bw * 0.5) - 0.5)
            let bh
            if (centerDist < 0.12) {
                bh = 0.048 + Math.random() * 0.052
            } else if (centerDist < 0.24) {
                bh = 0.062 + Math.random() * 0.078
            } else {
                bh = 0.070 + Math.random() * 0.125
            }

            const hasSpire = (bh > 0.095 && Math.random() < 0.55)
            const stepped = (bh > 0.070 && Math.random() < 0.45)
            const winRows = Math.max(3, Math.floor(bh * 72))
            const winCols = Math.max(2, Math.floor(bw * 155))
            const litWins = []
            for (let r = 0; r < winRows; r++) {
                for (let c = 0; c < winCols; c++) {
                    if (Math.random() < 0.26) {
                        litWins.push({
                            rx: (c + 0.5) / winCols,
                            ry: (r + 0.5) / winRows,
                            colType: Math.random() < 0.55 ? 0 : (Math.random() < 0.6 ? 1 : 2)
                        })
                    }
                }
            }
            bld.push({
                u: uCur,
                w: bw,
                h: bh,
                stepped: stepped,
                hasSpire: hasSpire,
                spireH: 0.020 + Math.random() * 0.034,
                wins: litWins
            })
            uCur += bw * (0.72 + Math.random() * 0.30)
        }
        skyline = bld

        const pls = []
        for (let i = 0; i < 14; i++) {
            pls.push({
                col: Math.floor(Math.random() * 25),
                z: Math.random(),
                spd: 0.010 + Math.random() * 0.016,
                len: 0.08 + Math.random() * 0.09,
                isCyan: (i % 2 === 0)
            })
        }
        lanePulses = pls

        const spec = []
        for (let i = 0; i < 25; i++) spec.push(0)
        smoothSpec = spec

        sceneReady = true
        repaintStatic()
    }

    function bandAvg(arr, from, to) {
        if (!arr || arr.length === 0) return 0
        const a = Math.min(arr.length - 1, from)
        const b = Math.min(arr.length, to)
        if (b <= a) return 0
        let s = 0
        for (let i = a; i < b; i++) s += (arr[i] || 0)
        return s / ((b - a) * 100.0)
    }

    function drawPalmOnCtx(ctx, baseX, baseY, crownX, crownY, scale, rimColor, facingSign) {
        const ctrlX = baseX + (crownX - baseX) * 0.25 + facingSign * 28 * scale
        const ctrlY = baseY + (crownY - baseY) * 0.58

        const steps = 12
        const leftPts = []
        const rightPts = []
        for (let i = 0; i <= steps; i++) {
            const s = i / steps
            const inv = 1.0 - s
            const px = inv * inv * baseX + 2 * inv * s * ctrlX + s * s * crownX
            const py = inv * inv * baseY + 2 * inv * s * ctrlY + s * s * crownY
            const tx = 2 * inv * (ctrlX - baseX) + 2 * s * (crownX - ctrlX)
            const ty = 2 * inv * (ctrlY - baseY) + 2 * s * (crownY - ctrlY)
            const len = Math.sqrt(tx * tx + ty * ty) || 1
            const nx = -ty / len
            const ny = tx / len
            const halfW = (11.5 * (1.0 - s * 0.68)) * scale
            leftPts.push({ x: px + nx * halfW, y: py + ny * halfW })
            rightPts.push({ x: px - nx * halfW, y: py - ny * halfW })
        }

        ctx.beginPath()
        const rimSide = (facingSign > 0) ? rightPts : leftPts
        for (let i = 0; i < rimSide.length; i++) {
            if (i === 0) ctx.moveTo(rimSide[i].x, rimSide[i].y)
            else ctx.lineTo(rimSide[i].x, rimSide[i].y)
        }
        ctx.strokeStyle = rimColor
        ctx.lineWidth = 2.6 * scale
        ctx.stroke()

        ctx.beginPath()
        for (let i = 0; i < leftPts.length; i++) {
            if (i === 0) ctx.moveTo(leftPts[i].x, leftPts[i].y)
            else ctx.lineTo(leftPts[i].x, leftPts[i].y)
        }
        for (let i = rightPts.length - 1; i >= 0; i--) ctx.lineTo(rightPts[i].x, rightPts[i].y)
        ctx.closePath()
        ctx.fillStyle = "#07030e"
        ctx.fill()

        const frondDefs = [
            { ang: -2.75, len: 138, arch: 44, droop: 52 },
            { ang: -2.28, len: 152, arch: 58, droop: 36 },
            { ang: -1.78, len: 146, arch: 62, droop: 28 },
            { ang: -1.25, len: 148, arch: 58, droop: 32 },
            { ang: -0.72, len: 156, arch: 52, droop: 44 },
            { ang: -0.22, len: 144, arch: 38, droop: 56 },
            { ang:  0.30, len: 118, arch: 24, droop: 54 },
            { ang:  2.88, len: 112, arch: 22, droop: 52 }
        ]

        ctx.lineCap = "round"
        for (let fi = 0; fi < frondDefs.length; fi++) {
            const fd = frondDefs[fi]
            const a = fd.ang
            const flen = fd.len * scale
            const tipX = crownX + Math.cos(a) * flen
            const tipY = crownY + Math.sin(a) * flen + fd.droop * scale
            const midX = crownX + Math.cos(a) * (flen * 0.52)
            const midY = crownY + Math.sin(a) * (flen * 0.52) - fd.arch * scale

            ctx.beginPath()
            ctx.moveTo(crownX, crownY)
            ctx.quadraticCurveTo(midX, midY, tipX, tipY)
            ctx.strokeStyle = rimColor
            ctx.lineWidth = 3.0 * scale
            ctx.stroke()

            ctx.beginPath()
            ctx.moveTo(crownX, crownY)
            ctx.quadraticCurveTo(midX, midY, tipX, tipY)
            ctx.strokeStyle = "#07030e"
            ctx.lineWidth = 3.2 * scale
            ctx.stroke()

            const leafCount = 13
            ctx.beginPath()
            for (let li = 1; li <= leafCount; li++) {
                const u = li / (leafCount + 1)
                const inv = 1.0 - u
                const lx = inv * inv * crownX + 2 * inv * u * midX + u * u * tipX
                const ly = inv * inv * crownY + 2 * inv * u * midY + u * u * tipY
                const env = Math.sin(u * Math.PI)
                const bladeLen = (14 + env * 34) * scale
                const sideDrift = (Math.cos(a) >= 0 ? 1 : -1) * (6 + u * 10) * scale
                ctx.moveTo(lx, ly)
                ctx.quadraticCurveTo(lx + sideDrift * 0.5, ly + bladeLen * 0.45, lx + sideDrift, ly + bladeLen)
            }
            ctx.strokeStyle = "#07030e"
            ctx.lineWidth = 2.3 * scale
            ctx.stroke()
        }
    }

    // ---------- СЛОЙ 1 (статичный): небо, звёзды, корона заката и земля ----------
    Canvas {
        id: skyBgCanvas
        anchors.fill: parent
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 0 || height <= 0 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const hY = root.horizonY

            const sky = ctx.createLinearGradient(0, 0, 0, hY)
            sky.addColorStop(0.00, "#070312")
            sky.addColorStop(0.36, "#16072b")
            sky.addColorStop(0.70, "#3b0c4a")
            sky.addColorStop(0.91, "rgba(148, 30, 96, 1)")
            sky.addColorStop(1.00, "rgba(255, 92, 128, 0.94)")
            ctx.fillStyle = sky
            ctx.fillRect(0, 0, W, hY + 2)

            for (let i = 0; i < root.stars.length; i++) {
                const s = root.stars[i]
                const sx = s.u * W
                const sy = s.v * hY
                const fade = Math.max(0, 1.0 - s.v * 1.2)
                const col = s.tint < 0.25 ? root.neonCyan : (s.tint < 0.45 ? root.neonPink : [255, 245, 255])
                ctx.fillStyle = root.rgbaStr(col, fade * s.a)
                ctx.beginPath()
                ctx.arc(sx, sy, s.r, 0, Math.PI * 2)
                ctx.fill()
            }

            const sunR = root.sunR
            const sunX = W * 0.5
            const sunY = hY - sunR * root.sunLift
            ctx.globalCompositeOperation = "lighter"
            const halo = ctx.createRadialGradient(sunX, sunY, sunR * 0.25, sunX, sunY, sunR * 3.1)
            halo.addColorStop(0.00, "rgba(255, 130, 95, 0.42)")
            halo.addColorStop(0.36, "rgba(255, 42, 138, 0.24)")
            halo.addColorStop(0.72, "rgba(110, 20, 145, 0.07)")
            halo.addColorStop(1.00, "rgba(0,0,0,0)")
            ctx.fillStyle = halo
            ctx.fillRect(0, 0, W, hY + 2)
            ctx.globalCompositeOperation = "source-over"

            const ground = ctx.createLinearGradient(0, hY, 0, H)
            ground.addColorStop(0.00, "#19062e")
            ground.addColorStop(0.24, "#0b0419")
            ground.addColorStop(1.00, "#04020a")
            ctx.fillStyle = ground
            ctx.fillRect(0, hY, W, H - hY)
        }
    }

    // ---------- СЛОЙ 2 (динамичный 0.60x, ПОД солнцем): тонкие дымки + аудио-аура ----------
    Canvas {
        id: skyDynCanvas
        readonly property real rs: 0.60
        width: Math.max(1, Math.round(root.width * rs))
        height: Math.max(1, Math.round(root.horizonY * rs))
        x: 0
        y: 0
        smooth: true
        transform: Scale {
            xScale: root.width / Math.max(1, skyDynCanvas.width)
            yScale: root.horizonY / Math.max(1, skyDynCanvas.height)
        }

        function drawHazeRibbon(ctx, cx, cy, w, h, rgb, alpha) {
            ctx.fillStyle = root.rgbaStr(rgb, alpha * 0.26)
            ctx.fillRect(cx - w * 0.50, cy - h * 0.50, w, h)
            ctx.fillStyle = root.rgbaStr(rgb, alpha * 0.34)
            ctx.fillRect(cx - w * 0.36, cy - h * 0.38, w * 0.72, h * 0.76)
            ctx.fillStyle = root.rgbaStr(rgb, alpha * 0.42)
            ctx.fillRect(cx - w * 0.22, cy - h * 0.26, w * 0.44, h * 0.52)
            ctx.fillStyle = root.rgbaStr([255, 215, 195], alpha * 0.28)
            ctx.fillRect(cx - w * 0.11, cy - h * 0.16, w * 0.22, h * 0.32)
        }

        function fillSmoothWave(ctx, pts, H, colorStr) {
            const n = pts.length
            if (n < 2) return
            ctx.beginPath()
            ctx.moveTo(pts[0].x, H)
            ctx.lineTo(pts[0].x, pts[0].y)
            for (let i = 0; i < n - 1; i++) {
                const mx = (pts[i].x + pts[i + 1].x) * 0.5
                const my = (pts[i].y + pts[i + 1].y) * 0.5
                ctx.quadraticCurveTo(pts[i].x, pts[i].y, mx, my)
            }
            ctx.lineTo(pts[n - 1].x, pts[n - 1].y)
            ctx.lineTo(pts[n - 1].x, H)
            ctx.closePath()
            ctx.fillStyle = colorStr
            ctx.fill()
        }

        onPaint: {
            if (!available || width <= 0 || height <= 0 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            ctx.clearRect(0, 0, W, H)

            if (root.cfgShowClouds) {
                const shiftX = -root.parX * 30
                const pinkHaze = [255, 118, 168]
                const warmHaze = [255, 178, 132]
                for (let i = 0; i < root.clouds.length; i++) {
                    const c = root.clouds[i]
                    const cx = c.u * W + shiftX
                    const cy = c.v * H
                    const cw = c.w * W
                    const ch = c.h * rs
                    const col = c.warm ? warmHaze : pinkHaze
                    drawHazeRibbon(ctx, cx, cy, cw, ch, col, c.a)
                    drawHazeRibbon(ctx, cx + c.subOffX * W, cy + c.subOffY * rs, cw * 0.72, ch * 0.65, col, c.a * 0.75)
                }
            }

            if (root.hasAudio) {
                const cols = 25
                const spec = root.smoothSpec
                const outerPts = []
                const innerPts = []
                const sunHalfFrac = root.clamp(root.cfgSunSize * 1.15, 0.12, 0.26)
                for (let i = 0; i < cols; i++) {
                    const x = (i / (cols - 1)) * W
                    const uAbs = Math.abs((i / (cols - 1)) * 2.0 - 1.0)
                    const flankMask = root.clamp((uAbs - sunHalfFrac) / 0.18, 0.0, 1.0)
                    const tFlank = root.clamp((uAbs - sunHalfFrac) / Math.max(0.1, 1.0 - sunHalfFrac), 0.0, 1.0)
                    const srcIdx = Math.round(12 * (1.0 - tFlank))
                    const sv = (spec[srcIdx] || 0) * flankMask
                    const bh = sv * H * 0.38
                    outerPts.push({ x: x, y: H - bh })
                    innerPts.push({ x: x, y: H - bh * 0.52 })
                }

                ctx.globalCompositeOperation = "lighter"
                fillSmoothWave(ctx, outerPts, H, root.rgbaStr(root.neonPink, 0.16 + root.smoothBass * 0.18))
                fillSmoothWave(ctx, innerPts, H, root.rgbaStr(root.neonCyan, 0.14 + root.smoothMid * 0.16))
                ctx.globalCompositeOperation = "source-over"
            }
        }
    }

    // ---------- СЛОЙ 3 (компактный холст): ретро-солнце со спускающимися полосами ----------
    Item {
        id: sunClip
        anchors.left: parent.left
        anchors.right: parent.right
        y: 0
        height: root.horizonY
        clip: true

        Canvas {
            id: sunCanvas
            width: Math.max(4, Math.round(root.sunR * 2.08))
            height: width
            x: Math.round(root.width * 0.5 - root.parX * 28 - width * 0.5)
            y: Math.round(sunClip.height - root.sunR * root.sunLift - height * 0.5)
            antialiasing: true
            transform: Scale {
                origin.x: sunCanvas.width * 0.5
                origin.y: sunCanvas.height * 0.5
                xScale: 1.0 + root.smoothBass * 0.045
                yScale: 1.0 + root.smoothBass * 0.045
            }
            onAvailableChanged: if (available) requestPaint()
            onWidthChanged: if (available) requestPaint()

            onPaint: {
                if (!available || width <= 4 || height <= 4) return
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)

                const cx = width * 0.5
                const cy = height * 0.5
                const r = root.sunR

                const g = ctx.createLinearGradient(cx, cy - r, cx, cy + r)
                g.addColorStop(0.00, "#fff3a0")
                g.addColorStop(0.36, "#ffbe52")
                g.addColorStop(0.70, "#ff6254")
                g.addColorStop(1.00, "#ff1e88")

                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                ctx.clip()

                ctx.fillStyle = g
                ctx.fillRect(0, 0, width, height)

                const stripeCount = 6
                for (let i = 0; i < stripeCount; i++) {
                    const u = (i + root.sunPhase) / stripeCount
                    const sh = r * Math.pow(u, 1.42) * 0.11
                    if (sh < 0.8) continue
                    const sy = cy + r * (-0.04 + Math.pow(u, 1.14) * 0.98)
                    const a = root.clamp(0.42 + u * 0.52, 0.0, 0.94)
                    ctx.fillStyle = "rgba(36, 7, 58," + a.toFixed(2) + ")"
                    ctx.fillRect(0, sy, width, sh)
                }
                ctx.restore()
            }
        }
    }

    // ---------- СЛОЙ 4 (статичный): панорама Вайс-Сити ----------
    Canvas {
        id: cityCanvas
        readonly property int padW: 160
        width: Math.max(4, root.width + padW)
        height: Math.max(4, Math.round(root.height * 0.28))
        x: Math.round(-padW * 0.5 - root.parX * 60)
        y: root.horizonY - height + 2
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 4 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const fullH = root.height
            ctx.clearRect(0, 0, W, H)

            for (let i = 0; i < root.skyline.length; i++) {
                const b = root.skyline[i]
                const bx = b.u * W
                const bw = b.w * W
                const bh = b.h * fullH
                const by = H - bh

                ctx.fillStyle = "#0a0417"
                ctx.fillRect(bx, by, bw + 1, bh + 2)

                if (b.stepped) {
                    const sw = bw * 0.56
                    const sh = bh * 0.16
                    ctx.fillRect(bx + (bw - sw) * 0.5, by - sh, sw, sh + 1)
                }

                ctx.fillStyle = root.rgbaStr((i % 3 === 0) ? root.neonCyan : root.neonPink, 0.42)
                ctx.fillRect(bx, by, bw, 1.4)

                if (b.hasSpire) {
                    const sx = bx + bw * 0.5
                    const sh = b.spireH * fullH
                    ctx.strokeStyle = "#14082b"
                    ctx.lineWidth = 1.4
                    ctx.beginPath()
                    ctx.moveTo(sx, by)
                    ctx.lineTo(sx, by - sh)
                    ctx.stroke()

                    ctx.fillStyle = root.rgbaStr(root.neonPink, 0.85)
                    ctx.beginPath()
                    ctx.arc(sx, by - sh, 1.8, 0, Math.PI * 2)
                    ctx.fill()
                }

                for (let wi = 0; wi < b.wins.length; wi++) {
                    const wn = b.wins[wi]
                    const wx = bx + wn.rx * bw
                    const wy = by + 4 + wn.ry * Math.max(4, bh - 8)
                    const wCol = wn.colType === 0 ? root.neonCyan : (wn.colType === 1 ? root.neonPink : root.sunTop)
                    ctx.fillStyle = root.rgbaStr(wCol, 0.68)
                    ctx.fillRect(wx, wy, 2.0, 2.0)
                }
            }
        }
    }

    // ---------- СЛОЙ 5 (динамичный 0.72x): 3D-сетка, блики и огни ----------
    Canvas {
        id: gridCanvas
        readonly property real rs: 0.72
        readonly property int overhangPx: 4
        readonly property real fullGridH: Math.max(1, (root.height - root.horizonY) + overhangPx)
        width: Math.max(1, Math.round(root.width * rs))
        height: Math.max(1, Math.round(fullGridH * rs))
        x: 0
        y: root.horizonY - overhangPx
        smooth: true
        antialiasing: true
        transform: Scale {
            xScale: root.width / Math.max(1, gridCanvas.width)
            yScale: gridCanvas.fullGridH / Math.max(1, gridCanvas.height)
        }

        onPaint: {
            if (!available || width <= 0 || height <= 0 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const hLocal = overhangPx * rs
            const groundH = H - hLocal
            const vanishX = W * (0.50 - root.parX * 0.11)
            const bass = root.smoothBass
            const t = root.t

            ctx.clearRect(0, 0, W, H)

            ctx.globalCompositeOperation = "lighter"
            const sunR = root.sunR * rs
            const reflCount = 13
            for (let ri = 0; ri < reflCount; ri++) {
                const z = (ri + root.scrollZ) / reflCount
                const depth = Math.pow(z, 1.9)
                const ry = hLocal + 3 + depth * (groundH - 5)
                const rw = sunR * (0.90 - z * 0.52) * (0.78 + 0.22 * Math.sin(t * 2.8 + ri * 1.7))
                const rh = 1.2 + depth * 3.8
                const ra = (1.0 - z * 0.72) * (0.24 + bass * 0.20)
                const col = z < 0.45 ? root.sunMid : root.neonPink
                ctx.fillStyle = root.rgbaStr(col, ra * 0.40)
                ctx.fillRect(vanishX - rw, ry, rw * 2, rh)
                ctx.fillStyle = root.rgbaStr(col, ra * 0.75)
                ctx.fillRect(vanishX - rw * 0.48, ry, rw * 0.96, rh)
            }
            ctx.globalCompositeOperation = "source-over"

            const cols = 25
            const rows = 15
            const spec = root.smoothSpec
            const hasAud = root.hasAudio

            function project(ci, zNorm) {
                const z = root.clamp(zNorm, 0.0, 1.0)
                const u = (ci / (cols - 1) - 0.5) * 2.0
                const depth = Math.pow(z, 1.85)
                const yBase = hLocal + depth * (groundH + 30 * rs)
                const spread = 0.30 + depth * 2.25
                const x = vanishX + u * W * 0.52 * spread
                let amp = 0
                if (hasAud && z > 0.001) {
                    const valley = Math.pow(Math.abs(u), 1.45)
                    const rawAmp = (spec[ci] || 0) * 115.0 * rs * valley * Math.sin(z * Math.PI)
                    const maxBelowHorizon = depth * groundH * 0.82
                    amp = Math.min(rawAmp, maxBelowHorizon)
                }
                return { x: x, y: yBase - amp }
            }

            const hBands = [
                { r0: 0, r1: 5, a: 0.26 + bass * 0.14, lw: 0.85 },
                { r0: 5, r1: 10, a: 0.48 + bass * 0.16, lw: 1.15 },
                { r0: 10, r1: rows, a: 0.74 + bass * 0.16, lw: 1.45 }
            ]
            for (let bi = 0; bi < hBands.length; bi++) {
                const hb = hBands[bi]
                ctx.beginPath()
                for (let r = hb.r0; r < hb.r1; r++) {
                    const z = (r + root.scrollZ) / rows
                    for (let c = 0; c < cols; c++) {
                        const pt = project(c, z)
                        if (c === 0) ctx.moveTo(pt.x, pt.y)
                        else ctx.lineTo(pt.x, pt.y)
                    }
                }
                ctx.strokeStyle = root.rgbaStr(root.neonPink, hb.a)
                ctx.lineWidth = hb.lw
                ctx.stroke()
            }

            const vStep = hasAud ? 1 : rows
            const vGroups = [
                { minU: 0.0, maxU: 0.28, col: root.neonCyan, a: 0.56 + bass * 0.18, lw: 1.15 },
                { minU: 0.28, maxU: 0.66, col: root.neonMix,  a: 0.40 + bass * 0.16, lw: 0.95 },
                { minU: 0.66, maxU: 1.05, col: root.neonPink, a: 0.26 + bass * 0.14, lw: 0.85 }
            ]
            for (let gi = 0; gi < vGroups.length; gi++) {
                const vg = vGroups[gi]
                ctx.beginPath()
                for (let c = 0; c < cols; c++) {
                    const uDist = Math.abs(c / (cols - 1) - 0.5) * 2.0
                    if (uDist < vg.minU || uDist >= vg.maxU) continue
                    for (let r = 0; r <= rows; r += vStep) {
                        const pt = project(c, r / rows)
                        if (r === 0) ctx.moveTo(pt.x, pt.y)
                        else ctx.lineTo(pt.x, pt.y)
                    }
                }
                ctx.strokeStyle = root.rgbaStr(vg.col, vg.a)
                ctx.lineWidth = vg.lw
                ctx.stroke()
            }

            ctx.globalCompositeOperation = "lighter"
            ctx.lineCap = "round"
            for (let i = 0; i < root.lanePulses.length; i++) {
                const p = root.lanePulses[i]
                const z0 = root.clamp(p.z - p.len, 0.0, 1.0)
                const z1 = root.clamp(p.z, 0.0, 1.0)
                if (z1 <= z0 + 0.005) continue
                const zMid = z0 + (z1 - z0) * 0.68
                const p0 = project(p.col, z0)
                const pMid = project(p.col, zMid)
                const p1 = project(p.col, z1)
                const col = p.isCyan ? root.neonCyan : root.neonPink
                const lw = (1.3 + z1 * 2.0) * rs

                ctx.strokeStyle = root.rgbaStr(col, 0.55 + bass * 0.30)
                ctx.lineWidth = lw
                ctx.beginPath()
                ctx.moveTo(p0.x, p0.y)
                ctx.lineTo(pMid.x, pMid.y)
                ctx.stroke()

                ctx.strokeStyle = "rgba(255, 255, 255, 0.92)"
                ctx.lineWidth = lw * 1.15
                ctx.beginPath()
                ctx.moveTo(pMid.x, pMid.y)
                ctx.lineTo(p1.x, p1.y)
                ctx.stroke()
            }

            ctx.strokeStyle = root.rgbaStr(root.neonPink, 0.28 + bass * 0.24)
            ctx.lineWidth = 4.5
            ctx.beginPath()
            ctx.moveTo(0, hLocal)
            ctx.lineTo(W, hLocal)
            ctx.stroke()

            ctx.strokeStyle = root.rgbaStr(root.sunTop, 0.78 + bass * 0.20)
            ctx.lineWidth = 1.3
            ctx.beginPath()
            ctx.moveTo(0, hLocal)
            ctx.lineTo(W, hLocal)
            ctx.stroke()
            ctx.globalCompositeOperation = "source-over"
        }
    }

    // ---------- СЛОЙ 6 (статичные пальмы, переключаются через cfgShowPalms) ----------
    Canvas {
        id: palmLeftCanvas
        visible: root.cfgShowPalms
        width: Math.max(4, Math.round(root.width * 0.30))
        height: Math.max(4, root.height)
        x: Math.round(-22 - root.parX * 52)
        y: 0
        antialiasing: true
        transform: Rotation {
            origin.x: 24
            origin.y: palmLeftCanvas.height
            angle: Math.sin(root.t * 0.85) * 1.15 + root.parX * 1.5
        }
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 4 || height <= 4) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const pScale = Math.min(root.width / 1920.0, root.height / 1080.0)
            root.drawPalmOnCtx(
                ctx,
                width * 0.16, height + 30,
                width * 0.44, height * 0.34,
                0.78 * pScale, root.rgbaStr(root.neonPink, 0.45), 1
            )
            root.drawPalmOnCtx(
                ctx,
                width * 0.04, height + 40,
                width * 0.28, height * 0.22,
                1.08 * pScale, root.rgbaStr(root.neonCyan, 0.42), 1
            )
        }
    }

    Canvas {
        id: palmRightCanvas
        visible: root.cfgShowPalms
        width: Math.max(4, Math.round(root.width * 0.30))
        height: Math.max(4, root.height)
        x: Math.round(root.width - width + 22 - root.parX * 52)
        y: 0
        antialiasing: true
        transform: Rotation {
            origin.x: palmRightCanvas.width - 24
            origin.y: palmRightCanvas.height
            angle: -Math.sin(root.t * 0.78 + 1.6) * 1.15 + root.parX * 1.5
        }
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 4 || height <= 4) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const pScale = Math.min(root.width / 1920.0, root.height / 1080.0)
            root.drawPalmOnCtx(
                ctx,
                width * 0.84, height + 30,
                width * 0.56, height * 0.37,
                0.76 * pScale, root.rgbaStr(root.neonCyan, 0.45), -1
            )
            root.drawPalmOnCtx(
                ctx,
                width * 0.96, height + 40,
                width * 0.72, height * 0.24,
                1.06 * pScale, root.rgbaStr(root.neonPink, 0.42), -1
            )
        }
    }

    Timer {
        interval: root.hasWindows ? 140 : (root.onBattery ? 75 : 38)
        repeat: true
        running: !root.paused && root.visible && root.width > 0 && root.height > 0
        onTriggered: {
            if (!root.sceneReady) root.initScene()

            const dt = interval / 33.0
            root.t += 0.022 * dt

            const arr = root.bars || []
            const bRaw = root.bandAvg(arr, 0, 7)
            const mRaw = root.bandAvg(arr, 7, 26)
            const hRaw = root.bandAvg(arr, 26, 54)
            root.smoothBass += (bRaw - root.smoothBass) * Math.min(0.65, 0.24 * dt)
            root.smoothMid  += (mRaw - root.smoothMid)  * Math.min(0.60, 0.20 * dt)
            root.smoothHigh += (hRaw - root.smoothHigh) * Math.min(0.60, 0.22 * dt)

            const gSpd = root.cfgGridSpeed
            root.scrollZ = (root.scrollZ + (0.022 + root.smoothBass * 0.044) * gSpd * dt) % 1.0
            root.sunPhase = (root.sunPhase + (0.014 + root.smoothBass * 0.018) * root.cfgSunStripeSpeed * dt) % 1.0

            const cols = 25
            let maxSpec = 0
            for (let i = 0; i < cols; i++) {
                const dist = Math.abs(i / (cols - 1) - 0.5) * 2.0
                const idx = arr.length > 0 ? Math.min(arr.length - 1, Math.floor(dist * (arr.length * 0.72))) : 0
                const target = arr.length > 0 ? ((arr[idx] || 0) / 100.0) : 0
                root.smoothSpec[i] += (target - root.smoothSpec[i]) * Math.min(0.65, 0.26 * dt)
                if (root.smoothSpec[i] > maxSpec) maxSpec = root.smoothSpec[i]
            }
            root.hasAudio = (maxSpec > 0.015)

            if (root.cfgShowClouds) {
                for (let i = 0; i < root.clouds.length; i++) {
                    const c = root.clouds[i]
                    c.u += c.spd * dt
                    if (c.u > 1.28) c.u = -0.28
                }
            }

            for (let i = 0; i < root.lanePulses.length; i++) {
                const p = root.lanePulses[i]
                p.z += (p.spd + root.smoothBass * 0.026) * gSpd * dt
                if (p.z > 1.12) {
                    p.z = -0.05
                    p.col = Math.floor(Math.random() * cols)
                    p.isCyan = Math.random() < 0.52
                }
            }

            const tx = (!root.hasWindows && root.cursorActive) ? ((root.cursorX / Math.max(1, root.width)) - 0.5) : 0
            const ty = (!root.hasWindows && root.cursorActive) ? ((root.cursorY / Math.max(1, root.height)) - 0.5) : 0
            root.parX += (tx - root.parX) * Math.min(0.4, 0.08 * dt)
            root.parY += (ty - root.parY) * Math.min(0.4, 0.08 * dt)

            if (root.cfgSunStripeSpeed > 0) sunCanvas.requestPaint()
            if (root.cfgShowClouds || root.hasAudio) skyDynCanvas.requestPaint()
            gridCanvas.requestPaint()
        }
    }
}
