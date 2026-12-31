import QtQuick

Item {
    id: ulStage
    anchors.fill: parent

    property var objects: []
    property int selectedIdx: -1
    property var selectedIndices: []
    property bool marqueeActive: false
    property real marqueeX1: 0
    property real marqueeY1: 0
    property real marqueeX2: 0
    property real marqueeY2: 0
    property bool _marqueeAdditive: false
    property var _marqueeBaseSel: []
    property var _groupDragSnap: []
    property var _groupStartBox: null
    property color accent: "#d8a6ff"
    property var i18n: ({})
    property int i18nRev: 0
    property int cardRadius: 12
    property int ctrlRadius: 8
    property int pillRadius: 999
    property bool isCyber: false
    property bool isFlux: false
    property bool isMaterial: true
    property bool isGlass: false

    function tr(key, fallback, vars) {
        void i18nRev
        let s = (i18n && i18n[key] !== undefined && i18n[key] !== "")
            ? i18n[key]
            : (fallback !== undefined ? fallback : key)
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }
    property string scalePivot: "center" // "center" | "edge"
    property string toolMode: "move"     // "move" | "scale" | "test"
    property var liveHitBoxes: ({})
    property real canvasW: 1920
    property real canvasH: 1080
    property string coordYMode: "math"
    property int gridMode: 2

    property real pulseBars: 0
    property real pulseCursor: 0
    property real pulseClick: 0
    property real pulseWin: 0
    property real pulseWorld: 0
    property real animTime: 0
    property real sceneTime: 0

    property var lassoPts: []
    property bool drawingLasso: false

    property string dragMode: ""         // "" | "pathNode" | "objMove" | "objScale" | "lasso"
    property string dragHandle: ""       // "l" | "r" | "t" | "b" | "tl" | "tr" | "bl" | "br" | "body"
    property int dragObjIdx: -1
    property int dragPtIdx: -1
    property real dragOffX: 0
    property real dragOffY: 0
    property real dragStartMouseX: 0
    property real dragStartMouseY: 0
    property real dragStartObjX: canvasW * 0.5
    property real dragStartObjY: canvasH * 0.5
    property real dragStartSize: 160
    property real dragStartSx: 1.0
    property real dragStartSy: 1.0
    property real dragStartDist: 100
    property bool dragFromCenter: true

    property string hoverKind: ""        // "" | "pathNode" | "pathMid" | "objScale" | "objMove" | "testObj"
    property string hoverHandle: ""
    property int hoverIdx: -1

    signal selectObject(int idx)
    signal toggleSelectObject(int idx)
    signal setSelection(var indices, int primaryIdx)
    signal batchTransformObjects(var updates)
    signal beginEdit()
    signal moveObject(int idx, real nx, real ny)
    signal resizeObject(int idx, real nsize)
    signal transformObject(int idx, real nx, real ny, real nsize, real nsx, real nsy)
    signal commitLassoPath(int idx, var pts)
    signal movePathPoint(int idx, int ptIdx, real nx, real ny)
    signal removePathPoint(int idx, int ptIdx)
    signal insertPathPoint(int idx, int afterIdx, real nx, real ny)
    signal testStageHover(real sx, real sy, bool active)
    signal testStageClick(real sx, real sy, int btn)

    readonly property var selObj: (selectedIdx >= 0 && selectedIdx < objects.length) ? objects[selectedIdx] : null
    readonly property var selPath: (selObj && Array.isArray(selObj.path) && selObj.path.length >= 2) ? selObj.path : []
    readonly property string selPathMode: (selObj && selObj.pathMode) ? String(selObj.pathMode) : "loop"

    onObjectsChanged: wireCanvas.requestPaint()
    onSelectedIdxChanged: wireCanvas.requestPaint()
    onToolModeChanged: {
        dragMode = ""
        dragHandle = ""
        hoverKind = ""
        hoverHandle = ""
        hoverIdx = -1
        drawingLasso = false
        lassoPts = []
        wireCanvas.requestPaint()
    }
    onAnimTimeChanged: if (visible) wireCanvas.requestPaint()

    function isRoundObject(o) {
        if (!o) return false
        const tp = String(o.type || "orb")
        if (tp === "orb" || tp === "ring" || tp === "arc") return true
        if (tp === "hitbox") return String(o.hbShape || "rect") === "circle"
        if (tp === "cava_ring" && String(o.cavaMode || "bars") === "radial") return true
        if (tp === "particles" && String(o.partEmitter || "box") === "ring") return true
        return false
    }

    function objBox(o) {
        const sz = Math.max(40, Number(o && o.size !== undefined ? o.size : 160))
        const sx = Math.max(0.15, Math.min(6.0, Number(o && o.scaleX !== undefined ? o.scaleX : 1.0)))
        const sy = Math.max(0.15, Math.min(6.0, Number(o && o.scaleY !== undefined ? o.scaleY : 1.0)))
        const ox = Number(o && o.x !== undefined ? o.x : ulStage.canvasW * 0.5)
        const oy = Number(o && o.y !== undefined ? o.y : ulStage.canvasH * 0.5)
        const rotRad = Number(o && o.baseRot !== undefined ? o.baseRot : 0) * 0.017453292519943295
        const w = Math.max(36, sz * sx)
        const h = Math.max(36, sz * sy)
        return {
            ox: ox, oy: oy, w: w, h: h, rx: w * 0.5, ry: h * 0.5,
            bx: ox - w * 0.5, by: oy - h * 0.5, sz: sz, sx: sx, sy: sy,
            rot: rotRad, round: isRoundObject(o)
        }
    }

    function liveObjBox(idx, o) {
        const b = objBox(o)
        if (toolMode === "test" && liveHitBoxes && liveHitBoxes[idx]) {
            const hb = liveHitBoxes[idx]
            const rx = Math.max(14, Number(hb.rx || b.rx))
            const ry = Math.max(14, Number(hb.ry || b.ry))
            const ox = Number(hb.x !== undefined ? hb.x : b.ox)
            const oy = Number(hb.y !== undefined ? hb.y : b.oy)
            const rot = Number(hb.rot !== undefined ? hb.rot : b.rot)
            return { ox: ox, oy: oy, w: rx * 2, h: ry * 2, rx: rx, ry: ry, bx: ox - rx, by: oy - ry, sz: b.sz, sx: b.sx, sy: b.sy, rot: rot, round: !!hb.round }
        }
        return b
    }

    function pointInObjHitbox(o, mx, my, idx) {
        const b = (idx !== undefined && idx >= 0) ? liveObjBox(idx, o) : objBox(o)
        const dx = mx - b.ox
        const dy = my - b.oy
        let lx = dx, ly = dy
        if (Math.abs(b.rot) > 0.0001) {
            const c = Math.cos(-b.rot), s = Math.sin(-b.rot)
            lx = dx * c - dy * s
            ly = dx * s + dy * c
        }
        const nx = lx / Math.max(14, b.rx)
        const ny = ly / Math.max(14, b.ry)
        if (b.round) return (nx * nx + ny * ny) <= 1.0
        return Math.abs(nx) <= 1.0 && Math.abs(ny) <= 1.0
    }

    function simplifyPath(pts, eps) {
        if (!pts || pts.length <= 2) return pts || []
        function perpDist(p, a, b) {
            const dx = b[0] - a[0], dy = b[1] - a[1]
            const lenSq = dx * dx + dy * dy
            if (lenSq < 0.001) return Math.hypot(p[0] - a[0], p[1] - a[1])
            let t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / lenSq
            t = Math.max(0, Math.min(1, t))
            return Math.hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))
        }
        function rdp(arr, tol) {
            let maxD = 0, idx = 0
            for (let i = 1; i < arr.length - 1; i++) {
                const d = perpDist(arr[i], arr[0], arr[arr.length - 1])
                if (d > maxD) { maxD = d; idx = i }
            }
            if (maxD > tol) {
                const left = rdp(arr.slice(0, idx + 1), tol)
                const right = rdp(arr.slice(idx), tol)
                return left.slice(0, -1).concat(right)
            }
            return [arr[0], arr[arr.length - 1]]
        }
        let out = rdp(pts, eps || 28)
        if (out.length >= 4) {
            const first = out[0], last = out[out.length - 1]
            if (Math.hypot(first[0] - last[0], first[1] - last[1]) < 48) {
                out = out.slice(0, -1)
            }
        }
        if (out.length > 16) {
            const step = (out.length - 1) / 15.0
            const trimmed = []
            for (let k = 0; k < 16; k++) trimmed.push(out[Math.round(k * step)])
            out = trimmed
        }
        return out
    }

    function calcPathLen(pts, closed) {
        if (!pts || pts.length < 2) return 0
        let total = 0
        const n = pts.length
        const segs = closed ? n : (n - 1)
        for (let i = 0; i < segs; i++) {
            const a = pts[i], b = pts[(i + 1) % n]
            total += Math.hypot(b[0] - a[0], b[1] - a[1])
        }
        return total
    }

    function sortedObjIndicesDesc() {
        const arr = []
        for (let i = 0; i < objects.length; i++) arr.push(i)
        arr.sort(function(a, b) {
            const oa = objects[a], ob = objects[b]
            let za = (oa && oa.zLayer !== undefined) ? Math.round(Number(oa.zLayer)) : 0
            let zb = (ob && ob.zLayer !== undefined) ? Math.round(Number(ob.zLayer)) : 0
            if (toolMode === "test" && liveHitBoxes) {
                if (liveHitBoxes[a] && liveHitBoxes[a].z !== undefined) za = Number(liveHitBoxes[a].z)
                if (liveHitBoxes[b] && liveHitBoxes[b].z !== undefined) zb = Number(liveHitBoxes[b].z)
            }
            return (zb - za) || (b - a)
        })
        return arr
    }

    onSelectedIndicesChanged: wireCanvas.requestPaint()

    function activeSelection() {
        const out = []
        const seen = {}
        const src = (selectedIndices && selectedIndices.length > 0) ? selectedIndices : (selectedIdx >= 0 ? [selectedIdx] : [])
        for (let i = 0; i < src.length; i++) {
            const k = Number(src[i])
            if (k >= 0 && k < objects.length && !seen[k]) {
                seen[k] = true
                out.push(k)
            }
        }
        return out
    }

    function isIdxSelected(idx) {
        return activeSelection().indexOf(idx) >= 0
    }

    function groupBox(indices) {
        const arr = indices || activeSelection()
        let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9
        let cnt = 0
        for (let k = 0; k < arr.length; k++) {
            const o = objects[arr[k]]
            if (!o || o.visible === false) continue
            const b = objBox(o)
            if (b.bx < minX) minX = b.bx
            if (b.by < minY) minY = b.by
            if (b.bx + b.w > maxX) maxX = b.bx + b.w
            if (b.by + b.h > maxY) maxY = b.by + b.h
            cnt++
        }
        if (cnt === 0) return null
        const w = Math.max(24, maxX - minX)
        const h = Math.max(24, maxY - minY)
        return { bx: minX, by: minY, w: w, h: h, ox: minX + w * 0.5, oy: minY + h * 0.5, count: cnt }
    }

    function hitTest(mx, my) {
        if (toolMode === "test") {
            const ordT = sortedObjIndicesDesc()
            for (let oi = 0; oi < ordT.length; oi++) {
                const i = ordT[oi]
                const o = objects[i]
                if (!o || o.visible === false) continue
                if (pointInObjHitbox(o, mx, my, i)) {
                    return { kind: "testObj", objIdx: i }
                }
            }
            return { kind: "" }
        }

        const sel = activeSelection()

        if (toolMode === "scale") {
            if (sel.length >= 2) {
                const gb = groupBox(sel)
                if (gb) {
                    const gHandles = [
                        { id: "br", x: gb.bx + gb.w, y: gb.by + gb.h },
                        { id: "tl", x: gb.bx,        y: gb.by },
                        { id: "tr", x: gb.bx + gb.w, y: gb.by },
                        { id: "bl", x: gb.bx,        y: gb.by + gb.h },
                        { id: "r",  x: gb.bx + gb.w, y: gb.oy },
                        { id: "l",  x: gb.bx,        y: gb.oy },
                        { id: "b",  x: gb.ox,        y: gb.by + gb.h },
                        { id: "t",  x: gb.ox,        y: gb.by }
                    ]
                    for (let h = 0; h < gHandles.length; h++) {
                        if (Math.hypot(mx - gHandles[h].x, my - gHandles[h].y) <= 24) {
                            return { kind: "groupScale", handle: gHandles[h].id, objIdx: selectedIdx }
                        }
                    }
                    if (mx >= gb.bx && mx <= gb.bx + gb.w && my >= gb.by && my <= gb.by + gb.h) {
                        return { kind: "groupScale", handle: "body", objIdx: selectedIdx }
                    }
                }
            } else if (selObj && selObj.visible !== false) {
                const b = objBox(selObj)
                const handles = [
                    { id: "br", x: b.bx + b.w, y: b.by + b.h },
                    { id: "tl", x: b.bx,       y: b.by },
                    { id: "tr", x: b.bx + b.w, y: b.by },
                    { id: "bl", x: b.bx,       y: b.by + b.h },
                    { id: "r",  x: b.bx + b.w, y: b.oy },
                    { id: "l",  x: b.bx,       y: b.oy },
                    { id: "b",  x: b.ox,       y: b.by + b.h },
                    { id: "t",  x: b.ox,       y: b.by }
                ]
                for (let h = 0; h < handles.length; h++) {
                    if (Math.hypot(mx - handles[h].x, my - handles[h].y) <= 24) {
                        return { kind: "objScale", handle: handles[h].id, objIdx: selectedIdx }
                    }
                }
                if (pointInObjHitbox(selObj, mx, my)) {
                    return { kind: "objScale", handle: "body", objIdx: selectedIdx }
                }
            }
        }

        if (toolMode === "move" && sel.length <= 1 && selPath.length >= 2) {
            for (let i = selPath.length - 1; i >= 0; i--) {
                const pt = selPath[i]
                if (Math.hypot(mx - Number(pt[0]), my - Number(pt[1])) <= 24) {
                    return { kind: "pathNode", objIdx: selectedIdx, ptIdx: i }
                }
            }
            const closed = (selPathMode === "loop")
            const segs = closed ? selPath.length : (selPath.length - 1)
            for (let i = 0; i < segs; i++) {
                const a = selPath[i]
                const b = selPath[(i + 1) % selPath.length]
                if (Math.hypot(b[0] - a[0], b[1] - a[1]) <= 70) continue
                const midX = (a[0] + b[0]) * 0.5
                const midY = (a[1] + b[1]) * 0.5
                if (Math.hypot(mx - midX, my - midY) <= 18) {
                    return { kind: "pathMid", objIdx: selectedIdx, ptIdx: i, mx: Math.round(midX), my: Math.round(midY) }
                }
            }
        }

        const ordM = sortedObjIndicesDesc()
        for (let oi = 0; oi < ordM.length; oi++) {
            const i = ordM[oi]
            const o = objects[i]
            if (!o || o.visible === false) continue
            if (pointInObjHitbox(o, mx, my, i)) {
                return { kind: "objMove", objIdx: i }
            }
        }
        return { kind: "" }
    }

    // Изотропная координатная сетка %H (шаг 10 %H, 0,0 строго по центру экрана)
    Item {
        id: originAxes
        anchors.fill: parent
        z: -1

        Canvas {
            id: gridCanvas
            anchors.fill: parent
            visible: ulStage.gridMode > 0
            antialiasing: false
            onAvailableChanged: if (available) requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            Connections {
                target: ulStage
                function onCoordYModeChanged() { gridCanvas.requestPaint() }
                function onAccentChanged() { gridCanvas.requestPaint() }
                function onGridModeChanged() { gridCanvas.requestPaint() }
            }

            onPaint: {
                const ctx = getContext("2d")
                if (!ctx || width <= 0 || height <= 0) return
                ctx.clearRect(0, 0, width, height)
                if (ulStage.gridMode <= 0) return

                const cx = width * 0.5
                const cy = height * 0.5
                const u = Math.max(1.0, height) / 100.0
                const step = 10.0 * u
                const ac = ulStage.accent
                const isMath = (ulStage.coordYMode === "math")

                if (ulStage.gridMode >= 2 && step >= 6) {
                    const maxStepsX = Math.floor(cx / step)
                    const maxStepsY = Math.floor(cy / step)

                    for (let k = -maxStepsX; k <= maxStepsX; k++) {
                        if (k === 0) continue
                        const gx = Math.round(cx + k * step) + 0.5
                        const isMaj = (k % 2 === 0)
                        ctx.beginPath()
                        ctx.moveTo(gx, 0)
                        ctx.lineTo(gx, height)
                        ctx.lineWidth = 1
                        ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, isMaj ? 0.16 : 0.08)
                        ctx.stroke()
                    }

                    for (let k = -maxStepsY; k <= maxStepsY; k++) {
                        if (k === 0) continue
                        const gy = Math.round(cy + k * step) + 0.5
                        const isMaj = (k % 2 === 0)
                        ctx.beginPath()
                        ctx.moveTo(0, gy)
                        ctx.lineTo(width, gy)
                        ctx.lineWidth = 1
                        ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, isMaj ? 0.16 : 0.08)
                        ctx.stroke()
                    }

                    ctx.font = '16px "JetBrainsMono Nerd Font"'
                    ctx.fillStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.52)
                    ctx.textBaseline = "top"
                    ctx.textAlign = "center"
                    for (let k = -maxStepsX; k <= maxStepsX; k += 2) {
                        if (k === 0) continue
                        const gx = cx + k * step
                        if (gx < 42 || gx > width - 42) continue
                        ctx.fillText(String(k * 10), gx, cy + 7)
                    }
                    ctx.textBaseline = "middle"
                    ctx.textAlign = "left"
                    for (let k = -maxStepsY; k <= maxStepsY; k++) {
                        if (k === 0) continue
                        const gy = cy + k * step
                        if (gy < 18 || gy > height - 24) continue
                        const val = k * 10 * (isMath ? -1 : 1)
                        ctx.fillText((val > 0 ? "+" : "") + String(val), cx + 8, gy)
                    }
                }

                // Главные оси X = 0 и Y = 0
                const cxLine = Math.round(cx) + 0.5
                const cyLine = Math.round(cy) + 0.5
                ctx.beginPath()
                ctx.moveTo(0, cyLine); ctx.lineTo(width, cyLine)
                ctx.moveTo(cxLine, 0); ctx.lineTo(cxLine, height)
                ctx.lineWidth = 1
                ctx.strokeStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.34)
                ctx.stroke()

                // Центральная точка (0, 0)
                ctx.beginPath()
                ctx.arc(cx, cy, 4.5, 0, Math.PI * 2)
                ctx.fillStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.65)
                ctx.fill()

                ctx.font = 'bold 16px "JetBrainsMono Nerd Font"'
                ctx.fillStyle = Qt.rgba(ac.r, ac.g, ac.b, 0.72)
                ctx.textBaseline = "top"
                ctx.textAlign = "left"
                ctx.fillText(isMath ? "(0, 0) %H · Y↑" : "(0, 0) %H · Y↓", cx + 10, cy + 7)
            }
        }
    }

    Canvas {
        id: wireCanvas
        anchors.fill: parent
        antialiasing: true

        function drawRoundRect(ctx, x, y, w, h, r) {
            const rad = Math.min(r, w * 0.5, h * 0.5)
            ctx.beginPath()
            ctx.moveTo(x + rad, y)
            ctx.lineTo(x + w - rad, y)
            ctx.quadraticCurveTo(x + w, y, x + w, y + rad)
            ctx.lineTo(x + w, y + h - rad)
            ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h)
            ctx.lineTo(x + rad, y + h)
            ctx.quadraticCurveTo(x, y + h, x, y + h - rad)
            ctx.lineTo(x, y + rad)
            ctx.quadraticCurveTo(x, y, x + rad, y)
            ctx.closePath()
        }

        function traceHitboxShape(ctx, box) {
            ctx.save()
            ctx.translate(box.ox, box.oy)
            if (Math.abs(box.rot) > 0.0001) ctx.rotate(box.rot)
            if (box.round) {
                ctx.beginPath()
                const segs = 64
                for (let k = 0; k <= segs; k++) {
                    const a = (k / segs) * Math.PI * 2
                    const px = Math.cos(a) * box.rx
                    const py = Math.sin(a) * box.ry
                    if (k === 0) ctx.moveTo(px, py)
                    else ctx.lineTo(px, py)
                }
                ctx.closePath()
            } else {
                drawRoundRect(ctx, -box.rx, -box.ry, box.w, box.h, 12)
            }
            ctx.restore()
        }

        onPaint: {
            const ctx = getContext("2d")
            if (!ctx || width <= 0 || height <= 0) return
            ctx.clearRect(0, 0, width, height)

            const isTest = (ulStage.toolMode === "test")
            const isScale = (ulStage.toolMode === "scale")

            const busNodes = [
                { key: "onTick",   y: 120, label: "TICK",   pulse: 0.72,                col: "#a6e3a1" },
                { key: "onTime",   y: 250, label: "TIME",   pulse: 0.0,                 col: "#f9e2af" },
                { key: "onBeat",   y: 380, label: "CAVA",   pulse: ulStage.pulseBars,   col: "#c084fc" },
                { key: "onCursor", y: 510, label: "CURSOR", pulse: ulStage.pulseCursor, col: "#38bdf8" },
                { key: "onClick",  y: 640, label: "CLICK",  pulse: ulStage.pulseClick,  col: "#f472b6" },
                { key: "onWorld",  y: 770, label: "3x3",    pulse: ulStage.pulseWorld,  col: "#4ade80" },
                { key: "onWindow", y: 900, label: "WINS",   pulse: ulStage.pulseWin,    col: "#fbbf24" },
                { key: "onHitbox", label: "HITBOX", y: 970, col: "#22d3ee", pulse: 0.75 }
            ]
            for (let ti = 0; ti < ulStage.objects.length; ti++) {
                const to = ulStage.objects[ti]
                if (!to || !to.triggers || !String(to.triggers.onTime || "").trim()) continue
                const tv = Math.max(0, Number(to.timeValue !== undefined ? to.timeValue : 3))
                const tu = String(to.timeUnit || "s")
                const tsec = tu === "ms" ? (tv / 1000.0) : (tu === "m" ? (tv * 60.0) : tv)
                if (String(to.timeMode || "after") === "every" || ulStage.sceneTime >= tsec) {
                    busNodes[1].pulse = 0.92
                    break
                }
            }

            for (let b = 0; b < busNodes.length; b++) {
                const bn = busNodes[b]
                const active = bn.pulse > 0.08
                ctx.save()
                ctx.globalAlpha = isTest ? (active ? 0.92 : 0.35) : 1.0
                ctx.beginPath()
                ctx.arc(36, bn.y, active ? 12 : 8.5, 0, Math.PI * 2)
                ctx.fillStyle = active ? bn.col : "#28ffffff"
                ctx.fill()
                ctx.lineWidth = 2.4
                ctx.strokeStyle = bn.col
                ctx.stroke()
                ctx.font = "bold 15px 'JetBrainsMono Nerd Font'"
                ctx.textAlign = "left"
                ctx.textBaseline = "middle"
                ctx.fillStyle = active ? "#ffffff" : "#99ffffff"
                ctx.fillText(bn.label, 56, bn.y)
                ctx.restore()
            }

            const _selArr = ulStage.activeSelection()
            const isMultiSel = (_selArr.length >= 2)
            for (let i = 0; i < ulStage.objects.length; i++) {
                const o = ulStage.objects[i]
                if (!o || o.visible === false) continue
                const isSel = ulStage.isIdxSelected(i)
                const box = ulStage.liveObjBox(i, o)
                const ox = box.ox
                const oy = box.oy

                if (o.type === "hitbox") {
                    ctx.save()
                    ctx.translate(ox, oy)
                    if (Math.abs(box.rot) > 0.0001) ctx.rotate(box.rot)
                    ctx.beginPath()
                    if (box.round) {
                        ctx.save()
                        ctx.scale(Math.max(14, box.rx), Math.max(14, box.ry))
                        ctx.arc(0, 0, 1, 0, Math.PI * 2)
                        ctx.restore()
                    } else {
                        ctx.rect(-box.rx, -box.ry, box.rx * 2, box.ry * 2)
                    }
                    ctx.fillStyle = isSel ? "rgba(34, 211, 238, 0.16)" : "rgba(34, 211, 238, 0.08)"
                    ctx.fill()
                    if (ctx.setLineDash) ctx.setLineDash([10, 6])
                    ctx.lineWidth = isSel ? 3.2 : 2.0
                    ctx.strokeStyle = isSel ? "#67e8f9" : "rgba(34, 211, 238, 0.72)"
                    ctx.stroke()
                    if (ctx.setLineDash) ctx.setLineDash([])
                    ctx.restore()

                    ctx.save()
                    const zTag = String(o.hbTag || "zone")
                    const zSense = String(o.hbSense || "object")
                    const zLbl = "⬚ " + zTag + " [" + zSense + "]"
                    ctx.font = "bold 16px 'JetBrainsMono Nerd Font'"
                    const tw = ctx.measureText(zLbl).width + 14
                    const lx = ox - tw * 0.5
                    const ly = oy - box.ry - 26
                    ctx.fillStyle = isSel ? "rgba(8, 47, 73, 0.92)" : "rgba(8, 25, 38, 0.78)"
                    ctx.fillRect(lx, ly, tw, 22)
                    ctx.strokeStyle = isSel ? "#67e8f9" : "rgba(34, 211, 238, 0.65)"
                    ctx.lineWidth = 1.5
                    ctx.strokeRect(lx, ly, tw, 22)
                    ctx.fillStyle = "#cffafe"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillText(zLbl, ox, ly + 11)
                    ctx.restore()
                }


                if (!isTest && o.path && o.path.length >= 2) {
                    const closed = ((o.pathMode || "loop") === "loop")
                    ctx.save()
                    ctx.beginPath()
                    ctx.moveTo(o.path[0][0], o.path[0][1])
                    for (let p = 1; p < o.path.length; p++) ctx.lineTo(o.path[p][0], o.path[p][1])
                    if (closed) ctx.closePath()
                    ctx.lineWidth = isSel ? 4.0 : 2.2
                    ctx.strokeStyle = isSel ? "#dd38bdf8" : "#5538bdf8"
                    ctx.stroke()

                    if (isSel && ulStage.toolMode === "move") {
                        const plen = Math.round(ulStage.calcPathLen(o.path, closed))
                        const spd = Math.round(Number(o.pathSpeedPx !== undefined ? o.pathSpeedPx : 260))
                        const md = String(o.pathMode || "loop")
                        const secs = spd > 0 ? ((md === "pingpong" ? plen * 2 : plen) / spd).toFixed(1) : "inf"
                        ctx.font = "bold 15px 'JetBrainsMono Nerd Font'"
                        ctx.textAlign = "left"
                        ctx.textBaseline = "bottom"
                        ctx.fillStyle = "#bae6fd"
                        ctx.fillText(ulStage.tr("studio_stage_path_hud", "Path: {len}px · {spd} %H/s · {mode} ({sec}s) · LMB move / MMB del", { len: plen, spd: spd, mode: md, sec: secs }), o.path[0][0] + 18, o.path[0][1] - 18)
                    }
                    ctx.restore()
                }

                const tr = o.triggers || ({})
                for (let b = 0; b < busNodes.length; b++) {
                    const bn = busNodes[b]
                    if (!tr[bn.key] || String(tr[bn.key]).trim().length === 0) continue
                    let pVal = bn.pulse
                    if (bn.key === "onTime") {
                        const tv = Math.max(0, Number(o.timeValue !== undefined ? o.timeValue : 3))
                        const tu = String(o.timeUnit || "s")
                        const tsec = tu === "ms" ? (tv / 1000.0) : (tu === "m" ? (tv * 60.0) : tv)
                        pVal = (String(o.timeMode || "after") === "every" || ulStage.sceneTime >= tsec) ? 0.95 : 0.0
                    }
                    const sx = 46, sy = bn.y
                    const cx1 = sx + (ox - sx) * 0.42
                    const cx2 = ox - (ox - sx) * 0.28

                    ctx.save()
                    ctx.beginPath()
                    ctx.moveTo(sx, sy)
                    ctx.bezierCurveTo(cx1, sy, cx2, oy, ox, oy)
                    ctx.lineWidth = 2.0 + pVal * 3.2
                    ctx.strokeStyle = bn.col
                    ctx.globalAlpha = (isTest ? 0.55 : 1.0) * (0.22 + pVal * 0.78)
                    ctx.stroke()

                    if (pVal > 0.08) {
                        const u = (ulStage.animTime * 1.4 + i * 0.23) % 1.0
                        const inv = 1.0 - u
                        const px = inv*inv*inv*sx + 3*inv*inv*u*cx1 + 3*inv*u*u*cx2 + u*u*u*ox
                        const py = inv*inv*inv*sy + 3*inv*inv*u*sy + 3*inv*u*u*oy + u*u*u*oy
                        ctx.beginPath()
                        ctx.arc(px, py, 7.0, 0, Math.PI * 2)
                        ctx.fillStyle = "#ffffff"
                        ctx.globalAlpha = Math.min(1, pVal + 0.2)
                        ctx.fill()
                    }
                    ctx.restore()
                }

                if (isTest) {
                    if (ulStage.hoverKind === "testObj" && ulStage.hoverIdx === i) {
                        const hasClick = !!(tr.onClick && String(tr.onClick).trim().length > 0)
                        ctx.save()
                        traceHitboxShape(ctx, box)
                        ctx.fillStyle = hasClick ? "rgba(74, 222, 128, 0.10)" : "rgba(255, 255, 255, 0.05)"
                        ctx.fill()
                        ctx.lineWidth = 2.2
                        ctx.strokeStyle = hasClick ? "#4ade80" : "#66ffffff"
                        ctx.stroke()
                        ctx.restore()
                    }
                    continue
                }

                ctx.save()
                traceHitboxShape(ctx, box)
                if (isSel) {
                    ctx.fillStyle = Qt.rgba(ulStage.accent.r, ulStage.accent.g, ulStage.accent.b, (ulStage.dragMode === "objMove" || ulStage.dragMode === "objScale" || ulStage.hoverKind === "objMove") ? 0.14 : 0.06)
                    ctx.fill()
                }
                ctx.lineWidth = isSel ? (isScale ? 2.6 : 2.2) : 1.4
                ctx.strokeStyle = isSel ? (isScale ? "#38bdf8" : ulStage.accent) : "#55ffffff"
                ctx.stroke()

                if (isSel && isScale && !isMultiSel && box.round) {
                    ctx.save()
                    ctx.setLineDash([7, 6])
                    drawRoundRect(ctx, box.bx, box.by, box.w, box.h, 8)
                    ctx.lineWidth = 1.4
                    ctx.strokeStyle = "#6638bdf8"
                    ctx.stroke()
                    ctx.restore()
                }

                const lbl = String(o.name || o.type || "Layer") + (isSel && isScale && !isMultiSel ? "  [SCALE]" : "")
                ctx.font = "bold 14px 'JetBrainsMono Nerd Font'"
                const tw = ctx.measureText(lbl).width
                const pw = tw + 18
                const ph = 24
                drawRoundRect(ctx, ox - pw * 0.5, box.by - ph - 14, pw, ph, 6)
                ctx.fillStyle = isSel ? (isScale ? "#38bdf8" : ulStage.accent) : "#bb0b0e18"
                ctx.fill()
                ctx.textAlign = "center"
                ctx.textBaseline = "middle"
                ctx.fillStyle = isSel ? "#0d0f16" : "#e6e8f2"
                ctx.fillText(lbl, ox, box.by - ph * 0.5 - 14)

                if (isSel && !isMultiSel) {
                    const pivHot = isScale && (ulStage.dragMode === "objScale" && ulStage.dragFromCenter)
                    ctx.beginPath()
                    ctx.moveTo(ox - (isScale ? 12 : 7), oy); ctx.lineTo(ox + (isScale ? 12 : 7), oy)
                    ctx.moveTo(ox, oy - (isScale ? 12 : 7)); ctx.lineTo(ox, oy + (isScale ? 12 : 7))
                    ctx.lineWidth = pivHot ? 2.6 : (isScale ? 1.8 : 1.3)
                    ctx.strokeStyle = pivHot ? "#f9e2af" : (isScale ? "#ccffffff" : "#66ffffff")
                    ctx.stroke()
                    if (isScale) {
                        ctx.beginPath()
                        ctx.arc(ox, oy, pivHot ? 6.5 : 4.5, 0, Math.PI * 2)
                        ctx.strokeStyle = pivHot ? "#f9e2af" : "#38bdf8"
                        ctx.stroke()
                    }

                    if (isScale) {
                        const corners = [
                            { id: "tl", x: box.bx,         y: box.by },
                            { id: "tr", x: box.bx + box.w, y: box.by },
                            { id: "bl", x: box.bx,         y: box.by + box.h },
                            { id: "br", x: box.bx + box.w, y: box.by + box.h }
                        ]
                        for (let c = 0; c < corners.length; c++) {
                            const ch = corners[c]
                            const hot = (ulStage.dragMode === "objScale" && ulStage.dragHandle === ch.id) || (ulStage.hoverKind === "objScale" && ulStage.hoverHandle === ch.id)
                            ctx.beginPath()
                            ctx.arc(ch.x, ch.y, hot ? 12.5 : 9.5, 0, Math.PI * 2)
                            ctx.fillStyle = hot ? "#ffffff" : ulStage.accent
                            ctx.fill()
                            ctx.lineWidth = 2.2
                            ctx.strokeStyle = hot ? ulStage.accent : "#ffffff"
                            ctx.stroke()
                        }

                        const xSides = [
                            { id: "l", x: box.bx,         y: oy },
                            { id: "r", x: box.bx + box.w, y: oy }
                        ]
                        for (let s = 0; s < xSides.length; s++) {
                            const sh = xSides[s]
                            const hot = (ulStage.dragMode === "objScale" && ulStage.dragHandle === sh.id) || (ulStage.hoverKind === "objScale" && ulStage.hoverHandle === sh.id)
                            const rw = hot ? 12 : 9
                            const rh = hot ? 30 : 24
                            drawRoundRect(ctx, sh.x - rw * 0.5, sh.y - rh * 0.5, rw, rh, 4)
                            ctx.fillStyle = hot ? "#ffffff" : "#38bdf8"
                            ctx.fill()
                            ctx.lineWidth = 2.0
                            ctx.strokeStyle = hot ? "#38bdf8" : "#0b1220"
                            ctx.stroke()
                        }

                        const ySides = [
                            { id: "t", x: ox, y: box.by },
                            { id: "b", x: ox, y: box.by + box.h }
                        ]
                        for (let s = 0; s < ySides.length; s++) {
                            const sh = ySides[s]
                            const hot = (ulStage.dragMode === "objScale" && ulStage.dragHandle === sh.id) || (ulStage.hoverKind === "objScale" && ulStage.hoverHandle === sh.id)
                            const rw = hot ? 30 : 24
                            const rh = hot ? 12 : 9
                            drawRoundRect(ctx, sh.x - rw * 0.5, sh.y - rh * 0.5, rw, rh, 4)
                            ctx.fillStyle = hot ? "#ffffff" : "#4ade80"
                            ctx.fill()
                            ctx.lineWidth = 2.0
                            ctx.strokeStyle = hot ? "#4ade80" : "#0b1220"
                            ctx.stroke()
                        }

                        const pivTxt = (ulStage.dragMode === "objScale" ? ulStage.dragFromCenter : (ulStage.scalePivot === "center")) ? "⊕ Center" : "◰ Edge"
                        const hud = "W: " + Math.round(box.w) + "px (" + box.sx.toFixed(2) + "×) · H: " + Math.round(box.h) + "px (" + box.sy.toFixed(2) + "×) · " + pivTxt + " · P: pivot · 0: 1:1"
                        ctx.font = "bold 13px 'JetBrainsMono Nerd Font'"
                        const hw = ctx.measureText(hud).width + 20
                        drawRoundRect(ctx, ox - hw * 0.5, box.by + box.h + 14, hw, 26, 7)
                        ctx.fillStyle = "#e8090d1a"
                        ctx.fill()
                        ctx.lineWidth = 1.4
                        ctx.strokeStyle = ulStage.dragMode === "objScale" ? "#f9e2af" : "#6638bdf8"
                        ctx.stroke()
                        ctx.textAlign = "center"
                        ctx.textBaseline = "middle"
                        ctx.fillStyle = ulStage.dragMode === "objScale" ? "#f9e2af" : "#bae6fd"
                        ctx.fillText(hud, ox, box.by + box.h + 27)
                    }
                }
                ctx.restore()
            }

            if (!isTest && isMultiSel) {
                const gb = ulStage.groupBox(_selArr)
                if (gb) {
                    ctx.save()
                    if (ctx.setLineDash) ctx.setLineDash([10, 6])
                    drawRoundRect(ctx, gb.bx, gb.by, gb.w, gb.h, 8)
                    ctx.fillStyle = Qt.rgba(ulStage.accent.r, ulStage.accent.g, ulStage.accent.b, (ulStage.dragMode === "groupMove" || ulStage.dragMode === "groupScale") ? 0.11 : 0.04)
                    ctx.fill()
                    ctx.lineWidth = isScale ? 2.6 : 2.2
                    ctx.strokeStyle = isScale ? "#38bdf8" : ulStage.accent
                    ctx.stroke()
                    if (ctx.setLineDash) ctx.setLineDash([])

                    const gLbl = "⬚ Group (" + gb.count + ")" + (isScale ? "  [SCALE]" : "  [MOVE]")
                    ctx.font = "bold 14px 'JetBrainsMono Nerd Font'"
                    const gtw = ctx.measureText(gLbl).width + 20
                    drawRoundRect(ctx, gb.ox - gtw * 0.5, gb.by - 38, gtw, 24, 6)
                    ctx.fillStyle = isScale ? "#38bdf8" : ulStage.accent
                    ctx.fill()
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillStyle = "#0d0f16"
                    ctx.fillText(gLbl, gb.ox, gb.by - 26)

                    const gPivHot = isScale && (ulStage.dragMode === "groupScale" && ulStage.dragFromCenter)
                    ctx.beginPath()
                    ctx.moveTo(gb.ox - 12, gb.oy); ctx.lineTo(gb.ox + 12, gb.oy)
                    ctx.moveTo(gb.ox, gb.oy - 12); ctx.lineTo(gb.ox, gb.oy + 12)
                    ctx.lineWidth = gPivHot ? 2.6 : 1.8
                    ctx.strokeStyle = gPivHot ? "#f9e2af" : "#ccffffff"
                    ctx.stroke()
                    ctx.beginPath()
                    ctx.arc(gb.ox, gb.oy, gPivHot ? 6.5 : 4.5, 0, Math.PI * 2)
                    ctx.strokeStyle = gPivHot ? "#f9e2af" : (isScale ? "#38bdf8" : ulStage.accent)
                    ctx.stroke()

                    if (isScale) {
                        const gCorners = [
                            { id: "tl", x: gb.bx,        y: gb.by },
                            { id: "tr", x: gb.bx + gb.w, y: gb.by },
                            { id: "bl", x: gb.bx,        y: gb.by + gb.h },
                            { id: "br", x: gb.bx + gb.w, y: gb.by + gb.h }
                        ]
                        for (let c = 0; c < gCorners.length; c++) {
                            const ch = gCorners[c]
                            const hot = (ulStage.dragMode === "groupScale" && ulStage.dragHandle === ch.id) || (ulStage.hoverKind === "groupScale" && ulStage.hoverHandle === ch.id)
                            ctx.beginPath()
                            ctx.arc(ch.x, ch.y, hot ? 12.5 : 9.5, 0, Math.PI * 2)
                            ctx.fillStyle = hot ? "#ffffff" : ulStage.accent
                            ctx.fill()
                            ctx.lineWidth = 2.2
                            ctx.strokeStyle = hot ? ulStage.accent : "#ffffff"
                            ctx.stroke()
                        }
                        const gxSides = [
                            { id: "l", x: gb.bx,        y: gb.oy },
                            { id: "r", x: gb.bx + gb.w, y: gb.oy }
                        ]
                        for (let s = 0; s < gxSides.length; s++) {
                            const sh = gxSides[s]
                            const hot = (ulStage.dragMode === "groupScale" && ulStage.dragHandle === sh.id) || (ulStage.hoverKind === "groupScale" && ulStage.hoverHandle === sh.id)
                            const rw = hot ? 12 : 9, rh = hot ? 30 : 24
                            drawRoundRect(ctx, sh.x - rw * 0.5, sh.y - rh * 0.5, rw, rh, 4)
                            ctx.fillStyle = hot ? "#ffffff" : "#38bdf8"
                            ctx.fill()
                            ctx.lineWidth = 2.0; ctx.strokeStyle = hot ? "#38bdf8" : "#0b1220"; ctx.stroke()
                        }
                        const gySides = [
                            { id: "t", x: gb.ox, y: gb.by },
                            { id: "b", x: gb.ox, y: gb.by + gb.h }
                        ]
                        for (let s = 0; s < gySides.length; s++) {
                            const sh = gySides[s]
                            const hot = (ulStage.dragMode === "groupScale" && ulStage.dragHandle === sh.id) || (ulStage.hoverKind === "groupScale" && ulStage.hoverHandle === sh.id)
                            const rw = hot ? 30 : 24, rh = hot ? 12 : 9
                            drawRoundRect(ctx, sh.x - rw * 0.5, sh.y - rh * 0.5, rw, rh, 4)
                            ctx.fillStyle = hot ? "#ffffff" : "#4ade80"
                            ctx.fill()
                            ctx.lineWidth = 2.0; ctx.strokeStyle = hot ? "#4ade80" : "#0b1220"; ctx.stroke()
                        }
                        const pivTxt = (ulStage.dragMode === "groupScale" ? ulStage.dragFromCenter : (ulStage.scalePivot === "center")) ? "⊕ Center" : "◰ Edge"
                        const gHud = "Group (" + gb.count + ") · W: " + Math.round(gb.w) + "px · H: " + Math.round(gb.h) + "px · " + pivTxt + " · Shift: free · 0: 1:1"
                        ctx.font = "bold 13px 'JetBrainsMono Nerd Font'"
                        const ghw = ctx.measureText(gHud).width + 20
                        drawRoundRect(ctx, gb.ox - ghw * 0.5, gb.by + gb.h + 14, ghw, 26, 7)
                        ctx.fillStyle = "#e8090d1a"; ctx.fill()
                        ctx.lineWidth = 1.4; ctx.strokeStyle = ulStage.dragMode === "groupScale" ? "#f9e2af" : "#6638bdf8"; ctx.stroke()
                        ctx.textAlign = "center"; ctx.textBaseline = "middle"
                        ctx.fillStyle = ulStage.dragMode === "groupScale" ? "#f9e2af" : "#bae6fd"
                        ctx.fillText(gHud, gb.ox, gb.by + gb.h + 27)
                    }
                    ctx.restore()
                }
            }

            if (ulStage.marqueeActive) {
                const mx0 = Math.min(ulStage.marqueeX1, ulStage.marqueeX2)
                const my0 = Math.min(ulStage.marqueeY1, ulStage.marqueeY2)
                const mw = Math.abs(ulStage.marqueeX2 - ulStage.marqueeX1)
                const mh = Math.abs(ulStage.marqueeY2 - ulStage.marqueeY1)
                if (mw > 3 || mh > 3) {
                    ctx.save()
                    ctx.fillStyle = Qt.rgba(ulStage.accent.r, ulStage.accent.g, ulStage.accent.b, 0.14)
                    ctx.fillRect(mx0, my0, mw, mh)
                    if (ctx.setLineDash) ctx.setLineDash([8, 5])
                    ctx.lineWidth = 2.0
                    ctx.strokeStyle = ulStage.accent
                    ctx.strokeRect(mx0, my0, mw, mh)
                    if (ctx.setLineDash) ctx.setLineDash([])
                    ctx.restore()
                }
            }

            if (ulStage.toolMode === "move" && !isMultiSel && ulStage.selPath.length >= 2) {
                const pts = ulStage.selPath
                const closed = (ulStage.selPathMode === "loop")
                const segs = closed ? pts.length : (pts.length - 1)

                for (let s = 0; s < segs; s++) {
                    const a = pts[s]
                    const b = pts[(s + 1) % pts.length]
                    if (Math.hypot(b[0] - a[0], b[1] - a[1]) <= 70) continue
                    const mx = (a[0] + b[0]) * 0.5
                    const my = (a[1] + b[1]) * 0.5
                    const hotM = (ulStage.hoverKind === "pathMid" && ulStage.hoverIdx === s)
                    ctx.save()
                    ctx.beginPath()
                    ctx.arc(mx, my, hotM ? 13 : 11, 0, Math.PI * 2)
                    ctx.fillStyle = hotM ? "#38bdf8" : "#cc0b1222"
                    ctx.fill()
                    ctx.lineWidth = 1.8
                    ctx.strokeStyle = hotM ? "#ffffff" : "#9938bdf8"
                    ctx.stroke()
                    ctx.font = "bold 15px 'JetBrainsMono Nerd Font'"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillStyle = hotM ? "#071018" : "#bae6fd"
                    ctx.fillText("+", mx, my + 0.5)
                    ctx.restore()
                }

                for (let k = 0; k < pts.length; k++) {
                    const px = Number(pts[k][0])
                    const py = Number(pts[k][1])
                    const activeN = (ulStage.dragMode === "pathNode" && ulStage.dragPtIdx === k)
                    const hotN = activeN || (ulStage.hoverKind === "pathNode" && ulStage.hoverIdx === k)
                    ctx.save()
                    ctx.beginPath()
                    ctx.arc(px, py, hotN ? 16.5 : 14.0, 0, Math.PI * 2)
                    ctx.fillStyle = k === 0 ? "#4ade80" : (hotN ? "#7dd3fc" : "#0ea5e9")
                    ctx.fill()
                    ctx.lineWidth = activeN ? 3.5 : 2.5
                    ctx.strokeStyle = "#ffffff"
                    ctx.stroke()
                    ctx.font = "bold 13px 'JetBrainsMono Nerd Font'"
                    ctx.textAlign = "center"
                    ctx.textBaseline = "middle"
                    ctx.fillStyle = "#071018"
                    ctx.fillText(String(k + 1), px, py + 0.5)
                    ctx.restore()
                }
            }

            if (isTest) {
                const msg = ulStage.tr("studio_stage_test_banner", "󰐊  TEST MODE — Click directly ON objects for onClick · Hover highlights exact hitbox  (V: Move · S: Scale)")
                ctx.save()
                ctx.font = "bold 14px 'JetBrainsMono Nerd Font'"
                const mw = ctx.measureText(msg).width + 26
                drawRoundRect(ctx, width * 0.5 - mw * 0.5, 18, mw, 30, 8)
                ctx.fillStyle = "#dd0b1814"
                ctx.fill()
                ctx.lineWidth = 1.6
                ctx.strokeStyle = "#4ade80"
                ctx.stroke()
                ctx.textAlign = "center"
                ctx.textBaseline = "middle"
                ctx.fillStyle = "#86efac"
                ctx.fillText(msg, width * 0.5, 33)
                ctx.restore()
            }

            if (ulStage.drawingLasso && ulStage.lassoPts.length >= 2) {
                ctx.save()
                ctx.beginPath()
                ctx.moveTo(ulStage.lassoPts[0][0], ulStage.lassoPts[0][1])
                for (let k = 1; k < ulStage.lassoPts.length; k++) ctx.lineTo(ulStage.lassoPts[k][0], ulStage.lassoPts[k][1])
                ctx.lineWidth = 4.5
                ctx.strokeStyle = "#38bdf8"
                ctx.stroke()
                ctx.restore()
            }
        }
    }

    MouseArea {
        id: stagePointer
        anchors.fill: parent
        z: 50
        hoverEnabled: true
        preventStealing: true
        propagateComposedEvents: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

        cursorShape: {
            if (ulStage.toolMode === "test") return (ulStage.hoverKind === "testObj") ? Qt.PointingHandCursor : Qt.ArrowCursor
            const h = (ulStage.dragMode === "objScale" || ulStage.dragMode === "groupScale")
                ? ulStage.dragHandle
                : ((ulStage.hoverKind === "objScale" || ulStage.hoverKind === "groupScale") ? ulStage.hoverHandle : "")
            if (h === "l" || h === "r") return Qt.SizeHorCursor
            if (h === "t" || h === "b") return Qt.SizeVerCursor
            if (h === "tl" || h === "br") return Qt.SizeFDiagCursor
            if (h === "tr" || h === "bl") return Qt.SizeBDiagCursor
            if (h === "body") return Qt.SizeAllCursor
            if (ulStage.dragMode === "pathNode" || ulStage.dragMode === "objMove" || ulStage.dragMode === "groupMove") return Qt.ClosedHandCursor
            if (ulStage.dragMode === "lasso" || ulStage.dragMode === "marquee") return Qt.CrossCursor
            if (ulStage.hoverKind === "pathNode" || ulStage.hoverKind === "objMove") return Qt.OpenHandCursor
            if (ulStage.hoverKind === "pathMid") return Qt.PointingHandCursor
            return Qt.ArrowCursor
        }

        function snapshotGroup(sel) {
            const snap = []
            for (let k = 0; k < sel.length; k++) {
                const idx = sel[k]
                const o = ulStage.objects[idx]
                if (!o || o.visible === false) continue
                const b = ulStage.objBox(o)
                snap.push({ idx: idx, x: b.ox, y: b.oy, size: b.sz, sx: b.sx, sy: b.sy })
            }
            return snap
        }

        function pickTopObjAt(mx, my) {
            const ord = ulStage.sortedObjIndicesDesc()
            for (let oi = 0; oi < ord.length; oi++) {
                const i = ord[oi]
                const o = ulStage.objects[i]
                if (!o || o.visible === false) continue
                if (ulStage.pointInObjHitbox(o, mx, my, i)) return i
            }
            return -1
        }

        onPressed: m => {
            ulStage.forceActiveFocus()

            if (ulStage.toolMode === "test") {
                const btn = (m.button === Qt.RightButton) ? 2 : (m.button === Qt.MiddleButton ? 3 : 1)
                ulStage.testStageHover(m.x, m.y, true)
                ulStage.testStageClick(m.x, m.y, btn)
                return
            }

            const hit = ulStage.hitTest(m.x, m.y)
            const shiftHeld = (m.modifiers & Qt.ShiftModifier) !== 0

            if (m.button === Qt.MiddleButton) {
                if (ulStage.toolMode === "move" && hit.kind === "pathNode" && ulStage.selPath.length > 2) {
                    ulStage.removePathPoint(hit.objIdx, hit.ptIdx)
                    return
                }
                if (ulStage.selectedIdx < 0) return
                ulStage.dragMode = "lasso"
                ulStage.drawingLasso = true
                ulStage.lassoPts = [[Math.round(m.x), Math.round(m.y)]]
                wireCanvas.requestPaint()
                return
            }
            if (m.button !== Qt.LeftButton) return

            if (hit.kind === "pathNode") {
                ulStage.dragMode = "pathNode"
                ulStage.dragObjIdx = hit.objIdx
                ulStage.dragPtIdx = hit.ptIdx
                wireCanvas.requestPaint()
                return
            }

            if (hit.kind === "pathMid") {
                ulStage.insertPathPoint(hit.objIdx, hit.ptIdx, hit.mx, hit.my)
                ulStage.dragMode = "pathNode"
                ulStage.dragObjIdx = hit.objIdx
                ulStage.dragPtIdx = hit.ptIdx + 1
                wireCanvas.requestPaint()
                return
            }

            if (hit.kind === "groupScale") {
                if (shiftHeld && hit.handle === "body") {
                    const oi = pickTopObjAt(m.x, m.y)
                    if (oi >= 0) {
                        ulStage.toggleSelectObject(oi)
                        wireCanvas.requestPaint()
                        return
                    }
                }
                const sel = ulStage.activeSelection()
                const gb = ulStage.groupBox(sel)
                if (!gb) return
                ulStage.beginEdit()
                ulStage._groupDragSnap = snapshotGroup(sel)
                ulStage._groupStartBox = gb
                ulStage.dragMode = "groupScale"
                ulStage.dragHandle = hit.handle
                ulStage.dragObjIdx = ulStage.selectedIdx
                ulStage.dragStartMouseX = m.x
                ulStage.dragStartMouseY = m.y
                ulStage.dragStartDist = Math.max(24, Math.hypot(m.x - gb.ox, m.y - gb.oy))
                const altHeld = (m.modifiers & Qt.AltModifier) !== 0
                ulStage.dragFromCenter = (ulStage.scalePivot === "center") ? !altHeld : altHeld
                wireCanvas.requestPaint()
                return
            }

            if (hit.kind === "objScale") {
                if (shiftHeld && hit.handle === "body") {
                    const oi = pickTopObjAt(m.x, m.y)
                    if (oi >= 0) {
                        ulStage.toggleSelectObject(oi)
                        wireCanvas.requestPaint()
                        return
                    }
                }
                const o = ulStage.objects[hit.objIdx]
                if (!o) return
                ulStage.beginEdit()
                const b = ulStage.objBox(o)
                ulStage.dragMode = "objScale"
                ulStage.dragHandle = hit.handle
                ulStage.dragObjIdx = hit.objIdx
                ulStage.dragStartMouseX = m.x
                ulStage.dragStartMouseY = m.y
                ulStage.dragStartObjX = b.ox
                ulStage.dragStartObjY = b.oy
                ulStage.dragStartSize = b.sz
                ulStage.dragStartSx = b.sx
                ulStage.dragStartSy = b.sy
                ulStage.dragStartDist = Math.max(24, Math.hypot(m.x - b.ox, m.y - b.oy))
                const altHeld = (m.modifiers & Qt.AltModifier) !== 0
                ulStage.dragFromCenter = (ulStage.scalePivot === "center") ? !altHeld : altHeld
                wireCanvas.requestPaint()
                return
            }

            if (hit.kind === "objMove") {
                if (shiftHeld) {
                    ulStage.toggleSelectObject(hit.objIdx)
                    wireCanvas.requestPaint()
                    return
                }
                const curSel = ulStage.activeSelection()
                if (curSel.length >= 2 && curSel.indexOf(hit.objIdx) >= 0) {
                    if (ulStage.toolMode === "scale") {
                        wireCanvas.requestPaint()
                        return
                    }
                    ulStage.beginEdit()
                    ulStage._groupDragSnap = snapshotGroup(curSel)
                    ulStage.dragMode = "groupMove"
                    ulStage.dragStartMouseX = m.x
                    ulStage.dragStartMouseY = m.y
                    wireCanvas.requestPaint()
                    return
                }
                ulStage.selectObject(hit.objIdx)
                if (ulStage.toolMode === "scale") {
                    wireCanvas.requestPaint()
                    return
                }
                const o = ulStage.objects[hit.objIdx]
                ulStage.beginEdit()
                ulStage.dragMode = "objMove"
                ulStage.dragObjIdx = hit.objIdx
                ulStage.dragOffX = Number(o.x || ulStage.canvasW * 0.5) - m.x
                ulStage.dragOffY = Number(o.y || ulStage.canvasH * 0.5) - m.y
                wireCanvas.requestPaint()
                return
            }

            ulStage.dragMode = "marquee"
            ulStage.marqueeActive = true
            ulStage.marqueeX1 = m.x
            ulStage.marqueeY1 = m.y
            ulStage.marqueeX2 = m.x
            ulStage.marqueeY2 = m.y
            ulStage._marqueeAdditive = shiftHeld
            ulStage._marqueeBaseSel = shiftHeld ? ulStage.activeSelection() : []
            wireCanvas.requestPaint()
        }

        onPositionChanged: m => {
            if (ulStage.toolMode === "test") {
                ulStage.testStageHover(m.x, m.y, true)
                const th = ulStage.hitTest(m.x, m.y)
                const tIdx = th.objIdx !== undefined ? th.objIdx : -1
                if (ulStage.hoverKind !== th.kind || ulStage.hoverIdx !== tIdx) {
                    ulStage.hoverKind = th.kind
                    ulStage.hoverIdx = tIdx
                    wireCanvas.requestPaint()
                }
                return
            }

            if (ulStage.dragMode === "marquee") {
                ulStage.marqueeX2 = m.x
                ulStage.marqueeY2 = m.y
                const x0 = Math.min(ulStage.marqueeX1, ulStage.marqueeX2)
                const y0 = Math.min(ulStage.marqueeY1, ulStage.marqueeY2)
                const x1 = Math.max(ulStage.marqueeX1, ulStage.marqueeX2)
                const y1 = Math.max(ulStage.marqueeY1, ulStage.marqueeY2)
                if (Math.hypot(x1 - x0, y1 - y0) >= 6) {
                    const picked = ulStage._marqueeAdditive ? ulStage._marqueeBaseSel.slice(0) : []
                    for (let i = 0; i < ulStage.objects.length; i++) {
                        const o = ulStage.objects[i]
                        if (!o || o.visible === false) continue
                        const b = ulStage.objBox(o)
                        const overlap = !(b.bx + b.w < x0 || b.bx > x1 || b.by + b.h < y0 || b.by > y1)
                        if (overlap && picked.indexOf(i) < 0) picked.push(i)
                    }
                    ulStage.setSelection(picked, picked.length > 0 ? picked[picked.length - 1] : -1)
                }
                wireCanvas.requestPaint()
                return
            }

            if (ulStage.dragMode === "lasso") {
                const pts = ulStage.lassoPts
                const last = pts[pts.length - 1]
                if (Math.hypot(m.x - last[0], m.y - last[1]) >= 22) {
                    const next = pts.slice(0)
                    next.push([Math.round(m.x), Math.round(m.y)])
                    ulStage.lassoPts = next
                    wireCanvas.requestPaint()
                }
                return
            }

            if (ulStage.dragMode === "pathNode") {
                const nx = Math.max(20, Math.min(ulStage.canvasW - 20, Math.round(m.x)))
                const ny = Math.max(20, Math.min(ulStage.canvasH - 20, Math.round(m.y)))
                ulStage.movePathPoint(ulStage.dragObjIdx, ulStage.dragPtIdx, nx, ny)
                return
            }

            if (ulStage.dragMode === "groupMove") {
                const dx = m.x - ulStage.dragStartMouseX
                const dy = m.y - ulStage.dragStartMouseY
                const snap = ulStage._groupDragSnap || []
                const updates = []
                for (let k = 0; k < snap.length; k++) {
                    const it = snap[k]
                    updates.push({
                        idx: it.idx,
                        x: Math.max(20, Math.min(ulStage.canvasW - 20, Math.round(it.x + dx))),
                        y: Math.max(20, Math.min(ulStage.canvasH - 20, Math.round(it.y + dy)))
                    })
                }
                ulStage.batchTransformObjects(updates)
                return
            }

            if (ulStage.dragMode === "objMove") {
                const nx = Math.max(40, Math.min(ulStage.canvasW - 40, Math.round(m.x + ulStage.dragOffX)))
                const ny = Math.max(40, Math.min(ulStage.canvasH - 40, Math.round(m.y + ulStage.dragOffY)))
                ulStage.moveObject(ulStage.dragObjIdx, nx, ny)
                return
            }

            if (ulStage.dragMode === "groupScale") {
                const gb = ulStage._groupStartBox
                const snap = ulStage._groupDragSnap || []
                if (!gb || snap.length === 0) return
                const h = ulStage.dragHandle
                const initW = Math.max(24, gb.w)
                const initH = Math.max(24, gb.h)
                const altHeld = (m.modifiers & Qt.AltModifier) !== 0
                const fromCenter = (ulStage.scalePivot === "center") ? !altHeld : altHeld
                ulStage.dragFromCenter = fromCenter
                const shiftHeld = (m.modifiers & Qt.ShiftModifier) !== 0

                let pivX = gb.ox
                let pivY = gb.oy
                let fx = 1.0
                let fy = 1.0
                let isUniform = false

                if (h === "body") {
                    const curD = Math.max(12, Math.hypot(m.x - gb.ox, m.y - gb.oy))
                    const ratio = Math.max(0.12, Math.min(6.0, curD / Math.max(24, ulStage.dragStartDist)))
                    fx = ratio; fy = ratio; isUniform = true
                } else {
                    const affectsX = (h === "l" || h === "r" || h === "tl" || h === "tr" || h === "bl" || h === "br")
                    const affectsY = (h === "t" || h === "b" || h === "tl" || h === "tr" || h === "bl" || h === "br")
                    const isCorner = affectsX && affectsY

                    if (fromCenter) {
                        if (affectsX) fx = Math.max(0.12, Math.min(6.0, (Math.abs(m.x - gb.ox) * 2.0) / initW))
                        if (affectsY) fy = Math.max(0.12, Math.min(6.0, (Math.abs(m.y - gb.oy) * 2.0) / initH))
                    } else {
                        if (h === "r" || h === "tr" || h === "br") {
                            pivX = gb.bx
                            fx = Math.max(0.12, Math.min(6.0, (m.x - pivX) / initW))
                        } else if (h === "l" || h === "tl" || h === "bl") {
                            pivX = gb.bx + gb.w
                            fx = Math.max(0.12, Math.min(6.0, (pivX - m.x) / initW))
                        }
                        if (h === "b" || h === "bl" || h === "br") {
                            pivY = gb.by
                            fy = Math.max(0.12, Math.min(6.0, (m.y - pivY) / initH))
                        } else if (h === "t" || h === "tl" || h === "tr") {
                            pivY = gb.by + gb.h
                            fy = Math.max(0.12, Math.min(6.0, (pivY - m.y) / initH))
                        }
                    }

                    if (isCorner && !shiftHeld) {
                        const uni = Math.max(fx, fy)
                        fx = uni; fy = uni; isUniform = true
                    }
                }

                const updates = []
                for (let k = 0; k < snap.length; k++) {
                    const it = snap[k]
                    const nx = Math.max(20, Math.min(ulStage.canvasW - 20, Math.round(pivX + (it.x - pivX) * fx)))
                    const ny = Math.max(20, Math.min(ulStage.canvasH - 20, Math.round(pivY + (it.y - pivY) * fy)))
                    if (isUniform) {
                        const rawSz = it.size * fx
                        const newSz = Math.max(24, Math.min(900, Math.round(rawSz)))
                        const rem = rawSz / Math.max(1, newSz)
                        updates.push({
                            idx: it.idx, x: nx, y: ny, size: newSz,
                            scaleX: Math.max(0.15, Math.min(6.0, it.sx * rem)),
                            scaleY: Math.max(0.15, Math.min(6.0, it.sy * rem))
                        })
                    } else {
                        updates.push({
                            idx: it.idx, x: nx, y: ny, size: it.size,
                            scaleX: Math.max(0.15, Math.min(6.0, it.sx * fx)),
                            scaleY: Math.max(0.15, Math.min(6.0, it.sy * fy))
                        })
                    }
                }
                ulStage.batchTransformObjects(updates)
                return
            }

            if (ulStage.dragMode === "objScale") {
                const h = ulStage.dragHandle
                const baseSz = Math.max(40, ulStage.dragStartSize)
                const initW = Math.max(36, baseSz * ulStage.dragStartSx)
                const initH = Math.max(36, baseSz * ulStage.dragStartSy)
                const altHeld = (m.modifiers & Qt.AltModifier) !== 0
                const fromCenter = (ulStage.scalePivot === "center") ? !altHeld : altHeld
                ulStage.dragFromCenter = fromCenter
                const shiftHeld = (m.modifiers & Qt.ShiftModifier) !== 0

                if (h === "body") {
                    const curD = Math.max(12, Math.hypot(m.x - ulStage.dragStartObjX, m.y - ulStage.dragStartObjY))
                    const ratio = curD / Math.max(24, ulStage.dragStartDist)
                    const newSz = Math.max(40, Math.min(900, Math.round(baseSz * ratio)))
                    ulStage.transformObject(ulStage.dragObjIdx, ulStage.dragStartObjX, ulStage.dragStartObjY, newSz, ulStage.dragStartSx, ulStage.dragStartSy)
                    return
                }

                let newX = ulStage.dragStartObjX
                let newY = ulStage.dragStartObjY
                let newSz = baseSz
                let newSx = ulStage.dragStartSx
                let newSy = ulStage.dragStartSy

                const affectsX = (h === "l" || h === "r" || h === "tl" || h === "tr" || h === "bl" || h === "br")
                const affectsY = (h === "t" || h === "b" || h === "tl" || h === "tr" || h === "bl" || h === "br")
                const isCorner = affectsX && affectsY

                let newW = initW
                let newH = initH

                if (fromCenter) {
                    if (affectsX) newW = Math.max(36, Math.min(ulStage.canvasW - 80, Math.abs(m.x - ulStage.dragStartObjX) * 2.0))
                    if (affectsY) newH = Math.max(36, Math.min(ulStage.canvasH - 40, Math.abs(m.y - ulStage.dragStartObjY) * 2.0))
                } else {
                    if (h === "r" || h === "tr" || h === "br") {
                        const leftEdge = ulStage.dragStartObjX - initW * 0.5
                        newW = Math.max(36, Math.min(ulStage.canvasW - 80, m.x - leftEdge))
                        newX = leftEdge + newW * 0.5
                    } else if (h === "l" || h === "tl" || h === "bl") {
                        const rightEdge = ulStage.dragStartObjX + initW * 0.5
                        newW = Math.max(36, Math.min(ulStage.canvasW - 80, rightEdge - m.x))
                        newX = rightEdge - newW * 0.5
                    }
                    if (h === "b" || h === "bl" || h === "br") {
                        const topEdge = ulStage.dragStartObjY - initH * 0.5
                        newH = Math.max(36, Math.min(ulStage.canvasH - 40, m.y - topEdge))
                        newY = topEdge + newH * 0.5
                    } else if (h === "t" || h === "tl" || h === "tr") {
                        const botEdge = ulStage.dragStartObjY + initH * 0.5
                        newH = Math.max(36, Math.min(ulStage.canvasH - 40, botEdge - m.y))
                        newY = botEdge - newH * 0.5
                    }
                }

                if (isCorner && !shiftHeld) {
                    const ratio = Math.max(newW / Math.max(1, initW), newH / Math.max(1, initH))
                    newSz = Math.max(40, Math.min(900, Math.round(baseSz * ratio)))
                    if (!fromCenter) {
                        const actualW = newSz * ulStage.dragStartSx
                        const actualH = newSz * ulStage.dragStartSy
                        if (h === "tr" || h === "br") newX = (ulStage.dragStartObjX - initW * 0.5) + actualW * 0.5
                        else newX = (ulStage.dragStartObjX + initW * 0.5) - actualW * 0.5
                        if (h === "bl" || h === "br") newY = (ulStage.dragStartObjY - initH * 0.5) + actualH * 0.5
                        else newY = (ulStage.dragStartObjY + initH * 0.5) - actualH * 0.5
                    }
                } else {
                    if (affectsX) newSx = Number(Math.max(0.15, Math.min(6.0, newW / baseSz)).toFixed(2))
                    if (affectsY) newSy = Number(Math.max(0.15, Math.min(6.0, newH / baseSz)).toFixed(2))
                }

                ulStage.transformObject(
                    ulStage.dragObjIdx,
                    Math.round(Math.max(20, Math.min(ulStage.canvasW - 20, newX))),
                    Math.round(Math.max(20, Math.min(ulStage.canvasH - 20, newY))),
                    newSz,
                    newSx,
                    newSy
                )
                return
            }

            const hit = ulStage.hitTest(m.x, m.y)
            const nextIdx = (hit.kind === "pathNode" || hit.kind === "pathMid") ? hit.ptIdx : (hit.objIdx !== undefined ? hit.objIdx : -1)
            const nextH = hit.handle || ""
            if (ulStage.hoverKind !== hit.kind || ulStage.hoverIdx !== nextIdx || ulStage.hoverHandle !== nextH) {
                ulStage.hoverKind = hit.kind
                ulStage.hoverIdx = nextIdx
                ulStage.hoverHandle = nextH
                wireCanvas.requestPaint()
            }
        }

        onReleased: {
            if (ulStage.dragMode === "marquee") {
                const dist = Math.hypot(ulStage.marqueeX2 - ulStage.marqueeX1, ulStage.marqueeY2 - ulStage.marqueeY1)
                if (dist < 6 && !ulStage._marqueeAdditive) {
                    ulStage.setSelection([], -1)
                }
                ulStage.marqueeActive = false
            }
            if (ulStage.dragMode === "lasso") {
                ulStage.drawingLasso = false
                if (ulStage.selectedIdx >= 0 && ulStage.lassoPts.length >= 2) {
                    const clean = ulStage.simplifyPath(ulStage.lassoPts, 28)
                    ulStage.commitLassoPath(ulStage.selectedIdx, clean)
                }
                ulStage.lassoPts = []
            }
            ulStage.dragMode = ""
            ulStage.dragHandle = ""
            ulStage.dragObjIdx = -1
            ulStage.dragPtIdx = -1
            ulStage._groupDragSnap = []
            ulStage._groupStartBox = null
            wireCanvas.requestPaint()
        }

        onCanceled: {
            ulStage.marqueeActive = false
            ulStage.drawingLasso = false
            ulStage.lassoPts = []
            ulStage.dragMode = ""
            ulStage.dragHandle = ""
            ulStage.dragObjIdx = -1
            ulStage.dragPtIdx = -1
            ulStage._groupDragSnap = []
            ulStage._groupStartBox = null
            wireCanvas.requestPaint()
        }

        onExited: {
            if (ulStage.toolMode === "test") {
                ulStage.testStageHover(0, 0, false)
            }
            if (ulStage.dragMode === "") {
                ulStage.hoverKind = ""
                ulStage.hoverHandle = ""
                ulStage.hoverIdx = -1
                wireCanvas.requestPaint()
            }
        }
    }
}
