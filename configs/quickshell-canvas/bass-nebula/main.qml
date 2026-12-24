// @title: Бас-Аура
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

    readonly property real cfgRingIntensity: cfgNum("ringIntensity", 1.0)
    readonly property real cfgNebulaGlow: cfgNum("nebulaGlow", 1.0)
    readonly property real cfgSparkSpeed: cfgNum("sparkSpeed", 1.0)
    readonly property bool cfgShockwaves: cfgBool("shockwaves", true)
    readonly property bool cfgCursorGravity: cfgBool("cursorGravity", true)

    readonly property bool hasWindows: !!(winRects && winRects.length > 0)

    property real t: 0
    property int frameCount: 0
    property real sBass: 0
    property real slowBass: 0
    property real sMid: 0
    property real sHigh: 0
    property real orbCurX: width * 0.5
    property real orbCurY: height * 0.5

    property var colMain: [160, 130, 255]
    property var colWarm: [235, 110, 225]
    property var colCool: [95, 185, 255]
    property var colBright: [215, 195, 255]

    property var specRing: []
    property var sparks: []
    property var waves: []
    property real waveCooldown: 0
    property real idleWaveTimer: 1.5
    property bool sceneReady: false

    Component.onCompleted: {
        updatePalette()
        initScene()
    }
    onAccentChanged: updatePalette()
    onCfgChanged: {
        if (!sceneReady) return
        if (!cfgShockwaves) waves = []
        bgCanvas.requestPaint()
        fgCanvas.requestPaint()
    }

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function hsvRgb(hueOffset, satMult, valMult) {
        const baseH = root.accent.hsvHue < 0 ? 0.68 : root.accent.hsvHue
        const h = ((baseH + hueOffset) % 1.0 + 1.0) % 1.0
        const baseS = Math.max(0.58, root.accent.hsvSaturation)
        const s = clamp(baseS * satMult, 0.45, 1.0)
        const v = clamp(Math.max(0.84, root.accent.hsvValue) * valMult, 0.55, 1.0)
        const c = Qt.hsva(h, s, v, 1.0)
        return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)]
    }

    function rgbaStr(rgb, a) {
        return "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + clamp(a, 0, 1).toFixed(2) + ")"
    }

    function updatePalette() {
        colMain = hsvRgb(0.00, 1.15, 1.05)
        colWarm = hsvRgb(0.11, 1.20, 1.05)
        colCool = hsvRgb(-0.12, 1.15, 1.02)
        colBright = hsvRgb(0.02, 0.78, 1.18)
    }

    function bandAvg(from, to) {
        const arr = bars || []
        if (arr.length === 0) return 0
        const a = Math.min(arr.length - 1, from)
        const b = Math.min(arr.length, to)
        if (b <= a) return 0
        let sum = 0
        for (let i = a; i < b; i++) sum += (arr[i] || 0)
        return sum / ((b - a) * 100.0)
    }

    function initScene() {
        const sr = []
        for (let i = 0; i < 64; i++) sr.push(0)
        specRing = sr

        const sp = []
        for (let i = 0; i < 72; i++) {
            const layer = i % 3
            const baseR = layer === 0 ? (0.16 + Math.random() * 0.16)
                        : (layer === 1 ? (0.28 + Math.random() * 0.22)
                                       : (0.42 + Math.random() * 0.34))
            sp.push({
                layer: layer,
                radFrac: baseR,
                ecc: 0.42 + Math.random() * 0.52,
                rot: Math.random() * Math.PI * 2,
                theta: Math.random() * Math.PI * 2,
                omega: (0.005 + Math.random() * 0.013) * (i % 2 === 0 ? 1 : -1),
                size: 1.0 + Math.random() * 1.8,
                px: 0, py: 0, ox: 0, oy: 0
            })
        }
        sparks = sp
        waves = []
        sceneReady = true
    }

    function spawnWave(strength, layer) {
        if (waves.length >= 5) waves.shift()
        waves.push({
            progress: 0.0,
            strength: clamp(strength, 0.25, 1.0),
            layer: layer
        })
    }

    // ---------- СЛОЙ 1 (0.35x): туманность и ядро ----------
    Canvas {
        id: bgCanvas
        readonly property real rs: 0.35
        width: Math.max(1, Math.round(root.width * rs))
        height: Math.max(1, Math.round(root.height * rs))
        x: 0
        y: 0
        smooth: true
        transform: Scale {
            xScale: root.width / Math.max(1, bgCanvas.width)
            yScale: root.height / Math.max(1, bgCanvas.height)
        }

        onPaint: {
            if (!available || width <= 0 || height <= 0 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const minDim = Math.min(W, H)
            const t = root.t
            const b = root.sBass
            const m = root.sMid
            const hi = root.sHigh
            const glow = root.cfgNebulaGlow

            const activeCur = root.cursorActive && !root.hasWindows && root.cfgCursorGravity
            const cx = W * 0.5 + (activeCur ? (root.orbCurX * rs - W * 0.5) * 0.05 : 0)
            const cy = H * 0.5 + (activeCur ? (root.orbCurY * rs - H * 0.5) * 0.05 : 0)

            ctx.globalCompositeOperation = "source-over"
            ctx.fillStyle = "#05060b"
            ctx.fillRect(0, 0, W, H)

            ctx.globalCompositeOperation = "lighter"

            const clouds = [
                { x: W * (0.30 + 0.14 * Math.sin(t * 0.65)), y: H * (0.38 + 0.16 * Math.cos(t * 0.50)), r: minDim * (0.58 + b * 0.24), col: root.colMain, a: (0.30 + b * 0.28) * glow },
                { x: W * (0.70 + 0.14 * Math.cos(t * 0.55)), y: H * (0.62 + 0.15 * Math.sin(t * 0.72)), r: minDim * (0.54 + m * 0.22), col: root.colWarm, a: (0.26 + m * 0.26) * glow },
                { x: W * (0.52 + 0.20 * Math.sin(t * 0.40 + 2.1)), y: H * (0.28 + 0.16 * Math.cos(t * 0.80)), r: minDim * (0.46 + hi * 0.22), col: root.colCool, a: (0.22 + hi * 0.24) * glow },
                { x: root.orbCurX * rs, y: root.orbCurY * rs, r: minDim * (0.28 + b * 0.20), col: root.colMain, a: (0.22 + b * 0.24) * glow }
            ]

            for (let i = 0; i < clouds.length; i++) {
                const c = clouds[i]
                const g = ctx.createRadialGradient(c.x, c.y, 2, c.x, c.y, c.r)
                g.addColorStop(0.0, root.rgbaStr(c.col, c.a))
                g.addColorStop(0.48, root.rgbaStr(c.col, c.a * 0.35))
                g.addColorStop(1.0, "rgba(0,0,0,0)")
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.arc(c.x, c.y, c.r, 0, Math.PI * 2)
                ctx.fill()
            }

            const coreR = minDim * (0.16 + b * 0.085)
            const coreG = ctx.createRadialGradient(cx, cy, 1, cx, cy, coreR)
            coreG.addColorStop(0.00, "rgba(255,255,255," + root.clamp((0.38 + b * 0.42) * Math.min(1.3, glow), 0, 1).toFixed(2) + ")")
            coreG.addColorStop(0.28, root.rgbaStr(root.colMain, (0.48 + b * 0.32) * glow))
            coreG.addColorStop(0.70, root.rgbaStr(root.colCool, (0.16 + m * 0.14) * glow))
            coreG.addColorStop(1.00, "rgba(0,0,0,0)")
            ctx.fillStyle = coreG
            ctx.beginPath()
            ctx.arc(cx, cy, coreR, 0, Math.PI * 2)
            ctx.fill()

            ctx.globalCompositeOperation = "source-over"
        }
    }

    // ---------- СЛОЙ 2 (0.72x): лучи, 3 жидких кольца, ударные волны и искры ----------
    Canvas {
        id: fgCanvas
        readonly property real rs: 0.72
        width: Math.max(1, Math.round(root.width * rs))
        height: Math.max(1, Math.round(root.height * rs))
        x: 0
        y: 0
        smooth: true
        antialiasing: true
        transform: Scale {
            xScale: root.width / Math.max(1, fgCanvas.width)
            yScale: root.height / Math.max(1, fgCanvas.height)
        }

        function traceClosedSmooth(ctx, pts) {
            const n = pts.length
            if (n < 3) return
            const firstMidX = (pts[n - 1].x + pts[0].x) * 0.5
            const firstMidY = (pts[n - 1].y + pts[0].y) * 0.5
            ctx.beginPath()
            ctx.moveTo(firstMidX, firstMidY)
            for (let i = 0; i < n; i++) {
                const p0 = pts[i]
                const p1 = pts[(i + 1) % n]
                ctx.quadraticCurveTo(p0.x, p0.y, (p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5)
            }
            ctx.closePath()
        }

        onPaint: {
            if (!available || width <= 0 || height <= 0 || !root.sceneReady) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const minDim = Math.min(W, H)
            const t = root.t
            const b = root.sBass
            const hi = root.sHigh
            const rAmp = root.cfgRingIntensity

            const activeCur = root.cursorActive && !root.hasWindows && root.cfgCursorGravity
            const cx = W * 0.5 + (activeCur ? (root.orbCurX * rs - W * 0.5) * 0.05 : 0)
            const cy = H * 0.5 + (activeCur ? (root.orbCurY * rs - H * 0.5) * 0.05 : 0)

            ctx.clearRect(0, 0, W, H)
            ctx.globalCompositeOperation = "lighter"

            const rayCount = 16
            const rayLen = minDim * (0.21 + b * 0.13 + hi * 0.11)
            ctx.beginPath()
            for (let ri = 0; ri < rayCount; ri++) {
                const ang = (ri / rayCount) * Math.PI * 2 + t * 0.16
                const len = rayLen * (0.75 + 0.35 * Math.sin(t * 2.0 + ri * 1.3))
                ctx.moveTo(cx, cy)
                ctx.lineTo(cx + Math.cos(ang) * len, cy + Math.sin(ang) * len)
            }
            ctx.strokeStyle = root.rgbaStr(root.colMain, 0.12 + hi * 0.18)
            ctx.lineWidth = 1.2 + b * 1.0
            ctx.stroke()

            ctx.beginPath()
            for (let ri = 0; ri < rayCount; ri++) {
                const ang = (ri / rayCount) * Math.PI * 2 + t * 0.16
                const len = rayLen * 0.48
                ctx.moveTo(cx, cy)
                ctx.lineTo(cx + Math.cos(ang) * len, cy + Math.sin(ang) * len)
            }
            ctx.strokeStyle = root.rgbaStr(root.colBright, 0.18 + hi * 0.22)
            ctx.lineWidth = 0.9
            ctx.stroke()

            const n = root.specRing.length
            const ringDefs = [
                { base: 0.155, specAmp: 0.085, idleAmp: 0.012, freq1: 3, freq2: 5, spd:  1.1, col: root.colMain, w: 1.7, fillA: 0.07, alpha: 0.72 },
                { base: 0.235, specAmp: 0.145, idleAmp: 0.016, freq1: 4, freq2: 7, spd: -0.8, col: root.colWarm, w: 1.5, fillA: 0.04, alpha: 0.60 },
                { base: 0.335, specAmp: 0.095, idleAmp: 0.020, freq1: 5, freq2: 8, spd:  0.6, col: root.colCool, w: 1.1, fillA: 0.00, alpha: 0.42 }
            ]

            for (let ri = 0; ri < ringDefs.length; ri++) {
                const rd = ringDefs[ri]
                const pts = []
                for (let i = 0; i < n; i++) {
                    const ang = (i / n) * Math.PI * 2 - Math.PI * 0.5
                    const sv = root.specRing[i] || 0
                    const idleWave =
                        (Math.sin(ang * rd.freq1 + t * rd.spd * 1.4) * rd.idleAmp +
                         Math.cos(ang * rd.freq2 - t * rd.spd * 0.9) * (rd.idleAmp * 0.6)) * rAmp
                    const rad = minDim * (rd.base + b * 0.035 * rAmp + idleWave + sv * rd.specAmp * rAmp)
                    pts.push({
                        x: cx + Math.cos(ang) * rad,
                        y: cy + Math.sin(ang) * rad
                    })
                }

                traceClosedSmooth(ctx, pts)

                if (rd.fillA > 0) {
                    ctx.fillStyle = root.rgbaStr(rd.col, rd.fillA + b * 0.07)
                    ctx.fill()
                }
                ctx.strokeStyle = root.rgbaStr(rd.col, (rd.alpha * 0.30) + b * 0.20)
                ctx.lineWidth = rd.w * 3.4
                ctx.stroke()

                ctx.strokeStyle = root.rgbaStr(rd.col, rd.alpha + b * 0.25)
                ctx.lineWidth = rd.w + b * 0.6
                ctx.stroke()
            }

            const layerCols = [root.colMain, root.colWarm, root.colCool]
            if (root.cfgShockwaves) {
                for (let i = 0; i < root.waves.length; i++) {
                    const w = root.waves[i]
                    const ease = 1.0 - Math.pow(1.0 - w.progress, 2.0)
                    const rad = minDim * (0.14 + ease * 0.72)
                    const a = Math.pow(1.0 - w.progress, 1.5) * (0.48 * w.strength)
                    const col = layerCols[w.layer % 3]

                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, 0, Math.PI * 2)
                    ctx.strokeStyle = root.rgbaStr(col, a * 0.42)
                    ctx.lineWidth = 4.0 * (1.0 - w.progress * 0.6)
                    ctx.stroke()

                    ctx.strokeStyle = root.rgbaStr(root.colBright, a)
                    ctx.lineWidth = 1.1
                    ctx.stroke()
                }
            }

            ctx.lineCap = "round"
            for (let li = 0; li < 3; li++) {
                const col = layerCols[li]

                ctx.beginPath()
                for (let i = 0; i < root.sparks.length; i++) {
                    const s = root.sparks[i]
                    if (s.layer !== li) continue
                    const px = s.px * rs
                    const py = s.py * rs
                    const ox = s.ox * rs
                    const oy = s.oy * rs
                    const dx = px - ox
                    const dy = py - oy
                    const d2 = dx * dx + dy * dy
                    if (d2 > 0.25 && d2 < 1600) {
                        ctx.moveTo(ox - dx * 1.5, oy - dy * 1.5)
                        ctx.lineTo(px, py)
                    }
                }
                ctx.strokeStyle = root.rgbaStr(col, 0.34 + hi * 0.24)
                ctx.lineWidth = 1.2
                ctx.stroke()

                ctx.beginPath()
                for (let i = 0; i < root.sparks.length; i++) {
                    const s = root.sparks[i]
                    if (s.layer !== li) continue
                    const px = s.px * rs
                    const py = s.py * rs
                    const rad = s.size * (1.7 + b * 0.5) * rs
                    ctx.moveTo(px + rad, py)
                    ctx.arc(px, py, rad, 0, Math.PI * 2)
                }
                ctx.fillStyle = root.rgbaStr(col, 0.32 + hi * 0.18)
                ctx.fill()
            }

            ctx.beginPath()
            for (let i = 0; i < root.sparks.length; i++) {
                const s = root.sparks[i]
                const px = s.px * rs
                const py = s.py * rs
                const rad = Math.max(0.8, s.size * 0.65 * rs)
                ctx.moveTo(px + rad, py)
                ctx.arc(px, py, rad, 0, Math.PI * 2)
            }
            ctx.fillStyle = "rgba(255,255,255," + Math.min(0.95, 0.72 + hi * 0.25).toFixed(2) + ")"
            ctx.fill()

            ctx.globalCompositeOperation = "source-over"
        }
    }

    Timer {
        interval: {
            if (root.powerProfile === "performance") return root.onBattery ? 38 : 20
            if (root.onBattery) return root.hasWindows ? 90 : 70
            return root.hasWindows ? 45 : 30
        }
        repeat: true
        running: !root.paused && root.visible && root.width > 0 && root.height > 0
        onTriggered: {
            if (!root.sceneReady) root.initScene()

            const dt = interval / 33.0
            root.t += 0.020 * dt
            root.frameCount++

            const instBass = root.bandAvg(0, 8)
            const instMid  = root.bandAvg(8, 28)
            const instHigh = root.bandAvg(28, 56)

            root.sBass += (instBass - root.sBass) * Math.min(0.65, 0.26 * dt)
            root.slowBass += (instBass - root.slowBass) * Math.min(0.25, 0.06 * dt)
            root.sMid  += (instMid  - root.sMid)  * Math.min(0.60, 0.22 * dt)
            root.sHigh += (instHigh - root.sHigh) * Math.min(0.60, 0.24 * dt)

            if (root.cfgShockwaves) {
                root.waveCooldown = Math.max(0, root.waveCooldown - 0.033 * dt)
                const beatDelta = instBass - root.slowBass
                if (beatDelta > 0.12 && instBass > 0.20 && root.waveCooldown <= 0) {
                    root.spawnWave(0.45 + instBass * 0.55, Math.floor(Math.random() * 3))
                    root.waveCooldown = 0.28
                    root.idleWaveTimer = 2.6
                } else {
                    root.idleWaveTimer -= 0.033 * dt
                    if (root.idleWaveTimer <= 0) {
                        root.spawnWave(0.32, 0)
                        root.idleWaveTimer = 3.2
                    }
                }
                for (let i = root.waves.length - 1; i >= 0; i--) {
                    const w = root.waves[i]
                    w.progress += (0.011 + root.sBass * 0.012) * dt
                    if (w.progress >= 1.0) root.waves.splice(i, 1)
                }
            }

            const arr = root.bars || []
            const n = root.specRing.length
            for (let i = 0; i < n; i++) {
                const sym = Math.abs((i / n) * 2.0 - 1.0)
                const idx = arr.length > 0 ? Math.min(arr.length - 1, Math.floor(sym * arr.length * 0.75)) : 0
                const target = arr.length > 0 ? ((arr[idx] || 0) / 100.0) : 0
                root.specRing[i] += (target - root.specRing[i]) * Math.min(0.65, 0.28 * dt)
            }

            const activeCur = root.cursorActive && !root.hasWindows && root.cfgCursorGravity
            const tx = activeCur ? root.cursorX : (root.width * (0.5 + 0.14 * Math.cos(root.t * 0.7)))
            const ty = activeCur ? root.cursorY : (root.height * (0.5 + 0.12 * Math.sin(root.t * 0.55)))
            root.orbCurX += (tx - root.orbCurX) * Math.min(0.4, 0.09 * dt)
            root.orbCurY += (ty - root.orbCurY) * Math.min(0.4, 0.09 * dt)

            const W = root.width
            const H = root.height
            const minDim = Math.min(W, H)
            const cx = W * 0.5 + (activeCur ? (root.orbCurX - W * 0.5) * 0.05 : 0)
            const cy = H * 0.5 + (activeCur ? (root.orbCurY - H * 0.5) * 0.05 : 0)
            const breathe = 1.0 + root.sBass * 0.22
            const rotDrift = root.t * 0.06
            const spMult = root.cfgSparkSpeed

            for (let i = 0; i < root.sparks.length; i++) {
                const s = root.sparks[i]
                s.theta += s.omega * (1.0 + root.sBass * 2.2 + root.sMid * 0.9) * spMult * dt
                const rx = s.radFrac * minDim * breathe
                const ry = rx * s.ecc
                const lx = Math.cos(s.theta) * rx
                const ly = Math.sin(s.theta) * ry
                const cr = Math.cos(s.rot + rotDrift)
                const sr = Math.sin(s.rot + rotDrift)
                let gx = cx + lx * cr - ly * sr
                let gy = cy + lx * sr + ly * cr

                if (activeCur) {
                    const dx = root.cursorX - gx
                    const dy = root.cursorY - gy
                    const d2 = dx * dx + dy * dy
                    if (d2 < 57600 && d2 > 4.0) {
                        const d = Math.sqrt(d2)
                        const f = 1.0 - d / 240.0
                        const pull = f * f * 34.0
                        gx += (dx / d) * pull - (dy / d) * f * 16.0
                        gy += (dy / d) * pull + (dx / d) * f * 16.0
                    }
                }

                s.ox = s.px === 0 ? gx : s.px
                s.oy = s.py === 0 ? gy : s.py
                s.px = gx
                s.py = gy
            }

            if (root.frameCount % 2 === 0 || root.frameCount <= 2) {
                bgCanvas.requestPaint()
            }
            fgCanvas.requestPaint()
        }
    }
}
