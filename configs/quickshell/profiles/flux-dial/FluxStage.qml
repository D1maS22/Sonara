import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

PanelWindow {
    id: stageWin

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "qs-flux-stage"
    color: "transparent"
    visible: !AppState.inFullscreen

    readonly property bool splitMode: AppState.fluxHasWindows && !AppState.dialSummoned
    readonly property bool dialVisible: !splitMode && AppState.activeHub === ""
    readonly property bool fullCatch: AppState.dialSummoned || AppState.activeHub !== ""
    readonly property bool anyEdgeHovered: topHint.hintHovered || bottomHint.hintHovered || leftHint.hintHovered || rightHint.hintHovered

    property real audioPhase: 0.0

    // =========================================================================
    // ЦВЕТ БАТАРЕИ + ИКОНКА РЕЖИМА ПИТАНИЯ
    // =========================================================================
    function mixColor(c1, c2, t) {
        const k = Math.max(0.0, Math.min(1.0, t))
        return Qt.rgba(
            c1.r + (c2.r - c1.r) * k,
            c1.g + (c2.g - c1.g) * k,
            c1.b + (c2.b - c1.b) * k,
            1.0
        )
    }

    readonly property color batteryColor: {
        if (AppState.fluxBatCharging) return Qt.color("#52eea2")
        const pct = AppState.fluxBatPct
        const colLow = Qt.color("#ff3b5c")
        const colMid = Qt.color("#ffb84d")
        const colHi = AppState.accent
        if (pct <= 15) return colLow
        if (pct < 35) return mixColor(colLow, colMid, (pct - 15.0) / 20.0)
        if (pct < 70) return mixColor(colMid, colHi, (pct - 35.0) / 35.0)
        return colHi
    }

    readonly property color sysLoadColor: {
        const peak = Math.max(AppState.cpuPct, AppState.ramPct)
        const colHi = Qt.color("#ff3b5c")
        const colMid = Qt.color("#ffb84d")
        if (peak >= 85) return colHi
        if (peak >= 60) return mixColor(colMid, colHi, (peak - 60.0) / 25.0)
        if (peak >= 35) return mixColor(AppState.accent, colMid, (peak - 35.0) / 25.0)
        return AppState.accent
    }
    readonly property color meterColor: AppState.showSysLoad ? sysLoadColor : batteryColor

    readonly property string powerGlyph: {
        if (AppState.powerProfile === "power-saver") return "󰌪"
        if (AppState.powerProfile === "performance") return "󰓅"
        return "󰾅"
    }

    readonly property color powerColor: {
        if (AppState.powerProfile === "power-saver") return Qt.color("#6ee7b7")
        if (AppState.powerProfile === "performance") return Qt.color("#ff7a59")
        return AppState.accent
    }

    // =========================================================================
    // OSD ГРОМКОСТИ / ЯРКОСТИ / МИКРОФОНА + ОБЪЁМНАЯ КАПЛЯ В ВОДЕ
    // =========================================================================
    property bool osdArmed: false
    property bool osdActive: false
    property string osdKind: "vol"
    property int osdValue: 0
    property bool osdMuted: false
    property real osdDisplayVal: 0.0
    property real osdExpand: osdActive ? 1.0 : 0.0

    property string _prevVolText: ""
    property string _prevBriText: ""
    property string _prevMicText: ""
    property string _prevPowerProfile: ""

    Behavior on osdDisplayVal {
        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
    }
    Behavior on osdExpand {
        NumberAnimation {
            duration: stageWin.osdActive ? 230 : 280
            easing.type: stageWin.osdActive ? Easing.OutBack : Easing.InOutCubic
            easing.overshoot: 1.08
        }
    }

    readonly property string osdGlyph: {
        if (osdKind === "bri") return "󰃠"
        if (osdKind === "mic") return osdMuted ? "󰍭" : "󰍬"
        return osdMuted ? "󰝟" : (osdValue <= 0 ? "󰕿" : (osdValue < 50 ? "󰖀" : "󰕾"))
    }

    readonly property color osdColor: {
        if (osdMuted) return Qt.color("#ff5c7a")
        if (osdKind === "bri") return Qt.color("#ffd166")
        if (osdKind === "mic") return Qt.color("#66f2ff")
        if (osdKind === "vol" && osdValue > 100) return Qt.color("#ff6b4a")
        return AppState.accent
    }

    function parsePct(str) {
        if (!str) return 0
        const m = String(str).match(/(\d+)/)
        return m ? Math.max(0, Math.min(150, parseInt(m[1], 10))) : 0
    }

    function isMutedStr(str) {
        const s = String(str || "").toLowerCase()
        return s.indexOf("mute") >= 0 || s.indexOf("󰝟") >= 0 || s.indexOf("󰍭") >= 0 || s.indexOf("\uf026") >= 0 || s.indexOf("\uf131") >= 0
    }

    function rippleOrigin() {
        if (stageWin.coreOrbiting && AppState.activeHub === "") {
            return { x: driftCore.visCenterX, y: driftCore.visCenterY }
        }
        return { x: stageWin.width * 0.5, y: stageWin.height * 0.5 }
    }

    function spawnWaterDrop(col, waveCount, maxRadius) {
        if (AppState.inFullscreen || AppState.powerProfile === "power-saver") return
        const orig = rippleOrigin()
        const cnt = Math.min(2, waveCount || 2)
        const maxR = maxRadius || (stageWin.coreOrbiting ? 300 : 230)
        const list = rippleCanvas.ripples.slice()
        const seedBase = Math.random() * 6.283

        // 0. Всплеск в точке удара капли
        list.push({
            kind: "splash",
            x: orig.x, y: orig.y,
            t: 0.0,
            maxR: 64,
            r: col.r, g: col.g, b: col.b,
            strength: 1.0,
            seed: seedBase
        })

        // 1-2. Широкие дисперсионные волны (основная + мягкая догоняющая)
        for (let i = 0; i < cnt; i++) {
            list.push({
                kind: "wave",
                x: orig.x, y: orig.y,
                t: -i * 0.21,
                maxR: maxR - i * 48,
                r: col.r, g: col.g, b: col.b,
                strength: i === 0 ? 1.0 : 0.62,
                seed: seedBase + i * 1.9
            })
        }

        // Не копим «радарную кашу» при быстрой прокрутке
        if (list.length > 6) list.splice(0, list.length - 6)
        rippleCanvas.ripples = list
        rippleCanvas.requestPaint()
    }

    function triggerOsd(kind, pct, muted, deltaSign) {
        osdKind = kind
        osdValue = pct
        osdMuted = muted
        osdDisplayVal = muted ? 0.0 : Math.min(1.0, pct / (kind === "vol" ? 150.0 : 100.0))
        osdActive = true
        osdHideTimer.restart()

        if (stageWin.dialVisible && deltaSign !== 0) {
            centralDial.gearAngle = (centralDial.gearAngle + deltaSign * 0.24 + Math.PI * 2) % (Math.PI * 2)
        }

        const now = Date.now()
        if ((now - rippleCanvas._lastDropMs) >= 260) {
            rippleCanvas._lastDropMs = now
            spawnWaterDrop(osdColor, 2, stageWin.coreOrbiting ? 320 : 240)
        }
    }

    Timer {
        id: osdArmTimer
        interval: 1200
        running: true
        onTriggered: {
            stageWin._prevVolText = AppState.volText
            stageWin._prevBriText = AppState.briText
            stageWin._prevMicText = AppState.micText
            stageWin._prevPowerProfile = AppState.powerProfile
            stageWin.osdArmed = true
        }
    }

    Timer {
        id: osdHideTimer
        interval: 1550
        onTriggered: stageWin.osdActive = false
    }

    Connections {
        target: AppState
        function onVolTextChanged() {
            const cur = AppState.volText
            if (!stageWin.osdArmed) { stageWin._prevVolText = cur; return }
            if (cur === stageWin._prevVolText) return
            const oldPct = stageWin.parsePct(stageWin._prevVolText)
            const newPct = stageWin.parsePct(cur)
            const muted = stageWin.isMutedStr(cur)
            const sign = (newPct > oldPct) ? 1 : (newPct < oldPct ? -1 : 0)
            stageWin._prevVolText = cur
            stageWin.triggerOsd("vol", newPct, muted, sign)
        }
        function onBriTextChanged() {
            const cur = AppState.briText
            if (!stageWin.osdArmed) { stageWin._prevBriText = cur; return }
            if (cur === stageWin._prevBriText) return
            const oldPct = stageWin.parsePct(stageWin._prevBriText)
            const newPct = stageWin.parsePct(cur)
            const sign = (newPct > oldPct) ? 1 : (newPct < oldPct ? -1 : 0)
            stageWin._prevBriText = cur
            stageWin.triggerOsd("bri", newPct, false, sign)
        }
        function onMicTextChanged() {
            const cur = AppState.micText
            if (!stageWin.osdArmed) { stageWin._prevMicText = cur; return }
            if (cur === stageWin._prevMicText) return
            const newPct = stageWin.parsePct(cur)
            const muted = stageWin.isMutedStr(cur)
            stageWin._prevMicText = cur
            stageWin.triggerOsd("mic", newPct, muted, 0)
        }
        function onPowerProfileChanged() {
            const cur = AppState.powerProfile
            if (!stageWin.osdArmed) { stageWin._prevPowerProfile = cur; return }
            if (cur === stageWin._prevPowerProfile) return
            stageWin._prevPowerProfile = cur
            stageWin.spawnWaterDrop(stageWin.powerColor, 2, stageWin.coreOrbiting ? 250 : 195)
        }
    }

    function domeRimColor(axis) {
        if (!AppState.ambiActive) return AppState.accent
        let arr = []
        if (axis === "top") arr = AppState.ambiTop
        else if (axis === "bottom") arr = AppState.ambiBottom
        else if (axis === "left") arr = AppState.ambiLeft
        else if (axis === "right") arr = AppState.ambiRight
        if (arr && arr.length > 0) {
            const c = arr[Math.floor(arr.length / 2)]
            if (c) return Qt.color(c)
        }
        return AppState.accent
    }

    // Базовая гладкая дуга с фейдом на концах (для импульсов переключения столов)
    function drawFeatheredArc(ctx, ocx, ocy, radius, a0, a1, r, g, b, alpha, widthMul) {
        if (alpha <= 0.01) return
        const x0 = ocx + Math.cos(a0) * radius
        const y0 = ocy + Math.sin(a0) * radius
        const x1 = ocx + Math.cos(a1) * radius
        const y1 = ocy + Math.sin(a1) * radius

        function makeGrad(peakA) {
            const gr = ctx.createLinearGradient(x0, y0, x1, y1)
            gr.addColorStop(0.00, Qt.rgba(r, g, b, 0.0))
            gr.addColorStop(0.18, Qt.rgba(r, g, b, peakA * 0.42))
            gr.addColorStop(0.50, Qt.rgba(r, g, b, peakA))
            gr.addColorStop(0.82, Qt.rgba(r, g, b, peakA * 0.42))
            gr.addColorStop(1.00, Qt.rgba(r, g, b, 0.0))
            return gr
        }

        const wm = widthMul || 1.0
        ctx.save()
        ctx.lineCap = "round"

        ctx.beginPath()
        ctx.arc(ocx, ocy, radius, a0, a1)
        ctx.lineWidth = 13.0 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * 0.16))
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(ocx, ocy, radius, a0, a1)
        ctx.lineWidth = 5.5 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * 0.36))
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(ocx, ocy, radius, a0, a1)
        ctx.lineWidth = 2.1 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * 0.96))
        ctx.stroke()

        ctx.restore()
    }

    // Живая музыкальная дуга с фейдом: 44 точки, модулируемые спектром CAVA + мягкий эхо-шлейф
    function drawLiveFeatheredArc(ctx, ocx, ocy, radius, a0, a1, r, g, b, alpha, widthMul, axis, waveAmp, bulgeDir) {
        if (alpha <= 0.01) return
        const bars = AppState.cavaBars || []
        const hasAudio = AppState.fluxAudioActive && bars.length > 0 && waveAmp > 0.1
        if (!hasAudio) {
            drawFeatheredArc(ctx, ocx, ocy, radius, a0, a1, r, g, b, alpha, widthMul)
            return
        }

        const nBars = bars.length
        let bStart = 0, bEnd = nBars - 1
        let phaseSeed = 0.0
        if (axis === "bottom") {
            // Бас и нижняя середина — самые мощные удары
            bStart = 0; bEnd = Math.max(6, Math.floor(nBars * 0.30)); phaseSeed = 0.0
        } else if (axis === "top") {
            // Верха и тарелки — живая искристая волна
            bStart = Math.floor(nBars * 0.45); bEnd = nBars - 1; phaseSeed = 2.1
        } else if (axis === "left") {
            bStart = Math.floor(nBars * 0.12); bEnd = Math.floor(nBars * 0.58); phaseSeed = 1.05
        } else {
            bStart = Math.floor(nBars * 0.18); bEnd = Math.floor(nBars * 0.68); phaseSeed = 3.15
        }

        const steps = 44
        const pts = []
        const echoPts = []
        const energy = AppState.fluxAudioEnergy
        const ph = stageWin.audioPhase
        const bDir = (bulgeDir === undefined) ? 1.0 : bulgeDir
        const spanBars = Math.max(1, bEnd - bStart)

        for (let i = 0; i <= steps; i++) {
            const u = i / steps
            const ang = a0 + u * (a1 - a0)
            // Колоколообразная огибающая: концы всегда идеально сходятся в 0
            const env = Math.pow(Math.sin(Math.PI * u), 1.30)
            // Симметрия от центра дуги к краям
            const mir = Math.abs(u * 2.0 - 1.0)
            const rawIdx = bStart + mir * spanBars
            const idx0 = Math.max(0, Math.min(nBars - 1, Math.floor(rawIdx)))
            const idxL = Math.max(0, idx0 - 1)
            const idxR = Math.min(nBars - 1, idx0 + 1)
            const smoothed = ((bars[idxL] || 0) * 0.25 + (bars[idx0] || 0) * 0.50 + (bars[idxR] || 0) * 0.25) / 100.0
            const boost = Math.pow(Math.max(0, smoothed), 0.82)

            // Бегущая гармоническая рябь вдоль струны
            const shimmer = Math.sin(u * Math.PI * 5.0 - ph * 5.2 + phaseSeed) * energy * (waveAmp * 0.18)
            const dr = (boost * waveAmp + shimmer) * env * bDir
            const rr = radius + dr
            pts.push([ocx + Math.cos(ang) * rr, ocy + Math.sin(ang) * rr])

            // Мягкий эхо-шлейф чуть дальше по волне
            const echoDr = (boost * waveAmp * 1.42 + energy * 4.5) * env * bDir
            const echoR = radius + echoDr
            echoPts.push([ocx + Math.cos(ang) * echoR, ocy + Math.sin(ang) * echoR])
        }

        const x0 = pts[0][0], y0 = pts[0][1]
        const x1 = pts[steps][0], y1 = pts[steps][1]

        function makeGrad(peakA) {
            const gr = ctx.createLinearGradient(x0, y0, x1, y1)
            gr.addColorStop(0.00, Qt.rgba(r, g, b, 0.0))
            gr.addColorStop(0.16, Qt.rgba(r, g, b, peakA * 0.45))
            gr.addColorStop(0.50, Qt.rgba(r, g, b, peakA))
            gr.addColorStop(0.84, Qt.rgba(r, g, b, peakA * 0.45))
            gr.addColorStop(1.00, Qt.rgba(r, g, b, 0.0))
            return gr
        }

        function traceSmooth(arr) {
            ctx.beginPath()
            ctx.moveTo(arr[0][0], arr[0][1])
            for (let i = 1; i < arr.length - 1; i++) {
                const mx = (arr[i][0] + arr[i + 1][0]) * 0.5
                const my = (arr[i][1] + arr[i + 1][1]) * 0.5
                ctx.quadraticCurveTo(arr[i][0], arr[i][1], mx, my)
            }
            ctx.lineTo(arr[arr.length - 1][0], arr[arr.length - 1][1])
        }

        const wm = (widthMul || 1.0) * (1.0 + energy * 0.28)
        ctx.save()
        ctx.lineCap = "round"
        ctx.lineJoin = "round"

        // Вторичный эхо-контур на громких битах
        if (energy > 0.08) {
            traceSmooth(echoPts)
            ctx.lineWidth = 3.2 * wm
            ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * energy * 0.34))
            ctx.stroke()
        }

        // Широкий мягкий ореол
        traceSmooth(pts)
        ctx.lineWidth = 14.0 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * (0.18 + energy * 0.14)))
        ctx.stroke()

        // Среднее свечение
        traceSmooth(pts)
        ctx.lineWidth = 5.8 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * (0.38 + energy * 0.16)))
        ctx.stroke()

        // Яркий световой хребет волны
        traceSmooth(pts)
        ctx.lineWidth = 2.2 * wm
        ctx.strokeStyle = makeGrad(Math.min(1.0, alpha * 0.98))
        ctx.stroke()

        ctx.restore()
    }

    Timer {
        id: audioPhaseTimer
        interval: 25
        repeat: true
        running: stageWin.visible && AppState.fluxAudioActive && AppState.activeHub === ""
        onTriggered: stageWin.audioPhase = (stageWin.audioPhase + 0.045) % (Math.PI * 200)
    }

    property bool coreOrbiting: splitMode
    property bool hintsDocked: splitMode

    onSplitModeChanged: {
        assembleTimer.stop()
        coreTransTimer.restart()
        driftCore.transitioning = true
        if (splitMode) {
            coreOrbiting = true
            hintsDocked = true
        } else {
            coreOrbiting = false
            assembleTimer.restart()
        }
    }

    Timer {
        id: assembleTimer
        interval: 75
        onTriggered: stageWin.hintsDocked = false
    }

    Timer {
        id: coreTransTimer
        interval: 430
        onTriggered: driftCore.transitioning = false
    }

    property real edgeProgress: hintsDocked ? 1.0 : 0.0
    Behavior on edgeProgress {
        NumberAnimation {
            duration: stageWin.hintsDocked ? 300 : 340
            easing.type: Easing.OutCubic
        }
    }

    mask: Region {
        regions: [
            Region { item: hitBackdrop },
            Region { item: hitDial },
            Region { item: hitTopHint },
            Region { item: hitBottomHint },
            Region { item: hitLeftHint },
            Region { item: hitRightHint },
            Region { item: hitCore }
        ]
    }

    Item {
        id: hitBackdrop
        x: 0; y: 0
        width: stageWin.fullCatch ? stageWin.width : 0
        height: stageWin.fullCatch ? stageWin.height : 0

        MouseArea {
            anchors.fill: parent
            enabled: stageWin.fullCatch
            onClicked: AppState.dismissDial()
        }
    }

    Item {
        id: hitDial
        readonly property real sz: centralDial.dialHovered ? 420 : 112
        width: stageWin.dialVisible ? sz : 0
        height: stageWin.dialVisible ? sz : 0
        x: (stageWin.width - width) * 0.5
        y: (stageWin.height - height) * 0.5
    }

    Item {
        id: hitTopHint
        x: topHint.x + 28; y: 0
        width: (stageWin.splitMode && topHint.visible) ? (topHint.width - 56) : 0
        height: (stageWin.splitMode && topHint.visible) ? 44 : 0
    }
    Item {
        id: hitBottomHint
        x: bottomHint.x + 28; y: stageWin.height - height
        width: (stageWin.splitMode && bottomHint.visible) ? (bottomHint.width - 56) : 0
        height: (stageWin.splitMode && bottomHint.visible) ? 44 : 0
    }
    Item {
        id: hitLeftHint
        x: 0; y: leftHint.y + 28
        width: (stageWin.splitMode && leftHint.visible) ? 44 : 0
        height: (stageWin.splitMode && leftHint.visible) ? (leftHint.height - 56) : 0
    }
    Item {
        id: hitRightHint
        x: stageWin.width - width; y: rightHint.y + 28
        width: (stageWin.splitMode && rightHint.visible) ? 44 : 0
        height: (stageWin.splitMode && rightHint.visible) ? (rightHint.height - 56) : 0
    }
    Item {
        id: hitCore
        readonly property real hSz: Math.round(40 + stageWin.osdExpand * 30)
        width: (stageWin.splitMode && !stageWin.anyEdgeHovered) ? hSz : 0
        height: (stageWin.splitMode && !stageWin.anyEdgeHovered) ? hSz : 0
        x: driftCore.visCenterX - width * 0.5
        y: driftCore.visCenterY - height * 0.5
    }

    // =========================================================================
    // ОБЪЁМНАЯ КАПЛЯ В ВОДЕ (ВСПЛЕСК + ШИРОКИЕ ГРАДИЕНТНЫЕ ВАЛЫ ГРЕБЕНЬ/ВПАДИНА)
    // =========================================================================
    Canvas {
        id: rippleCanvas
        anchors.fill: parent
        antialiasing: true
        z: 1
        visible: ripples.length > 0 && !AppState.inFullscreen

        property var ripples: []
        property double _lastDropMs: 0

        Timer {
            interval: 16
            repeat: true
            running: rippleCanvas.ripples.length > 0
            onTriggered: {
                const next = []
                for (let i = 0; i < rippleCanvas.ripples.length; i++) {
                    const rp = rippleCanvas.ripples[i]
                    const step = (rp.kind === "splash") ? 0.042 : 0.0175
                    const nt = rp.t + step
                    if (nt < 1.0) {
                        next.push({
                            kind: rp.kind,
                            x: rp.x, y: rp.y, t: nt, maxR: rp.maxR,
                            r: rp.r, g: rp.g, b: rp.b,
                            strength: rp.strength, seed: rp.seed
                        })
                    }
                }
                rippleCanvas.ripples = next
                rippleCanvas.requestPaint()
            }
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)

            for (let i = 0; i < ripples.length; i++) {
                const rp = ripples[i]
                if (rp.t <= 0.0) continue
                const u = rp.t

                if (rp.kind === "splash") {
                    // Мягкий световой всплеск поверхности в точке падения капли
                    const rad = 10.0 + (1.0 - Math.pow(1.0 - u, 2.2)) * rp.maxR
                    const a = Math.sin(Math.PI * u) * 0.55
                    const g = ctx.createRadialGradient(rp.x, rp.y, rad * 0.15, rp.x, rp.y, rad)
                    g.addColorStop(0.0, Qt.rgba(1.0, 1.0, 1.0, a * 0.45))
                    g.addColorStop(0.45, Qt.rgba(rp.r, rp.g, rp.b, a * 0.32))
                    g.addColorStop(0.80, Qt.rgba(rp.r, rp.g, rp.b, a * 0.14))
                    g.addColorStop(1.0, Qt.rgba(rp.r, rp.g, rp.b, 0.0))
                    ctx.beginPath()
                    ctx.arc(rp.x, rp.y, rad, 0, Math.PI * 2)
                    ctx.fillStyle = g
                    ctx.fill()
                    continue
                }

                // Дисперсионный водный вал: ширина волны растёт по мере распространения
                const ease = 1.0 - Math.pow(1.0 - u, 2.15)
                const rad = 18.0 + ease * rp.maxR
                const bandW = 14.0 + u * 28.0
                const innerR = Math.max(1.0, rad - bandW * 0.68)
                const outerR = rad + bandW * 0.34
                const env = Math.min(1.0, u * 5.0) * Math.pow(1.0 - u, 1.45) * rp.strength

                // 1. Объёмная полоса преломления (тёмная впадина сзади -> мягкий гребень спереди)
                const wg = ctx.createRadialGradient(rp.x, rp.y, innerR, rp.x, rp.y, outerR)
                wg.addColorStop(0.00, Qt.rgba(rp.r, rp.g, rp.b, 0.0))
                wg.addColorStop(0.24, Qt.rgba(0.02, 0.04, 0.08, env * 0.34))
                wg.addColorStop(0.56, Qt.rgba(rp.r, rp.g, rp.b, env * 0.18))
                wg.addColorStop(0.76, Qt.rgba(
                    rp.r * 0.50 + 0.50,
                    rp.g * 0.50 + 0.50,
                    rp.b * 0.50 + 0.50,
                    env * 0.46
                ))
                wg.addColorStop(0.88, Qt.rgba(1.0, 1.0, 1.0, env * 0.28))
                wg.addColorStop(1.00, Qt.rgba(rp.r, rp.g, rp.b, 0.0))

                ctx.save()
                ctx.beginPath()
                ctx.arc(rp.x, rp.y, outerR, 0, Math.PI * 2)
                ctx.arc(rp.x, rp.y, innerR, 0, Math.PI * 2, true)
                ctx.fillStyle = wg
                ctx.fill()

                // 2. Мягкий органический блик по гребню (лёгкая водная неровность вместо циркуля)
                const segs = 56
                const wobble = 0.016 * (1.0 - u * 0.35)
                const crestR = innerR + (outerR - innerR) * 0.78
                ctx.beginPath()
                for (let k = 0; k <= segs; k++) {
                    const ang = (k / segs) * Math.PI * 2
                    const wMod = 1.0 + wobble * Math.sin(ang * 3.0 + rp.seed) + (wobble * 0.65) * Math.cos(ang * 5.0 - rp.seed * 1.3)
                    const px = rp.x + Math.cos(ang) * crestR * wMod
                    const py = rp.y + Math.sin(ang) * crestR * wMod
                    if (k === 0) ctx.moveTo(px, py)
                    else ctx.lineTo(px, py)
                }
                ctx.closePath()
                // Направленный блик света на поверхности воды (ярче сверху-слева)
                const specG = ctx.createLinearGradient(
                    rp.x - crestR, rp.y - crestR,
                    rp.x + crestR, rp.y + crestR
                )
                specG.addColorStop(0.0, Qt.rgba(1.0, 1.0, 1.0, env * 0.58))
                specG.addColorStop(0.45, Qt.rgba(rp.r * 0.4 + 0.6, rp.g * 0.4 + 0.6, rp.b * 0.4 + 0.6, env * 0.22))
                specG.addColorStop(1.0, Qt.rgba(rp.r, rp.g, rp.b, env * 0.06))
                ctx.lineWidth = Math.max(1.0, 2.2 * (1.0 - u * 0.45))
                ctx.strokeStyle = specG
                ctx.stroke()
                ctx.restore()
            }
        }
    }

    // =========================================================================
    // ЦЕНТРАЛЬНАЯ ШЕСТЕРНЯ + 4 ДУГИ-ПОДСКАЗКИ + БАТАРЕЯ ФОНОМ + РЕЖИМ В ЦЕНТРЕ
    // =========================================================================
    Item {
        id: centralDial
        width: 440
        height: 440
        x: (stageWin.width - width) * 0.5
        y: (stageWin.height - height) * 0.5
        z: 2

        readonly property real cx: width * 0.5
        readonly property real cy: height * 0.5

        property bool dialHovered: false
        property bool dialDragging: false
        property string dragAxis: ""
        property real dragFill: 0.0
        property real cursorDx: 0
        property real cursorDy: 0
        property real cursorDist: 0
        property real gearAngle: 0
        property real smoothRotSpeed: 0.0014

        property int wsPulseDx: 0
        property int wsPulseDy: 0
        property real wsPulseAlpha: 0.0
        property double _lastWsPulseMs: 0

        Connections {
            target: AppState
            function onWsTransition(fromId, toId, dx, dy) {
                if (dx === 0 && dy === 0) return
                const now = Date.now()
                const foldDiag = AppState.wsMode === "grid"
                    && wsPulseAnim.running
                    && (now - centralDial._lastWsPulseMs) < 260
                    && ((centralDial.wsPulseDx !== 0 && centralDial.wsPulseDy === 0 && dx === 0 && dy !== 0)
                        || (centralDial.wsPulseDy !== 0 && centralDial.wsPulseDx === 0 && dy === 0 && dx !== 0))

                if (foldDiag) {
                    centralDial.wsPulseDx += dx
                    centralDial.wsPulseDy += dy
                } else {
                    centralDial.wsPulseDx = dx
                    centralDial.wsPulseDy = dy
                    centralDial._lastWsPulseMs = now
                }
                wsPulseAnim.restart()
            }
        }

        SequentialAnimation {
            id: wsPulseAnim
            NumberAnimation {
                target: centralDial
                property: "wsPulseAlpha"
                from: 0.0
                to: 1.0
                duration: 65
                easing.type: Easing.OutCubic
            }
            PauseAnimation { duration: 190 }
            NumberAnimation {
                target: centralDial
                property: "wsPulseAlpha"
                from: 1.0
                to: 0.0
                duration: 390
                easing.type: Easing.OutQuad
            }
            onFinished: {
                centralDial.wsPulseDx = 0
                centralDial.wsPulseDy = 0
            }
        }

        opacity: stageWin.dialVisible ? (1.0 - stageWin.edgeProgress * 0.85) : 0.0
        scale: stageWin.dialVisible ? (1.0 - stageWin.edgeProgress * 0.25) : 0.72
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: 220 } }
        Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutBack } }

        property real ringR: dialHovered
            ? 74
            : (stageWin.osdActive
                ? 48
                : ((AppState.fluxAudioHold && !AppState.fluxHasWindows) ? 44 : 38))

        Behavior on ringR {
            NumberAnimation {
                duration: 260
                easing.type: (centralDial.dialHovered || stageWin.osdActive) ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: 1.08
            }
        }

        readonly property real expandFactor: Math.max(0, Math.min(1, (ringR - 48) / 26.0))

        function arcClarity(axis, ax, ay) {
            if (dialDragging) return dragAxis === axis ? 1.0 : 0.14
            if (cursorDist < 16) return 0.52
            const dot = (cursorDx * ax + cursorDy * ay) / cursorDist
            const norm = Math.max(0, Math.min(1, (dot + 1.0) * 0.5))
            return 0.14 + 0.86 * Math.pow(norm, 1.55)
        }

        Timer {
            interval: 28
            repeat: true
            running: centralDial.visible
            onTriggered: {
                const targetSpd = AppState.fluxAudioActive
                    ? (0.0014 + Math.pow(AppState.fluxAudioEnergy, 1.15) * 0.040)
                    : 0.0012
                centralDial.smoothRotSpeed = centralDial.smoothRotSpeed * 0.82 + targetSpd * 0.18
                centralDial.gearAngle = (centralDial.gearAngle + centralDial.smoothRotSpeed) % (Math.PI * 2)
                dialCanvas.requestPaint()
            }
        }

        Canvas {
            id: dialCanvas
            anchors.fill: parent
            antialiasing: true

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)

                const cx = centralDial.cx
                const cy = centralDial.cy
                const r = centralDial.ringR
                const exp = centralDial.expandFactor
                const acc = AppState.accent
                const bat = stageWin.meterColor
                const bars = AppState.cavaBars || []
                const hasAudio = AppState.fluxAudioActive && bars.length > 0

                // 1. 4 вогнутые дуги-подсказки (живая реакция на музыку + фейд на концах)
                if (exp > 0.02) {
                    const span = Math.PI * 0.195
                    const arcs = [
                        { axis: "top",    ax: 0,  ay: -1, a0: Math.PI * 0.5 - span,  a1: Math.PI * 0.5 + span },
                        { axis: "bottom", ax: 0,  ay: 1,  a0: -Math.PI * 0.5 - span, a1: -Math.PI * 0.5 + span },
                        { axis: "left",   ax: -1, ay: 0,  a0: -span,                 a1: span },
                        { axis: "right",  ax: 1,  ay: 0,  a0: Math.PI - span,        a1: Math.PI + span }
                    ]
                    const ovalR = 235
                    const edgeGap = r + 24 + (1.0 - exp) * 24

                    for (let i = 0; i < arcs.length; i++) {
                        const a = arcs[i]
                        const clar = centralDial.arcClarity(a.axis, a.ax, a.ay)
                        const isTarget = centralDial.dialDragging && centralDial.dragAxis === a.axis
                        const fill = isTarget ? centralDial.dragFill : 0.0
                        const ocx = cx + a.ax * (edgeGap + ovalR)
                        const ocy = cy + a.ay * (edgeGap + ovalR)
                        const alpha = exp * Math.min(1.0, clar * (0.85 + fill * 0.45))

                        const mixR = acc.r * (0.35 - fill * 0.15) + (0.65 + fill * 0.15)
                        const mixG = acc.g * (0.35 - fill * 0.15) + (0.65 + fill * 0.15)
                        const mixB = acc.b * (0.35 - fill * 0.15) + (0.65 + fill * 0.15)
                        stageWin.drawLiveFeatheredArc(
                            ctx, ocx, ocy, ovalR, a.a0, a.a1,
                            mixR, mixG, mixB, alpha,
                            1.0 + fill * 0.45,
                            a.axis, 11.0 * clar, -1.0
                        )
                    }
                }

                // 2. Радиальная волна CAVA по внешнему ободу кольца
                if (hasAudio) {
                    const waveBaseR = r + 7
                    const maxAmp = centralDial.dialHovered ? 13 : 22
                    const nPts = 64
                    const waveAlpha = centralDial.dialHovered ? 0.34 : 0.74

                    ctx.save()
                    ctx.beginPath()
                    for (let i = 0; i <= nPts; i++) {
                        const idx = i % nPts
                        const bIdx = Math.floor((idx / nPts) * bars.length)
                        const v0 = bars[(bIdx - 1 + bars.length) % bars.length] || 0
                        const v1 = bars[bIdx] || 0
                        const v2 = bars[(bIdx + 1) % bars.length] || 0
                        const amp = ((v0 * 0.25 + v1 * 0.5 + v2 * 0.25) / 100.0) * maxAmp
                        const ang = (idx / nPts) * Math.PI * 2 - Math.PI * 0.5
                        const rr = waveBaseR + amp
                        const px = cx + Math.cos(ang) * rr
                        const py = cy + Math.sin(ang) * rr
                        if (i === 0) ctx.moveTo(px, py)
                        else ctx.lineTo(px, py)
                    }
                    ctx.closePath()
                    ctx.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, waveAlpha * 0.20)
                    ctx.fill()
                    ctx.lineWidth = centralDial.dialHovered ? 1.6 : 2.2
                    ctx.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, waveAlpha)
                    ctx.stroke()
                    ctx.restore()
                }

                // 3. Внешнее стеклянное кольцо с фоновой подсветкой БАТАРЕИ за шестернёй
                ctx.save()
                ctx.beginPath()
                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                const batStrength = AppState.showSysLoad ? (0.24 + Math.min(1.0, Math.max(AppState.cpuPct, AppState.ramPct) / 100.0) * 0.28) : ((AppState.fluxBatCharging || AppState.fluxBatPct < 45) ? 0.46 : 0.26)
                const bgGrad = ctx.createRadialGradient(cx, cy, r * 0.12, cx, cy, r)
                bgGrad.addColorStop(0.0, Qt.rgba(
                    AppState.bg.r * (1.0 - batStrength) + bat.r * batStrength,
                    AppState.bg.g * (1.0 - batStrength) + bat.g * batStrength,
                    AppState.bg.b * (1.0 - batStrength) + bat.b * batStrength,
                    0.90
                ))
                bgGrad.addColorStop(0.72, Qt.rgba(
                    AppState.bg.r * (1.0 - batStrength * 0.65) + bat.r * (batStrength * 0.65),
                    AppState.bg.g * (1.0 - batStrength * 0.65) + bat.g * (batStrength * 0.65),
                    AppState.bg.b * (1.0 - batStrength * 0.65) + bat.b * (batStrength * 0.65),
                    0.84
                ))
                bgGrad.addColorStop(1.0, Qt.rgba(0.032, 0.038, 0.068, 0.92))
                ctx.fillStyle = bgGrad
                ctx.fill()

                ctx.lineWidth = 4.0
                ctx.strokeStyle = Qt.rgba(bat.r, bat.g, bat.b, 0.26)
                ctx.stroke()

                ctx.lineWidth = 2.0
                ctx.strokeStyle = Qt.rgba(
                    bat.r * 0.55 + 0.45,
                    bat.g * 0.55 + 0.45,
                    bat.b * 0.55 + 0.45,
                    centralDial.dialHovered ? 0.92 : 0.78
                )
                ctx.stroke()
                ctx.restore()

                // 3z. Полудуги нагрузки CPU (слева) и RAM (справа) на ободе кольца
                if (AppState.showSysLoad && stageWin.osdExpand < 0.08) {
                    const cpuF = Math.max(0.02, Math.min(1.0, AppState.cpuPct / 100.0))
                    const ramF = Math.max(0.02, Math.min(1.0, AppState.ramPct / 100.0))
                    const spanA = Math.PI * 0.86
                    const cpuCol = AppState.cpuPct >= 80 ? Qt.color("#ff4d6d") : acc
                    const ramCol = AppState.ramPct >= 85 ? Qt.color("#ff4d6d") : Qt.color("#66f2ff")
                    const arR = r + 3.0
                    ctx.save()
                    ctx.lineCap = "round"
                    ctx.lineWidth = 2.6
                    // Трек обеих дуг
                    ctx.strokeStyle = "rgba(255,255,255,0.14)"
                    ctx.beginPath(); ctx.arc(cx, cy, arR, Math.PI * 0.57, Math.PI * 0.57 + spanA); ctx.stroke()
                    ctx.beginPath(); ctx.arc(cx, cy, arR, Math.PI * 0.43, Math.PI * 0.43 - spanA, true); ctx.stroke()
                    // Левая полудуга — CPU
                    ctx.strokeStyle = Qt.rgba(cpuCol.r, cpuCol.g, cpuCol.b, 0.94)
                    ctx.beginPath(); ctx.arc(cx, cy, arR, Math.PI * 0.57, Math.PI * 0.57 + spanA * cpuF); ctx.stroke()
                    // Правая полудуга — RAM
                    ctx.strokeStyle = Qt.rgba(ramCol.r, ramCol.g, ramCol.b, 0.94)
                    ctx.beginPath(); ctx.arc(cx, cy, arR, Math.PI * 0.43, Math.PI * 0.43 - spanA * ramF, true); ctx.stroke()
                    ctx.restore()
                }

                // 3a. Круговая дуга-шкала громкости / яркости / микрофона по ободу кольца
                if (stageWin.osdExpand > 0.02) {
                    const oc = stageWin.osdColor
                    const a0 = -Math.PI * 0.5
                    const frac = stageWin.osdMuted ? 1.0 : Math.max(0.02, Math.min(1.0, stageWin.osdDisplayVal))
                    const a1 = a0 + frac * Math.PI * 2
                    ctx.save()
                    ctx.lineCap = "round"

                    ctx.beginPath()
                    ctx.arc(cx, cy, r + 3.5, 0, Math.PI * 2)
                    ctx.lineWidth = 3.2
                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.14 * stageWin.osdExpand)
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(cx, cy, r + 3.5, a0, a1)
                    ctx.lineWidth = 7.5
                    ctx.strokeStyle = Qt.rgba(oc.r, oc.g, oc.b, 0.26 * stageWin.osdExpand)
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(cx, cy, r + 3.5, a0, a1)
                    ctx.lineWidth = 3.2
                    ctx.strokeStyle = Qt.rgba(oc.r, oc.g, oc.b, 0.96 * stageWin.osdExpand)
                    ctx.stroke()
                    ctx.restore()
                }

                // 3b. Световой блик на ободе кольца в сторону переключения стола
                if (centralDial.wsPulseAlpha > 0.02 && (centralDial.wsPulseDx !== 0 || centralDial.wsPulseDy !== 0)) {
                    const pAng = Math.atan2(-centralDial.wsPulseDy, centralDial.wsPulseDx)
                    const pSpan = 0.58
                    const pa = centralDial.wsPulseAlpha
                    stageWin.drawFeatheredArc(
                        ctx, cx, cy, r + 1.5,
                        pAng - pSpan, pAng + pSpan,
                        acc.r * 0.55 + 0.45,
                        acc.g * 0.55 + 0.45,
                        acc.b * 0.55 + 0.45,
                        pa, 1.15
                    )
                }

                // 4. Классическая 8-зубая шестерня внутри кольца
                const teeth = 8
                const gOuter = r * (centralDial.dialHovered ? 0.56 : 0.66)
                const gInner = gOuter * 0.76
                const gHole = gOuter * (stageWin.osdExpand > 0.1 ? 0.48 : 0.42)
                const step = (Math.PI * 2) / teeth

                ctx.save()
                ctx.translate(cx, cy)
                ctx.rotate(centralDial.gearAngle)

                ctx.beginPath()
                for (let k = 0; k < teeth; k++) {
                    const a0 = k * step
                    const a1 = a0 + step * 0.14
                    const a2 = a0 + step * 0.48
                    const a3 = a0 + step * 0.62
                    if (k === 0) ctx.moveTo(Math.cos(a0) * gInner, Math.sin(a0) * gInner)
                    else ctx.lineTo(Math.cos(a0) * gInner, Math.sin(a0) * gInner)
                    ctx.lineTo(Math.cos(a1) * gOuter, Math.sin(a1) * gOuter)
                    ctx.lineTo(Math.cos(a2) * gOuter, Math.sin(a2) * gOuter)
                    ctx.lineTo(Math.cos(a3) * gInner, Math.sin(a3) * gInner)
                }
                ctx.closePath()
                ctx.fillStyle = Qt.rgba(acc.r * 0.22 + 0.78, acc.g * 0.22 + 0.78, acc.b * 0.22 + 0.78, 0.92)
                ctx.fill()

                ctx.beginPath()
                ctx.arc(0, 0, gHole * 1.15, 0, Math.PI * 2)
                ctx.fillStyle = "#e6080a10"
                ctx.fill()
                ctx.lineWidth = 1.2
                ctx.strokeStyle = Qt.rgba(
                    stageWin.osdExpand > 0.1 ? stageWin.osdColor.r : stageWin.powerColor.r,
                    stageWin.osdExpand > 0.1 ? stageWin.osdColor.g : stageWin.powerColor.g,
                    stageWin.osdExpand > 0.1 ? stageWin.osdColor.b : stageWin.powerColor.b,
                    0.75
                )
                ctx.stroke()
                ctx.restore()
            }
        }

        // Центр шестерни: режим питания или OSD
        Item {
            anchors.centerIn: parent
            width: 44; height: 44

            Text {
                anchors.centerIn: parent
                visible: stageWin.osdExpand < 0.35
                opacity: 1.0 - stageWin.osdExpand * 2.8
                text: stageWin.powerGlyph
                color: stageWin.powerColor
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: centralDial.dialHovered ? 15 : 13
                font.bold: true
            }

            Column {
                anchors.centerIn: parent
                spacing: 0
                visible: stageWin.osdExpand >= 0.25
                opacity: Math.max(0, Math.min(1, (stageWin.osdExpand - 0.2) * 1.3))
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: stageWin.osdGlyph
                    color: stageWin.osdColor
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 12
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: stageWin.osdMuted ? AppState.tr("osd_muted", "MUTE") : (stageWin.osdValue + "%")
                    color: "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 9
                    font.bold: true
                }
            }
        }

        component DialArrow: Item {
            id: arr
            required property string glyph
            required property real ox
            required property real oy
            property bool allowedInMode: true

            readonly property bool isPulsing: (ox !== 0 && ((ox > 0 && centralDial.wsPulseDx > 0) || (ox < 0 && centralDial.wsPulseDx < 0)))
                || (oy !== 0 && ((oy < 0 && centralDial.wsPulseDy > 0) || (oy > 0 && centralDial.wsPulseDy < 0)))
            readonly property real pulseAmt: isPulsing ? centralDial.wsPulseAlpha : 0.0

            readonly property real innerR: centralDial.ringR * 0.78
            readonly property real outerR: centralDial.ringR + 14 + pulseAmt * 6
            readonly property real curR: centralDial.expandFactor > 0.35
                ? (innerR + pulseAmt * 3)
                : outerR

            width: 28; height: 28
            x: centralDial.cx + ox * curR - width * 0.5
            y: centralDial.cy + oy * curR - height * 0.5
            opacity: Math.max(centralDial.expandFactor, pulseAmt)
            scale: 1.0 + pulseAmt * 0.28
            visible: allowedInMode && opacity > 0.03

            readonly property bool nearCursor: centralDial.dialHovered &&
                Math.hypot(centralDial.cursorDx - ox * innerR,
                           centralDial.cursorDy - oy * innerR) < 18

            Rectangle {
                visible: arr.pulseAmt > 0.03
                anchors.centerIn: parent
                width: 24; height: 24; radius: 12
                color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, arr.pulseAmt * 0.30)
                border.width: 1
                border.color: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, arr.pulseAmt * 0.72)
            }

            Text {
                anchors.centerIn: parent
                text: arr.glyph
                color: (arr.nearCursor || arr.pulseAmt > 0.15) ? AppState.accent : "#ebffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: (arr.nearCursor || arr.pulseAmt > 0.15) ? 14 : 12
                font.bold: true
            }
        }

        DialArrow { allowedInMode: AppState.wsMode === "grid"; glyph: "\uf077"; ox: 0;  oy: -1 }
        DialArrow { allowedInMode: AppState.wsMode === "grid"; glyph: "\uf078"; ox: 0;  oy: 1 }
        DialArrow { glyph: "\uf053"; ox: -1; oy: 0 }
        DialArrow { glyph: "\uf054"; ox: 1;  oy: 0 }

        component ArcHintIcon: Item {
            id: ahi
            required property string axis
            required property string iconGlyph
            required property real ax
            required property real ay

            readonly property real clar: centralDial.arcClarity(axis, ax, ay)
            readonly property bool isTarget: centralDial.dialDragging && centralDial.dragAxis === axis
            readonly property real audioBeat: AppState.fluxAudioActive ? (AppState.fluxAudioEnergy * 0.12) : 0.0
            readonly property real dist: centralDial.ringR + 48 + (1.0 - centralDial.expandFactor) * 24

            width: 36; height: 36
            x: centralDial.cx + ax * dist - width * 0.5
            y: centralDial.cy + ay * dist - height * 0.5
            opacity: centralDial.expandFactor * Math.max(0.16, clar)
            scale: 0.90 + 0.22 * clar + (isTarget ? centralDial.dragFill * 0.16 : 0) + audioBeat
            visible: centralDial.expandFactor > 0.05

            Behavior on opacity { NumberAnimation { duration: 100 } }
            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

            Text {
                anchors.centerIn: parent
                text: ahi.iconGlyph
                color: (ahi.clar > 0.72 || ahi.isTarget) ? "#ffffff" : AppState.accent
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 18
                font.bold: true
            }
        }

        ArcHintIcon { id: hintTop;    axis: "top";    iconGlyph: "󰒓"; ax: 0;  ay: -1 }
        ArcHintIcon { id: hintBottom; axis: "bottom"; iconGlyph: "󰀻"; ax: 0;  ay: 1 }
        ArcHintIcon { id: hintLeft;   axis: "left";   iconGlyph: "󰂚"; ax: -1; ay: 0 }
        ArcHintIcon { id: hintRight;  axis: "right";  iconGlyph: AppState.aiEnabled ? AppState.aiBadge : "󰅌"; ax: 1; ay: 0 }

        MouseArea {
            id: dialMouse
            anchors.fill: parent
            enabled: stageWin.dialVisible
            hoverEnabled: true
            preventStealing: true

            property real pressX: 0
            property real pressY: 0
            property bool firedDuringDrag: false

            function updateCursor(mx, my) {
                const dx = mx - centralDial.cx
                const dy = my - centralDial.cy
                const d = Math.hypot(dx, dy)
                centralDial.cursorDx = dx
                centralDial.cursorDy = dy
                centralDial.cursorDist = d
                if (!centralDial.dialDragging) {
                    const enterR = 48
                    const leaveR = 205
                    centralDial.dialHovered = centralDial.dialHovered ? (d <= leaveR) : (d <= enterR)
                }
            }

            onEntered: updateCursor(mouseX, mouseY)
            onExited: {
                if (!centralDial.dialDragging) {
                    centralDial.dialHovered = false
                    centralDial.cursorDx = 0
                    centralDial.cursorDy = 0
                    centralDial.cursorDist = 0
                }
            }

            onPressed: mouse => {
                pressX = mouse.x
                pressY = mouse.y
                firedDuringDrag = false
                centralDial.dialDragging = false
                centralDial.dragAxis = ""
                centralDial.dragFill = 0
                updateCursor(mouse.x, mouse.y)
            }

            onPositionChanged: mouse => {
                updateCursor(mouse.x, mouse.y)
                if (!pressed || firedDuringDrag) return

                const ddx = mouse.x - pressX
                const ddy = mouse.y - pressY
                const ddist = Math.hypot(ddx, ddy)

                if (ddist >= 12) {
                    centralDial.dialDragging = true
                    const ax = Math.abs(ddx) >= Math.abs(ddy)
                        ? (ddx > 0 ? "right" : "left")
                        : (ddy > 0 ? "bottom" : "top")
                    centralDial.dragAxis = ax

                    let proj = 0
                    if (ax === "top") proj = -ddy
                    else if (ax === "bottom") proj = ddy
                    else if (ax === "left") proj = -ddx
                    else if (ax === "right") proj = ddx

                    centralDial.dragFill = Math.max(0, Math.min(1, (proj - 12) / 64.0))
                    if (centralDial.dragFill >= 0.96) {
                        firedDuringDrag = true
                        const chosen = ax
                        centralDial.dialDragging = false
                        centralDial.dragFill = 0
                        centralDial.dialHovered = false
                        AppState.openHub(chosen)
                    }
                }
            }

            onReleased: mouse => {
                if (firedDuringDrag) {
                    firedDuringDrag = false
                    return
                }
                if (centralDial.dialDragging) {
                    const chosen = centralDial.dragAxis
                    const ok = centralDial.dragFill >= 0.52
                    centralDial.dialDragging = false
                    centralDial.dragAxis = ""
                    centralDial.dragFill = 0
                    if (ok && chosen) {
                        centralDial.dialHovered = false
                        AppState.openHub(chosen)
                    }
                    return
                }

                const dx = mouse.x - centralDial.cx
                const dy = mouse.y - centralDial.cy
                const ar = centralDial.ringR * 0.78

                if (AppState.wsMode === "grid" && Math.hypot(dx, dy + ar) < 18) {
                    AppState.fluxNavigateGrid(0, 1)
                } else if (AppState.wsMode === "grid" && Math.hypot(dx, dy - ar) < 18) {
                    AppState.fluxNavigateGrid(0, -1)
                } else if (Math.hypot(dx + ar, dy) < 18) {
                    AppState.fluxNavigateGrid(-1, 0)
                } else if (Math.hypot(dx - ar, dy) < 18) {
                    AppState.fluxNavigateGrid(1, 0)
                } else if (Math.hypot(dx, dy) > centralDial.ringR + 14) {
                    const chosen = Math.abs(dx) >= Math.abs(dy)
                        ? (dx > 0 ? "right" : "left")
                        : (dy > 0 ? "bottom" : "top")
                    centralDial.dialHovered = false
                    AppState.openHub(chosen)
                }
            }
        }
    }

    // =========================================================================
    // 4 КРАЕВЫЕ ДУГИ-ПОДСКАЗКИ С ЖИВОЙ СПЕКТРАЛЬНОЙ ВОЛНОЙ CAVA
    // =========================================================================
    component EdgeArcHint: Item {
        id: eHint
        required property string axis
        required property string iconGlyph

        readonly property bool horiz: axis === "top" || axis === "bottom"
        property bool hintHovered: false
        property bool hintDragging: false
        property real swipeFill: 0.0

        property real glowAmt: (hintHovered || hintDragging) ? 1.0 : 0.0
        Behavior on glowAmt { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // Увеличенный запас глубины (84px) под выразительные пики аудио-волн без обрезки
        width: horiz ? 360 : 84
        height: horiz ? 84 : 300
        z: 2

        readonly property real targetX: axis === "left" ? 0
            : (axis === "right" ? stageWin.width - width : (stageWin.width - width) * 0.5)
        readonly property real targetY: axis === "top" ? 0
            : (axis === "bottom" ? stageWin.height - height : (stageWin.height - height) * 0.5)
        readonly property real centerX: (stageWin.width - width) * 0.5
        readonly property real centerY: (stageWin.height - height) * 0.5

        x: centerX + (targetX - centerX) * stageWin.edgeProgress
        y: centerY + (targetY - centerY) * stageWin.edgeProgress
        opacity: Math.max(0, Math.min(1, stageWin.edgeProgress * 1.4))
        visible: stageWin.edgeProgress > 0.03 && AppState.activeHub !== axis

        onGlowAmtChanged: arcCanvas.requestPaint()
        onSwipeFillChanged: arcCanvas.requestPaint()

        Timer {
            interval: 25
            repeat: true
            running: eHint.visible && (AppState.fluxAudioActive || eHint.hintDragging)
            onTriggered: arcCanvas.requestPaint()
        }

        Connections {
            target: AppState
            function onAccentChanged() { arcCanvas.requestPaint() }
            function onFrameAmbiChanged() { arcCanvas.requestPaint() }
            function onFluxAudioActiveChanged() { arcCanvas.requestPaint() }
        }

        Canvas {
            id: arcCanvas
            anchors.fill: parent
            antialiasing: true

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)

                const edgeCol = stageWin.domeRimColor(eHint.axis)
                const acc = AppState.accent
                const baseR = AppState.frameAmbi ? (edgeCol.r * 0.55 + acc.r * 0.45) : acc.r
                const baseG = AppState.frameAmbi ? (edgeCol.g * 0.55 + acc.g * 0.45) : acc.g
                const baseB = AppState.frameAmbi ? (edgeCol.b * 0.55 + acc.b * 0.45) : acc.b

                const gAmt = eHint.glowAmt
                const sw = eHint.swipeFill
                const audioLift = AppState.fluxAudioActive ? (AppState.fluxAudioEnergy * 7.5) : 0.0
                const apexDepth = (eHint.iconGlyph.length > 1 ? 30 : 26) + gAmt * 8 + sw * 10 + audioLift

                const rArc = eHint.horiz ? 430 : 340
                const halfSpan = eHint.horiz ? 0.36 : 0.38

                let ocx = width * 0.5, ocy = height * 0.5
                let a0 = 0, a1 = 0
                if (eHint.axis === "top") {
                    ocx = width * 0.5; ocy = apexDepth - rArc
                    a0 = Math.PI * 0.5 - halfSpan; a1 = Math.PI * 0.5 + halfSpan
                } else if (eHint.axis === "bottom") {
                    ocx = width * 0.5; ocy = height - apexDepth + rArc
                    a0 = -Math.PI * 0.5 - halfSpan; a1 = -Math.PI * 0.5 + halfSpan
                } else if (eHint.axis === "left") {
                    ocx = apexDepth - rArc; ocy = height * 0.5
                    a0 = -halfSpan; a1 = halfSpan
                } else {
                    ocx = width - apexDepth + rArc; ocy = height * 0.5
                    a0 = Math.PI - halfSpan; a1 = Math.PI + halfSpan
                }

                const energy = AppState.fluxAudioActive ? AppState.fluxAudioEnergy : 0.0
                const brightBoost = Math.min(1.0, gAmt * 0.45 + energy * 0.25)
                const rr = baseR * (1.0 - brightBoost) + brightBoost
                const gg = baseG * (1.0 - brightBoost) + brightBoost
                const bb = baseB * (1.0 - brightBoost) + brightBoost
                const alpha = Math.min(1.0, 0.58 + gAmt * 0.34 + sw * 0.12 + energy * 0.24)
                const amp = (eHint.axis === "bottom") ? 24.0 : 20.0

                stageWin.drawLiveFeatheredArc(
                    ctx, ocx, ocy, rArc, a0, a1,
                    rr, gg, bb, alpha,
                    0.95 + gAmt * 0.25 + sw * 0.35,
                    eHint.axis, amp, 1.0
                )
            }
        }

        Text {
            readonly property real audioPulse: AppState.fluxAudioActive ? (AppState.fluxAudioEnergy * 0.16) : 0.0
            text: eHint.iconGlyph
            color: (eHint.hintHovered || eHint.hintDragging) ? "#ffffff" : AppState.accent
            opacity: Math.min(1.0, 0.78 + eHint.glowAmt * 0.22 + audioPulse * 0.8)
            scale: 0.96 + eHint.glowAmt * 0.16 + eHint.swipeFill * 0.12 + audioPulse
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: eHint.iconGlyph.length > 1 ? 11 : 14
            font.letterSpacing: eHint.iconGlyph.length > 1 ? -0.8 : 0
            font.bold: true

            readonly property real edgePadPx: eHint.iconGlyph.length > 1 ? 4 : 10
            x: eHint.axis === "left" ? (edgePadPx + eHint.glowAmt * 4)
             : (eHint.axis === "right" ? (eHint.width - width - edgePadPx - eHint.glowAmt * 3)
             : (eHint.width - width) * 0.5)
            y: eHint.axis === "top" ? (6 + eHint.glowAmt * 3)
             : (eHint.axis === "bottom" ? (eHint.height - height - 6 - eHint.glowAmt * 3)
             : (eHint.height - height) * 0.5)

            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            anchors.fill: parent
            enabled: stageWin.splitMode && eHint.visible
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor

            property real startX: 0
            property real startY: 0
            property bool fired: false

            onEntered: eHint.hintHovered = true
            onExited: if (!pressed) eHint.hintHovered = false

            onPressed: mouse => {
                startX = mouse.x
                startY = mouse.y
                fired = false
                eHint.hintDragging = false
                eHint.swipeFill = 0
            }

            onPositionChanged: mouse => {
                if (!pressed || fired) return
                const ddx = mouse.x - startX
                const ddy = mouse.y - startY
                let inward = 0
                if (eHint.axis === "top") inward = ddy
                else if (eHint.axis === "bottom") inward = -ddy
                else if (eHint.axis === "left") inward = ddx
                else inward = -ddx

                if (inward > 6) {
                    eHint.hintDragging = true
                    eHint.swipeFill = Math.max(0, Math.min(1, (inward - 6) / 60.0))
                    if (eHint.swipeFill >= 0.95) {
                        fired = true
                        eHint.hintDragging = false
                        eHint.hintHovered = false
                        eHint.swipeFill = 0
                        AppState.openHub(eHint.axis)
                    }
                }
            }

            onReleased: mouse => {
                if (fired) { fired = false; return }
                const moved = Math.hypot(mouse.x - startX, mouse.y - startY)
                const shouldOpen = (moved < 12) || (eHint.swipeFill >= 0.45)
                eHint.hintDragging = false
                eHint.swipeFill = 0
                if (shouldOpen) {
                    eHint.hintHovered = false
                    AppState.openHub(eHint.axis)
                }
            }
        }
    }

    EdgeArcHint { id: topHint;    axis: "top";    iconGlyph: "󰒓" }
    EdgeArcHint { id: bottomHint; axis: "bottom"; iconGlyph: "󰀻" }
    EdgeArcHint { id: leftHint;   axis: "left";   iconGlyph: "󰂚" }
    EdgeArcHint { id: rightHint;  axis: "right";  iconGlyph: AppState.aiEnabled ? AppState.aiBadge : "󰅌" }

    // =========================================================================
    // ЖИВОЕ ЯДРО: НЕПРЕРЫВНОЕ МЯГКОЕ ПРИТЯЖЕНИЕ К КУРСОРУ (СИЛЬНЕЕ У КРАЁВ)
    // =========================================================================
    Process {
        id: cursorWatchProc
        running: stageWin.coreOrbiting && stageWin.visible && AppState.activeHub === "" && AppState.powerProfile !== "power-saver"
        command: [
            "python3", "-u", "-c",
            "import json, os, socket, time\n" +
            "sig = os.environ.get('HYPRLAND_INSTANCE_SIGNATURE', '')\n" +
            "xdg = os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')\n" +
            "cands = [f'{xdg}/hypr/{sig}/.socket.sock', f'/tmp/hypr/{sig}/.socket.sock'] if sig else []\n" +
            "sock_path = next((p for p in cands if os.path.exists(p)), '')\n" +
            "if not sock_path:\n" +
            "    for base in (f'{xdg}/hypr', '/tmp/hypr'):\n" +
            "        if os.path.isdir(base):\n" +
            "            for d in os.listdir(base):\n" +
            "                p = os.path.join(base, d, '.socket.sock')\n" +
            "                if os.path.exists(p): sock_path = p; break\n" +
            "        if sock_path: break\n" +
            "lx, ly = -9999, -9999\n" +
            "while sock_path:\n" +
            "    try:\n" +
            "        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)\n" +
            "        s.settimeout(0.15)\n" +
            "        s.connect(sock_path)\n" +
            "        s.sendall(b'j/cursorpos')\n" +
            "        s.shutdown(socket.SHUT_WR)\n" +
            "        data = b''\n" +
            "        while True:\n" +
            "            ch = s.recv(512)\n" +
            "            if not ch: break\n" +
            "            data += ch\n" +
            "        s.close()\n" +
            "        j = json.loads(data.decode('utf-8', 'ignore'))\n" +
            "        cx, cy = int(j.get('x', -1)), int(j.get('y', -1))\n" +
            "        if abs(cx - lx) >= 2 or abs(cy - ly) >= 2:\n" +
            "            lx, ly = cx, cy\n" +
            "            print(f'{cx} {cy}', flush=True)\n" +
            "    except Exception:\n" +
            "        pass\n" +
            "    time.sleep(0.04)\n"
        ]
        stdout: SplitParser {
            onRead: line => {
                const parts = line.trim().split(" ")
                if (parts.length === 2) {
                    const px = Number(parts[0])
                    const py = Number(parts[1])
                    if (!isNaN(px) && !isNaN(py)) {
                        driftCore.ptrX = px
                        driftCore.ptrY = py
                        driftCore.ptrValid = true
                    }
                }
            }
        }
    }

    Item {
        id: driftCore
        width: 84
        height: 84
        z: 3

        property bool coreHovered: false
        property bool transitioning: false
        property real attractAmt: 0.0
        property real orbitT: 0.08
        property real velPx: 0.0
        property real waveTime: 0.0
        property real coreX: 16
        property real coreY: 16

        property real ptrX: 960
        property real ptrY: 540
        property bool ptrValid: false

        readonly property real padIn: 44
        readonly property real clampedX: Math.max(padIn, Math.min(Math.max(padIn, stageWin.width - padIn), coreX))
        readonly property real clampedY: Math.max(padIn, Math.min(Math.max(padIn, stageWin.height - padIn), coreY))
        readonly property real visCenterX: stageWin.coreOrbiting
            ? (coreX + (clampedX - coreX) * stageWin.osdExpand)
            : (stageWin.width * 0.5)
        readonly property real visCenterY: stageWin.coreOrbiting
            ? (coreY + (clampedY - coreY) * stageWin.osdExpand)
            : (stageWin.height * 0.5)

        readonly property color indicatorColor: stageWin.meterColor

        function updateOrbitPos() {
            const m = 15
            const w = Math.max(100, stageWin.width - m * 2)
            const h = Math.max(100, stageWin.height - m * 2)
            const perim = 2 * (w + h)
            const tNorm = ((orbitT % 1.0) + 1.0) % 1.0
            const dist = tNorm * perim

            // Перпендикулярное покачивание плавно затухает по мере приближения курсора к грани
            const bobAmp = (coreHovered || stageWin.osdActive) ? 0.0 : Math.max(0.0, 1.0 - attractAmt * 0.92)
            const bob = (Math.sin(waveTime * 1.85) * 4.0 + Math.cos(waveTime * 0.78) * 1.6) * bobAmp

            if (dist < w) {
                coreX = m + dist
                coreY = m + Math.max(-4, bob)
            } else if (dist < w + h) {
                coreX = m + w - Math.max(-4, bob)
                coreY = m + (dist - w)
            } else if (dist < 2 * w + h) {
                coreX = m + w - (dist - w - h)
                coreY = m + h - Math.max(-4, bob)
            } else {
                coreX = m + Math.max(-4, bob)
                coreY = m + h - (dist - 2 * w - h)
            }
        }

        Component.onCompleted: updateOrbitPos()
        Connections {
            target: stageWin
            function onWidthChanged() { driftCore.updateOrbitPos() }
            function onHeightChanged() { driftCore.updateOrbitPos() }
        }

        Timer {
            interval: 25
            repeat: true
            running: stageWin.coreOrbiting && !driftCore.transitioning && stageWin.visible
            onTriggered: {
                const m = 15
                const W = Math.max(200, stageWin.width)
                const H = Math.max(200, stageWin.height)
                const w = W - m * 2
                const h = H - m * 2
                const perim = 2 * (w + h)
                const dtSec = 0.025
                driftCore.waveTime += dtSec

                // Во время OSD или прямого наведения на само ядро — спокойно тормозим
                if (stageWin.osdActive || (driftCore.coreHovered && !stageWin.anyEdgeHovered)) {
                    driftCore.velPx *= 0.75
                    driftCore.updateOrbitPos()
                    return
                }

                const deadZones = [
                    { axis: "top",    center: w * 0.5,             half: 215 },
                    { axis: "right",  center: w + h * 0.5,         half: 175 },
                    { axis: "bottom", center: w + h + w * 0.5,     half: 215 },
                    { axis: "left",   center: 2 * w + h + h * 0.5, half: 175 }
                ]

                function shortestDeltaDist(fromD, toD) {
                    let dd = toD - fromD
                    if (dd > perim * 0.5) dd -= perim
                    else if (dd < -perim * 0.5) dd += perim
                    return dd
                }

                function clampVal(v, lo, hi) {
                    return v < lo ? lo : (v > hi ? hi : v)
                }

                const curDist = (((driftCore.orbitT % 1.0) + 1.0) % 1.0) * perim
                let desiredVelPx = 0.0
                let maxAccel = 420.0
                let targetAttract = 0.0

                // Проверка активной мёртвой зоны (при наведении на краевую подсказку)
                let activeDeadZone = null
                if (topHint.hintHovered) activeDeadZone = deadZones[0]
                else if (rightHint.hintHovered) activeDeadZone = deadZones[1]
                else if (bottomHint.hintHovered) activeDeadZone = deadZones[2]
                else if (leftHint.hintHovered) activeDeadZone = deadZones[3]

                let hasRayTarget = false
                let cursorDist = curDist
                let edgeProx = 0.0
                let hitZoneIdx = -1

                if (driftCore.ptrValid) {
                    const halfW = W * 0.5
                    const halfH = H * 0.5
                    const cx = clampVal(driftCore.ptrX, 0, W)
                    const cy = clampVal(driftCore.ptrY, 0, H)
                    const dx = cx - halfW
                    const dy = cy - halfH

                    const nx = Math.abs(dx) / Math.max(1.0, halfW)
                    const ny = Math.abs(dy) / Math.max(1.0, halfH)
                    edgeProx = clampVal(Math.max(nx, ny), 0.0, 1.0)

                    // Гладкая лучевая проекция из центра экрана на периметр (без разрывов на диагоналях)
                    if (Math.hypot(dx, dy) > 6.0) {
                        hasRayTarget = true
                        const sx = (Math.abs(dx) > 1e-4) ? ((w * 0.5) / Math.abs(dx)) : 1e9
                        const sy = (Math.abs(dy) > 1e-4) ? ((h * 0.5) / Math.abs(dy)) : 1e9
                        const s = Math.min(sx, sy)
                        const px = halfW + dx * s
                        const py = halfH + dy * s

                        if (sy <= sx) {
                            if (dy < 0) {
                                cursorDist = clampVal(px - m, 0, w)
                                hitZoneIdx = 0
                            } else {
                                cursorDist = w + h + clampVal((m + w) - px, 0, w)
                                hitZoneIdx = 2
                            }
                        } else {
                            if (dx > 0) {
                                cursorDist = w + clampVal(py - m, 0, h)
                                hitZoneIdx = 1
                            } else {
                                cursorDist = 2 * w + h + clampVal((m + h) - py, 0, h)
                                hitZoneIdx = 3
                            }
                        }

                        // Если курсор подходит к краю именно в зоне подсказки — активируем мёртвую зону
                        if (!activeDeadZone && edgeProx > 0.72 && hitZoneIdx >= 0) {
                            const z = deadZones[hitZoneIdx]
                            if (Math.abs(shortestDeltaDist(z.center, cursorDist)) < z.half) {
                                activeDeadZone = z
                            }
                        }
                    }
                }

                if (activeDeadZone) {
                    // Мягко уходим за границу зоны подсказки, чтобы не мешать кликам
                    const rel = shortestDeltaDist(activeDeadZone.center, curDist)
                    const safeRadius = activeDeadZone.half + 58
                    if (Math.abs(rel) < safeRadius) {
                        const dir = rel >= 0 ? 1.0 : -1.0
                        const escapeDist = ((activeDeadZone.center + dir * (safeRadius + 24)) % perim + perim) % perim
                        const diffPx = shortestDeltaDist(curDist, escapeDist)
                        desiredVelPx = clampVal(diffPx * 2.8, -520.0, 520.0)
                        maxAccel = 950.0
                    } else {
                        // За пределами зоны спокойно покачиваемся
                        const wt = driftCore.waveTime
                        desiredVelPx = 18.0 * Math.sin(wt * 0.65)
                        maxAccel = 280.0
                    }
                    targetAttract = 0.0
                } else if (hasRayTarget) {
                    // Непрерывная тяга: чем ближе к краю, тем сильнее стремление к курсору;
                    // чем ближе к центру — тем больше ленивого плавания в той же стороне экрана
                    const pull = Math.pow(edgeProx, 2.15)
                    const wt = driftCore.waveTime
                    const wanderAmp = (1.0 - pull) * 310.0
                    const wanderPx = (Math.sin(wt * 0.44) * 0.62 + Math.sin(wt * 0.96 + 1.7) * 0.38) * wanderAmp
                    const aimDist = ((cursorDist + wanderPx) % perim + perim) % perim
                    const diffPx = shortestDeltaDist(curDist, aimDist)

                    const gain = 0.42 + pull * 2.35
                    const maxSpd = 115.0 + pull * 590.0
                    desiredVelPx = clampVal(diffPx * gain, -maxSpd, maxSpd)
                    maxAccel = 260.0 + pull * 920.0
                    targetAttract = pull
                } else {
                    // Курсор строго в центре — спокойный свободный дрейф
                    const wt = driftCore.waveTime
                    desiredVelPx = 12.0 + 24.0 * Math.sin(wt * 0.50) + 12.0 * Math.cos(wt * 1.15)
                    maxAccel = 240.0
                    targetAttract = 0.0
                }

                // Ограничение ускорения (slew-rate): скорость меняется всегда плавно, без рывков
                const dv = clampVal(desiredVelPx - driftCore.velPx, -maxAccel * dtSec, maxAccel * dtSec)
                driftCore.velPx += dv
                driftCore.attractAmt = driftCore.attractAmt * 0.88 + targetAttract * 0.12

                driftCore.orbitT = ((driftCore.orbitT + (driftCore.velPx * dtSec) / perim) % 1.0 + 1.0) % 1.0
                driftCore.updateOrbitPos()
            }
        }

        x: visCenterX - width * 0.5
        y: visCenterY - height * 0.5
        opacity: (stageWin.coreOrbiting || transitioning) && AppState.activeHub === "" ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on x {
            enabled: driftCore.transitioning
            NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: driftCore.transitioning
            NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
        }
        Behavior on opacity { NumberAnimation { duration: 180 } }

        Rectangle {
            id: notifPulse
            anchors.centerIn: parent
            width: 24
            height: width
            radius: width * 0.5
            color: "transparent"
            border.width: 1.5
            border.color: driftCore.indicatorColor
            visible: AppState.notifs.length > 0 && stageWin.coreOrbiting && stageWin.osdExpand < 0.15
            opacity: 0

            SequentialAnimation on width {
                running: notifPulse.visible
                loops: Animation.Infinite
                NumberAnimation { from: 20; to: 40; duration: 1400; easing.type: Easing.OutCubic }
                PauseAnimation { duration: 1200 }
            }
            SequentialAnimation on opacity {
                running: notifPulse.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0.85; to: 0.0; duration: 1400; easing.type: Easing.OutCubic }
                PauseAnimation { duration: 1200 }
            }
        }

        Rectangle {
            id: coreBody
            anchors.centerIn: parent
            readonly property real restSz: driftCore.coreHovered
                ? 28
                : (23 + driftCore.attractAmt * 3.0 + AppState.fluxAudioEnergy * 3.5)
            readonly property real curSz: restSz + (68.0 - restSz) * stageWin.osdExpand
            width: curSz
            height: curSz
            radius: curSz * 0.5
            color: Qt.rgba(0.032, 0.038, 0.068, stageWin.osdExpand > 0.1 ? 0.94 : (0.88 + driftCore.attractAmt * 0.07))
            border.width: stageWin.osdExpand > 0.2 ? 1.5 : (driftCore.coreHovered ? 2.2 : (1.7 + driftCore.attractAmt * 0.5))
            border.color: stageWin.osdExpand > 0.2
                ? Qt.rgba(stageWin.osdColor.r, stageWin.osdColor.g, stageWin.osdColor.b, 0.45)
                : driftCore.indicatorColor

            Behavior on border.color { ColorAnimation { duration: 240 } }

            Canvas {
                id: coreLoadCanvas
                anchors.fill: parent
                anchors.margins: -4
                antialiasing: true
                visible: AppState.showSysLoad && stageWin.osdExpand <= 0.05

                property int cpu: AppState.cpuPct
                property int ram: AppState.ramPct
                property color acc: AppState.accent
                property bool showLoad: AppState.showSysLoad

                onCpuChanged: requestPaint()
                onRamChanged: requestPaint()
                onAccChanged: requestPaint()
                onShowLoadChanged: requestPaint()
                onWidthChanged: requestPaint()
                onAvailableChanged: if (available && visible) requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset(); ctx.clearRect(0, 0, width, height)
                    if (!showLoad) return
                    const cx = width * 0.5, cy = height * 0.5
                    const rad = Math.max(6, Math.min(cx, cy) - 2.5)
                    const spanA = Math.PI * 0.82
                    const cpuF = Math.max(0.04, Math.min(1.0, cpu / 100.0))
                    const ramF = Math.max(0.04, Math.min(1.0, ram / 100.0))
                    const cCol = cpu >= 80 ? Qt.color("#ff4d6d") : acc
                    const rCol = ram >= 85 ? Qt.color("#ff4d6d") : Qt.color("#66f2ff")

                    ctx.save()
                    ctx.lineCap = "round"
                    ctx.lineWidth = 2.2
                    ctx.strokeStyle = "rgba(255,255,255,0.16)"
                    ctx.beginPath(); ctx.arc(cx, cy, rad, Math.PI * 0.59, Math.PI * 0.59 + spanA); ctx.stroke()
                    ctx.beginPath(); ctx.arc(cx, cy, rad, Math.PI * 0.41, Math.PI * 0.41 - spanA, true); ctx.stroke()

                    ctx.strokeStyle = Qt.rgba(cCol.r, cCol.g, cCol.b, 0.96)
                    ctx.beginPath(); ctx.arc(cx, cy, rad, Math.PI * 0.59, Math.PI * 0.59 + spanA * cpuF); ctx.stroke()
                    ctx.strokeStyle = Qt.rgba(rCol.r, rCol.g, rCol.b, 0.96)
                    ctx.beginPath(); ctx.arc(cx, cy, rad, Math.PI * 0.41, Math.PI * 0.41 - spanA * ramF, true); ctx.stroke()
                    ctx.restore()
                }
            }

            Canvas {
                id: coreOsdCanvas
                anchors.fill: parent
                anchors.margins: -5
                antialiasing: true
                visible: stageWin.osdExpand > 0.05

                property real val: stageWin.osdDisplayVal
                property real exp: stageWin.osdExpand
                property color col: stageWin.osdColor
                property bool muted: stageWin.osdMuted

                onValChanged: requestPaint()
                onExpChanged: requestPaint()
                onColChanged: requestPaint()
                onMutedChanged: requestPaint()
                onWidthChanged: requestPaint()
                onAvailableChanged: if (available && visible) requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.clearRect(0, 0, width, height)
                    if (exp <= 0.05) return
                    const cx = width * 0.5
                    const cy = height * 0.5
                    const rad = Math.max(8, Math.min(cx, cy) - 4)
                    const a0 = -Math.PI * 0.5
                    const frac = muted ? 1.0 : Math.max(0.02, Math.min(1.0, val))
                    const a1 = a0 + frac * Math.PI * 2

                    ctx.save()
                    ctx.lineCap = "round"
                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, 0, Math.PI * 2)
                    ctx.lineWidth = 3.2
                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.14 * exp)
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, a0, a1)
                    ctx.lineWidth = 7.0
                    ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.28 * exp)
                    ctx.stroke()

                    ctx.beginPath()
                    ctx.arc(cx, cy, rad, a0, a1)
                    ctx.lineWidth = 3.2
                    ctx.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.98 * exp)
                    ctx.stroke()
                    ctx.restore()
                }
            }

            Rectangle {
                anchors.centerIn: parent
                visible: stageWin.osdExpand < 0.45
                opacity: Math.max(0.0, 1.0 - stageWin.osdExpand * 2.5)
                width: Math.max(13, parent.width * 0.62)
                height: width
                radius: width * 0.5
                color: driftCore.indicatorColor
                Behavior on color { ColorAnimation { duration: 300 } }

                Text {
                    anchors.centerIn: parent
                    text: stageWin.powerGlyph
                    color: "#0b0d14"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: Math.max(9, Math.round(parent.width * 0.64))
                    font.bold: true
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 1
                visible: stageWin.osdExpand >= 0.30
                opacity: Math.max(0.0, Math.min(1.0, (stageWin.osdExpand - 0.30) / 0.70))

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: stageWin.osdGlyph
                    color: stageWin.osdColor
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 16
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: stageWin.osdMuted ? AppState.tr("osd_muted", "MUTE") : (stageWin.osdValue + "%")
                    color: "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.bold: true
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: stageWin.splitMode && !stageWin.anyEdgeHovered
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: driftCore.coreHovered = true
            onExited: driftCore.coreHovered = false
            onClicked: {
                driftCore.coreHovered = false
                AppState.summonDial()
            }
        }
    }
}
