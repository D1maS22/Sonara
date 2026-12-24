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
    readonly property int armT: 32
    readonly property int edgeInset: 6
    readonly property int blArmH: 132
    readonly property int trArmH: 146
    readonly property int cavaExtraW: 118
    readonly property int specLen: 32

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
        x: blCorner.x; y: blCorner.y
        width: !MaterialTheme.blOpen ? (stageWin.armT + 4) : 0
        height: !MaterialTheme.blOpen ? stageWin.blArmH : 0
    }
    Item {
        id: blHitH
        x: blCorner.x; y: blCorner.y + stageWin.blArmH - stageWin.armT - 2
        width: !MaterialTheme.blOpen ? Math.ceil(blCorner.curArmW) : 0
        height: !MaterialTheme.blOpen ? (stageWin.armT + 4) : 0
    }
    Item {
        id: trHitH
        x: trCorner.x + Math.floor(trCorner.width - trCorner.curArmW); y: trCorner.y
        width: !MaterialTheme.trOpen ? Math.ceil(trCorner.curArmW) : 0
        height: !MaterialTheme.trOpen ? (stageWin.armT + 4) : 0
    }
    Item {
        id: trHitV
        x: trCorner.x + trCorner.width - stageWin.armT - 2; y: trCorner.y
        width: !MaterialTheme.trOpen ? (stageWin.armT + 4) : 0
        height: !MaterialTheme.trOpen ? stageWin.trArmH : 0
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
    // 1. НИЖНИЙ ЛЕВЫЙ УГОЛ — БУКВА ┗ (BL): компактная в тишине, вытягивается с волной
    // =========================================================================
    Item {
        id: blCorner
        visible: !MaterialTheme.blOpen
        x: stageWin.edgeInset
        y: stageWin.height - height - stageWin.edgeInset
        width: 268 + stageWin.cavaExtraW
        height: stageWin.blArmH

        readonly property real compactW: Math.min(264, wsBadge.x + wsBadge.width + 10 + blInfoRow.implicitWidth + 14)
        readonly property real curArmW: compactW + stageWin.cavaExtraW * stageWin.audioStretch
        property real hvAnim: stageWin.blHovered ? 1.0 : 0.0
        Behavior on hvAnim { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        onHvAnimChanged: if (blCanvas.available) blCanvas.requestPaint()
        onCurArmWChanged: if (blCanvas.available) blCanvas.requestPaint()

        // Фиксированный GPU-буфер Canvas (0 переаллокаций и мерцания при вытягивании!)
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

            onSbChanged: requestPaint()
            onAccAChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const w = blCorner.curArmW
                const h = blCorner.height
                const t = stageWin.armT

                MaterialTheme.drawLShadow(ctx, true, P, P, w, h, t, 15, 18, 0, 2, 13, 0.42, 9)

                MaterialTheme.traceLShape(ctx, true, P, P, w, h, t, 15, 18)
                const g = ctx.createLinearGradient(P, P, P + w, P + h)
                g.addColorStop(0.0, MaterialTheme.cssRgba(blCorner.hvAnim > 0.3 ? MaterialTheme.tonalContainer : sb2, 1.0))
                g.addColorStop(0.55, MaterialTheme.cssRgba(sb, 1.0))
                g.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g
                ctx.fill()

                // Гладкая 2-слойная волна Matugen прямо в теле ┗ без рамки (пик к центру экрана)
                if (stageWin.audioStretch > 0.05) {
                    const rx = P + blCorner.compactW - 6
                    const rw = Math.max(0, (P + w) - rx)
                    const ry = P + h - t
                    ctx.save()
                    MaterialTheme.traceLShape(ctx, true, P, P, w, h, t, 15, 18)
                    ctx.clip()
                    stageWin.paintArmWave(ctx, rx, ry, rw, t, true, Math.min(1.0, stageWin.audioStretch * 1.45))
                    ctx.restore()
                }

                if (blCorner.hvAnim > 0.02) {
                    ctx.save()
                    MaterialTheme.traceLShape(ctx, true, P, P, w, h, t, 15, 18)
                    ctx.clip()
                    const gEdge = ctx.createLinearGradient(P, P, P + w, P + h)
                    gEdge.addColorStop(0.0, MaterialTheme.cssRgba(accA, 1.0))
                    gEdge.addColorStop(1.0, MaterialTheme.cssRgba(accB, 1.0))
                    ctx.strokeStyle = gEdge
                    ctx.lineWidth = 3.0 * blCorner.hvAnim
                    ctx.stroke()
                    ctx.restore()
                }
            }
        }

        // Сгиб ┗: в ленте — кружок 1..9, в сетке — компактная градиентная пилюля с координатами (0 0, -1 -1)
        Rectangle {
            id: wsBadge
            x: 4; y: parent.height - stageWin.armT + 4
            width: AppState.wsMode === "grid" ? Math.max(36, wsLbl.implicitWidth + 12) : 24
            height: 24; radius: 12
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

        // Вертикальное плечо ┗
        Column {
            x: 0; y: 12
            width: stageWin.armT
            spacing: 10
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰀻"; color: MaterialTheme.accentA; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: AppState.wsMode === "grid" ? "3×3" : "1·9"; color: MaterialTheme.inkDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 6; height: 18; radius: 3
                gradient: Gradient {
                    GradientStop { position: 0.0; color: MaterialTheme.accentC }
                    GradientStop { position: 1.0; color: MaterialTheme.accentA }
                }
            }
        }

        // Горизонтальное плечо ┗: компактные CPU / RAM (не дёргаются при вытягивании волны)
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
            x: 0; y: 0; width: stageWin.armT; height: parent.height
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
            x: 0; y: parent.height - stageWin.armT; width: blCorner.curArmW; height: stageWin.armT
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
    // 2. ВЕРХНИЙ ПРАВЫЙ УГОЛ — БУКВА ┓ (TR): компактная в тишине, вытягивается влево с волной
    // =========================================================================
    Item {
        id: trCorner
        visible: !MaterialTheme.trOpen
        x: stageWin.width - width - stageWin.edgeInset
        y: stageWin.edgeInset
        width: 248 + stageWin.cavaExtraW
        height: stageWin.trArmH

        readonly property real compactW: Math.min(244, stageWin.armT + 10 + trInfoRow.implicitWidth + 14)
        readonly property real curArmW: compactW + stageWin.cavaExtraW * stageWin.audioStretch
        property real hvAnim: stageWin.trHovered ? 1.0 : 0.0
        Behavior on hvAnim { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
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

            onSbChanged: requestPaint()
            onAccAChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                const P = pad
                const w = trCorner.curArmW
                const ox = P + (trCorner.width - w)
                const h = trCorner.height
                const t = stageWin.armT

                MaterialTheme.drawLShadow(ctx, false, ox, P, w, h, t, 15, 18, 0, 2, 13, 0.42, 9)

                MaterialTheme.traceLShape(ctx, false, ox, P, w, h, t, 15, 18)
                const g = ctx.createLinearGradient(ox + w, P, ox, P + h)
                g.addColorStop(0.0, MaterialTheme.cssRgba(trCorner.hvAnim > 0.3 ? MaterialTheme.tonalContainer : sb2, 1.0))
                g.addColorStop(0.55, MaterialTheme.cssRgba(sb, 1.0))
                g.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g
                ctx.fill()

                // Гладкая 2-слойная волна Matugen прямо в теле ┓ без рамки (пик к центру экрана)
                if (stageWin.audioStretch > 0.05) {
                    const rx = ox
                    const rightLim = P + trCorner.width - trCorner.compactW + 6
                    const rw = Math.max(0, rightLim - rx)
                    const ry = P
                    ctx.save()
                    MaterialTheme.traceLShape(ctx, false, ox, P, w, h, t, 15, 18)
                    ctx.clip()
                    stageWin.paintArmWave(ctx, rx, ry, rw, t, false, Math.min(1.0, stageWin.audioStretch * 1.45))
                    ctx.restore()
                }

                if (trCorner.hvAnim > 0.02) {
                    ctx.save()
                    MaterialTheme.traceLShape(ctx, false, ox, P, w, h, t, 15, 18)
                    ctx.clip()
                    const gEdge = ctx.createLinearGradient(ox, P, ox + w, P + h)
                    gEdge.addColorStop(0.0, MaterialTheme.cssRgba(accB, 1.0))
                    gEdge.addColorStop(1.0, MaterialTheme.cssRgba(accA, 1.0))
                    ctx.strokeStyle = gEdge
                    ctx.lineWidth = 3.0 * trCorner.hvAnim
                    ctx.stroke()
                    ctx.restore()
                }
            }
        }

        Rectangle {
            x: parent.width - stageWin.armT + 4; y: 4
            width: 24; height: 24; radius: 12
            gradient: (AppState.nitraStatus !== "idle" && AppState.nitraStatus !== "offline" && AppState.nitraStatus !== "paused")
                ? nitraActGrad : nitraIdleGrad
            Gradient { id: nitraActGrad; GradientStop { position: 0.0; color: MaterialTheme.accentB } GradientStop { position: 1.0; color: MaterialTheme.accentC } }
            Gradient { id: nitraIdleGrad; GradientStop { position: 0.0; color: MaterialTheme.accentA } GradientStop { position: 1.0; color: MaterialTheme.accentB } }
            Text { anchors.centerIn: parent; text: "{N}"; color: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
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
                width: 8; height: 64; radius: 4
                color: MaterialTheme.surfaceDeep
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(8, parent.height * Math.max(0, Math.min(1, AppState.batPct / 100.0)))
                    radius: 4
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
                    width: 7; height: 60; radius: 3.5
                    color: MaterialTheme.surfaceDeep
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(6, parent.height * Math.max(0, Math.min(1, AppState.cpuPct / 100.0)))
                        radius: 3.5
                        color: AppState.cpuPct >= 80 ? Qt.color("#ff4d6d") : MaterialTheme.accentA
                        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }

                Rectangle {
                    width: 7; height: 60; radius: 3.5
                    color: MaterialTheme.surfaceDeep
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(6, parent.height * Math.max(0, Math.min(1, AppState.ramPct / 100.0)))
                        radius: 3.5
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
            x: parent.width - trCorner.curArmW; y: 0; width: trCorner.curArmW; height: stageWin.armT
            HoverHandler { id: trHoverH }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    else if (event.angleDelta.y < 0) AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                }
                onClicked: mouse => {
                    openTRTimer.stop()
                    if (mouse.button === Qt.RightButton) AppState.openSettings("visual")
                    else MaterialTheme.openTR(true)
                }
            }
        }
        Item {
            x: parent.width - stageWin.armT; y: 0; width: stageWin.armT; height: parent.height
            HoverHandler { id: trHoverV }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onWheel: event => {
                    if (event.angleDelta.y > 0) AppState.sh("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
                    else if (event.angleDelta.y < 0) AppState.sh("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf 'refresh_fast' > /tmp/qs_bridge_cmd")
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
    // 3. ЧИСТЫЙ БЕЗРАМОЧНЫЙ MATERIAL 3 OSD (внизу по центру)
    // =========================================================================
    Item {
        id: osdWrap
        anchors.horizontalCenter: parent.horizontalCenter
        y: stageWin.height - 92 + (1.0 - stageWin.osdAnim) * 84
        width: 312; height: 50
        visible: stageWin.osdAnim > 0.02

        Canvas {
            readonly property int pad: 18
            x: -pad; y: -pad
            width: parent.width + pad * 2; height: parent.height + pad * 2
            antialiasing: true
            property color sb: MaterialTheme.surfaceBase
            property color sd: MaterialTheme.surfaceDeep
            onSbChanged: requestPaint()
            onAvailableChanged: if (available) requestPaint()
            Component.onCompleted: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset(); ctx.clearRect(0, 0, width, height)
                MaterialTheme.drawRoundedShadow(ctx, pad, pad, osdWrap.width, osdWrap.height, 25, 25, 25, 25, 0, 4, 15, 0.44, 10)
                MaterialTheme.traceRoundedRect(ctx, pad, pad, osdWrap.width, osdWrap.height, 25, 25, 25, 25)
                const g = ctx.createLinearGradient(pad, pad, pad + osdWrap.width, pad + osdWrap.height)
                g.addColorStop(0.0, MaterialTheme.cssRgba(sb, 1.0))
                g.addColorStop(1.0, MaterialTheme.cssRgba(sd, 1.0))
                ctx.fillStyle = g
                ctx.fill()
            }
        }

        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 16; spacing: 12
            Rectangle {
                Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: stageWin.osdColA }
                    GradientStop { position: 1.0; color: stageWin.osdColB }
                }
                Text { anchors.centerIn: parent; text: stageWin.osdGlyph; color: MaterialTheme.onAccent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; font.bold: true }
            }
            Rectangle {
                Layout.fillWidth: true; height: 20; radius: 10; color: MaterialTheme.surfaceDeep
                Rectangle {
                    x: 2; y: 2; height: parent.height - 4
                    width: Math.max(0, (parent.width - 4) * Math.max(0, Math.min(1, stageWin.osdBarFrac)))
                    radius: 8
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: stageWin.osdColA }
                        GradientStop { position: 1.0; color: stageWin.osdColB }
                    }
                }
            }
            Text {
                Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight
                text: stageWin.osdLabel; color: MaterialTheme.ink
                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
            }
        }
    }
}
