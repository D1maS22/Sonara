// @title: Амби-Сферы
import QtQuick

Item {
    id: root
    property var bars: []
    property color accent: "#b3c5ff"
    property color bg: "#000000"
    property real cursorX: -1
    property real cursorY: -1
    property bool cursorActive: false
    property bool paused: false
    property bool onBattery: false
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

    readonly property int cfgOrbCount: Math.round(clamp(cfgNum("orbCount", 88), 20, 180))
    readonly property real cfgBlurScale: clamp(cfgNum("blurScale", 1.0), 0.5, 2.0)
    readonly property real cfgColorSpeed: clamp(cfgNum("colorSpeed", 1.0), 0.2, 3.0)
    readonly property real cfgDriftFreedom: clamp(cfgNum("driftFreedom", 1.0), 0.3, 2.5)
    readonly property bool cfgCursorReact: cfgBool("cursorReact", true)

    // Данные об окнах, отступах рамы и зонах амбилайта
    property var winRects: []
    property var ambiTop: []
    property var ambiBottom: []
    property var ambiLeft: []
    property var ambiRight: []
    property bool ambiActive: false
    property var frameInsets: ({ l: 26, t: 26, r: 26, b: 26 })

    // Разброс вокруг базового акцента по HSV-кругу (0.42 ≈ 84% спектра, 0.50 = все 360°)
    readonly property real hueSpread: 0.42

    property var orbs: []
    property var freeCells: []
    property bool hadWindows: false

    // 0.0 = чёткие диски без ореола (пустой стол), 1.0 = мягкое размытие (при окнах)
    property real blurMix: 0.0

    // Скорость движения курсора для «размешивания» шариков
    property real prevCurX: -1
    property real prevCurY: -1
    property real curVx: 0
    property real curVy: 0

    onWinRectsChanged: rebuildGaps()
    onFrameInsetsChanged: rebuildGaps()
    onWidthChanged: rebuildGaps()
    onHeightChanged: rebuildGaps()
    onAccentChanged: retargetHsvPalette()
    onCfgOrbCountChanged: syncOrbCount()
    onCfgDriftFreedomChanged: {
        if (hadWindows && freeCells.length > 0) {
            for (let i = 0; i < orbs.length; i++) {
                const wp = pickLocalSlotPoint(orbs[i])
                orbs[i].wpX = wp.x
                orbs[i].wpY = wp.y
            }
        }
    }
    onCfgChanged: cv.requestPaint()

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function baseHue() {
        const h = root.accent.hsvHue
        const s = root.accent.hsvSaturation
        return (h < 0 || s < 0.08) ? 0.62 : h
    }

    function randomHsvFromBase() {
        const offset = (Math.random() - 0.5) * 2.0 * hueSpread
        const h = ((baseHue() + offset) % 1.0 + 1.0) % 1.0
        const isWarm = (h > 0.03 && h < 0.15)
        const s = isWarm ? (0.85 + Math.random() * 0.15) : (0.72 + Math.random() * 0.28)
        const v = isWarm ? (0.94 + Math.random() * 0.06) : (0.82 + Math.random() * 0.18)
        return { h: h, s: s, v: v }
    }

    function hsvToRgbObj(h, s, v) {
        const hn = ((h % 1.0) + 1.0) % 1.0
        const c = Qt.hsva(hn, clamp(s, 0.0, 1.0), clamp(v, 0.0, 1.0), 1.0)
        return {
            r: Math.round(c.r * 255),
            g: Math.round(c.g * 255),
            b: Math.round(c.b * 255)
        }
    }

    function retargetHsvPalette() {
        for (let i = 0; i < orbs.length; i++) {
            const p = randomHsvFromBase()
            orbs[i].th = p.h
            orbs[i].ts = p.s
            orbs[i].tv = p.v
            orbs[i].colorTimer = 30 + Math.random() * 65
        }
    }

    function parseHexRgb(hexStr) {
        if (!hexStr || typeof hexStr !== "string" || hexStr.length < 7) {
            return {
                r: Math.round(root.accent.r * 255),
                g: Math.round(root.accent.g * 255),
                b: Math.round(root.accent.b * 255)
            }
        }
        return {
            r: parseInt(hexStr.slice(1, 3), 16) || 0,
            g: parseInt(hexStr.slice(3, 5), 16) || 0,
            b: parseInt(hexStr.slice(5, 7), 16) || 0
        }
    }

    // Линейная интерполяция между соседними зонами массива амбилайта
    function sampleArrayLerp(arr, t) {
        if (!arr || arr.length === 0) {
            return {
                r: Math.round(root.accent.r * 255),
                g: Math.round(root.accent.g * 255),
                b: Math.round(root.accent.b * 255)
            }
        }
        const n = arr.length
        if (n === 1) return parseHexRgb(arr[0])
        const pos = clamp(t * n - 0.5, 0.0, n - 1.0)
        const i0 = Math.floor(pos)
        const i1 = Math.min(n - 1, i0 + 1)
        const f = pos - i0
        const c0 = parseHexRgb(arr[i0])
        if (i0 === i1 || f <= 0.001) return c0
        const c1 = parseHexRgb(arr[i1])
        return {
            r: c0.r + (c1.r - c0.r) * f,
            g: c0.g + (c1.g - c0.g) * f,
            b: c0.b + (c1.b - c0.b) * f
        }
    }

    // Плавный забор цвета по координате с пиксельным стыком углов и точным маппингом под edge_ambi
    function sampleAmbiAtCenter(cx, cy) {
        if (!root.ambiActive) {
            return {
                r: Math.round(root.accent.r * 255),
                g: Math.round(root.accent.g * 255),
                b: Math.round(root.accent.b * 255)
            }
        }
        const W = Math.max(1, root.width)
        const H = Math.max(1, root.height)

        const u = clamp((cx - W * 0.048) / (W * 0.904), 0.0, 1.0)
        const v = clamp((cy - H * 0.080) / (H * 0.840), 0.0, 1.0)

        const dTop = cy
        const dBot = H - cy
        const dLeft = cx
        const dRight = W - cx
        const dVert = Math.min(dTop, dBot)
        const dHoriz = Math.min(dLeft, dRight)

        const cVert = (dTop <= dBot)
            ? sampleArrayLerp(root.ambiTop, u)
            : sampleArrayLerp(root.ambiBottom, u)
        const cHoriz = (dLeft <= dRight)
            ? sampleArrayLerp(root.ambiLeft, v)
            : sampleArrayLerp(root.ambiRight, v)

        const cornerBlend = 64.0
        const wVert = clamp(0.5 + (dHoriz - dVert) / (2.0 * cornerBlend), 0.0, 1.0)
        const wHoriz = 1.0 - wVert
        return {
            r: cVert.r * wVert + cHoriz.r * wHoriz,
            g: cVert.g * wVert + cHoriz.g * wHoriz,
            b: cVert.b * wVert + cHoriz.b * wHoriz
        }
    }

    function pointInsideAnyWin(px, py) {
        const ws = root.winRects || []
        for (let i = 0; i < ws.length; i++) {
            const w = ws[i]
            if (px >= w.x && px <= w.x + w.w && py >= w.y && py <= w.y + w.h) return true
        }
        return false
    }

    function pointInCell(px, py, c) {
        return px >= c.x && px <= c.x + c.w && py >= c.y && py <= c.y + c.h
    }

    // Широкий свободный дрейф вдоль закреплённой полосы зазора
    function pickLocalSlotPoint(o) {
        if (!freeCells || freeCells.length === 0) {
            return { x: Math.random() * root.width, y: Math.random() * root.height }
        }
        const ci = (o.cellIdx >= 0 && o.cellIdx < freeCells.length) ? o.cellIdx : 0
        const c = freeCells[ci]
        const padX = Math.min(4, c.w * 0.2)
        const padY = Math.min(4, c.h * 0.2)
        const df = root.cfgDriftFreedom
        const tx = o.slotX + (Math.random() - 0.5) * 2.0 * o.driftX * df
        const ty = o.slotY + (Math.random() - 0.5) * 2.0 * o.driftY * df
        return {
            x: clamp(tx, c.x + padX, c.x + Math.max(padX, c.w - padX)),
            y: clamp(ty, c.y + padY, c.y + Math.max(padY, c.h - padY))
        }
    }

    // Периодический обмен якорями между соседями одной полосы — даёт живое течение без дыр
    function swapNeighborSlots() {
        const n = orbs.length
        if (n < 2 || freeCells.length === 0) return
        const i = Math.floor(Math.random() * n)
        const a = orbs[i]
        if (a.cellIdx < 0 || pointInsideAnyWin(a.x, a.y)) return

        let bestJ = -1
        let bestScore = 1e18
        for (let k = 0; k < 10; k++) {
            const j = Math.floor(Math.random() * n)
            if (j === i) continue
            const b = orbs[j]
            if (b.cellIdx !== a.cellIdx || pointInsideAnyWin(b.x, b.y)) continue
            const dx = b.slotX - a.slotX
            const dy = b.slotY - a.slotY
            const d2 = dx * dx + dy * dy
            if (d2 > 1600 && d2 < 90000 && d2 < bestScore) {
                bestScore = d2
                bestJ = j
            }
        }
        if (bestJ < 0) return

        const b = orbs[bestJ]
        const sx = a.slotX, sy = a.slotY
        a.slotX = b.slotX; a.slotY = b.slotY
        b.slotX = sx;      b.slotY = sy

        const wpA = pickLocalSlotPoint(a)
        a.wpX = wpA.x; a.wpY = wpA.y; a.wpTimer = 70 + Math.random() * 110
        const wpB = pickLocalSlotPoint(b)
        b.wpX = wpB.x; b.wpY = wpB.y; b.wpTimer = 70 + Math.random() * 110
    }

    // Распределяем количество шариков по свободным ячейкам (метод наибольших остатков)
    function allocateOrbCounts(cells, totalOrbs) {
        const m = cells.length
        const counts = new Array(m).fill(0)
        if (m === 0 || totalOrbs <= 0) return counts

        let remaining = totalOrbs
        if (m <= Math.floor(totalOrbs * 0.5)) {
            for (let i = 0; i < m; i++) {
                if (cells[i].w >= 14 && cells[i].h >= 14 && remaining > 0) {
                    counts[i] = 1
                    remaining--
                }
            }
        }

        let sumW = 0
        const weights = new Array(m)
        for (let i = 0; i < m; i++) {
            const cw = cells[i].w
            const ch = cells[i].h
            const w = Math.max(cw, ch) * Math.pow(Math.min(cw, ch), 0.35)
            weights[i] = w
            sumW += w
        }
        if (sumW <= 0) sumW = 1

        const fracs = []
        let added = 0
        for (let i = 0; i < m; i++) {
            const exact = (weights[i] / sumW) * remaining
            const fl = Math.floor(exact)
            counts[i] += fl
            added += fl
            fracs.push({ idx: i, frac: exact - fl })
        }

        fracs.sort((a, b) => b.frac - a.frac)
        let left = remaining - added
        for (let i = 0; i < fracs.length && left > 0; i++) {
            counts[fracs[i].idx]++
            left--
        }
        return counts
    }

    // Якоря с широкой зоной свободного плавания (без эффекта «бус на нитке»)
    function buildSlotsForCells(cells, counts) {
        const slots = []
        for (let ci = 0; ci < cells.length; ci++) {
            const c = cells[ci]
            const k = counts[ci]
            if (k <= 0) continue

            const padX = Math.min(6, c.w * 0.2)
            const padY = Math.min(6, c.h * 0.2)
            const uw = Math.max(1, c.w - padX * 2)
            const uh = Math.max(1, c.h - padY * 2)

            let cols = 1
            let rows = 1
            if (k > 1) {
                if (c.w >= c.h) {
                    rows = Math.max(1, Math.min(k, Math.round(Math.sqrt(k * c.h / Math.max(1, c.w)))))
                    cols = Math.ceil(k / rows)
                    rows = Math.ceil(k / cols)
                } else {
                    cols = Math.max(1, Math.min(k, Math.round(Math.sqrt(k * c.w / Math.max(1, c.h)))))
                    rows = Math.ceil(k / cols)
                }
            }

            const stepY = uh / rows
            const driftY = Math.min(c.h * 0.48, Math.max(16, stepY * 2.2))

            let placed = 0
            for (let r = 0; r < rows && placed < k; r++) {
                const remain = k - placed
                const colsInRow = (r === rows - 1) ? remain : cols
                const rowStepX = uw / colsInRow
                const driftX = Math.min(c.w * 0.48, Math.max(16, rowStepX * 2.2))
                for (let col = 0; col < colsInRow && placed < k; col++) {
                    const jx = (Math.random() - 0.5) * rowStepX * 0.45
                    const jy = (Math.random() - 0.5) * stepY * 0.45
                    slots.push({
                        cellIdx: ci,
                        x: clamp(c.x + padX + (col + 0.5) * rowStepX + jx, c.x + padX, c.x + c.w - padX),
                        y: clamp(c.y + padY + (r + 0.5) * stepY + jy, c.y + padY, c.y + c.h - padY),
                        driftX: driftX,
                        driftY: driftY
                    })
                    placed++
                }
            }
        }
        return slots
    }

    function assignGapSlots(cells) {
        if (!orbs || orbs.length === 0 || !cells || cells.length === 0) return
        const counts = allocateOrbCounts(cells, orbs.length)
        const slots = buildSlotsForCells(cells, counts)
        if (slots.length === 0) return

        const used = new Array(orbs.length).fill(false)
        for (let si = 0; si < slots.length; si++) {
            const s = slots[si]
            let bestIdx = -1
            let bestD2 = 1e18
            for (let oi = 0; oi < orbs.length; oi++) {
                if (used[oi]) continue
                const dx = orbs[oi].x - s.x
                const dy = orbs[oi].y - s.y
                const d2 = dx * dx + dy * dy
                if (d2 < bestD2) {
                    bestD2 = d2
                    bestIdx = oi
                }
            }
            if (bestIdx >= 0) {
                used[bestIdx] = true
                const o = orbs[bestIdx]
                o.cellIdx = s.cellIdx
                o.slotX = s.x
                o.slotY = s.y
                o.driftX = s.driftX
                o.driftY = s.driftY
                const wp = pickLocalSlotPoint(o)
                o.wpX = wp.x
                o.wpY = wp.y
                o.wpTimer = 50 + Math.random() * 110
            }
        }
    }

    // Точное вычисление пустых зазоров между рамой и окнами (coordinate compression)
    function rebuildGaps() {
        const W = root.width
        const H = root.height
        if (W <= 0 || H <= 0) return

        const ws = root.winRects || []
        const hasWin = ws.length > 0
        if (!hasWin) {
            freeCells = []
            if (hadWindows) {
                retargetHsvPalette()
                for (let i = 0; i < orbs.length; i++) {
                    const o = orbs[i]
                    const dx = W * 0.5 - o.x
                    const dy = H * 0.5 - o.y
                    const d = Math.sqrt(dx * dx + dy * dy) || 1
                    const kick = 1.2 + Math.random() * 2.2
                    o.vx += (dx / d) * kick + (Math.random() - 0.5) * 1.4
                    o.vy += (dy / d) * kick + (Math.random() - 0.5) * 1.4
                    o.angle = Math.atan2(o.vy, o.vx)
                }
            }
            hadWindows = false
            return
        }

        const ins = root.frameInsets || { l: 26, t: 26, r: 26, b: 26 }
        const minX = clamp(ins.l || 0, 0, W * 0.4)
        const maxX = clamp(W - (ins.r || 0), W * 0.6, W)
        const minY = clamp(ins.t || 0, 0, H * 0.4)
        const maxY = clamp(H - (ins.b || 0), H * 0.6, H)

        let rawX = [minX, maxX]
        let rawY = [minY, maxY]
        for (let i = 0; i < ws.length; i++) {
            const w = ws[i]
            rawX.push(clamp(w.x, minX, maxX), clamp(w.x + w.w, minX, maxX))
            rawY.push(clamp(w.y, minY, maxY), clamp(w.y + w.h, minY, maxY))
        }
        rawX.sort((a, b) => a - b)
        rawY.sort((a, b) => a - b)

        const xs = [rawX[0]]
        for (let i = 1; i < rawX.length; i++) {
            if (rawX[i] - xs[xs.length - 1] >= 2) xs.push(rawX[i])
        }
        const ys = [rawY[0]]
        for (let i = 1; i < rawY.length; i++) {
            if (rawY[i] - ys[ys.length - 1] >= 2) ys.push(rawY[i])
        }

        const cells = []
        for (let ix = 0; ix < xs.length - 1; ix++) {
            const x1 = xs[ix], cw = xs[ix + 1] - x1
            if (cw < 3) continue
            const midX = x1 + cw * 0.5
            for (let iy = 0; iy < ys.length - 1; iy++) {
                const y1 = ys[iy], ch = ys[iy + 1] - y1
                if (ch < 3) continue
                const midY = y1 + ch * 0.5
                if (!pointInsideAnyWin(midX, midY)) {
                    cells.push({ x: x1, y: y1, w: cw, h: ch })
                }
            }
        }

        if (cells.length === 0) {
            const strip = 12
            cells.push(
                { x: minX, y: minY, w: maxX - minX, h: strip },
                { x: minX, y: maxY - strip, w: maxX - minX, h: strip },
                { x: minX, y: minY, w: strip, h: maxY - minY },
                { x: maxX - strip, y: minY, w: strip, h: maxY - minY }
            )
        }

        freeCells = cells
        hadWindows = true
        assignGapSlots(cells)
    }

    function createOrb(W, H, idx) {
        const p0 = randomHsvFromBase()
        const p1 = randomHsvFromBase()
        const rgb0 = hsvToRgbObj(p0.h, p0.s, p0.v)
        const ang = Math.random() * Math.PI * 2
        const spd = 0.55 + Math.random() * 0.95
        const rad = 11 + Math.random() * 30
        const x0 = Math.random() * W
        const y0 = Math.random() * H
        return {
            x: x0,
            y: y0,
            vx: Math.cos(ang) * spd,
            vy: Math.sin(ang) * spd,
            angle: ang,
            speed: spd,
            spin: (idx % 2 === 0) ? 1 : -1,
            boost: 0,
            r: rad,
            targetR: 11 + Math.random() * 30,
            cr: rgb0.r, cg: rgb0.g, cb: rgb0.b,
            ch: p0.h, cs: p0.s, cv: p0.v,
            th: p1.h, ts: p1.s, tv: p1.v,
            colorTimer: 30 + Math.random() * 75,
            colorBias: Math.random(),
            cellIdx: -1,
            slotX: x0,
            slotY: y0,
            driftX: 120,
            driftY: 120,
            wpX: x0,
            wpY: y0,
            wpTimer: 50 + Math.random() * 110
        }
    }

    function initOrbs(W, H) {
        const arr = []
        const count = root.cfgOrbCount
        for (let i = 0; i < count; i++) {
            arr.push(createOrb(W, H, i))
        }
        orbs = arr
        rebuildGaps()
        blurMix = (winRects && winRects.length > 0) ? 1.0 : 0.0
    }

    function syncOrbCount() {
        if (!orbs || orbs.length === 0 || width <= 0 || height <= 0) return
        const target = root.cfgOrbCount
        if (orbs.length === target) return
        if (orbs.length < target) {
            for (let i = orbs.length; i < target; i++) {
                orbs.push(createOrb(width, height, i))
            }
        } else {
            orbs.splice(target)
        }
        if (hadWindows && freeCells.length > 0) {
            assignGapSlots(freeCells)
        }
        cv.requestPaint()
    }

    Timer {
        interval: root.onBattery ? 80 : ((root.winRects && root.winRects.length > 0) ? 66 : 38)
        repeat: true
        running: !root.paused && root.visible && root.width > 0 && root.height > 0
        onTriggered: {
            if (root.orbs.length === 0) root.initOrbs(root.width, root.height)

            const W = root.width
            const H = root.height
            const hasWin = (root.winRects && root.winRects.length > 0 && root.freeCells.length > 0)
            const hasCur = !hasWin && root.cfgCursorReact && root.cursorActive && root.cursorX >= 0 && root.cursorY >= 0

            const targetBlur = hasWin ? 1.0 : 0.0
            root.blurMix += (targetBlur - root.blurMix) * 0.12
            if (Math.abs(targetBlur - root.blurMix) < 0.005) root.blurMix = targetBlur

            if (hasCur) {
                if (root.prevCurX >= 0) {
                    const dvx = root.clamp(root.cursorX - root.prevCurX, -48, 48)
                    const dvy = root.clamp(root.cursorY - root.prevCurY, -48, 48)
                    root.curVx += (dvx - root.curVx) * 0.45
                    root.curVy += (dvy - root.curVy) * 0.45
                }
                root.prevCurX = root.cursorX
                root.prevCurY = root.cursorY
            } else {
                root.prevCurX = -1
                root.prevCurY = -1
                root.curVx *= 0.7
                root.curVy *= 0.7
            }

            const df = root.cfgDriftFreedom
            const cSpd = root.cfgColorSpeed

            // Мягкое короткое расталкивание + редкий обмен якорями: сферы перекрываются, но не слипаются в комки
            if (hasWin) {
                if (Math.random() < Math.min(0.35, 0.10 * df)) root.swapNeighborSlots()

                const repR = 30.0
                const repR2 = repR * repR
                const n = root.orbs.length
                for (let i = 0; i < n; i++) {
                    const a = root.orbs[i]
                    for (let j = i + 1; j < n; j++) {
                        const b = root.orbs[j]
                        const dx = b.x - a.x
                        const dy = b.y - a.y
                        const d2 = dx * dx + dy * dy
                        if (d2 < repR2 && d2 > 0.25) {
                            const d = Math.sqrt(d2)
                            const f = (1.0 - d / repR) * 0.075
                            const nx = (dx / d) * f
                            const ny = (dy / d) * f
                            a.vx -= nx
                            a.vy -= ny
                            b.vx += nx
                            b.vy += ny
                        }
                    }
                }
            }

            const mx = root.cursorX
            const my = root.cursorY
            const interactR = 260.0
            const interactR2 = interactR * interactR
            const batBoost = (interval > 50) ? 1.55 : 1.0

            for (let i = 0; i < root.orbs.length; i++) {
                const o = root.orbs[i]

                // Плавное дыхание радиуса
                o.r += (o.targetR - o.r) * 0.015
                if (Math.abs(o.r - o.targetR) < 0.6) {
                    o.targetR = 10 + Math.random() * 33
                }

                if (!hasWin) {
                    const effSpeed = o.speed * df
                    o.angle += (Math.random() - 0.5) * 0.14 * df
                    const tvx = Math.cos(o.angle) * effSpeed
                    const tvy = Math.sin(o.angle) * effSpeed
                    o.vx += (tvx - o.vx) * 0.05
                    o.vy += (tvy - o.vy) * 0.05

                    let targetBoost = 0.0

                    if (hasCur) {
                        const dx = mx - o.x
                        const dy = my - o.y
                        const d2 = dx * dx + dy * dy
                        if (d2 < interactR2 && d2 > 1.0) {
                            const d = Math.sqrt(d2)
                            const nx = dx / d
                            const ny = dy / d
                            const falloff = 1.0 - d / interactR
                            const coreR = 52.0 + o.r

                            if (d < coreR) {
                                const push = (1.0 - d / coreR) * 1.15
                                o.vx -= nx * push
                                o.vy -= ny * push
                            } else {
                                const pull = falloff * 0.24
                                const swirl = falloff * 0.16 * o.spin
                                o.vx += nx * pull - ny * swirl
                                o.vy += ny * pull + nx * swirl
                            }

                            o.vx += root.curVx * 0.075 * falloff
                            o.vy += root.curVy * 0.075 * falloff
                            targetBoost = falloff * 0.22
                        }
                    }

                    const maxCap = Math.max(6.5, effSpeed * 3.0)
                    const curSpd = Math.sqrt(o.vx * o.vx + o.vy * o.vy)
                    if (curSpd > maxCap) {
                        o.vx = (o.vx / curSpd) * maxCap
                        o.vy = (o.vy / curSpd) * maxCap
                    } else if (curSpd > effSpeed * 1.35) {
                        o.vx *= 0.96
                        o.vy *= 0.96
                        o.angle = Math.atan2(o.vy, o.vx)
                    }

                    o.boost += (targetBoost - o.boost) * 0.14
                    o.x += o.vx
                    o.y += o.vy

                    if (o.x < -o.r) o.x = W + o.r
                    else if (o.x > W + o.r) o.x = -o.r
                    if (o.y < -o.r) o.y = H + o.r
                    else if (o.y > H + o.r) o.y = -o.r

                    // Живой HSV-перелив на пустом рабочем столе
                    o.colorTimer -= cSpd
                    if (o.colorTimer <= 0) {
                        const np = root.randomHsvFromBase()
                        o.th = np.h; o.ts = np.s; o.tv = np.v
                        o.colorTimer = 35 + Math.random() * 70
                    }
                    let dh = o.th - o.ch
                    if (dh > 0.5) dh -= 1.0
                    else if (dh < -0.5) dh += 1.0
                    o.ch = (o.ch + dh * Math.min(0.25, 0.045 * cSpd) + 1.0) % 1.0
                    o.cs += (o.ts - o.cs) * Math.min(0.25, 0.050 * cSpd)
                    o.cv += (o.tv - o.cv) * Math.min(0.25, 0.050 * cSpd)

                    const targetRgb = root.hsvToRgbObj(o.ch, o.cs, o.cv)
                    const rgbLerp = Math.min(0.65, 0.24 * cSpd)
                    o.cr += (targetRgb.r - o.cr) * rgbLerp
                    o.cg += (targetRgb.g - o.cg) * rgbLerp
                    o.cb += (targetRgb.b - o.cb) * rgbLerp
                } else {
                    o.boost *= 0.85

                    const insideWin = root.pointInsideAnyWin(o.x, o.y)
                    const ownCell = (o.cellIdx >= 0 && o.cellIdx < root.freeCells.length)
                        ? root.freeCells[o.cellIdx] : null
                    const wasInOwnCell = ownCell !== null && root.pointInCell(o.x, o.y, ownCell)

                    const tx = insideWin ? o.slotX : o.wpX
                    const ty = insideWin ? o.slotY : o.wpY
                    let dx = tx - o.x
                    let dy = ty - o.y
                    let dist = Math.sqrt(dx * dx + dy * dy)

                    o.wpTimer -= df
                    if (!insideWin && (dist < 14 || o.wpTimer <= 0)) {
                        const wp = root.pickLocalSlotPoint(o)
                        o.wpX = wp.x
                        o.wpY = wp.y
                        o.wpTimer = 70 + Math.random() * 130
                        dx = o.wpX - o.x
                        dy = o.wpY - o.y
                        dist = Math.sqrt(dx * dx + dy * dy)
                    }

                    if (dist > 0.5) {
                        const maxSpd = insideWin ? 9.5 : (1.55 + o.speed * 0.55) * df
                        const steer = insideWin ? 0.24 : 0.042
                        const desiredSpd = Math.min(maxSpd, dist * (insideWin ? 0.22 : 0.065 * df))
                        const tvx = (dx / dist) * desiredSpd
                        const tvy = (dy / dist) * desiredSpd
                        o.vx += (tvx - o.vx) * steer
                        o.vy += (tvy - o.vy) * steer
                    }

                    o.vx += (Math.random() - 0.5) * 0.075 * df
                    o.vy += (Math.random() - 0.5) * 0.075 * df
                    o.vx *= 0.96
                    o.vy *= 0.96

                    let nx = root.clamp(o.x + o.vx, 2, W - 2)
                    let ny = root.clamp(o.y + o.vy, 2, H - 2)

                    if (wasInOwnCell) {
                        nx = root.clamp(nx, ownCell.x + 2, ownCell.x + Math.max(2, ownCell.w - 2))
                        ny = root.clamp(ny, ownCell.y + 2, ownCell.y + Math.max(2, ownCell.h - 2))
                    }
                    o.x = nx
                    o.y = ny

                    // Быстрый подхват у мелких сфер и мягкое перетекание у крупных ореолов
                    const ac = root.sampleAmbiAtCenter(o.x, o.y)
                    const sizeFactor = root.clamp((o.r - 10.0) / 33.0, 0.0, 1.0)
                    const baseLerp = 0.32 - sizeFactor * 0.12 - o.colorBias * 0.06
                    const cLerp = Math.min(0.85, baseLerp * batBoost * cSpd)
                    const maxStep = (34.0 - sizeFactor * 12.0) * batBoost * cSpd
                    o.cr += root.clamp((ac.r - o.cr) * cLerp, -maxStep, maxStep)
                    o.cg += root.clamp((ac.g - o.cg) * cLerp, -maxStep, maxStep)
                    o.cb += root.clamp((ac.b - o.cb) * cLerp, -maxStep, maxStep)
                }
            }

            cv.requestPaint()
        }
    }

    Canvas {
        id: cv
        anchors.fill: parent
        antialiasing: true

        onPaint: {
            if (!available || width <= 0 || height <= 0) return
            const ctx = getContext("2d")
            const W = width
            const H = height
            const bm = root.blurMix
            const bScale = root.cfgBlurScale

            ctx.globalCompositeOperation = "source-over"
            ctx.fillStyle = "#000000"
            ctx.fillRect(0, 0, W, H)

            // Аддитивное смешивание цветов при наслоении (Blending)
            ctx.globalCompositeOperation = "lighter"

            for (let i = 0; i < root.orbs.length; i++) {
                const o = root.orbs[i]
                const cx = o.x
                const cy = o.y
                const rI = Math.round(root.clamp(o.cr, 0, 255))
                const gI = Math.round(root.clamp(o.cg, 0, 255))
                const bI = Math.round(root.clamp(o.cb, 0, 255))

                if (bm < 0.02) {
                    const rad = Math.max(3.0, o.r * 0.78 * bScale)
                    const a = Math.min(0.92, 0.76 + o.boost * 0.55)
                    ctx.fillStyle = "rgba(" + rI + "," + gI + "," + bI + "," + a.toFixed(2) + ")"
                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, 0, Math.PI * 2)
                    ctx.fill()
                } else {
                    const effR = Math.max(o.r, 17.0 * bm)
                    const rad = Math.max(4.0, effR * (0.78 + bm * 0.42) * bScale)
                    const stopMid = 0.94 - bm * 0.42
                    const stopEdge = 0.98 - bm * 0.14

                    const a0 = Math.min(0.95, 0.76 + bm * 0.06 + o.boost * 0.55)
                    const a1 = Math.min(0.85, 0.76 - bm * 0.11 + o.boost * 0.45)
                    const a2 = Math.min(0.42, 0.35 - bm * 0.13 + o.boost * 0.25)

                    const g = ctx.createRadialGradient(cx, cy, 0.5, cx, cy, rad)
                    g.addColorStop(0.0,      "rgba(" + rI + "," + gI + "," + bI + "," + a0.toFixed(2) + ")")
                    g.addColorStop(stopMid,  "rgba(" + rI + "," + gI + "," + bI + "," + a1.toFixed(2) + ")")
                    g.addColorStop(stopEdge, "rgba(" + rI + "," + gI + "," + bI + "," + a2.toFixed(2) + ")")
                    g.addColorStop(1.0,      "rgba(" + rI + "," + gI + "," + bI + ",0.0)")

                    ctx.fillStyle = g
                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, 0, Math.PI * 2)
                    ctx.fill()
                }
            }

            ctx.globalCompositeOperation = "source-over"
        }
    }
}
