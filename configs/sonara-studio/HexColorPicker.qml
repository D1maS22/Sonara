import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

// Быстрый векторный Full-RGB шестиугольник (Белый центр -> Чистый RGB -> Чёрные края + Sat + HEX)
Rectangle {
    id: picker
    radius: 10
    color: "#cc090c16"
    border.width: 1
    border.color: "#33ffffff"
    implicitHeight: pickCol.implicitHeight + 14

    property string currentHex: "#d8a6ff"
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
    property color dim: "#c5c6d0"
    property color textMain: "#f5f5fa"
    property color borderColor: "#28ffffff"

    property real saturation: 1.0
    property real cursorNormX: 0.0
    property real cursorNormY: -0.45
    property bool _internalUpdate: false

    signal colorPicked(string hexColor)

    function hexEdgeRadius(theta, R) {
        const sector = Math.PI / 3.0
        const a = ((theta % sector) + sector) % sector - (Math.PI / 6.0)
        return (R * 0.8660254037844386) / Math.cos(a)
    }

    function hslToRgb(hDeg, s, l) {
        const h = (((hDeg % 360.0) + 360.0) % 360.0) / 360.0
        const c = (1.0 - Math.abs(2.0 * l - 1.0)) * s
        const x = c * (1.0 - Math.abs(((h * 6.0) % 2.0) - 1.0))
        const m = l - c * 0.5
        const hp = h * 6.0
        let r = 0, g = 0, b = 0
        if (hp < 1)      { r = c; g = x; b = 0 }
        else if (hp < 2) { r = x; g = c; b = 0 }
        else if (hp < 3) { r = 0; g = c; b = x }
        else if (hp < 4) { r = 0; g = x; b = c }
        else if (hp < 5) { r = x; g = 0; b = c }
        else             { r = c; g = 0; b = x }
        return [
            Math.max(0, Math.min(255, Math.round((r + m) * 255))),
            Math.max(0, Math.min(255, Math.round((g + m) * 255))),
            Math.max(0, Math.min(255, Math.round((b + m) * 255)))
        ]
    }

    function rgbToHex(r, g, b) {
        function h2(n) { const s = Math.max(0, Math.min(255, Math.round(n))).toString(16); return s.length < 2 ? ("0" + s) : s }
        return "#" + h2(r) + h2(g) + h2(b)
    }

    function syncCursorFromHex(hx) {
        if (hexMa.pressed || satMa.pressed) return
        const s = String(hx || "").trim()
        if (!/^#[0-9a-fA-F]{6}$/.test(s)) return
        const r = parseInt(s.slice(1, 3), 16) / 255.0
        const g = parseInt(s.slice(3, 5), 16) / 255.0
        const b = parseInt(s.slice(5, 7), 16) / 255.0
        const mx = Math.max(r, g, b), mn = Math.min(r, g, b)
        const l = (mx + mn) * 0.5
        const d = mx - mn
        let h = 0, sat = 0
        if (d > 0.0001) {
            sat = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn)
            if (mx === r) h = ((g - b) / d + (g < b ? 6 : 0)) * 60.0
            else if (mx === g) h = ((b - r) / d + 2) * 60.0
            else h = ((r - g) / d + 4) * 60.0
        }
        const dist = Math.max(0.0, Math.min(1.0, 1.0 - l))
        const theta = (h * Math.PI) / 180.0
        const maxR = hexEdgeRadius(theta, 1.0)
        cursorNormX = Math.cos(theta) * dist * maxR
        cursorNormY = Math.sin(theta) * dist * maxR
        if (d > 0.02 && Math.abs(saturation - sat) > 0.05) {
            saturation = Math.max(0.0, Math.min(1.0, Number(sat.toFixed(2))))
            hexCanvas.requestPaint()
        }
        if (!hexInput.activeFocus) hexInput.text = s.toUpperCase()
    }

    onCurrentHexChanged: {
        if (!_internalUpdate) syncCursorFromHex(currentHex)
    }

    onVisibleChanged: {
        if (visible) {
            syncCursorFromHex(currentHex)
            hexCanvas.requestPaint()
        }
    }

    Component.onCompleted: syncCursorFromHex(currentHex)

    function pickAtPoint(mx, my) {
        const cx = hexBox.width * 0.5
        const cy = hexBox.height * 0.5
        const R = Math.min(cx, cy) - 4
        if (R <= 2) return
        let dx = mx - cx
        let dy = my - cy
        const theta = Math.atan2(dy, dx)
        const maxR = hexEdgeRadius(theta, R)
        const distPx = Math.hypot(dx, dy)
        const clamped = Math.min(distPx, maxR)
        if (distPx > maxR && distPx > 0.001) {
            dx = (dx / distPx) * maxR
            dy = (dy / distPx) * maxR
        }
        cursorNormX = dx / R
        cursorNormY = dy / R

        const normD = Math.max(0.0, Math.min(1.0, clamped / Math.max(1.0, maxR)))
        const hueDeg = ((theta * 180.0) / Math.PI + 360.0) % 360.0
        const light = Math.max(0.0, Math.min(1.0, 1.0 - normD))
        const rgb = hslToRgb(hueDeg, saturation, light)
        const hx = rgbToHex(rgb[0], rgb[1], rgb[2])
        _internalUpdate = true
        currentHex = hx
        if (!hexInput.activeFocus) hexInput.text = hx.toUpperCase()
        _internalUpdate = false
        colorPicked(hx)
    }

    ColumnLayout {
        id: pickCol
        anchors.fill: parent
        anchors.margins: 7
        spacing: 6

        Item {
            id: hexBox
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 184
            Layout.preferredHeight: 164

            Canvas {
                id: hexCanvas
                anchors.fill: parent
                antialiasing: true
                onAvailableChanged: if (available) requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    if (!ctx || width <= 0 || height <= 0) return
                    const cx = width * 0.5
                    const cy = height * 0.5
                    const R = Math.min(cx, cy) - 4
                    if (R <= 4) return
                    const apothem = R * 0.8660254037844386
                    const sat = picker.saturation

                    ctx.clearRect(0, 0, width, height)

                    // 1. Обрезка по контуру шестиугольника
                    ctx.save()
                    ctx.beginPath()
                    for (let k = 0; k < 6; k++) {
                        const a = (k * Math.PI) / 3.0
                        const vx = cx + Math.cos(a) * R
                        const vy = cy + Math.sin(a) * R
                        if (k === 0) ctx.moveTo(vx, vy)
                        else ctx.lineTo(vx, vy)
                    }
                    ctx.closePath()
                    ctx.clip()

                    // 2. 120 угловых секторов чистого спектра HSL(hue, sat, 0.5)
                    const slices = 120
                    const step = (Math.PI * 2.0) / slices
                    const outerR = R + 2.0
                    for (let i = 0; i < slices; i++) {
                        const a0 = i * step - 0.005
                        const a1 = (i + 1) * step + 0.005
                        const deg = ((i + 0.5) / slices) * 360.0
                        const rgb = picker.hslToRgb(deg, sat, 0.5)
                        ctx.beginPath()
                        ctx.moveTo(cx, cy)
                        ctx.lineTo(cx + Math.cos(a0) * outerR, cy + Math.sin(a0) * outerR)
                        ctx.lineTo(cx + Math.cos(a1) * outerR, cy + Math.sin(a1) * outerR)
                        ctx.closePath()
                        ctx.fillStyle = "rgb(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + ")"
                        ctx.fill()
                    }

                    // 3. 6 граней шестиугольника: Белый центр -> Спектр -> Чёрные края
                    for (let k = 0; k < 6; k++) {
                        const a0 = (k * Math.PI) / 3.0
                        const a1 = ((k + 1) * Math.PI) / 3.0
                        const midA = a0 + Math.PI / 6.0
                        const nx = Math.cos(midA)
                        const ny = Math.sin(midA)
                        const v0x = cx + Math.cos(a0) * (R + 1.0)
                        const v0y = cy + Math.sin(a0) * (R + 1.0)
                        const v1x = cx + Math.cos(a1) * (R + 1.0)
                        const v1y = cy + Math.sin(a1) * (R + 1.0)

                        ctx.beginPath()
                        ctx.moveTo(cx, cy)
                        ctx.lineTo(v0x, v0y)
                        ctx.lineTo(v1x, v1y)
                        ctx.closePath()

                        const gw = ctx.createLinearGradient(cx, cy, cx + nx * apothem * 0.5, cy + ny * apothem * 0.5)
                        gw.addColorStop(0.0, "rgba(255,255,255,1.0)")
                        gw.addColorStop(1.0, "rgba(255,255,255,0.0)")
                        ctx.fillStyle = gw
                        ctx.fill()

                        const gb = ctx.createLinearGradient(cx + nx * apothem * 0.5, cy + ny * apothem * 0.5, cx + nx * apothem, cy + ny * apothem)
                        gb.addColorStop(0.0, "rgba(0,0,0,0.0)")
                        gb.addColorStop(1.0, "rgba(0,0,0,1.0)")
                        ctx.fillStyle = gb
                        ctx.fill()
                    }
                    ctx.restore()

                    // 4. Рамка шестиугольника
                    ctx.beginPath()
                    for (let k = 0; k < 6; k++) {
                        const a = (k * Math.PI) / 3.0
                        const vx = cx + Math.cos(a) * R
                        const vy = cy + Math.sin(a) * R
                        if (k === 0) ctx.moveTo(vx, vy)
                        else ctx.lineTo(vx, vy)
                    }
                    ctx.closePath()
                    ctx.lineWidth = 1.4
                    ctx.strokeStyle = "#55ffffff"
                    ctx.stroke()
                }
            }

            Rectangle {
                readonly property real hexR: Math.min(hexBox.width, hexBox.height) * 0.5 - 4
                x: hexBox.width * 0.5 + picker.cursorNormX * hexR - 7
                y: hexBox.height * 0.5 + picker.cursorNormY * hexR - 7
                width: 14; height: 14; radius: 7
                color: picker.currentHex
                border.width: 2
                border.color: "#ffffff"
                Rectangle {
                    anchors.fill: parent; anchors.margins: -1; radius: 8
                    color: "transparent"; border.width: 1; border.color: "#aa000000"
                }
            }

            MouseArea {
                id: hexMa
                anchors.fill: parent
                cursorShape: Qt.CrossCursor
                preventStealing: true
                onPressed: m => picker.pickAtPoint(m.x, m.y)
                onPositionChanged: m => { if (pressed) picker.pickAtPoint(m.x, m.y) }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text { text: tr("studio_color_sat", "Sat"); color: picker.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
            Item {
                id: satBar
                Layout.fillWidth: true
                implicitHeight: 16
                function setFromX(mx) {
                    const ns = Number(Math.max(0, Math.min(1, mx / Math.max(1, width))).toFixed(2))
                    if (Math.abs(ns - picker.saturation) >= 0.01) {
                        picker.saturation = ns
                        hexCanvas.requestPaint()
                        const hexR = Math.min(hexBox.width, hexBox.height) * 0.5 - 4
                        picker.pickAtPoint(hexBox.width * 0.5 + picker.cursorNormX * hexR, hexBox.height * 0.5 + picker.cursorNormY * hexR)
                    }
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 5; radius: 3
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#888888" }
                        GradientStop { position: 1.0; color: picker.accent }
                    }
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, parent.width * picker.saturation - width * 0.5))
                    width: 11; height: 11; radius: 6; color: "#ffffff"; border.width: 2; border.color: picker.accent
                }
                MouseArea {
                    id: satMa
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    onPressed: m => satBar.setFromX(m.x)
                    onPositionChanged: m => { if (pressed) satBar.setFromX(m.x) }
                }
            }
            Text { text: Math.round(picker.saturation * 100) + "%"; color: picker.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Rectangle {
                width: 24; height: 24; radius: 6
                color: picker.currentHex
                border.width: 1.5; border.color: "#ccffffff"
            }
            TextField {
                id: hexInput
                Layout.preferredWidth: 82
                implicitHeight: 24
                text: picker.currentHex.toUpperCase()
                color: picker.textMain
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 10
                font.bold: true
                topPadding: 2; bottomPadding: 2
                background: Rectangle { radius: 5; color: "#1cffffff"; border.width: 1; border.color: hexInput.activeFocus ? picker.accent : picker.borderColor }
                onTextEdited: {
                    let s = text.trim()
                    if (s.length === 6 && /^[0-9a-fA-F]{6}$/.test(s)) s = "#" + s
                    if (/^#[0-9a-fA-F]{6}$/.test(s)) {
                        picker._internalUpdate = true
                        picker.currentHex = s.toLowerCase()
                        picker.syncCursorFromHex(picker.currentHex)
                        picker._internalUpdate = false
                        picker.colorPicked(picker.currentHex)
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: picker.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 8
                text: {
                    const s = String(picker.currentHex || "#ffffff")
                    if (!/^#[0-9a-fA-F]{6}$/.test(s)) return ""
                    return "RGB(" + parseInt(s.slice(1,3),16) + "," + parseInt(s.slice(3,5),16) + "," + parseInt(s.slice(5,7),16) + ")"
                }
            }
        }
    }
}
