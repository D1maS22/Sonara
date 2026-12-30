import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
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
    WlrLayershell.namespace: "qs-chroma-stage"
    color: "transparent"
    visible: !AppState.inFullscreen

    // Геометрия L-углов: в тишине — компактно по тексту; при звуке — плечи вытягиваются под волну
    readonly property int armT: 30
    readonly property int edgeInset: 6
    readonly property int activeInset: 0
    readonly property int blArmH: 132
    readonly property int trArmH: 146
    readonly property int cavaExtraW: 118
    readonly property int specLen: 32

    function publishPerches() {
        if (AppState.profileName !== "chroma-stack") return
        const W = stageWin.width
        const H = stageWin.height
        if (W < 300 || H < 200) {
            AppState.shellPerches = []
            return
        }

        const out = []

        if (!MaterialTheme.blOpen) {
            const t1 = stageWin.armT + 12
            const x0 = stageWin.activeInset + t1 + 10
            const x1 = stageWin.activeInset + blCorner.compactW + 40
            if (x1 - x0 >= 56) {
                out.push({
                    id: "cs-bl",
                    xStart: Math.round(x0),
                    xEnd: Math.round(x1),
                    y: Math.round(H - stageWin.activeInset - t1),
                    barH: t1,
                    isGlass: false
                })
            }
        }

        {
            const t1 = 32
            const w1 = 160
            const x0 = W - stageWin.edgeInset - w1 + 18
            const x1 = W - stageWin.edgeInset - t1 - 8
            if (x1 - x0 >= 56) {
                out.push({
                    id: "cs-br",
                    xStart: Math.round(x0),
                    xEnd: Math.round(x1),
                    y: Math.round(H - stageWin.edgeInset - t1),
                    barH: t1,
                    isGlass: false
                })
            }
        }

        AppState.shellPerches = out
    }

    onWidthChanged: publishPerches()
    onHeightChanged: publishPerches()
    Component.onCompleted: Qt.callLater(publishPerches)

    Connections {
        target: MaterialTheme
        function onBlOpenChanged() { stageWin.publishPerches() }
    }
    Connections {
        target: AppState
        function onProfileNameChanged() { stageWin.publishPerches() }
    }

    // =========================================================================
    // ДВИЖОК ГЛАДКОЙ ЗАПОЛНЕННОЙ ВОЛНЫ CAVA (внутри выдвижных L-плеч)
    // =========================================================================
    property bool audioHold: false
    property real audioStretch: audioHold ? 1.0 : 0.0
    property var smoothSpectrum: []
    property var targetSpectrum: []

    Behavior on audioStretch {
        NumberAnimation {
            duration: stageWin.audioHold ? 320 : 440
            easing.type: stageWin.audioHold ? Easing.OutCubic : Easing.InOutCubic
        }
    }

    onAudioStretchChanged: {
        if (blCanvas.available && !MaterialTheme.blOpen) blCanvas.requestPaint()
        if (trCanvas.available && !MaterialTheme.trOpen) trCanvas.requestPaint()
        if (tlCanvas.available) tlCanvas.requestPaint()
        if (brCanvas.available) brCanvas.requestPaint()
    }

    Timer {
        id: audioHoldTimer
        interval: 1100
        onTriggered: {
            stageWin.audioHold = false
            const z = []
            for (let i = 0; i < stageWin.specLen; i++) z.push(0.0)
            stageWin.targetSpectrum = z
        }
    }

    Connections {
        target: AppState
        function onCavaBarsChanged() {
            const bars = AppState.cavaBars || []
            const n = bars.length
            let peak = 0
            for (let i = 0; i < n; i++) {
                if ((bars[i] || 0) > peak) peak = bars[i]
            }
            const m = stageWin.specLen
            const arr = []
            if (n > 0 && peak > 2) {
                for (let j = 0; j < m; j++) {
                    const idx = Math.min(n - 1, Math.floor((j / m) * n * 0.88))
                    arr.push(Math.min(100.0, bars[idx] || 0.0))
                }
                stageWin.targetSpectrum = arr
                stageWin.audioHold = true
                audioHoldTimer.restart()
            } else {
                for (let j = 0; j < m; j++) arr.push(0.0)
                stageWin.targetSpectrum = arr
            }
        }
    }

    Timer {
        id: waveAnimTimer
        interval: 22
        repeat: true
        running: stageWin.visible && (stageWin.audioHold || stageWin.audioStretch > 0.005)
        onTriggered: {
            const m = stageWin.specLen
            const nxt = []
            for (let i = 0; i < m; i++) {
                const trg = stageWin.targetSpectrum[i] || 0.0
                const prv = stageWin.smoothSpectrum[i] || 0.0
                nxt.push(trg > prv ? (prv * 0.28 + trg * 0.72) : (prv * 0.76 + trg * 0.24))
            }
            stageWin.smoothSpectrum = nxt
            if (blCanvas.available && !MaterialTheme.blOpen) blCanvas.requestPaint()
            if (trCanvas.available && !MaterialTheme.trOpen) trCanvas.requestPaint()
        }
    }

    // Монотонная кубическая интерполяция Эрмита (как у волны cyber-hud)
    function sampleHermite(arr, su, peakPower) {
        const n = arr ? arr.length : 0
        if (n < 2) return 0.0
        const s = Math.max(0.0, Math.min(1.0, su))
        const pos = s * (n - 1)
        const i = Math.floor(pos)
        const j = Math.min(n - 1, i + 1)
        const t = pos - i

        const y0 = arr[Math.max(0, i - 1)] || 0.0
        const y1 = arr[i] || 0.0
        const y2 = arr[j] || 0.0
        const y3 = arr[Math.min(n - 1, j + 1)] || 0.0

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

        const norm = Math.max(0.0, Math.min(1.0, raw / 100.0))
        return Math.pow(norm, peakPower)
    }

    // Двухслойная 100% непрозрачная градиентная волна прямо в теле L-плеча (без рамки):
    // затухает в 0 у индикаторов (t = 0) и выходит на полную высоту к центру экрана (t = 1) без затухания
    function paintArmWave(ctx, rx, ry, rw, rh, isBL, alpha) {
        if (rw < 14 || alpha <= 0.02) return
        const arr = stageWin.smoothSpectrum
        if (!arr || arr.length < 2) return

        ctx.save()
        ctx.globalAlpha = alpha

        const nPts = Math.max(20, Math.ceil(rw / 2.5))
        const maxBack = rh * 0.88
        const maxFront = rh * 0.72
        const baseY = isBL ? (ry + rh) : ry
        const dir = isBL ? -1.0 : 1.0

        const backPts = []
        const frontPts = []

        for (let k = 0; k <= nPts; k++) {
            const u = k / nPts
            const x = rx + u * rw
            // t = 0 у индикаторов, t = 1 на внешнем торце (к центру экрана)
            const t = isBL ? u : (1.0 - u)
            const env = Math.pow(Math.sin(t * Math.PI * 0.5), 1.85)
            const distTip = 1.0 - t

            const suFront = isBL ? (distTip * 0.72) : (0.10 + distTip * 0.76)
            const suBack  = isBL ? (0.08 + distTip * 0.78) : (distTip * 0.72)

            const aFront = (2.2 + sampleHermite(arr, suFront, 1.02) * (maxFront - 2.2)) * env
            const aBack  = (3.8 + sampleHermite(arr, suBack, 0.94) * (maxBack - 3.8)) * env

            frontPts.push([x, baseY + dir * aFront])
            backPts.push([x, baseY + dir * aBack])
        }

        const gx0 = isBL ? rx : (rx + rw)
        const gx1 = isBL ? (rx + rw) : rx

        // 1. Дальняя 100% непрозрачная градиентная волна (accentC -> accentB)
        ctx.beginPath()
        ctx.moveTo(rx, baseY)
        for (let k = 0; k < backPts.length; k++) ctx.lineTo(backPts[k][0], backPts[k][1])
        ctx.lineTo(rx + rw, baseY)
        ctx.closePath()
        const gBack = ctx.createLinearGradient(gx0, 0, gx1, 0)
        gBack.addColorStop(0.0, MaterialTheme.cssRgba(MaterialTheme.accentC, 1.0))
        gBack.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.accentB, 1.0))
        ctx.fillStyle = gBack
        ctx.fill()

        // 2. Передняя 100% непрозрачная яркая градиентная волна (accentC -> accentA -> accentB)
        ctx.beginPath()
        ctx.moveTo(rx, baseY)
        for (let k = 0; k < frontPts.length; k++) ctx.lineTo(frontPts[k][0], frontPts[k][1])
        ctx.lineTo(rx + rw, baseY)
        ctx.closePath()
        const gFront = ctx.createLinearGradient(gx0, baseY, gx1, baseY + dir * maxFront)
        gFront.addColorStop(0.0, MaterialTheme.cssRgba(MaterialTheme.accentC, 1.0))
        gFront.addColorStop(0.55, MaterialTheme.cssRgba(MaterialTheme.accentA, 1.0))
        gFront.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.accentB, 1.0))
        ctx.fillStyle = gFront
        ctx.fill()

        // 3. Чёткий светлый контур по гребню передней волны
        ctx.beginPath()
        ctx.moveTo(frontPts[0][0], frontPts[0][1])
        for (let k = 1; k < frontPts.length; k++) ctx.lineTo(frontPts[k][0], frontPts[k][1])
        ctx.lineWidth = 1.4
        ctx.strokeStyle = MaterialTheme.cssRgba(MaterialTheme.mixOpaque(MaterialTheme.accentA, MaterialTheme.ink, 0.48), 1.0)
        ctx.stroke()

        // 4. Плавная направленная тень поверх волны без швов и дуг:
        //    снизу (┗) — справа налево; сверху (┓) — слева направо
        const gShade = isBL
            ? ctx.createLinearGradient(rx + rw, 0, rx, 0)
            : ctx.createLinearGradient(rx, 0, rx + rw, 0)
        gShade.addColorStop(0.00, "rgba(0,0,0,0.82)")
        gShade.addColorStop(0.14, "rgba(0,0,0,0.56)")
        gShade.addColorStop(0.32, "rgba(0,0,0,0.30)")
        gShade.addColorStop(0.55, "rgba(0,0,0,0.11)")
        gShade.addColorStop(0.80, "rgba(0,0,0,0.02)")
        gShade.addColorStop(1.00, "rgba(0,0,0,0.0)")
        ctx.fillStyle = gShade
        ctx.fillRect(rx, ry, rw, rh)

        ctx.restore()
    }

    // =========================================================================
    // НЕПРОЗРАЧНЫЙ БЕЗРАМОЧНЫЙ OSD (внизу по центру)
    // =========================================================================
    property bool osdArmed: false
    property bool osdVisible: false
    property string osdKind: "vol"
    property int osdPct: 0
    property bool osdMuted: false
    property real osdBarFrac: 0.0
    property string osdLabel: ""
    property real osdAnim: osdVisible ? 1.0 : 0.0

    property string _prevVol: ""
    property string _prevBri: ""
    property string _prevMic: ""
    property string _prevPower: ""

    Behavior on osdBarFrac { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    Behavior on osdAnim {
        NumberAnimation {
            duration: stageWin.osdVisible ? 200 : 220
            easing.type: stageWin.osdVisible ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 0.9
        }
    }

    readonly property string osdGlyph: {
        if (osdKind === "power") return MaterialTheme.powerGlyph
        if (osdKind === "bri") return "󰃠"
        if (osdKind === "mic") return osdMuted ? "󰍭" : "󰍬"
        return osdMuted ? "󰝟" : (osdPct <= 0 ? "󰕿" : (osdPct < 50 ? "󰖀" : "󰕾"))
    }

    readonly property color osdColA: {
        if (osdMuted) return Qt.color("#ff4d6d")
        if (osdKind === "bri") return Qt.color("#ffd166")
        if (osdKind === "mic") return MaterialTheme.accentC
        if (osdKind === "power") return MaterialTheme.powerColor
        if (osdKind === "vol" && osdPct > 100) return Qt.color("#ffb703")
        return MaterialTheme.accentA
    }

    readonly property color osdColB: {
        if (osdMuted) return Qt.color("#ff7a59")
        if (osdKind === "bri") return Qt.color("#ff9f1c")
        if (osdKind === "vol" && osdPct > 100) return Qt.color("#ff4d6d")
        return MaterialTheme.accentB
    }

    function parsePct(s) {
        const m = String(s || "").match(/(\d+)/)
        return m ? Math.max(0, Math.min(150, parseInt(m[1], 10))) : 0
    }

    function isMutedStr(s) {
        const lo = String(s || "").toLowerCase()
        return lo.indexOf("mute") >= 0 || lo.indexOf("󰝟") >= 0 || lo.indexOf("󰍭") >= 0
    }

    function showOsd(kind, pct, muted, label) {
        osdKind = kind; osdPct = pct; osdMuted = muted
        osdLabel = label || (muted ? AppState.tr("osd_muted", "MUTE") : (pct + "%"))
        osdBarFrac = muted ? 0.0 : Math.min(1.0, pct / (kind === "vol" ? 150.0 : 100.0))
        osdVisible = true
        osdHideTimer.restart()
    }

    Timer {
        interval: 1200; running: true
        onTriggered: {
            stageWin._prevVol = AppState.volText
            stageWin._prevBri = AppState.briText
            stageWin._prevMic = AppState.micText
            stageWin._prevPower = AppState.powerProfile
            stageWin.osdArmed = true
        }
    }

    Timer { id: osdHideTimer; interval: 1500; onTriggered: stageWin.osdVisible = false }

    Connections {
        target: AppState
        function onVolTextChanged() {
            const c = AppState.volText
            if (!stageWin.osdArmed) { stageWin._prevVol = c; return }
            if (c === stageWin._prevVol) return
            stageWin._prevVol = c
            stageWin.showOsd("vol", stageWin.parsePct(c), stageWin.isMutedStr(c), "")
        }
        function onBriTextChanged() {
            const c = AppState.briText
            if (!stageWin.osdArmed) { stageWin._prevBri = c; return }
            if (c === stageWin._prevBri) return
            stageWin._prevBri = c
            stageWin.showOsd("bri", stageWin.parsePct(c), false, "")
        }
        function onMicTextChanged() {
            const c = AppState.micText
            if (!stageWin.osdArmed) { stageWin._prevMic = c; return }
            if (c === stageWin._prevMic) return
            stageWin._prevMic = c
            stageWin.showOsd("mic", stageWin.parsePct(c), stageWin.isMutedStr(c), "")
        }
        function onPowerProfileChanged() {
            const c = AppState.powerProfile
            if (!stageWin.osdArmed) { stageWin._prevPower = c; return }
            if (c === stageWin._prevPower) return
            stageWin._prevPower = c
            const lbl = c === "power-saver" ? "ECO" : (c === "performance" ? "PERF" : "BAL")
            const frac = c === "power-saver" ? 33 : (c === "performance" ? 100 : 66)
            stageWin.showOsd("power", frac, false, lbl)
        }
    }

    // Динамическая Wayland-маска по двум плечам каждой L (растягивается вместе с волной)
    mask: Region {
        regions: [
            Region { item: blHitV },
            Region { item: blHitH },
            Region { item: trHitH },
            Region { item: trHitV }
        ]
    }

    Item {
        id: blHitV
        x: blCorner.x; y: blCorner.y + Math.floor(blCorner.height - blCorner.outerH)
        width: !MaterialTheme.blOpen ? (stageWin.armT + 14) : 0
        height: !MaterialTheme.blOpen ? Math.ceil(blCorner.outerH) : 0
    }
    Item {
        id: blHitH
        x: blCorner.x; y: blCorner.y + blCorner.height - stageWin.armT - 12
        width: !MaterialTheme.blOpen ? Math.ceil(blCorner.outerW) : 0
        height: !MaterialTheme.blOpen ? (stageWin.armT + 14) : 0
    }
    Item {
        id: trHitH
        x: trCorner.x + Math.floor(trCorner.width - trCorner.outerW); y: trCorner.y
        width: !MaterialTheme.trOpen ? Math.ceil(trCorner.outerW) : 0
        height: !MaterialTheme.trOpen ? (stageWin.armT + 14) : 0
    }
    Item {
        id: trHitV
        x: trCorner.x + trCorner.width - stageWin.armT - 12; y: trCorner.y
        width: !MaterialTheme.trOpen ? (stageWin.armT + 14) : 0
        height: !MaterialTheme.trOpen ? Math.ceil(trCorner.outerH) : 0
    }

    property bool blHovered: blHoverV.hovered || blHoverH.hovered
    property bool trHovered: trHoverH.hovered || trHoverV.hovered

    onBlHoveredChanged: {
        if (blHovered && !MaterialTheme.blOpen) openBLTimer.restart()
        else openBLTimer.stop()
    }
    onTrHoveredChanged: {
        if (trHovered && !MaterialTheme.trOpen) openTRTimer.restart()
        else openTRTimer.stop()
    }

    Timer { id: openBLTimer; interval: 95; onTriggered: if (stageWin.blHovered && !MaterialTheme.blOpen) MaterialTheme.openBL(false) }
    Timer { id: openTRTimer; interval: 95; onTriggered: if (stageWin.trHovered && !MaterialTheme.trOpen) MaterialTheme.openTR(false) }

    // =========================================================================
    // 1. НИЖНИЙ ЛЕВЫЙ УГОЛ — 3-СЛОЙНАЯ ХРОМА-ПЛАСТИНА ┗ (BL)
    // =========================================================================
    Item {
        id: blCorner
        visible: !MaterialTheme.blOpen
        x: stageWin.activeInset
        y: stageWin.height - height - stageWin.activeInset
        width: 288 + stageWin.cavaExtraW + 96
        height: stageWin.blArmH + 74

        readonly property real compactW: Math.min(284, wsBadge.x + wsBadge.width + 10 + blInfoRow.implicitWidth + 24)
        readonly property real curArmW: compactW + stageWin.cavaExtraW * stageWin.audioStretch
        property real hvAnim: stageWin.blHovered ? 1.0 : 0.0
        Behavior on hvAnim { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

        readonly property real outerW: curArmW + 68 + 12 * hvAnim
        readonly property real outerH: stageWin.blArmH + 52 + 10 * hvAnim

        onHvAnimChanged: if (blCanvas.available) blCanvas.requestPaint()
        onCurArmWChanged: if (blCanvas.available) blCanvas.requestPaint()
        onCompactWChanged: stageWin.publishPerches()

        Canvas {
            id: blCanvas
            readonly property int pad: 18
            x: -pad; y: -pad
            width: parent.width + pad * 2
            height: parent.height + pad * 2
            antialiasing: true

            property color sb: MaterialTheme.surfaceBase
            property color sb2: MaterialTheme.surfaceBase2
            property color sd: MaterialTheme.surfaceDeep
            property color accA: MaterialTheme.accentA
            property color accB: MaterialTheme.accentB
            property color accC: MaterialTheme.accentC

            onSbChanged: requestPaint()
            onAccAChanged: requestPaint()
            onAccBChanged: requestPaint()
            onAccCChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const B = P + blCorner.height
                const hv = blCorner.hvAnim

                const w3 = blCorner.curArmW, h3 = stageWin.blArmH, t3 = stageWin.armT, c3 = 16
                const w2 = w3 + 34 + 6 * hv, h2 = h3 + 26 + 5 * hv,  t2 = t3 + 6,    c2 = 20
                const w1 = w3 + 68 + 12 * hv, h1 = h3 + 52 + 10 * hv, t1 = t3 + 12,  c1 = 24

                const oy1 = B - h1
                const oy2 = B - h2
                const oy3 = B - h3

                // Слой 1 (нижний): сочная цветовая база accentC -> accentB -> accentA
                MaterialTheme.drawCornerSlabShadow(ctx, "bl", P, oy1, w1, h1, t1, 0, 8, c1, 0, 3, 12, 0.44, 8)
                MaterialTheme.traceCornerSlab(ctx, "bl", P, oy1, w1, h1, t1, 0, 8, c1)
                const g1 = ctx.createLinearGradient(P, oy1, P + w1, B)
                g1.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                g1.addColorStop(0.55, MaterialTheme.cssRgba(accB, 1.0))
                g1.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                ctx.fillStyle = g1
                ctx.fill()

                // Слой 2 (средний): яркий акцент с физической тенью внутри слоя 1
                ctx.save()
                MaterialTheme.traceCornerSlab(ctx, "bl", P, oy1, w1, h1, t1, 0, 8, c1)
                ctx.clip()
                MaterialTheme.drawCornerSlabShadow(ctx, "bl", P, oy2, w2, h2, t2, 0, 7, c2, 2, -2, 9, 0.54, 7)
                ctx.restore()

                MaterialTheme.traceCornerSlab(ctx, "bl", P, oy2, w2, h2, t2, 0, 7, c2)
                const g2 = ctx.createLinearGradient(P, B, P + w2, oy2)
                g2.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(accB, MaterialTheme.ink, 0.14), 1.0))
                ctx.fillStyle = g2
                ctx.fill()

                // Слой 3 (верхний): тёмная функциональная бронепластина с тенью внутри слоя 2
                ctx.save()
                MaterialTheme.traceCornerSlab(ctx, "bl", P, oy2, w2, h2, t2, 0, 7, c2)
                ctx.clip()
                MaterialTheme.drawCornerSlabShadow(ctx, "bl", P, oy3, w3, h3, t3, 0, 6, c3, 2, -2, 7, 0.58, 6)
                ctx.restore()

                MaterialTheme.traceCornerSlab(ctx, "bl", P, oy3, w3, h3, t3, 0, 6, c3)
                const g3 = ctx.createLinearGradient(P, oy3, P + w3, B)
                g3.addColorStop(0.0, MaterialTheme.cssRgba(hv > 0.3 ? MaterialTheme.tonalContainer : sb2, 1.0))
                g3.addColorStop(0.55, MaterialTheme.cssRgba(sb, 1.0))
                g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g3
                ctx.fill()

                // Гладкая 2-слойная волна Matugen внутри скошенного тела ┗
                if (stageWin.audioStretch > 0.05) {
                    const rx = P + blCorner.compactW - 14
                    const rw = Math.max(0, (P + w3) - rx)
                    const ry = B - t3
                    ctx.save()
                    MaterialTheme.traceCornerSlab(ctx, "bl", P, oy3, w3, h3, t3, 0, 6, c3)
                    ctx.clip()
                    stageWin.paintArmWave(ctx, rx, ry, rw, t3, true, Math.min(1.0, stageWin.audioStretch * 1.45))
                    ctx.restore()
                }

                if (hv > 0.02) {
                    ctx.save()
                    MaterialTheme.traceCornerSlab(ctx, "bl", P, oy3, w3, h3, t3, 0, 6, c3)
                    ctx.clip()
                    const gEdge = ctx.createLinearGradient(P, oy3, P + w3, B)
                    gEdge.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                    gEdge.addColorStop(1.0, MaterialTheme.cssRgba(accB, 1.0))
                    ctx.strokeStyle = gEdge
                    ctx.lineWidth = 2.6 * hv
                    ctx.stroke()
                    ctx.restore()
                }
            }
        }

        // Сгиб ┗: собранный техно-бейдж с координатами или номером стола
        Rectangle {
            id: wsBadge
            x: 3; y: parent.height - stageWin.armT + 3
            width: AppState.wsMode === "grid" ? Math.max(36, wsLbl.implicitWidth + 12) : 24
            height: 24; radius: 7
            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: MaterialTheme.accentA }
                GradientStop { position: 1.0; color: MaterialTheme.accentB }
            }
            Text {
                id: wsLbl
                anchors.centerIn: parent
                text: MaterialTheme.wsDisplay(AppState.focusedId)
                color: MaterialTheme.onAccent
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: AppState.wsMode === "grid" ? 10 : 12
                font.bold: true
            }
        }

        // Вертикальное плечо ┗ (сдвинуто под 45°-срез верхней пластины)
        Column {
            x: 0; y: (parent.height - stageWin.blArmH) + 18
            width: stageWin.armT
            spacing: 8
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰀻"; color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: AppState.wsMode === "grid" ? "3×3" : "1·9"; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 5; height: 15; radius: 2.5
                gradient: Gradient {
                    GradientStop { position: 0.0; color: MaterialTheme.accentC }
                    GradientStop { position: 1.0; color: MaterialTheme.accentA }
                }
            }
        }

        // Горизонтальное плечо ┗: CPU / RAM
        Row {
            id: blInfoRow
            x: wsBadge.x + wsBadge.width + 10
            y: parent.height - stageWin.armT
            height: stageWin.armT
            spacing: 9

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "CPU " + AppState.cpuPct + "%"
                color: MaterialTheme.ink
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "RAM " + AppState.ramPct + "%"
                color: MaterialTheme.inkDim
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
            }
        }

        Item {
            x: 0; y: parent.height - blCorner.outerH; width: stageWin.armT + 12; height: blCorner.outerH
            HoverHandler { id: blHoverV }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.navigateDirection(-1, 0)
                    else if (event.angleDelta.y < 0) AppState.navigateDirection(1, 0)
                }
                onClicked: mouse => {
                    openBLTimer.stop()
                    if (mouse.button === Qt.RightButton) AppState.toggleWsMode()
                    else MaterialTheme.openBL(true)
                }
            }
        }
        Item {
            x: 0; y: parent.height - stageWin.armT - 12; width: blCorner.outerW; height: stageWin.armT + 12
            HoverHandler { id: blHoverH }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.navigateDirection(-1, 0)
                    else if (event.angleDelta.y < 0) AppState.navigateDirection(1, 0)
                }
                onClicked: mouse => {
                    openBLTimer.stop()
                    if (mouse.button === Qt.RightButton) AppState.toggleWsMode()
                    else MaterialTheme.openBL(true)
                }
            }
        }
    }

    // =========================================================================
    // 2. ВЕРХНИЙ ПРАВЫЙ УГОЛ — 3-СЛОЙНАЯ ХРОМА-ПЛАСТИНА ┓ (TR)
    // =========================================================================
    Item {
        id: trCorner
        visible: !MaterialTheme.trOpen
        x: stageWin.width - width - stageWin.activeInset
        y: stageWin.activeInset
        width: 268 + stageWin.cavaExtraW + 96
        height: stageWin.trArmH + 74

        readonly property real compactW: Math.min(264, stageWin.armT + 10 + trInfoRow.implicitWidth + 24)
        readonly property real curArmW: compactW + stageWin.cavaExtraW * stageWin.audioStretch
        property real hvAnim: stageWin.trHovered ? 1.0 : 0.0
        Behavior on hvAnim { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

        readonly property real outerW: curArmW + 68 + 12 * hvAnim
        readonly property real outerH: stageWin.trArmH + 52 + 10 * hvAnim

        onHvAnimChanged: if (trCanvas.available) trCanvas.requestPaint()
        onCurArmWChanged: if (trCanvas.available) trCanvas.requestPaint()

        Canvas {
            id: trCanvas
            readonly property int pad: 18
            x: -pad; y: -pad
            width: parent.width + pad * 2
            height: parent.height + pad * 2
            antialiasing: true

            property color sb: MaterialTheme.surfaceBase
            property color sb2: MaterialTheme.surfaceBase2
            property color sd: MaterialTheme.surfaceDeep
            property color accA: MaterialTheme.accentA
            property color accB: MaterialTheme.accentB
            property color accC: MaterialTheme.accentC

            onSbChanged: requestPaint()
            onAccAChanged: requestPaint()
            onAccBChanged: requestPaint()
            onAccCChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const R = P + trCorner.width
                const hv = trCorner.hvAnim

                const w3 = trCorner.curArmW, h3 = stageWin.trArmH, t3 = stageWin.armT, c3 = 16
                const w2 = w3 + 34 + 6 * hv, h2 = h3 + 26 + 5 * hv,  t2 = t3 + 6,    c2 = 20
                const w1 = w3 + 68 + 12 * hv, h1 = h3 + 52 + 10 * hv, t1 = t3 + 12,  c1 = 24

                const ox1 = R - w1
                const ox2 = R - w2
                const ox3 = R - w3

                // Слой 1 (нижний): сочная цветовая база accentA -> accentB -> accentC
                MaterialTheme.drawCornerSlabShadow(ctx, "tr", ox1, P, w1, h1, t1, 0, 8, c1, 0, 3, 12, 0.44, 8)
                MaterialTheme.traceCornerSlab(ctx, "tr", ox1, P, w1, h1, t1, 0, 8, c1)
                const g1 = ctx.createLinearGradient(R, P + h1, ox1, P)
                g1.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                g1.addColorStop(0.55, MaterialTheme.cssRgba(accB, 1.0))
                g1.addColorStop(1.0, MaterialTheme.cssRgba(accC, 1.0))
                ctx.fillStyle = g1
                ctx.fill()

                // Слой 2 (средний): яркий акцент с физической тенью внутри слоя 1
                ctx.save()
                MaterialTheme.traceCornerSlab(ctx, "tr", ox1, P, w1, h1, t1, 0, 8, c1)
                ctx.clip()
                MaterialTheme.drawCornerSlabShadow(ctx, "tr", ox2, P, w2, h2, t2, 0, 7, c2, -2, 2, 9, 0.54, 7)
                ctx.restore()

                MaterialTheme.traceCornerSlab(ctx, "tr", ox2, P, w2, h2, t2, 0, 7, c2)
                const g2 = ctx.createLinearGradient(R, P, ox2, P + h2)
                g2.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(accA, MaterialTheme.ink, 0.14), 1.0))
                ctx.fillStyle = g2
                ctx.fill()

                // Слой 3 (верхний): тёмная функциональная бронепластина с тенью внутри слоя 2
                ctx.save()
                MaterialTheme.traceCornerSlab(ctx, "tr", ox2, P, w2, h2, t2, 0, 7, c2)
                ctx.clip()
                MaterialTheme.drawCornerSlabShadow(ctx, "tr", ox3, P, w3, h3, t3, 0, 6, c3, -2, 2, 7, 0.58, 6)
                ctx.restore()

                MaterialTheme.traceCornerSlab(ctx, "tr", ox3, P, w3, h3, t3, 0, 6, c3)
                const g3 = ctx.createLinearGradient(R, P, ox3, P + h3)
                g3.addColorStop(0.0, MaterialTheme.cssRgba(hv > 0.3 ? MaterialTheme.tonalContainer : sb2, 1.0))
                g3.addColorStop(0.55, MaterialTheme.cssRgba(sb, 1.0))
                g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g3
                ctx.fill()

                // Гладкая 2-слойная волна Matugen внутри скошенного тела ┓
                if (stageWin.audioStretch > 0.05) {
                    const rx = ox3
                    const rightLim = P + trCorner.width - trCorner.compactW + 14
                    const rw = Math.max(0, rightLim - rx)
                    const ry = P
                    ctx.save()
                    MaterialTheme.traceCornerSlab(ctx, "tr", ox3, P, w3, h3, t3, 0, 6, c3)
                    ctx.clip()
                    stageWin.paintArmWave(ctx, rx, ry, rw, t3, false, Math.min(1.0, stageWin.audioStretch * 1.45))
                    ctx.restore()
                }

                if (hv > 0.02) {
                    ctx.save()
                    MaterialTheme.traceCornerSlab(ctx, "tr", ox3, P, w3, h3, t3, 0, 6, c3)
                    ctx.clip()
                    const gEdge = ctx.createLinearGradient(ox3, P, R, P + h3)
                    gEdge.addColorStop(0.0, MaterialTheme.cssRgba(accB, 1.0))
                    gEdge.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                    ctx.strokeStyle = gEdge
                    ctx.lineWidth = 2.6 * hv
                    ctx.stroke()
                    ctx.restore()
                }
            }
        }

        Rectangle {
            x: parent.width - stageWin.armT + 3; y: 3
            width: 24; height: 24; radius: 7
            gradient: (AppState.nitraStatus !== "idle" && AppState.nitraStatus !== "offline" && AppState.nitraStatus !== "paused")
                ? nitraActGrad : nitraIdleGrad
            Gradient { id: nitraActGrad; GradientStop { position: 0.0; color: MaterialTheme.accentB } GradientStop { position: 1.0; color: MaterialTheme.accentC } }
            Gradient { id: nitraIdleGrad; GradientStop { position: 0.0; color: MaterialTheme.accentA } GradientStop { position: 1.0; color: MaterialTheme.accentB } }
            Text { anchors.centerIn: parent; text: AppState.aiEnabled ? AppState.aiBadge : "󰅌"; color: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: AppState.aiEnabled ? 9 : 13; font.bold: true }
        }

        Row {
            id: trInfoRow
            anchors.right: parent.right
            anchors.rightMargin: stageWin.armT + 10
            y: 0
            height: stageWin.armT
            spacing: 11

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰂚"
                    color: AppState.notifs.length > 0 ? MaterialTheme.accentC : MaterialTheme.inkDim
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                }
                Text {
                    visible: AppState.notifs.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(Math.min(99, AppState.notifs.length))
                    color: MaterialTheme.accentC
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: MaterialTheme.powerGlyph
                color: MaterialTheme.powerColor
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: MaterialTheme.shortClock
                color: MaterialTheme.ink
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14; font.bold: true
            }
        }

        Column {
            visible: !AppState.showSysLoad
            x: parent.width - stageWin.armT
            y: stageWin.armT + 8
            width: stageWin.armT
            spacing: 6

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 8; height: 64; radius: 3
                color: MaterialTheme.surfaceDeep
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(8, parent.height * Math.max(0, Math.min(1, AppState.batPct / 100.0)))
                    radius: 3
                    color: MaterialTheme.batColor
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: (AppState.batCharging ? "⚡" : "") + AppState.batPct
                color: MaterialTheme.batColor
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true
            }
        }

        Column {
            visible: AppState.showSysLoad
            x: parent.width - stageWin.armT
            y: stageWin.armT + 8
            width: stageWin.armT
            spacing: 4

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4

                Rectangle {
                    width: 7; height: 60; radius: 3
                    color: MaterialTheme.surfaceDeep
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(6, parent.height * Math.max(0, Math.min(1, AppState.cpuPct / 100.0)))
                        radius: 3
                        color: AppState.cpuPct >= 80 ? Qt.color("#ff4d6d") : MaterialTheme.accentA
                        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }

                Rectangle {
                    width: 7; height: 60; radius: 3
                    color: MaterialTheme.surfaceDeep
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(6, parent.height * Math.max(0, Math.min(1, AppState.ramPct / 100.0)))
                        radius: 3
                        color: AppState.ramPct >= 85 ? Qt.color("#ff4d6d") : MaterialTheme.accentC
                        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -1
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "C" + AppState.cpuPct
                    color: AppState.cpuPct >= 80 ? Qt.color("#ff4d6d") : MaterialTheme.accentA
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "R" + AppState.ramPct
                    color: AppState.ramPct >= 85 ? Qt.color("#ff4d6d") : MaterialTheme.accentC
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true
                }
            }
        }

        Item {
            x: parent.width - trCorner.outerW; y: 0; width: trCorner.outerW; height: stageWin.armT + 12
            HoverHandler { id: trHoverH }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf refresh_fast > /tmp/qs_bridge_cmd")
                    else if (event.angleDelta.y < 0) AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf refresh_fast > /tmp/qs_bridge_cmd")
                }
                onClicked: mouse => {
                    openTRTimer.stop()
                    if (mouse.button === Qt.RightButton) AppState.openSettings("visual")
                    else MaterialTheme.openTR(true)
                }
            }
        }
        Item {
            x: parent.width - stageWin.armT - 12; y: 0; width: stageWin.armT + 12; height: trCorner.outerH
            HoverHandler { id: trHoverV }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf refresh_fast > /tmp/qs_bridge_cmd")
                    else if (event.angleDelta.y < 0) AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf refresh_fast > /tmp/qs_bridge_cmd")
                }
                onClicked: mouse => {
                    openTRTimer.stop()
                    if (mouse.button === Qt.RightButton) AppState.openSettings("visual")
                    else MaterialTheme.openTR(true)
                }
            }
        }
    }

    // =========================================================================
    // 2B. ДЕКОРАТИВНЫЕ 3-СЛОЙНЫЕ ХРОМА-ПЛАСТИНЫ — ┏ (TL) И ┛ (BR) (сквозные)
    // =========================================================================
    Item {
        id: tlCorner
        x: stageWin.edgeInset
        y: stageWin.edgeInset
        width: 198
        height: 124

        Canvas {
            id: tlCanvas
            readonly property int pad: 18
            x: -pad; y: -pad
            width: parent.width + pad * 2
            height: parent.height + pad * 2
            antialiasing: true

            property color sb2: MaterialTheme.surfaceBase2
            property color sd: MaterialTheme.surfaceDeep
            property color accA: MaterialTheme.accentA
            property color accB: MaterialTheme.accentB
            property color accC: MaterialTheme.accentC

            onSb2Changed: requestPaint()
            onAccAChanged: requestPaint()
            onAccBChanged: requestPaint()
            onAccCChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const s = stageWin.audioStretch

                const w1 = 160 + 34 * s, h1 = 104 + 16 * s, t1 = 32, c1 = 16
                const w2 = 118 + 20 * s, h2 = 76 + 9 * s,  t2 = 24, c2 = 13
                const w3 = 76 + 8 * s,   h3 = 48 + 4 * s,  t3 = 15, c3 = 9

                // Слой 1 (нижний): сочная цветовая база accentC -> accentB -> accentA
                MaterialTheme.drawDecoSlabShadow(ctx, true, P, P, w1, h1, t1, 13, 8, c1, 0, 3, 12, 0.44, 8)
                MaterialTheme.traceDecoSlab(ctx, true, P, P, w1, h1, t1, 13, 8, c1)
                const g1 = ctx.createLinearGradient(P, P + h1, P + w1, P)
                g1.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                g1.addColorStop(0.55, MaterialTheme.cssRgba(accB, 1.0))
                g1.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                ctx.fillStyle = g1
                ctx.fill()

                // Слой 2 (средний): яркий акцент с физической тенью строго внутри слоя 1
                ctx.save()
                MaterialTheme.traceDecoSlab(ctx, true, P, P, w1, h1, t1, 13, 8, c1)
                ctx.clip()
                MaterialTheme.drawDecoSlabShadow(ctx, true, P, P, w2, h2, t2, 13, 7, c2, 2, 2, 9, 0.54, 7)
                ctx.restore()

                MaterialTheme.traceDecoSlab(ctx, true, P, P, w2, h2, t2, 13, 7, c2)
                const g2 = ctx.createLinearGradient(P, P, P + w2, P + h2)
                g2.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(accB, MaterialTheme.ink, 0.14), 1.0))
                ctx.fillStyle = g2
                ctx.fill()

                // Слой 3 (верхний): тёмная бронепластина с тенью внутри слоя 2 + грубая акцентная вставка
                ctx.save()
                MaterialTheme.traceDecoSlab(ctx, true, P, P, w2, h2, t2, 13, 7, c2)
                ctx.clip()
                MaterialTheme.drawDecoSlabShadow(ctx, true, P, P, w3, h3, t3, 13, 6, c3, 2, 2, 7, 0.58, 6)
                ctx.restore()

                MaterialTheme.traceDecoSlab(ctx, true, P, P, w3, h3, t3, 13, 6, c3)
                const g3 = ctx.createLinearGradient(P, P, P + w3, P + h3)
                g3.addColorStop(0.0, MaterialTheme.cssRgba(sb2, 1.0))
                g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g3
                ctx.fill()

                // Акцентный блок и короткая полоса на верхней пластине
                MaterialTheme.traceRoundedRect(ctx, P + 5, P + 5, 5, 5, 1.5, 1.5, 1.5, 1.5)
                ctx.fillStyle = MaterialTheme.cssRgba(accA, 1.0)
                ctx.fill()

                const bw = 24 + 8 * s
                MaterialTheme.traceRoundedRect(ctx, P + 14, P + 5.5, bw, 4, 2, 2, 2, 2)
                const gb = ctx.createLinearGradient(P + 14, 0, P + 14 + bw, 0)
                gb.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                gb.addColorStop(1.0, MaterialTheme.cssRgba(accB, 1.0))
                ctx.fillStyle = gb
                ctx.fill()
            }
        }
    }

    Item {
        id: brCorner
        x: stageWin.width - width - stageWin.edgeInset
        y: stageWin.height - height - stageWin.edgeInset
        width: 198
        height: 124

        Canvas {
            id: brCanvas
            readonly property int pad: 18
            x: -pad; y: -pad
            width: parent.width + pad * 2
            height: parent.height + pad * 2
            antialiasing: true

            property color sb2: MaterialTheme.surfaceBase2
            property color sd: MaterialTheme.surfaceDeep
            property color accA: MaterialTheme.accentA
            property color accB: MaterialTheme.accentB
            property color accC: MaterialTheme.accentC

            onSb2Changed: requestPaint()
            onAccAChanged: requestPaint()
            onAccBChanged: requestPaint()
            onAccCChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const s = stageWin.audioStretch
                const R = P + brCorner.width
                const B = P + brCorner.height

                const w1 = 160 + 34 * s, h1 = 104 + 16 * s, t1 = 32, c1 = 16
                const w2 = 118 + 20 * s, h2 = 76 + 9 * s,  t2 = 24, c2 = 13
                const w3 = 76 + 8 * s,   h3 = 48 + 4 * s,  t3 = 15, c3 = 9

                const ox1 = R - w1, oy1 = B - h1
                const ox2 = R - w2, oy2 = B - h2
                const ox3 = R - w3, oy3 = B - h3

                // Слой 1 (нижний): сочная цветовая база accentA -> accentB -> accentC
                MaterialTheme.drawDecoSlabShadow(ctx, false, ox1, oy1, w1, h1, t1, 13, 8, c1, 0, 3, 12, 0.44, 8)
                MaterialTheme.traceDecoSlab(ctx, false, ox1, oy1, w1, h1, t1, 13, 8, c1)
                const g1 = ctx.createLinearGradient(R, oy1, ox1, B)
                g1.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                g1.addColorStop(0.55, MaterialTheme.cssRgba(accB, 1.0))
                g1.addColorStop(1.0, MaterialTheme.cssRgba(accC, 1.0))
                ctx.fillStyle = g1
                ctx.fill()

                // Слой 2 (средний)
                ctx.save()
                MaterialTheme.traceDecoSlab(ctx, false, ox1, oy1, w1, h1, t1, 13, 8, c1)
                ctx.clip()
                MaterialTheme.drawDecoSlabShadow(ctx, false, ox2, oy2, w2, h2, t2, 13, 7, c2, -2, -2, 9, 0.54, 7)
                ctx.restore()

                MaterialTheme.traceDecoSlab(ctx, false, ox2, oy2, w2, h2, t2, 13, 7, c2)
                const g2 = ctx.createLinearGradient(R, B, ox2, oy2)
                g2.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(accA, MaterialTheme.ink, 0.14), 1.0))
                ctx.fillStyle = g2
                ctx.fill()

                // Слой 3 (верхний)
                ctx.save()
                MaterialTheme.traceDecoSlab(ctx, false, ox2, oy2, w2, h2, t2, 13, 7, c2)
                ctx.clip()
                MaterialTheme.drawDecoSlabShadow(ctx, false, ox3, oy3, w3, h3, t3, 13, 6, c3, -2, -2, 7, 0.58, 6)
                ctx.restore()

                MaterialTheme.traceDecoSlab(ctx, false, ox3, oy3, w3, h3, t3, 13, 6, c3)
                const g3 = ctx.createLinearGradient(R, B, ox3, oy3)
                g3.addColorStop(0.0, MaterialTheme.cssRgba(sb2, 1.0))
                g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g3
                ctx.fill()

                MaterialTheme.traceRoundedRect(ctx, R - 10, B - 10, 5, 5, 1.5, 1.5, 1.5, 1.5)
                ctx.fillStyle = MaterialTheme.cssRgba(accC, 1.0)
                ctx.fill()

                const bw = 24 + 8 * s
                MaterialTheme.traceRoundedRect(ctx, R - 14 - bw, B - 9.5, bw, 4, 2, 2, 2, 2)
                const gb = ctx.createLinearGradient(R - 14 - bw, 0, R - 14, 0)
                gb.addColorStop(0.0, MaterialTheme.cssRgba(accB, 1.0))
                gb.addColorStop(1.0, MaterialTheme.cssRgba(accC, 1.0))
                ctx.fillStyle = gb
                ctx.fill()
            }
        }
    }

    // =========================================================================
    // 3. ЧИСТЫЙ БЕЗРАМОЧНЫЙ MATERIAL 3 OSD (внизу по центру)
    // =========================================================================
    Item {
        id: osdWrap
        anchors.horizontalCenter: parent.horizontalCenter
        y: stageWin.height - 96 + (1.0 - stageWin.osdAnim) * 84
        width: 324; height: 52
        visible: stageWin.osdAnim > 0.02

        Canvas {
            readonly property int pad: 24
            x: -pad; y: -pad
            width: parent.width + pad * 2; height: parent.height + pad * 2
            antialiasing: true
            property color sb: MaterialTheme.surfaceBase
            property color sd: MaterialTheme.surfaceDeep
            property color accA: MaterialTheme.accentA
            property color accB: MaterialTheme.accentB
            property color accC: MaterialTheme.accentC
            onSbChanged: requestPaint()
            onAccAChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset(); ctx.clearRect(0, 0, width, height)
                const P = pad, w = osdWrap.width, h = osdWrap.height

                // Слой 1 (нижний цветной)
                MaterialTheme.drawChamferBoxShadow(ctx, P - 10, P - 5, w + 20, h + 10, 16, 16, 16, 16, 0, 4, 14, 0.44, 9)
                MaterialTheme.traceChamferBox(ctx, P - 10, P - 5, w + 20, h + 10, 16, 16, 16, 16, 4)
                const g1 = ctx.createLinearGradient(P - 10, P, P + w + 10, P + h)
                g1.addColorStop(0.0, MaterialTheme.cssRgba(accC, 1.0))
                g1.addColorStop(0.5, MaterialTheme.cssRgba(accB, 1.0))
                g1.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                ctx.fillStyle = g1
                ctx.fill()

                // Слой 2 (средний)
                ctx.save()
                MaterialTheme.traceChamferBox(ctx, P - 10, P - 5, w + 20, h + 10, 16, 16, 16, 16, 4)
                ctx.clip()
                MaterialTheme.drawChamferBoxShadow(ctx, P - 5, P - 2.5, w + 10, h + 5, 14, 14, 14, 14, 0, 2, 8, 0.52, 6)
                ctx.restore()
                MaterialTheme.traceChamferBox(ctx, P - 5, P - 2.5, w + 10, h + 5, 14, 14, 14, 14, 4)
                const g2 = ctx.createLinearGradient(P - 5, P, P + w + 5, P)
                g2.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                g2.addColorStop(1.0, MaterialTheme.cssRgba(MaterialTheme.mixOpaque(accB, MaterialTheme.ink, 0.14), 1.0))
                ctx.fillStyle = g2
                ctx.fill()

                // Слой 3 (верхняя тёмная панель)
                ctx.save()
                MaterialTheme.traceChamferBox(ctx, P - 5, P - 2.5, w + 10, h + 5, 14, 14, 14, 14, 4)
                ctx.clip()
                MaterialTheme.drawChamferBoxShadow(ctx, P, P, w, h, 12, 12, 12, 12, 0, 2, 6, 0.56, 5)
                ctx.restore()
                MaterialTheme.traceChamferBox(ctx, P, P, w, h, 12, 12, 12, 12, 4)
                const g3 = ctx.createLinearGradient(P, P, P + w, P + h)
                g3.addColorStop(0.0, MaterialTheme.cssRgba(sb, 1.0))
                g3.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g3
                ctx.fill()
            }
        }

        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 16; spacing: 12
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 8
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: stageWin.osdColA }
                    GradientStop { position: 1.0; color: stageWin.osdColB }
                }
                Text { anchors.centerIn: parent; text: stageWin.osdGlyph; color: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; font.bold: true }
            }
            Rectangle {
                Layout.fillWidth: true; height: 18; radius: 6; color: MaterialTheme.surfaceDeep
                Rectangle {
                    x: 2; y: 2; height: parent.height - 4
                    width: Math.max(0, (parent.width - 4) * Math.max(0, Math.min(1, stageWin.osdBarFrac)))
                    radius: 4
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: stageWin.osdColA }
                        GradientStop { position: 1.0; color: stageWin.osdColB }
                    }
                }
            }
            Text {
                Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight
                text: stageWin.osdLabel; color: MaterialTheme.ink
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
            }
        }
    }
}
