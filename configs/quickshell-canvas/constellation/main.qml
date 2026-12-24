// @title: Созвездие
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

    readonly property real cfgSpeed: cfgNum("speed", 1.0)
    readonly property real cfgLinkDist: cfgNum("linkDist", 1.0)
    readonly property bool cfgCursorLinks: cfgBool("cursorLinks", true)
    readonly property bool hasWindows: !!(winRects && winRects.length > 0)

    property var nodes: []
    property var waves: []
    property real smoothBass: 0
    property real prevBass: 0
    property real t: 0
    property real lastDt: 1.0

    onCfgChanged: cv.requestPaint()

    function initNodes(w, h) {
        const arr = []
        for (let i = 0; i < 62; i++) {
            arr.push({
                x: Math.random() * w,
                y: Math.random() * h,
                vx: (Math.random() - 0.5) * 0.75,
                vy: (Math.random() - 0.5) * 0.75,
                r: 1.6 + Math.random() * 2.0,
                p: Math.random() * Math.PI * 2
            })
        }
        nodes = arr
    }

    Timer {
        interval: {
            if (root.powerProfile === "performance") return root.onBattery ? 38 : 16
            if (root.onBattery) return root.hasWindows ? 85 : 66
            return root.hasWindows ? 42 : 28
        }
        repeat: true
        running: !root.paused && root.visible && root.width > 0 && root.height > 0
        onTriggered: {
            const dt = interval / 33.0
            root.lastDt = dt
            root.t += 0.033 * dt
            const arr = root.bars || []
            let bass = 0
            if (arr.length > 0) {
                const cnt = Math.min(6, arr.length)
                for (let i = 0; i < cnt; i++) bass += (arr[i] || 0)
                bass /= (cnt * 100.0)
            }
            root.smoothBass += (bass - root.smoothBass) * Math.min(0.65, 0.28 * dt)
            if (bass > 0.48 && (bass - root.prevBass) > 0.11 && root.waves.length < 4) {
                const useCur = root.cursorActive && root.cfgCursorLinks && !root.hasWindows
                const cx = useCur ? root.cursorX : (root.width * 0.5)
                const cy = useCur ? root.cursorY : (root.height * 0.5)
                root.waves.push({ x: cx, y: cy, r: 18, alpha: 0.55 + bass * 0.35 })
            }
            root.prevBass = bass
            cv.requestPaint()
        }
    }

    Canvas {
        id: cv
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            if (!available || width <= 0 || height <= 0) return
            if (root.nodes.length === 0) root.initNodes(width, height)

            const ctx = getContext("2d")
            const W = width
            const H = height
            const acc = root.accent
            const rA = Math.round(acc.r * 255)
            const gA = Math.round(acc.g * 255)
            const bA = Math.round(acc.b * 255)
            const bass = root.smoothBass
            const dt = root.lastDt

            const bgGrad = ctx.createRadialGradient(W * 0.5, H * 0.5, 40, W * 0.5, H * 0.5, Math.max(W, H) * 0.72)
            bgGrad.addColorStop(0, "rgba(" + Math.round(rA * 0.14) + "," + Math.round(gA * 0.14) + "," + Math.round(bA * 0.14) + ",1)")
            bgGrad.addColorStop(1, "#07080f")
            ctx.fillStyle = bgGrad
            ctx.fillRect(0, 0, W, H)

            for (let i = root.waves.length - 1; i >= 0; i--) {
                const wv = root.waves[i]
                wv.r += (11 + bass * 14) * dt
                wv.alpha *= Math.pow(0.93, dt)
                if (wv.alpha < 0.02 || wv.r > Math.max(W, H)) {
                    root.waves.splice(i, 1)
                    continue
                }
                ctx.beginPath()
                ctx.arc(wv.x, wv.y, wv.r, 0, Math.PI * 2)
                ctx.strokeStyle = "rgba(" + rA + "," + gA + "," + bA + "," + wv.alpha.toFixed(3) + ")"
                ctx.lineWidth = 2.0
                ctx.stroke()
            }

            const mx = root.cursorX
            const my = root.cursorY
            const hasCur = root.cursorActive && root.cfgCursorLinks && !root.hasWindows && mx >= 0 && my >= 0
            const spdBoost = (1.0 + bass * 2.4) * root.cfgSpeed * dt

            for (let i = 0; i < root.nodes.length; i++) {
                const nd = root.nodes[i]
                if (hasCur) {
                    const dx = mx - nd.x
                    const dy = my - nd.y
                    const d2 = dx * dx + dy * dy
                    if (d2 < 52000 && d2 > 4) {
                        const d = Math.sqrt(d2)
                        const force = d < 65 ? -0.42 : 0.12
                        nd.vx += (dx / d) * force * (1.0 - d / 230.0) * dt
                        nd.vy += (dy / d) * force * (1.0 - d / 230.0) * dt
                    }
                }
                const damp = Math.pow(0.985, dt)
                nd.vx *= damp
                nd.vy *= damp
                const sp = Math.sqrt(nd.vx * nd.vx + nd.vy * nd.vy)
                if (sp < 0.25) {
                    nd.vx += Math.cos(root.t + nd.p) * 0.04 * dt
                    nd.vy += Math.sin(root.t + nd.p) * 0.04 * dt
                } else if (sp > 2.6) {
                    nd.vx = (nd.vx / sp) * 2.6
                    nd.vy = (nd.vy / sp) * 2.6
                }

                nd.x += nd.vx * spdBoost
                nd.y += nd.vy * spdBoost
                if (nd.x < -20) nd.x = W + 20
                else if (nd.x > W + 20) nd.x = -20
                if (nd.y < -20) nd.y = H + 20
                else if (nd.y > H + 20) nd.y = -20
            }

            const maxDist = (175 + bass * 45) * root.cfgLinkDist
            const maxD2 = maxDist * maxDist
            const curDist = 210.0 * root.cfgLinkDist
            ctx.lineWidth = 1.0 + bass * 0.7

            for (let i = 0; i < root.nodes.length; i++) {
                const a = root.nodes[i]
                for (let j = i + 1; j < root.nodes.length; j++) {
                    const b = root.nodes[j]
                    const dx = a.x - b.x
                    const dy = a.y - b.y
                    const d2 = dx * dx + dy * dy
                    if (d2 < maxD2) {
                        const alpha = (1.0 - Math.sqrt(d2) / maxDist) * (0.28 + bass * 0.45)
                        ctx.beginPath()
                        ctx.moveTo(a.x, a.y)
                        ctx.lineTo(b.x, b.y)
                        ctx.strokeStyle = "rgba(" + rA + "," + gA + "," + bA + "," + alpha.toFixed(3) + ")"
                        ctx.stroke()
                    }
                }

                if (hasCur) {
                    const dx = mx - a.x
                    const dy = my - a.y
                    const d = Math.sqrt(dx * dx + dy * dy)
                    if (d < curDist) {
                        const ca = (1.0 - d / curDist) * 0.55
                        ctx.beginPath()
                        ctx.moveTo(a.x, a.y)
                        ctx.lineTo(mx, my)
                        ctx.strokeStyle = "rgba(255,255,255," + ca.toFixed(3) + ")"
                        ctx.stroke()
                    }
                }
            }

            for (let i = 0; i < root.nodes.length; i++) {
                const nd = root.nodes[i]
                const rad = nd.r + bass * 2.2
                ctx.beginPath()
                ctx.arc(nd.x, nd.y, rad, 0, Math.PI * 2)
                ctx.fillStyle = "rgba(" + rA + "," + gA + "," + bA + "," + (0.65 + bass * 0.35).toFixed(2) + ")"
                ctx.fill()
            }

            if (hasCur) {
                const cg = ctx.createRadialGradient(mx, my, 2, mx, my, 120 + bass * 40)
                cg.addColorStop(0, "rgba(" + rA + "," + gA + "," + bA + ",0.22)")
                cg.addColorStop(1, "rgba(" + rA + "," + gA + "," + bA + ",0)")
                ctx.fillStyle = cg
                ctx.beginPath()
                ctx.arc(mx, my, 120 + bass * 40, 0, Math.PI * 2)
                ctx.fill()
            }
        }
    }
}
