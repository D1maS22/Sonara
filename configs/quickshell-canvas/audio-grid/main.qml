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
    property string powerProfile: "balanced"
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

    function drawPalmOnCtx(ctx, baseX, baseY, crownX, crownY, scale, rimRgb, facingSign, variant) {
        const fillCol = "#05020b"
        const v = variant || 0
        const rgb = Array.isArray(rimRgb) ? rimRgb : root.neonCyan

        // 1. Геометрия ствола
        const ctrlX = baseX + (crownX - baseX) * 0.24 - facingSign * (28 + (v % 2) * 14) * scale
        const ctrlY = baseY + (crownY - baseY) * 0.56

        const steps = 34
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

            const flare = s < 0.14 ? Math.pow(1.0 - s / 0.14, 2.0) * 6.5 : 0.0
            const baseHalf = (15.5 * Math.pow(1.0 - s, 1.50) + 4.4 + flare) * scale
            const notch = (i > 2 && i < steps - 1) ? ((i % 2 === 0) ? 1.07 : 0.94) : 1.0
            const halfW = baseHalf * notch
            leftPts.push({ x: px - nx * halfW, y: py - ny * halfW })
            rightPts.push({ x: px + nx * halfW, y: py + ny * halfW })
        }

        function addFeatherBlade(lx, ly, utx, uty, dirX, dirY, gravPull, bLen, hw) {
            const dLen = Math.sqrt(dirX * dirX + dirY * dirY) || 1
            const l0x = dirX / dLen
            const l0y = dirY / dLen

            let tx = l0x * 0.72
            let ty = l0y * 0.72 + gravPull
            const tLen = Math.sqrt(tx * tx + ty * ty) || 1
            tx /= tLen; ty /= tLen

            const bx = lx + tx * bLen
            const by = ly + ty * bLen
            const mx = lx + l0x * bLen * 0.42
            const my = ly + l0y * bLen * 0.42

            let px = -l0y
            let py = l0x
            if (px * utx + py * uty < 0) { px = -px; py = -py }

            const b1x = lx - utx * hw, b1y = ly - uty * hw
            const b2x = lx + utx * hw, b2y = ly + uty * hw
            const c1x = mx - px * hw * 0.46, c1y = my - py * hw * 0.46
            const c2x = mx + px * hw * 0.46, c2y = my + py * hw * 0.46

            ctx.moveTo(b1x, b1y)
            ctx.quadraticCurveTo(c1x, c1y, bx, by)
            ctx.quadraticCurveTo(c2x, c2y, b2x, b2y)
            ctx.closePath()
        }

        const frondDefs = [
            { ang: -2.18, len: 162, arch: 40, droop:  6, mode: "up",   wDown: 28, wUp: 24, cnt: 42 },
            { ang: -1.80, len: 158, arch: 30, droop:  0, mode: "up",   wDown: 26, wUp: 24, cnt: 42 },
            { ang: -1.36, len: 156, arch: 32, droop:  2, mode: "up",   wDown: 26, wUp: 24, cnt: 42 },
            { ang: -0.96, len: 166, arch: 44, droop: 10, mode: "up",   wDown: 28, wUp: 24, cnt: 42 },

            { ang: -2.62, len: 196, arch: 68, droop: 36, mode: "side", wDown: 48, wUp: 22, cnt: 50 },
            { ang: -3.02, len: 192, arch: 58, droop: 64, mode: "side", wDown: 52, wUp: 18, cnt: 50 },
            { ang: -0.52, len: 198, arch: 70, droop: 38, mode: "side", wDown: 48, wUp: 22, cnt: 50 },
            { ang: -0.12, len: 194, arch: 60, droop: 66, mode: "side", wDown: 52, wUp: 18, cnt: 50 },

            { ang:  2.72, len: 166, arch: 46, droop: 62, mode: "low",  wDown: 44, wUp: 16, cnt: 44 },
            { ang:  2.26, len: 148, arch: 34, droop: 52, mode: "low",  wDown: 34, wUp: 18, cnt: 40 },
            { ang:  0.42, len: 168, arch: 46, droop: 64, mode: "low",  wDown: 44, wUp: 16, cnt: 44 },
            { ang:  0.88, len: 150, arch: 34, droop: 52, mode: "low",  wDown: 34, wUp: 18, cnt: 40 }
        ]

        function paintCrown(fillStyle) {
            ctx.fillStyle = fillStyle
            ctx.beginPath()
            ctx.arc(crownX, crownY + 2 * scale, 11.0 * scale, 0, Math.PI * 2)
            ctx.fill()

            for (let fi = 0; fi < frondDefs.length; fi++) {
                const fd = frondDefs[fi]
                const jitterAng = Math.sin(fi * 2.3 + v * 1.7) * 0.065
                const jitterLen = 1.0 + Math.cos(fi * 1.9 + v * 2.1) * 0.06
                const a = fd.ang + jitterAng
                const flen = fd.len * scale * jitterLen
                const tipX = crownX + Math.cos(a) * flen
                const tipY = crownY + Math.sin(a) * flen + fd.droop * scale
                const midX = crownX + Math.cos(a) * (flen * 0.46)
                const midY = crownY + Math.sin(a) * (flen * 0.46) - fd.arch * scale

                const coreN = 18
                const coreTop = []
                const coreBot = []
                for (let ci = 0; ci <= coreN; ci++) {
                    const u = ci / coreN
                    const inv = 1.0 - u
                    const sx = inv * inv * crownX + 2 * inv * u * midX + u * u * tipX
                    const sy = inv * inv * crownY + 2 * inv * u * midY + u * u * tipY
                    const stx = 2 * inv * (midX - crownX) + 2 * u * (tipX - midX)
                    const sty = 2 * inv * (midY - crownY) + 2 * u * (tipY - midY)
                    const slen = Math.sqrt(stx * stx + sty * sty) || 1
                    let dnx = -sty / slen
                    let dny = stx / slen
                    if (dny < 0) { dnx = -dnx; dny = -dny }

                    const env = Math.pow(Math.sin(Math.pow(u, 0.72) * Math.PI), 0.72)
                    const baseSpine = 2.6 * (1.0 - u * 0.80) * scale
                    const dCore = baseSpine + env * fd.wDown * 0.44 * scale
                    const uCore = baseSpine + env * fd.wUp * (fd.mode === "up" ? 0.42 : 0.34) * scale

                    coreBot.push({ x: sx + dnx * dCore, y: sy + dny * dCore })
                    coreTop.push({ x: sx - dnx * uCore, y: sy - dny * uCore })
                }

                ctx.beginPath()
                for (let ci = 0; ci <= coreN; ci++) {
                    if (ci === 0) ctx.moveTo(coreTop[ci].x, coreTop[ci].y)
                    else ctx.lineTo(coreTop[ci].x, coreTop[ci].y)
                }
                for (let ci = coreN; ci >= 0; ci--) ctx.lineTo(coreBot[ci].x, coreBot[ci].y)
                ctx.closePath()
                ctx.fill()

                ctx.beginPath()
                const cnt = fd.cnt
                for (let li = 0; li < cnt; li++) {
                    const u = 0.04 + (li / Math.max(1, cnt - 1)) * 0.94
                    const inv = 1.0 - u
                    const lx = inv * inv * crownX + 2 * inv * u * midX + u * u * tipX
                    const ly = inv * inv * crownY + 2 * inv * u * midY + u * u * tipY

                    const stx = 2 * inv * (midX - crownX) + 2 * u * (tipX - midX)
                    const sty = 2 * inv * (midY - crownY) + 2 * u * (tipY - midY)
                    const slen = Math.sqrt(stx * stx + sty * sty) || 1
                    const utx = stx / slen
                    const uty = sty / slen

                    let dnx = -uty
                    let dny = utx
                    if (dny < 0) { dnx = -dnx; dny = -dny }

                    const env = Math.pow(Math.sin(Math.pow(u, 0.72) * Math.PI), 0.72)
                    const clump = 0.76 + 0.36 * Math.pow(0.5 + 0.5 * Math.sin(li * 1.18 + fi * 2.1 + v * 1.3), 1.35)
                    const micro = 0.90 + 0.20 * (0.5 + 0.5 * Math.sin(li * 4.3 + fi * 1.7))
                    const lenMod = clump * micro
                    const tipPull = (1.0 - u) * 0.22

                    const dLen = (7.0 + env * fd.wDown * 1.18) * scale * lenMod
                    const dHw = (2.2 + env * 2.2) * scale
                    const fwdD = fd.mode === "up" ? 0.74 : (0.58 + u * 0.22)
                    const sprD = fd.mode === "up" ? 0.68 : 0.78
                    const gravD = fd.mode === "up" ? 0.16 : (0.34 + tipPull)
                    addFeatherBlade(lx, ly, utx, uty, utx * fwdD + dnx * sprD, uty * fwdD + dny * sprD, gravD, dLen, dHw)

                    const uLen = (5.0 + env * fd.wUp * (fd.mode === "up" ? 1.12 : 0.92)) * scale * (0.82 + 0.28 * (0.5 + 0.5 * Math.cos(li * 1.35 + fi * 1.9)))
                    const uHw = (1.9 + env * 1.8) * scale
                    const fwdU = fd.mode === "up" ? 0.74 : 0.84
                    const sprU = fd.mode === "up" ? 0.68 : 0.44
                    const gravU = fd.mode === "up" ? 0.12 : 0.08
                    addFeatherBlade(lx, ly, utx, uty, utx * fwdU - dnx * sprU, uty * fwdU - dny * sprU, gravU, uLen, uHw)
                }
                ctx.fill()
            }
        }

        ctx.save()
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        // ПРОХОД 1 (контровой неон): сначала ствол, затем крона со сдвигом к солнцу
        const rimSide = (facingSign > 0) ? rightPts : leftPts
        const trunkRimGrad = ctx.createLinearGradient(0, crownY, 0, baseY)
        trunkRimGrad.addColorStop(0.00, root.rgbaStr(rgb, 0.54))
        trunkRimGrad.addColorStop(0.55, root.rgbaStr(rgb, 0.36))
        trunkRimGrad.addColorStop(1.00, root.rgbaStr(rgb, 0.20))

        ctx.beginPath()
        for (let i = 0; i < rimSide.length; i++) {
            const rx = rimSide[i].x + facingSign * 1.1 * scale
            const ry = rimSide[i].y
            if (i === 0) ctx.moveTo(rx, ry)
            else ctx.lineTo(rx, ry)
        }
        ctx.strokeStyle = trunkRimGrad
        ctx.lineWidth = 2.2 * scale
        ctx.stroke()

        // Односторонний контровой свет строго на солнечной половине кроны (в продолжение ствола)
        const rSpan = 215 * scale
        const crownRimGrad = ctx.createLinearGradient(
            crownX + facingSign * rSpan, crownY,
            crownX - facingSign * 4 * scale, crownY
        )
        crownRimGrad.addColorStop(0.00, root.rgbaStr(rgb, 0.72))
        crownRimGrad.addColorStop(0.55, root.rgbaStr(rgb, 0.46))
        crownRimGrad.addColorStop(0.86, root.rgbaStr(rgb, 0.16))
        crownRimGrad.addColorStop(1.00, root.rgbaStr(rgb, 0.00))

        ctx.save()
        ctx.translate(facingSign * 1.9 * scale, 0.0)
        paintCrown(crownRimGrad)
        ctx.restore()

        // ПРОХОД 2 (чистый тёмный силуэт поверх — перекрывает всё лишнее, оставляя ровный контур)
        ctx.beginPath()
        for (let i = 0; i < leftPts.length; i++) {
            if (i === 0) ctx.moveTo(leftPts[i].x, leftPts[i].y)
            else ctx.lineTo(leftPts[i].x, leftPts[i].y)
        }
        for (let i = rightPts.length - 1; i >= 0; i--) ctx.lineTo(rightPts[i].x, rightPts[i].y)
        ctx.closePath()
        ctx.fillStyle = fillCol
        ctx.fill()

        paintCrown(fillCol)

        ctx.restore()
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
        width: Math.max(4, Math.round(root.width * 0.36))
        height: Math.max(4, root.height)
        x: Math.round(-16 - root.parX * 48)
        y: 0
        antialiasing: true
        transform: Rotation {
            origin.x: 16
            origin.y: palmLeftCanvas.height
            angle: Math.sin(root.t * 0.82) * 0.85 + root.parX * 1.4
        }
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 4 || height <= 4) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const pScale = Math.min(root.width / 1920.0, root.height / 1080.0)
            root.drawPalmOnCtx(
                ctx,
                width * 0.20, height + 36,
                width * 0.58, height * 0.44,
                0.76 * pScale, root.neonPink, 1, 1
            )
            root.drawPalmOnCtx(
                ctx,
                width * 0.02, height + 44,
                width * 0.34, height * 0.22,
                1.12 * pScale, root.neonCyan, 1, 0
            )
        }
    }

    Canvas {
        id: palmRightCanvas
        visible: root.cfgShowPalms
        width: Math.max(4, Math.round(root.width * 0.36))
        height: Math.max(4, root.height)
        x: Math.round(root.width - width + 16 - root.parX * 48)
        y: 0
        antialiasing: true
        transform: Rotation {
            origin.x: palmRightCanvas.width - 16
            origin.y: palmRightCanvas.height
            angle: -Math.sin(root.t * 0.76 + 1.6) * 0.85 + root.parX * 1.4
        }
        onAvailableChanged: if (available) requestPaint()

        onPaint: {
            if (!available || width <= 4 || height <= 4) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const pScale = Math.min(root.width / 1920.0, root.height / 1080.0)
            root.drawPalmOnCtx(
                ctx,
                width * 0.80, height + 36,
                width * 0.42, height * 0.47,
                0.72 * pScale, root.neonCyan, -1, 3
            )
            root.drawPalmOnCtx(
                ctx,
                width * 0.98, height + 44,
                width * 0.66, height * 0.25,
                1.08 * pScale, root.neonPink, -1, 2
            )
        }
    }

    Timer {
        interval: {
            if (root.powerProfile === "performance") return root.onBattery ? 38 : 18
            if (root.onBattery) return root.hasWindows ? 90 : 70
            return root.hasWindows ? 45 : 30
        }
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
