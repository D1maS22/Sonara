import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.core

PanelWindow {
    id: netWin

    readonly property bool isOpen: AppState.netModalTab !== ""
    readonly property string tab: AppState.netModalTab

    readonly property bool isCyber: AppState.profileName === "cyber-hud"
    readonly property bool isFlux: AppState.profileName === "flux-dial"
    readonly property bool isChroma: AppState.profileName === "chroma-stack"
    readonly property bool isQuad: !isCyber && !isFlux && !isChroma

    visible: isOpen
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: isCyber ? "qs-hud-net" : (isChroma ? "qs-chroma-net" : "qs-quad-hud-net")
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    // Плавный радиальный вылет для flux-dial
    property real openAnim: 0.0
    Behavior on openAnim { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
    onIsOpenChanged: {
        if (isOpen) { openAnim = 0.0; openKick.restart() }
        else { openKick.stop(); openAnim = 0.0 }
    }
    Timer { id: openKick; interval: 16; onTriggered: if (netWin.isOpen) netWin.openAnim = 1.0 }

    // --- Палитра 100% непрозрачного Material 3 Expressive для chroma-stack ---
    function clamp01(v) { return Math.max(0.0, Math.min(1.0, v)) }
    function mixOpaque(c1, c2, t) {
        const k = clamp01(t)
        return Qt.rgba(
            clamp01(c1.r + (c2.r - c1.r) * k),
            clamp01(c1.g + (c2.g - c1.g) * k),
            clamp01(c1.b + (c2.b - c1.b) * k),
            1.0
        )
    }
    function scaleOpaque(c, f) {
        return Qt.rgba(clamp01(c.r * f), clamp01(c.g * f), clamp01(c.b * f), 1.0)
    }
    function shiftHue(c, deg) {
        const r = c.r, g = c.g, b = c.b
        const mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn
        let h = 0.0
        if (d > 1e-5) {
            if (mx === r) h = ((g - b) / d) % 6.0
            else if (mx === g) h = (b - r) / d + 2.0
            else h = (r - g) / d + 4.0
            h = (h * 60.0 + 360.0) % 360.0
        }
        let s = mx > 1e-5 ? (d / mx) : 0.0
        let v = mx
        h = (h + deg + 360.0) % 360.0
        s = clamp01(Math.max(0.42, s * 1.18))
        v = clamp01(Math.max(0.58, Math.min(0.96, v * 0.96)))
        const k = v * s
        const x = k * (1.0 - Math.abs(((h / 60.0) % 2.0) - 1.0))
        const m = v - k
        let rr = 0, gg = 0, bb = 0
        if (h < 60) { rr = k; gg = x }
        else if (h < 120) { rr = x; gg = k }
        else if (h < 180) { gg = k; bb = x }
        else if (h < 240) { gg = x; bb = k }
        else if (h < 300) { rr = x; bb = k }
        else { rr = k; bb = x }
        return Qt.rgba(clamp01(rr + m), clamp01(gg + m), clamp01(bb + m), 1.0)
    }

    readonly property color rawBase: Qt.rgba(AppState.themeBg.r, AppState.themeBg.g, AppState.themeBg.b, 1.0)
    readonly property color accA: Qt.rgba(AppState.accent.r, AppState.accent.g, AppState.accent.b, 1.0)
    readonly property color accB: shiftHue(accA, 38.0)
    readonly property color m3Deep: mixOpaque(scaleOpaque(rawBase, 0.66), accA, 0.11)
    readonly property color m3Base: mixOpaque(scaleOpaque(rawBase, 0.86), accA, 0.16)
    readonly property color m3Tonal: mixOpaque(rawBase, accA, 0.25)
    readonly property color m3TonalAlt: mixOpaque(rawBase, accB, 0.24)
    readonly property color m3Hover: mixOpaque(rawBase, accA, 0.36)
    readonly property color m3Input: mixOpaque(scaleOpaque(rawBase, 0.56), accA, 0.14)
    readonly property color m3OnAcc: ((0.299 * accA.r + 0.587 * accA.g + 0.114 * accA.b) > 0.54)
        ? Qt.rgba(0.06, 0.07, 0.11, 1.0) : Qt.rgba(0.98, 0.98, 1.00, 1.0)

    readonly property int cardW: isFlux ? 532 : 438
    readonly property int cardH: isFlux ? 456 : 508
    readonly property int cardRad: isCyber ? 10 : (isFlux ? 44 : (isChroma ? 24 : 14))
    readonly property int rowRad: isCyber ? 8 : (isFlux ? 29 : (isChroma ? 16 : 10))
    readonly property color cardFill: isCyber
        ? "#f5000000"
        : (isChroma ? m3Deep : (isFlux ? Qt.rgba(0.032, 0.038, 0.068, 0.92) : AppState.glassTint(0.84)))
    readonly property real cardBorderW: isCyber ? 2.0 : (isChroma ? 0.0 : (isFlux ? 2.0 : 1.2))
    readonly property color cardBorderCol: isCyber
        ? AppState.accent
        : (isFlux ? Qt.rgba(accA.r, accA.g, accA.b, 0.78) : "#44ffffff")

    property bool wifiEnabled: true
    property var wifiNetworks: []
    property bool btPowered: false
    property var btDevices: []

    property bool loading: false
    property bool busy: false
    property string statusText: ""
    property bool statusError: false

    property bool passOpen: false
    property string passSsid: ""
    property bool showPass: false
    property string pendingPass: ""
    property string pendingKind: ""

    readonly property string toolPath: Quickshell.env("HOME") + "/.config/hypr/scripts/net_tool.py"

    function tr(key, fallback, vars) {
        if (typeof AppState.tr === "function") return AppState.tr(key, fallback, vars)
        let s = fallback || key
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }

    onTabChanged: {
        passOpen = false
        statusText = ""
        statusError = false
        if (tab === "wifi") loadList("wifi_list")
        else if (tab === "bt") loadList("bt_list")
    }

    function closeAll() {
        passOpen = false
        passField.text = ""
        AppState.netModalTab = ""
    }

    function loadList(mode) {
        if (listProc.running) listProc.running = false
        loading = true
        listProc.reqMode = mode
        listProc.command = ["python3", toolPath, mode]
        listProc.running = true
    }

    function runAction(args, label, passStr) {
        if (busy) return
        busy = true
        statusError = false
        statusText = label
        pendingPass = passStr || ""
        pendingKind = args[0] || ""
        actionProc.command = ["python3", toolPath].concat(args)
        actionProc.running = true
    }

    function openWifiPass(ssid) {
        passSsid = ssid
        showPass = false
        passOpen = true
        passField.text = ""
        Qt.callLater(() => passField.forceActiveFocus())
    }

    function submitWifiPass() {
        const pw = passField.text
        if (!pw) return
        const ssid = passSsid
        passOpen = false
        passField.text = ""
        runAction(["wifi_connect", ssid, "--stdin-pass"], tr("net_connecting_to", "Подключение к {name}...", { name: ssid }), pw)
    }

    function wifiGlyph(sig) {
        if (sig >= 75) return "󰤨"
        if (sig >= 50) return "󰤥"
        if (sig >= 25) return "󰤢"
        return "󰤟"
    }

    function btGlyph(iconName) {
        if (!iconName) return "󰂯"
        if (iconName.indexOf("audio") !== -1 || iconName.indexOf("head") !== -1) return "󰋋"
        if (iconName.indexOf("keyboard") !== -1) return "󰌌"
        if (iconName.indexOf("mouse") !== -1) return "󰍽"
        if (iconName.indexOf("phone") !== -1) return "󰏲"
        if (iconName.indexOf("gaming") !== -1) return "󰊗"
        return "󰂯"
    }

    function toggleCurrentAdapter() {
        if (tab === "wifi") {
            runAction(["wifi_toggle", wifiEnabled ? "off" : "on"], tr("net_toggling_wifi", "Переключение Wi-Fi..."))
        } else {
            runAction(["bt_toggle", btPowered ? "off" : "on"], tr("net_toggling_bt", "Переключение Bluetooth..."))
        }
    }

    function scanCurrent() {
        if (tab === "wifi") loadList("wifi_scan")
        else loadList("bt_scan")
    }

    Process {
        id: listProc
        property string reqMode: ""
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (listProc.reqMode.startsWith("wifi")) {
                        netWin.wifiEnabled = !!msg.enabled
                        netWin.wifiNetworks = msg.networks || []
                    } else if (listProc.reqMode.startsWith("bt")) {
                        netWin.btPowered = !!msg.powered
                        netWin.btDevices = msg.devices || []
                    }
                } catch (e) {}
            }
        }
        onExited: netWin.loading = false
    }

    Process {
        id: actionProc
        stdinEnabled: true
        onStarted: {
            if (netWin.pendingPass.length > 0) {
                actionProc.write(netWin.pendingPass + "\n")
                netWin.pendingPass = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const msg = JSON.parse(line)
                    if (netWin.pendingKind === "wifi_toggle") {
                        netWin.wifiEnabled = !!msg.enabled
                        netWin.wifiNetworks = msg.networks || []
                        netWin.statusText = ""
                        return
                    }
                    if (netWin.pendingKind === "bt_toggle") {
                        netWin.btPowered = !!msg.powered
                        netWin.btDevices = msg.devices || []
                        netWin.statusText = ""
                        return
                    }
                    if (msg.ok) {
                        netWin.statusError = false
                        netWin.statusText = msg.msg_code
                            ? netWin.tr(msg.msg_code, msg.msg || netWin.tr("common_done", "Готово"), { name: msg.target || "" })
                            : (msg.msg || netWin.tr("common_done", "Готово"))
                    } else {
                        netWin.statusError = true
                        netWin.statusText = msg.err_code
                            ? netWin.tr(msg.err_code, msg.error || netWin.tr("common_error", "Ошибка"), { name: msg.target || "" })
                            : (msg.error || netWin.tr("common_error", "Ошибка"))
                        if (msg.need_password && netWin.pendingKind === "wifi_connect") {
                            const targetSsid = actionProc.command[3] || ""
                            if (targetSsid) netWin.openWifiPass(targetSsid)
                        }
                    }
                } catch (e) {}
            }
        }
        onExited: {
            netWin.busy = false
            netWin.pendingPass = ""
            if (netWin.tab === "wifi" && netWin.pendingKind !== "wifi_toggle") netWin.loadList("wifi_list")
            else if (netWin.tab === "bt" && netWin.pendingKind !== "bt_toggle") netWin.loadList("bt_list")
        }
    }

    component PillBtn: Rectangle {
        id: pb
        property string text: ""
        property bool active: false
        property bool danger: false
        signal clicked()
        implicitHeight: 32
        height: 32
        radius: (netWin.isFlux || netWin.isChroma) ? (height * 0.5) : 8
        color: {
            if (danger) {
                if (netWin.isChroma) return pMa.containsMouse ? "#e03e5c" : "#6b1f30"
                return pMa.containsMouse ? "#ccff4d6d" : "#44ff4d6d"
            }
            if (active) return netWin.isChroma ? netWin.accA : AppState.accent
            if (netWin.isChroma) return pMa.containsMouse ? netWin.m3Hover : netWin.m3Tonal
            if (netWin.isCyber) return pMa.containsMouse ? AppState.accentDim : "#0dffffff"
            if (netWin.isFlux) return pMa.containsMouse ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.24) : Qt.rgba(0.075, 0.088, 0.145, 0.86)
            return pMa.containsMouse ? AppState.accentDim : "#380b0d14"
        }
        gradient: (netWin.isChroma && active && !danger) ? pbGrad : null
        Gradient {
            id: pbGrad; orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: netWin.accA }
            GradientStop { position: 1.0; color: netWin.accB }
        }
        border.width: netWin.isChroma ? 0 : 1
        border.color: danger
            ? "#ff4d6d"
            : (active ? AppState.accent : (netWin.isFlux ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.36) : "#26ffffff"))
        Behavior on color { ColorAnimation { duration: 130 } }

        Text {
            anchors.centerIn: parent
            text: pb.text
            color: (pb.active && !pb.danger) ? (netWin.isChroma ? netWin.m3OnAcc : "#0f0f14") : "#ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12; font.bold: true
        }
        MouseArea {
            id: pMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pb.clicked()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: netWin.isCyber ? "#38000000" : (netWin.isFlux ? "#2604050c" : "#1806080f")
        focus: netWin.isOpen && !netWin.passOpen
        Keys.onEscapePressed: netWin.closeAll()

        MouseArea {
            anchors.fill: parent
            onClicked: netWin.closeAll()
        }

        // Мягкая тающая тень под непрозрачной карточкой chroma-stack
        Canvas {
            visible: netWin.isChroma
            readonly property int pad: 28
            x: card.x - pad
            y: card.y - pad
            width: card.width + pad * 2
            height: card.height + pad * 2
            antialiasing: true
            onVisibleChanged: if (visible && available) requestPaint()
            onAvailableChanged: if (available) requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset(); ctx.clearRect(0, 0, width, height)
                const P = pad, bw = card.width, bh = card.height, R = 24
                for (let i = 11; i >= 1; i--) {
                    const u = (i - 0.5) / 11.0
                    const s = u * 24.0
                    const a = 0.46 * Math.pow(1.0 - u, 2.0)
                    const rx = P - s, ry = P + 5 - s, rw = bw + s * 2, rh = bh + s * 2, rr = R + s * 0.5
                    ctx.beginPath()
                    ctx.moveTo(rx + rr, ry)
                    ctx.lineTo(rx + rw - rr, ry)
                    ctx.quadraticCurveTo(rx + rw, ry, rx + rw, ry + rr)
                    ctx.lineTo(rx + rw, ry + rh - rr)
                    ctx.quadraticCurveTo(rx + rw, ry + rh, rx + rw - rr, ry + rh)
                    ctx.lineTo(rx + rr, ry + rh)
                    ctx.quadraticCurveTo(rx, ry + rh, rx, ry + rh - rr)
                    ctx.lineTo(rx, ry + rr)
                    ctx.quadraticCurveTo(rx, ry, rx + rr, ry)
                    ctx.closePath()
                    ctx.fillStyle = "rgba(0,0,0," + a.toFixed(4) + ")"
                    ctx.fill()
                }
            }
        }

        Rectangle {
            visible: netWin.isFlux
            anchors.fill: card
            anchors.margins: -6
            radius: card.radius + 6
            scale: card.scale
            opacity: card.opacity
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.34)
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: netWin.cardW
            height: netWin.cardH
            radius: netWin.cardRad
            color: netWin.cardFill
            border.width: netWin.cardBorderW
            border.color: netWin.cardBorderCol
            clip: netWin.isFlux
            scale: netWin.isFlux ? (0.91 + 0.09 * netWin.openAnim) : 1.0
            opacity: netWin.isFlux ? Math.min(1.0, netWin.openAnim * 1.35) : 1.0

            // Орбитальное радиальное свечение, кольца циферблата и световые дуги для flux-dial
            Canvas {
                id: fluxBgCanvas
                visible: netWin.isFlux
                anchors.fill: parent
                antialiasing: true
                property color aCol: netWin.accA
                onAColChanged: if (visible && available) requestPaint()
                onVisibleChanged: if (visible && available) requestPaint()
                onAvailableChanged: if (available) requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset(); ctx.clearRect(0, 0, width, height)
                    const w = width, h = height, cx = w * 0.5
                    const r = Math.round(aCol.r * 255)
                    const g = Math.round(aCol.g * 255)
                    const b = Math.round(aCol.b * 255)

                    // 1. Радиальное свечение вокруг верхнего орбитального узла (в стиле ядра flux-dial)
                    const rg = ctx.createRadialGradient(cx, 54, 8, cx, 54, w * 0.58)
                    rg.addColorStop(0.0, "rgba(" + r + "," + g + "," + b + ",0.24)")
                    rg.addColorStop(0.45, "rgba(" + r + "," + g + "," + b + ",0.08)")
                    rg.addColorStop(1.0, "rgba(0,0,0,0.0)")
                    ctx.fillStyle = rg
                    ctx.fillRect(0, 0, w, h)

                    // 2. Тонкие орбитальные дуги-циферблаты на подложке
                    ctx.save()
                    ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.10)"
                    ctx.lineWidth = 1.0
                    ctx.beginPath(); ctx.arc(cx, 54, 108, 0, Math.PI * 2); ctx.stroke()
                    ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.06)"
                    ctx.beginPath(); ctx.arc(cx, 54, 184, 0, Math.PI * 2); ctx.stroke()
                    ctx.restore()

                    // 3. Светящаяся верхняя и нижняя кромка-дуга (фирменный акцент flux-dial)
                    const gTop = ctx.createLinearGradient(w * 0.16, 0, w * 0.84, 0)
                    gTop.addColorStop(0.0, "rgba(" + r + "," + g + "," + b + ",0.0)")
                    gTop.addColorStop(0.5, "rgba(" + r + "," + g + "," + b + ",0.92)")
                    gTop.addColorStop(1.0, "rgba(" + r + "," + g + "," + b + ",0.0)")
                    ctx.fillStyle = gTop
                    ctx.fillRect(w * 0.16, 0, w * 0.68, 2.5)
                    ctx.fillRect(w * 0.24, h - 2.5, w * 0.52, 2.5)
                }
            }

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: netWin.isFlux ? 20 : 15
                spacing: netWin.isFlux ? 12 : 10

                // ===== ОРБИТАЛЬНАЯ ШАПКА ТОЛЬКО ДЛЯ FLUX-DIAL =====
                RowLayout {
                    visible: netWin.isFlux
                    Layout.fillWidth: true
                    spacing: 10

                    // Круглая кнопка сканирования слева
                    PillBtn {
                        Layout.preferredWidth: 38; height: 38
                        text: "󰑓"
                        active: netWin.loading
                        onClicked: netWin.scanCurrent()
                    }

                    // Левая вкладка Wi-Fi
                    PillBtn {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; height: 36
                        text: "󰤨  Wi-Fi"
                        active: netWin.tab === "wifi"
                        onClicked: AppState.netModalTab = "wifi"
                    }

                    // Центральный орбитальный узел — круглый тумблер питания адаптера!
                    Rectangle {
                        id: fluxDialHub
                        readonly property bool isOn: netWin.tab === "wifi" ? netWin.wifiEnabled : netWin.btPowered
                        Layout.preferredWidth: 50; Layout.preferredHeight: 50; radius: 25
                        color: isOn
                            ? netWin.accA
                            : (fdMa.containsMouse ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.28) : "#38070912")
                        border.width: 2
                        border.color: isOn ? "#ffffff" : Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.45)
                        Behavior on color { ColorAnimation { duration: 150 } }

                        // Тонкое внешнее кольцо ореола при включённом адаптере
                        Rectangle {
                            visible: fluxDialHub.isOn
                            anchors.fill: parent; anchors.margins: -5; radius: 30
                            color: "transparent"
                            border.width: 1.5
                            border.color: Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.42)
                        }

                        Column {
                            anchors.centerIn: parent; spacing: 0
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: netWin.tab === "wifi" ? (fluxDialHub.isOn ? "󰤨" : "󰤮") : (fluxDialHub.isOn ? "󰂯" : "󰂲")
                                color: fluxDialHub.isOn ? "#0b0d14" : "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 16; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: fluxDialHub.isOn ? "ON" : "OFF"
                                color: fluxDialHub.isOn ? "#0b0d14" : AppState.dim
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true
                            }
                        }

                        MouseArea {
                            id: fdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: netWin.toggleCurrentAdapter()
                        }
                    }

                    // Правая вкладка Bluetooth
                    PillBtn {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; height: 36
                        text: "󰂯  Bluetooth"
                        active: netWin.tab === "bt"
                        onClicked: AppState.netModalTab = "bt"
                    }

                    // Круглая кнопка закрытия справа
                    PillBtn {
                        Layout.preferredWidth: 38; height: 38
                        text: "󰅖"
                        onClicked: netWin.closeAll()
                    }
                }

                // ===== СТАНДАРТНАЯ ШАПКА ДЛЯ CYBER-HUD / QUAD-FRAME / CHROMA-STACK =====
                Rectangle {
                    visible: !netWin.isFlux
                    Layout.fillWidth: true
                    Layout.preferredHeight: netWin.isChroma ? 42 : 34
                    radius: netWin.isChroma ? 21 : 0
                    color: netWin.isChroma ? netWin.m3Base : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: netWin.isChroma ? 4 : 0
                        spacing: 6

                        PillBtn {
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                            text: "󰤨  Wi-Fi"
                            active: netWin.tab === "wifi"
                            onClicked: AppState.netModalTab = "wifi"
                        }

                        PillBtn {
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                            text: "󰂯  Bluetooth"
                            active: netWin.tab === "bt"
                            onClicked: AppState.netModalTab = "bt"
                        }

                        PillBtn {
                            Layout.preferredWidth: netWin.isChroma ? 34 : 32
                            Layout.fillHeight: true
                            text: "󰅖"
                            onClicked: netWin.closeAll()
                        }
                    }
                }

                RowLayout {
                    visible: !netWin.isFlux
                    Layout.fillWidth: true
                    spacing: 6

                    PillBtn {
                        Layout.fillWidth: true
                        text: netWin.tab === "wifi"
                            ? ((netWin.wifiEnabled ? "󰤨 " : "󰤮 ") + netWin.tr(netWin.wifiEnabled ? "net_adapter_on" : "net_adapter_off", netWin.wifiEnabled ? netWin.tr("net_adapter_on", "Адаптер: ВКЛ") : netWin.tr("net_adapter_off", "Адаптер: ВЫКЛ")))
                            : ((netWin.btPowered ? "󰂯 " : "󰂲 ") + netWin.tr(netWin.btPowered ? "net_adapter_on" : "net_adapter_off", netWin.btPowered ? netWin.tr("net_adapter_on", "Адаптер: ВКЛ") : netWin.tr("net_adapter_off", "Адаптер: ВЫКЛ")))
                        active: netWin.tab === "wifi" ? netWin.wifiEnabled : netWin.btPowered
                        onClicked: netWin.toggleCurrentAdapter()
                    }

                    PillBtn {
                        Layout.preferredWidth: 136
                        text: "󰑓 " + (netWin.loading ? netWin.tr("net_scanning", "Поиск...") : netWin.tr("net_scan", "Сканировать"))
                        onClicked: netWin.scanCurrent()
                    }
                }

                Rectangle {
                    visible: netWin.statusText.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: netWin.isFlux ? 16 : netWin.rowRad
                    color: netWin.statusError
                        ? (netWin.isChroma ? "#681d2b" : "#55ff4d6d")
                        : (netWin.isChroma ? netWin.m3Base : "#440a0c12")
                    border.width: netWin.isChroma ? 0 : 1
                    border.color: netWin.statusError ? "#ff4d6d" : AppState.accentDim

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 14; anchors.rightMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: netWin.isFlux ? Text.AlignHCenter : Text.AlignLeft
                        elide: Text.ElideRight
                        text: (netWin.busy ? "󰑓 " : (netWin.statusError ? "󰀦 " : "󰄬 ")) + netWin.statusText
                        color: netWin.statusError ? "#ffd6de" : "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11; font.bold: true
                    }
                }

                // Разделитель: в flux-dial — градиентная нить с затуханием к краям
                Rectangle {
                    visible: !netWin.isChroma
                    Layout.fillWidth: true
                    height: 1
                    color: netWin.isFlux ? "transparent" : (netWin.isCyber ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.35) : "#24ffffff")
                    gradient: netWin.isFlux ? fluxDivGrad : null
                    Gradient {
                        id: fluxDivGrad; orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.5; color: Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.50) }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }

                // ===== WI-FI =====
                Item {
                    visible: netWin.tab === "wifi"
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Text {
                        visible: !netWin.wifiEnabled || (!netWin.loading && netWin.wifiNetworks.length === 0)
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: !netWin.wifiEnabled ? netWin.tr("net_wifi_off", "Wi-Fi выключен") : netWin.tr("net_wifi_empty", "Сети не найдены")
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                    }

                    ListView {
                        visible: netWin.wifiEnabled && netWin.wifiNetworks.length > 0
                        anchors.fill: parent
                        clip: true
                        spacing: netWin.isFlux ? 9 : 7
                        model: netWin.wifiNetworks
                        delegate: Rectangle {
                            id: wItem
                            required property var modelData
                            width: ListView.view.width
                            height: netWin.isFlux ? 58 : 56
                            radius: netWin.rowRad
                            color: {
                                if (netWin.isChroma) {
                                    return modelData.connected ? netWin.m3TonalAlt : (wMa.containsMouse ? netWin.m3Hover : netWin.m3Tonal)
                                }
                                if (netWin.isFlux) {
                                    return modelData.connected
                                        ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.20)
                                        : (wMa.containsMouse ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.18) : Qt.rgba(0.072, 0.084, 0.140, 0.86))
                                }
                                if (netWin.isCyber) {
                                    return modelData.connected ? AppState.accentDim : (wMa.containsMouse ? "#18ffffff" : "#0bffffff")
                                }
                                return modelData.connected ? AppState.accentDim : (wMa.containsMouse ? "#4c121624" : "#380a0c12")
                            }
                            border.width: netWin.isChroma ? 0 : (netWin.isFlux && modelData.connected ? 1.5 : 1)
                            border.color: modelData.connected
                                ? AppState.accent
                                : (netWin.isFlux ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.24) : "#24ffffff")

                            MouseArea {
                                id: wMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (wItem.modelData.connected) return
                                    if (wItem.modelData.saved || !wItem.modelData.secured) {
                                        netWin.runAction(["wifi_connect", wItem.modelData.ssid], netWin.tr("net_connecting_to", "Подключение к {name}...", { name: wItem.modelData.ssid }))
                                    } else {
                                        netWin.openWifiPass(wItem.modelData.ssid)
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: netWin.isFlux ? 11 : 12
                                anchors.rightMargin: netWin.isFlux ? 12 : 10
                                spacing: 11

                                // В flux-dial иконка живёт в круглом светящемся медальоне
                                Rectangle {
                                    visible: netWin.isFlux
                                    Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                                    color: wItem.modelData.connected ? netWin.accA : Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.16)
                                    Text {
                                        anchors.centerIn: parent
                                        text: netWin.wifiGlyph(wItem.modelData.signal)
                                        color: wItem.modelData.connected ? "#0b0d14" : netWin.accA
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 17; font.bold: true
                                    }
                                }

                                Text {
                                    visible: !netWin.isFlux
                                    text: netWin.wifiGlyph(wItem.modelData.signal)
                                    color: wItem.modelData.connected ? AppState.accent : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5
                                        Text {
                                            Layout.fillWidth: true
                                            text: wItem.modelData.ssid
                                            elide: Text.ElideRight
                                            color: "#ffffff"
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Text {
                                            visible: wItem.modelData.secured
                                            text: "󰌾"
                                            color: AppState.dim
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: (wItem.modelData.connected
                                                ? netWin.tr("net_connected", "Подключено")
                                                : (wItem.modelData.saved
                                                    ? netWin.tr("net_saved", "Сохранено")
                                                    : (wItem.modelData.secured ? wItem.modelData.security : netWin.tr("net_open", "Открытая"))))
                                            + (wItem.modelData.band ? (" · " + wItem.modelData.band) : "")
                                            + " · " + wItem.modelData.signal + "%"
                                        elide: Text.ElideRight
                                        color: wItem.modelData.connected ? AppState.accent : AppState.dim
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                    }
                                }

                                PillBtn {
                                    visible: wItem.modelData.connected
                                    Layout.preferredWidth: 66
                                    height: netWin.isFlux ? 30 : 28
                                    text: netWin.tr("net_disconnect_short", "Откл")
                                    onClicked: netWin.runAction(["wifi_disconnect", wItem.modelData.ssid], netWin.tr("net_disconnecting", "Отключение..."))
                                }

                                PillBtn {
                                    visible: wItem.modelData.saved
                                    Layout.preferredWidth: netWin.isFlux ? 30 : 28
                                    height: netWin.isFlux ? 30 : 28
                                    danger: true
                                    text: "󰆴"
                                    onClicked: netWin.runAction(["wifi_forget", wItem.modelData.ssid], netWin.tr("net_forgetting_wifi", "Удаление сети..."))
                                }
                            }
                        }
                    }
                }

                // ===== BLUETOOTH =====
                Item {
                    visible: netWin.tab === "bt"
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Text {
                        visible: !netWin.btPowered || (!netWin.loading && netWin.btDevices.length === 0)
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: !netWin.btPowered
                            ? netWin.tr("net_bt_off", "Bluetooth выключен")
                            : netWin.tr("net_bt_empty", "Устройства не найдены\nНажми «Сканировать»")
                        color: AppState.dim
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                    }

                    ListView {
                        visible: netWin.btPowered && netWin.btDevices.length > 0
                        anchors.fill: parent
                        clip: true
                        spacing: netWin.isFlux ? 9 : 7
                        model: netWin.btDevices
                        delegate: Rectangle {
                            id: bItem
                            required property var modelData
                            width: ListView.view.width
                            height: netWin.isFlux ? 58 : 56
                            radius: netWin.rowRad
                            color: {
                                if (netWin.isChroma) {
                                    return modelData.connected ? netWin.m3TonalAlt : (bMa.containsMouse ? netWin.m3Hover : netWin.m3Tonal)
                                }
                                if (netWin.isFlux) {
                                    return modelData.connected
                                        ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.20)
                                        : (bMa.containsMouse ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.18) : Qt.rgba(0.072, 0.084, 0.140, 0.86))
                                }
                                if (netWin.isCyber) {
                                    return modelData.connected ? AppState.accentDim : (bMa.containsMouse ? "#18ffffff" : "#0bffffff")
                                }
                                return modelData.connected ? AppState.accentDim : (bMa.containsMouse ? "#4c121624" : "#380a0c12")
                            }
                            border.width: netWin.isChroma ? 0 : (netWin.isFlux && modelData.connected ? 1.5 : 1)
                            border.color: modelData.connected
                                ? AppState.accent
                                : (netWin.isFlux ? Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.24) : "#24ffffff")

                            MouseArea {
                                id: bMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (bItem.modelData.connected) {
                                        netWin.runAction(["bt_disconnect", bItem.modelData.mac], netWin.tr("net_disconnecting_from", "Отключение {name}...", { name: bItem.modelData.name }))
                                    } else {
                                        netWin.runAction(["bt_connect", bItem.modelData.mac], netWin.tr("net_connecting_to", "Подключение к {name}...", { name: bItem.modelData.name }))
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: netWin.isFlux ? 11 : 12
                                anchors.rightMargin: netWin.isFlux ? 12 : 10
                                spacing: 11

                                Rectangle {
                                    visible: netWin.isFlux
                                    Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                                    color: bItem.modelData.connected ? netWin.accA : Qt.rgba(netWin.accA.r, netWin.accA.g, netWin.accA.b, 0.16)
                                    Text {
                                        anchors.centerIn: parent
                                        text: netWin.btGlyph(bItem.modelData.icon)
                                        color: bItem.modelData.connected ? "#0b0d14" : netWin.accA
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 17; font.bold: true
                                    }
                                }

                                Text {
                                    visible: !netWin.isFlux
                                    text: netWin.btGlyph(bItem.modelData.icon)
                                    color: bItem.modelData.connected ? AppState.accent : "#ffffff"
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: bItem.modelData.name
                                        elide: Text.ElideRight
                                        color: "#ffffff"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 13; font.bold: true
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: (bItem.modelData.connected
                                                ? netWin.tr("net_connected", "Подключено")
                                                : (bItem.modelData.paired
                                                    ? netWin.tr("net_paired", "Сопряжено")
                                                    : netWin.tr("net_new_device", "Новое устройство")))
                                            + (bItem.modelData.battery >= 0 ? (" · 🔋" + bItem.modelData.battery + "%") : "")
                                        elide: Text.ElideRight
                                        color: bItem.modelData.connected ? AppState.accent : AppState.dim
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                    }
                                }

                                PillBtn {
                                    Layout.preferredWidth: 74
                                    height: netWin.isFlux ? 30 : 28
                                    active: !bItem.modelData.connected
                                    text: bItem.modelData.connected
                                        ? netWin.tr("net_disconnect_short", "Откл")
                                        : (bItem.modelData.paired ? netWin.tr("net_connect_short", "Подкл") : netWin.tr("net_pair_short", "Пара"))
                                    onClicked: {
                                        if (bItem.modelData.connected) {
                                            netWin.runAction(["bt_disconnect", bItem.modelData.mac], netWin.tr("net_disconnecting", "Отключение..."))
                                        } else {
                                            netWin.runAction(["bt_connect", bItem.modelData.mac], netWin.tr("net_connecting_to", "Подключение к {name}...", { name: bItem.modelData.name }))
                                        }
                                    }
                                }

                                PillBtn {
                                    visible: bItem.modelData.paired
                                    Layout.preferredWidth: netWin.isFlux ? 30 : 28
                                    height: netWin.isFlux ? 30 : 28
                                    danger: true
                                    text: "󰆴"
                                    onClicked: netWin.runAction(["bt_remove", bItem.modelData.mac], netWin.tr("net_removing_bt", "Удаление устройства..."))
                                }
                            }
                        }
                    }
                }
            }

            // Модалка пароля Wi-Fi
            Rectangle {
                visible: netWin.passOpen
                anchors.fill: parent
                radius: netWin.cardRad
                color: netWin.isChroma ? Qt.rgba(netWin.m3Deep.r, netWin.m3Deep.g, netWin.m3Deep.b, 0.94) : "#d908090e"
                z: 20

                MouseArea { anchors.fill: parent; onClicked: netWin.passOpen = false }

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width - 44
                    height: pCol.implicitHeight + 28
                    radius: netWin.isFlux ? 28 : (netWin.rowRad + 2)
                    color: netWin.isCyber ? AppState.bg : (netWin.isChroma ? netWin.m3Base : (netWin.isFlux ? "#ee090b14" : AppState.glassTint(0.94)))
                    border.width: netWin.isChroma ? 0 : 1.5
                    border.color: AppState.accent

                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: pCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: "󰌾  " + netWin.tr("net_pass_for", "Пароль для {name}", { name: netWin.passSsid })
                            elide: Text.ElideRight
                            color: AppState.accent
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TextField {
                                id: passField
                                Layout.fillWidth: true
                                Layout.preferredHeight: 36
                                echoMode: netWin.showPass ? TextInput.Normal : TextInput.Password
                                placeholderText: netWin.tr("net_pass_placeholder", "Ключ сети...")
                                placeholderTextColor: AppState.dim
                                color: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                leftPadding: 14; rightPadding: 14
                                background: Rectangle {
                                    radius: (netWin.isFlux || netWin.isChroma) ? 18 : 8
                                    color: netWin.isChroma ? netWin.m3Input : "#440a0c12"
                                    border.width: netWin.isChroma ? 0 : 1
                                    border.color: passField.activeFocus ? AppState.accent : "#30ffffff"
                                }
                                Keys.onEscapePressed: netWin.passOpen = false
                                onAccepted: netWin.submitWifiPass()
                            }

                            PillBtn {
                                Layout.preferredWidth: 36
                                height: 36
                                text: netWin.showPass ? "󰈉" : "󰈈"
                                onClicked: netWin.showPass = !netWin.showPass
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            PillBtn {
                                Layout.fillWidth: true
                                height: 34
                                text: netWin.tr("common_cancel_esc", "Отмена [Esc]")
                                onClicked: netWin.passOpen = false
                            }
                            PillBtn {
                                Layout.fillWidth: true
                                height: 34
                                active: true
                                text: netWin.tr("net_connect", "Подключить")
                                onClicked: netWin.submitWifiPass()
                            }
                        }
                    }
                }
            }
        }
    }
}
