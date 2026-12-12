import Quickshell
import Quickshell.Wayland
import QtQuick
import "."

PanelWindow {
    id: waveWin
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    implicitHeight: 120

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "qs-quad-cava"
    color: "transparent"
    mask: Region {}

    Canvas {
        id: waveCanvas
        anchors.fill: parent

        property var bars: AppState.cavaBars
        property var ambiB: AppState.ambiBottom
        property color accCol: AppState.accent
        property bool isAmbi: AppState.ambiActive

        onBarsChanged: requestPaint()
        onAmbiBChanged: requestPaint()
        onAccColChanged: requestPaint()
        onIsAmbiChanged: requestPaint()
        onAvailableChanged: if (available) requestPaint()
        Component.onCompleted: requestPaint()

        function colorWithAlpha(hexStr, a) {
            const c = Qt.color(hexStr)
            return Qt.rgba(c.r, c.g, c.b, a)
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()

            const W = width
            const H = height
            const baseH = AppState.frameT     // 30px — прячется за нижней рамой
            const padX = AppState.cornerSize  // 50px — от левого до правого выступа
            const spanW = Math.max(1, W - padX * 2)
            const maxAmp = 62                 // пики плавно выходят в 20px-канал и за окна

            const arr = bars || []
            const n = arr.length

            // Градиент по нижним зонам edge_ambi
            const grad = ctx.createLinearGradient(padX, 0, W - padX, 0)
            if (isAmbi && ambiB && ambiB.length >= 2) {
                const len = ambiB.length
                for (let i = 0; i < len; i++) {
                    grad.addColorStop(i / (len - 1), colorWithAlpha(ambiB[i], AppState.waveAlpha))
                }
            } else {
                const c = colorWithAlpha(accCol.toString(), AppState.waveAlpha)
                grad.addColorStop(0, c)
                grad.addColorStop(1, c)
            }

            // Формируем симметричный спектр с басом по центру (0.5)
            const pts = []
            const samples = 56
            let hasSound = false

            for (let i = 0; i <= samples; i++) {
                const t = i / samples
                const env = Math.pow(Math.sin(Math.PI * t), 0.75) // мягкое гашение к углам
                let val = 0
                if (n > 0) {
                    const distCenter = Math.abs(t - 0.5) * 2.0
                    const idx = Math.min(n - 1, Math.floor(distCenter * (n * 0.72)))
                    val = (arr[idx] || 0) / 100.0
                    if (val > 0.01) hasSound = true
                }
                const x = padX + t * spanW
                const y = H - baseH - val * maxAmp * env
                pts.push({ x: x, y: y })
            }

            // В тишине оставляем тонкую матовую подложку внутри 30px рамы,
            // чтобы цвета edge_ambi мягко просвечивали сквозь стекло
            ctx.beginPath()
            ctx.moveTo(padX, H)
            if (!hasSound) {
                ctx.lineTo(padX, H - baseH)
                ctx.lineTo(W - padX, H - baseH)
            } else {
                ctx.lineTo(pts[0].x, pts[0].y)
                for (let i = 0; i < pts.length - 1; i++) {
                    const mx = (pts[i].x + pts[i + 1].x) * 0.5
                    const my = (pts[i].y + pts[i + 1].y) * 0.5
                    ctx.quadraticCurveTo(pts[i].x, pts[i].y, mx, my)
                }
                const last = pts[pts.length - 1]
                ctx.lineTo(last.x, last.y)
            }
            ctx.lineTo(W - padX, H)
            ctx.closePath()

            ctx.fillStyle = grad
            ctx.fill()

            // Мягкий матовый верхний край волны при звуке (без жёсткого неона)
            if (hasSound) {
                ctx.beginPath()
                ctx.moveTo(pts[0].x, pts[0].y)
                for (let i = 0; i < pts.length - 1; i++) {
                    const mx = (pts[i].x + pts[i + 1].x) * 0.5
                    const my = (pts[i].y + pts[i + 1].y) * 0.5
                    ctx.quadraticCurveTo(pts[i].x, pts[i].y, mx, my)
                }
                const last = pts[pts.length - 1]
                ctx.lineTo(last.x, last.y)
                ctx.lineWidth = 1.5
                ctx.strokeStyle = "rgba(255, 255, 255, 0.22)"
                ctx.stroke()
            }
        }
    }
}
