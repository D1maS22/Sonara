import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

PanelWindow {
    id: win

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sonara-settings"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    color: "transparent"

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string scriptsDir: homeDir + "/.config/hypr/scripts"
    readonly property string settingsTool: scriptsDir + "/settings_tool.py"
    readonly property string workshopTool: scriptsDir + "/workshop_tool.py"
    readonly property string netTool: scriptsDir + "/net_tool.py"

    // =========================================================================
    // ПАЛИТРА И АДАПТИВНАЯ ТЕМА ПОД АКТИВНЫЙ ПРОФИЛЬ
    // =========================================================================
    property color themeBg: "#e0121318"
    property color accent: "#b3c5ff"
    property color accentDim: "#40b3c5ff"
    property color dim: "#c5c6d0"

    property string activeProfile: "quad-frame"
    readonly property bool isCyber: activeProfile === "cyber-hud"
    readonly property bool isFlux: activeProfile === "flux-dial"
    readonly property bool isMaterial: activeProfile === "chroma-stack"
    readonly property bool isGlass: !isCyber && !isFlux && !isMaterial

    readonly property int winRadius: isCyber ? 12 : (isFlux ? 36 : (isMaterial ? 26 : 16))
    readonly property int cardRadius: isCyber ? 10 : (isFlux ? 22 : (isMaterial ? 18 : 12))
    readonly property int ctrlRadius: isCyber ? 8 : (isFlux ? 16 : (isMaterial ? 14 : 8))
    readonly property int pillRadius: isCyber ? 8 : (isGlass ? 8 : 999)
    readonly property real winBorderW: isCyber ? 2.0 : (isFlux ? 2.0 : (isMaterial ? 0.0 : 1.2))

    function mixGlass(alpha, extraLight) {
        const l = extraLight !== undefined ? extraLight : 0.10
        const r = Math.min(1.0, themeBg.r * 0.68 + accent.r * 0.20 + l)
        const g = Math.min(1.0, themeBg.g * 0.68 + accent.g * 0.20 + l)
        const b = Math.min(1.0, themeBg.b * 0.68 + accent.b * 0.20 + l)
        return Qt.rgba(r, g, b, alpha)
    }

    function mixOpaque(scaleBase, accMix) {
        const r = Math.min(1.0, Math.max(0.0, themeBg.r * scaleBase * (1.0 - accMix) + accent.r * accMix))
        const g = Math.min(1.0, Math.max(0.0, themeBg.g * scaleBase * (1.0 - accMix) + accent.g * accMix))
        const b = Math.min(1.0, Math.max(0.0, themeBg.b * scaleBase * (1.0 - accMix) + accent.b * accMix))
        return Qt.rgba(r, g, b, 1.0)
    }

    readonly property color winBgColor: isCyber
        ? "#f5000000"
        : (isFlux ? Qt.rgba(0.032, 0.038, 0.068, 0.92) : (isMaterial ? mixOpaque(0.66, 0.11) : mixGlass(0.84, 0.12)))
    readonly property color sidebarBgColor: isCyber
        ? "#0affffff"
        : (isFlux ? Qt.rgba(0.020, 0.024, 0.046, 0.92) : (isMaterial ? mixOpaque(0.84, 0.16) : "#28080a12"))
    readonly property color cardBgColor: isCyber
        ? "#0affffff"
        : (isFlux ? Qt.rgba(0.072, 0.084, 0.140, 0.86) : (isMaterial ? mixOpaque(0.96, 0.24) : "#300a0c12"))
    readonly property color cardFillColor: isMaterial
        ? mixOpaque(0.96, 0.24)
        : cardBgColor
    readonly property color cardBorderColor: isCyber
        ? "#22ffffff"
        : (isFlux ? Qt.rgba(accent.r, accent.g, accent.b, 0.28) : (isMaterial ? "transparent" : "#24ffffff"))
    readonly property color winBorderColor: isCyber
        ? accent
        : (isFlux ? Qt.rgba(accent.r, accent.g, accent.b, 0.80) : (isMaterial ? "transparent" : "#44ffffff"))
    readonly property color textMain: "#f5f5fa"
    readonly property color textOnAccent: "#0d0f16"

    Behavior on accent { ColorAnimation { duration: 220 } }
    Behavior on accentDim { ColorAnimation { duration: 220 } }
    Behavior on themeBg { ColorAnimation { duration: 220 } }

    // =========================================================================
    // ЛОКАЛИЗАЦИЯ И СОСТОЯНИЕ НАВИГАЦИИ
    // =========================================================================
    property string langCode: "ru"
    property var i18n: ({})
    property int i18nRev: 0

    function tr(key, fallback, vars) {
        void win.i18nRev
        let s = (win.i18n && win.i18n[key] !== undefined && win.i18n[key] !== "")
            ? win.i18n[key]
            : (fallback !== undefined ? fallback : key)
        if (vars) {
            for (const k in vars) s = s.replace("{" + k + "}", vars[k])
        }
        return s
    }

    function initTabFromEnv() {
        const t = String(Quickshell.env("SONARA_SETTINGS_TAB") || "visual").trim().toLowerCase()
        if (t === "canvas") { activeTab = "visual"; visualSubTab = "canvas"; return }
        if (t === "img" || t === "wallpapers") { activeTab = "visual"; visualSubTab = "img"; return }
        if (t === "vid" || t === "video") { activeTab = "visual"; visualSubTab = "vid"; return }
        if (t === "themes" || t === "profiles") { activeTab = "visual"; visualSubTab = "profiles"; return }
        if (t === "color" || t === "colors" || t === "palette") { activeTab = "visual"; visualSubTab = "color"; return }
        if (t === "workshop") { activeTab = "workshop"; workshopSubTab = "canvases"; return }
        if (t === "wifi" || t === "network") { activeTab = "network"; netSubTab = "wifi"; return }
        if (t === "bt" || t === "bluetooth") { activeTab = "network"; netSubTab = "bt"; return }
        if (t === "devices" || t === "audio" || t === "power") { activeTab = "devices"; return }
        if (t === "ai" || t === "nitra") { activeTab = "ai"; return }
        if (t === "system") { activeTab = "system"; return }
        activeTab = "visual"
    }

    property string activeTab: "visual"
    property string visualSubTab: "img"       // img | vid | canvas | profiles
    property string workshopSubTab: "canvases" // canvases | profiles
    property string netSubTab: "wifi"          // wifi | bt
    property string aiSubTab: "online"         // online | offline | privacy

    property string statusText: ""
    property bool statusError: false
    property bool actionBusy: false

    function showStatus(text, isErr) {
        statusError = !!isErr
        statusText = text || ""
        statusClearTimer.restart()
    }

    function sh(cmd) {
        Quickshell.execDetached(["bash", "-c", cmd])
    }

    // Общие данные Sonara
    property var sonaraState: ({ activeProfile: "quad-frame", wsMode: "grid", frameAmbi: true, cornerGlueEnabled: true, barPos: "bottom", drawerSide: "right" })
    property var profilesList: []
    property bool bridgedRunning: true
    property string imgWallDir: homeDir + "/Pictures/Wallpapers"
    property string vidWallDir: homeDir + "/Videos/WP_Videos"
    property string currentWpKind: ""
    property string currentWpPath: ""
    property bool wpMuted: false
    property bool wpPaused: false
    property bool wpAuto: false

    // Цветовая схема (свой matugen)
    property var colorScheme: ({ source: "wallpaper", hex: "#d0bcfe", preset: "", scheme: "scheme-fidelity", mode: "dark" })
    property var colorPresets: []
    property bool colorBusy: false
    property string customHexDraft: "#d0bcfe"
    property string pendingColorPayload: ""
    property real hexNx: 0.0
    property real hexNy: 0.0
    readonly property var quickSwatches: ["#d0bcfe", "#7aa2f7", "#2ee6a6", "#ff2a85", "#ff6b4a", "#fabd2f", "#38bdf8", "#f472b6", "#a3e635", "#9ca3af"]

    function rgb255ToHex(r, g, b) {
        function hx(v) {
            const n = Math.max(0, Math.min(255, Math.round(v)))
            return (n < 16 ? "0" : "") + n.toString(16)
        }
        return "#" + hx(r) + hx(g) + hx(b)
    }

    function hexPointToRgb(nx, ny) {
        const s = ny / 0.8660254037844386
        let r0 = nx + 0.5 * s
        let g0 = s
        let b0 = 0.0
        let mx = Math.max(r0, g0, b0)
        let mn = Math.min(r0, g0, b0)
        const span = mx - mn
        let cx = nx, cy = ny
        if (span > 1.0) {
            const inv = 1.0 / span
            cx *= inv; cy *= inv
            r0 *= inv; g0 *= inv; b0 *= inv
            mx *= inv
        }
        const r = Math.round((1.0 - (mx - r0)) * 255)
        const g = Math.round((1.0 - (mx - g0)) * 255)
        const b = Math.round((1.0 - (mx - b0)) * 255)
        return { r: r, g: g, b: b, nx: cx, ny: cy, span: span, hex: rgb255ToHex(r, g, b) }
    }

    function parseDraftRgb() {
        const s = String(customHexDraft || "").trim()
        if (!/^#[0-9a-fA-F]{6}$/.test(s)) return { r: 255, g: 255, b: 255 }
        return {
            r: parseInt(s.slice(1, 3), 16),
            g: parseInt(s.slice(3, 5), 16),
            b: parseInt(s.slice(5, 7), 16)
        }
    }

    function syncPickerFromHex(hexStr) {
        const s = String(hexStr || "").trim()
        if (!/^#[0-9a-fA-F]{6}$/.test(s)) return
        const r = parseInt(s.slice(1, 3), 16) / 255.0
        const g = parseInt(s.slice(3, 5), 16) / 255.0
        const b = parseInt(s.slice(5, 7), 16) / 255.0
        const mx = Math.max(r, g, b)
        if (mx < 0.004) { hexNx = 0.0; hexNy = 0.0; return }
        const rn = r / mx, gn = g / mx, bn = b / mx
        hexNx = rn - 0.5 * (gn + bn)
        hexNy = 0.8660254037844386 * (gn - bn)
    }

    function updateFromHexPoint(nx, ny) {
        const res = hexPointToRgb(nx, ny)
        hexNx = res.nx
        hexNy = res.ny
        customHexDraft = res.hex
    }

    function applyColorScheme(patch) {
        if (colorBusy) return
        const p = patch || {}
        const src = p.source || colorScheme.source || "custom"
        const defScheme = (src === "custom") ? "scheme-fidelity" : (colorScheme.scheme || "scheme-fidelity")
        const payload = Object.assign({
            source: src,
            hex: customHexDraft || colorScheme.hex || "#d0bcfe",
            preset: colorScheme.preset || "",
            scheme: defScheme,
            mode: "dark"
        }, p)
        colorBusy = true
        pendingColorPayload = JSON.stringify(payload)
        if (colorApplyProc.running) colorApplyProc.running = false
        colorApplyProc.running = true
    }

    Process {
        id: colorApplyProc
        command: ["python3", win.settingsTool, "color-apply"]
        stdinEnabled: true
        onStarted: {
            if (win.pendingColorPayload.length > 0) {
                colorApplyProc.write(win.pendingColorPayload + "\n")
                win.pendingColorPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.colors) {
                        win.themeBg = d.colors.bg
                        win.accent = d.colors.accent
                        win.accentDim = d.colors.accentDim
                        win.dim = d.colors.dim
                    }
                    if (d.colorScheme) {
                        win.colorScheme = d.colorScheme
                        if (d.colorScheme.hex) {
                            win.customHexDraft = d.colorScheme.hex
                            win.syncPickerFromHex(d.colorScheme.hex)
                        }
                    }
                    if (d.ok) win.showStatus(win.tr("color_applied", "Цветовая схема применена"), false)
                    else win.showStatus(d.error || win.tr("color_err", "Ошибка применения цветов"), true)
                } catch (e) {}
            }
        }
        onExited: win.colorBusy = false
    }

    // Фото / Видео обои
    property var imgWallpapers: []
    property var vidWallpapers: []
    property bool importModalOpen: false
    property string importModalKind: "img"

    // Канвасы и Мастерская
    property var localCanvases: []
    property string activeCanvas: ""
    property string selectedId: ""
    property var canvasCfg: ({})
    property string pendingCid: ""
    property string pendingKey: ""
    property var pendingVal: null

    property var catalogItems: []
    property bool catalogLoading: false
    property bool catalogOffline: false
    property string catalogIndexUrl: ""
    property string searchQuery: ""
    property string selectedTag: ""

    readonly property var selectedScene: {
        for (let i = 0; i < localCanvases.length; i++) {
            if (localCanvases[i].id === selectedId) return localCanvases[i]
        }
        return localCanvases.length > 0 ? localCanvases[0] : null
    }

    readonly property var allCatalogTags: {
        const seen = {}
        const out = []
        for (let i = 0; i < catalogItems.length; i++) {
            const tags = catalogItems[i].tags || []
            for (let j = 0; j < tags.length; j++) {
                const tg = tags[j]
                if (tg && !seen[tg]) { seen[tg] = true; out.push(tg) }
            }
        }
        return out
    }

    readonly property var filteredCatalog: {
        const q = searchQuery.trim().toLowerCase()
        const tg = selectedTag
        const out = []
        for (let i = 0; i < catalogItems.length; i++) {
            const it = catalogItems[i]
            if (tg && (!it.tags || it.tags.indexOf(tg) === -1)) continue
            if (q) {
                const hay = ((it.name || "") + " " + (it.description || "") + " " + (it.author || "") + " " + ((it.tags || []).join(" "))).toLowerCase()
                if (hay.indexOf(q) === -1) continue
            }
            out.push(it)
        }
        return out
    }

    // Сеть / Bluetooth
    property bool wifiEnabled: true
    property var wifiNetworks: []
    property bool btPowered: false
    property var btDevices: []
    property bool netLoading: false
    property bool netBusy: false
    property bool wifiPassOpen: false
    property string wifiPassSsid: ""
    property bool showWifiPass: false
    property string pendingNetPass: ""
    property string pendingNetKind: ""

    // Устройства и звук
    property int volPct: 50
    property bool volMuted: false
    property int micPct: 50
    property bool micMuted: false
    property var audioSinks: []
    property var audioSources: []
    property bool hasBacklight: false
    property int briPct: 100
    property bool hasBattery: false
    property string meterMode: "battery"
    property int batPct: 100
    property string batStatus: "AC"
    property string powerProfile: "balanced"
    property var inputCfg: ({ kbLayout: "us,ua,ru", kbOptions: "grp:alt_shift_toggle", sensitivity: 0.0, naturalScroll: true, followMouse: 1 })
    property string pendingInputPayload: ""

    property var memStats: ({ local: { facts: 0, messages: 0, events: 0, game: 0 }, shared: { facts: 0, messages: 0, events: 0, game: 0 } })
    property real memSizeKb: 0
    property bool memLoading: false
    property string memConfirmKey: ""
    property string memClearScope: ""

    property var workshopProfiles: []
    property int profThumbRev: 0
    property bool profBusy: false
    property string profConfirmDel: ""

    Timer { id: memConfirmTimer; interval: 3200; onTriggered: win.memConfirmKey = "" }
    Timer { id: profDelTimer; interval: 3200; onTriggered: win.profConfirmDel = "" }

    function saveInputCfg(patch) {
        const next = Object.assign({}, win.inputCfg || {}, patch || {})
        win.inputCfg = next
        win.pendingInputPayload = JSON.stringify(patch || {})
        if (inputSetProc.running) inputSetProc.running = false
        inputSetProc.running = true
    }

    function reloadMemoryStats() {
        win.memLoading = true
        if (memStatsProc.running) memStatsProc.running = false
        memStatsProc.running = true
    }

    function requestMemoryClear(scope, target) {
        const key = scope + ":" + target
        if (win.memConfirmKey !== key) {
            win.memConfirmKey = key
            memConfirmTimer.restart()
            win.showStatus(win.tr("mem_confirm_again", "Нажми ещё раз для подтверждения очистки ({scope} / {target})", { scope: scope, target: target }), false)
            return
        }
        win.memConfirmKey = ""
        memConfirmTimer.stop()
        memClearProc.command = ["python3", win.settingsTool, "memory-clear", scope, target]
        memClearProc.running = true
    }

    function reloadWorkshopProfiles() {
        if (profListProc.running) profListProc.running = false
        profListProc.running = true
    }

    function captureActiveProfileThumb() {
        if (win.profBusy) return
        win.profBusy = true
        win.visible = false
        profCapProc.command = ["python3", win.settingsTool, "profile-capture", win.activeProfile]
        profCapProc.running = true
    }

    function requestRemoveProfile(name) {
        if (win.profConfirmDel !== name) {
            win.profConfirmDel = name
            profDelTimer.restart()
            win.showStatus(win.tr("prof_confirm_delete", "Нажми ещё раз для удаления профиля {name}", { name: name }), false)
            return
        }
        win.profConfirmDel = ""
        profDelTimer.stop()
        profActProc.command = ["python3", win.settingsTool, "profile-remove", name]
        profActProc.running = true
    }

    Process {
        id: inputSetProc
        command: ["python3", win.settingsTool, "input-set"]
        stdinEnabled: true
        onStarted: {
            if (win.pendingInputPayload.length > 0) {
                inputSetProc.write(win.pendingInputPayload + "\n")
                win.pendingInputPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.input) win.inputCfg = d.input
                    if (d.ok) win.showStatus(win.tr("input_applied", win.tr("input_applied", "Input settings applied")), false)
                    else win.showStatus(d.error || win.tr("input_apply_err", win.tr("input_apply_err", "Failed to apply input settings")), true)
                } catch (e) {}
            }
        }
    }

    Process {
        id: memStatsProc
        command: ["python3", win.settingsTool, "memory-stats"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.stats) win.memStats = d.stats
                    if (d.sizeKb !== undefined) win.memSizeKb = Number(d.sizeKb) || 0
                } catch (e) {}
            }
        }
        onExited: win.memLoading = false
    }

    Process {
        id: memClearProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) {
                        win.showStatus(win.tr("mem_cleared", "Память очищена ({scope} / {target})", { scope: d.scope, target: d.target }), false)
                        win.reloadMemoryStats()
                    } else {
                        win.showStatus(d.error || win.tr("mem_clear_err", win.tr("mem_clear_err", "Failed to clear memory")), true)
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: profListProc
        command: ["python3", win.settingsTool, "profiles-list"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.activeProfile) win.activeProfile = d.activeProfile
                    if (d.hasBattery !== undefined) win.hasBattery = !!d.hasBattery
                    if (d.state && d.state.meterMode) win.meterMode = d.state.meterMode
                    if (d.items) win.workshopProfiles = d.items
                } catch (e) {}
            }
        }
    }

    Process {
        id: profCapProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) {
                        win.profThumbRev++
                        win.showStatus(win.tr("prof_preview_saved", "Превью сохранено: {name}", { name: d.name }), false)
                    } else {
                        win.showStatus(d.error || win.tr("prof_preview_err", win.tr("prof_preview_err", "Failed to capture preview")), true)
                    }
                } catch (e) {}
            }
        }
        onExited: {
            win.profBusy = false
            win.visible = true
            win.reloadWorkshopProfiles()
        }
    }

    Process {
        id: profActProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.cancelled) return
                    if (d.ok) {
                        win.profThumbRev++
                        win.showStatus(win.tr("done_named", "Готово: {name}", { name: d.name || win.tr("prof_updated", "профили обновлены") }), false)
                        win.reloadWorkshopProfiles()
                    } else {
                        win.showStatus(d.error || win.tr("prof_op_err", win.tr("prof_op_err", "Profile operation failed")), true)
                    }
                } catch (e) {}
            }
        }
    }
    property bool powerAdaptiveHz: true
    property bool powerVrr: true
    property bool powerEcoEffects: true
    property bool powerEcoPauseMedia: true

    Timer {
        id: pwrRefreshTimer
        interval: 850
        onTriggered: { devProc.running = true }
    }

    function setPowerPref(key, val) {
        if (key === "powerAdaptiveHz") powerAdaptiveHz = val
        else if (key === "powerVrr") powerVrr = val
        else if (key === "powerEcoEffects") powerEcoEffects = val
        else if (key === "powerEcoPauseMedia") powerEcoPauseMedia = val
        const obj = {}; obj[key] = val
        sh("python3 " + JSON.stringify(settingsTool) + " set-state " + JSON.stringify(JSON.stringify(obj)))
        pwrRefreshTimer.restart()
    }
    property var monitorsList: []

    property string pendingDevKind: ""
    property int pendingDevVal: 0

    // ИИ (.env, Ollama, Приватность)
    property var envItems: []
    property bool recApiExpanded: false
    property bool _recApiTouched: false
    readonly property var recApiProviders: [
        { name: "NVIDIA NIM", envKey: "NVIDIA_API_KEY", url: "https://build.nvidia.com/", noteKey: "api_note_nvidia", noteEn: "Free tier · Nemotron / Vision" },
        { name: "Google AI Studio", envKey: "GOOGLE_API_KEY", url: "https://aistudio.google.com/apikey", noteKey: "api_note_google", noteEn: "Gemini Flash + Live Audio" },
        { name: "OpenRouter", envKey: "OPENROUTER_API_KEY", url: "https://openrouter.ai/keys", noteKey: "api_note_openrouter", noteEn: "For :free models set Credit Limit = Unlimited" },
        { name: "Groq", envKey: "GROQ_API_KEY", url: "https://console.groq.com/keys", noteKey: "api_note_groq", noteEn: "Fast free fallback" },
        { name: "Mistral", envKey: "MISTRAL_API_KEY", url: "https://console.mistral.ai/api-keys/", noteKey: "api_note_mistral", noteEn: "Free tier" }
    ]

    function hasEnvKey(keyName) {
        const list = win.envItems || []
        for (let i = 0; i < list.length; i++) {
            if (list[i].name === keyName) return true
        }
        return false
    }

    function openAddEnvModal(presetName) {
        win.envAddOpen = true
        envNameField.text = presetName || ""
        envValField.text = ""
        win.envRevealInput = false
        Qt.callLater(() => {
            if (presetName) envValField.forceActiveFocus()
            else envNameField.forceActiveFocus()
        })
    }
    property string envPath: homeDir + "/.local/share/nitra/.env"
    property bool envAddOpen: false
    property bool envRevealInput: false
    property string pendingEnvPayload: ""
    property var aiModeCfg: ({ mode: "normal", unloadOnBattery: true, ollamaUrl: "http://127.0.0.1:11434", ollamaTextModel: "", ollamaVisionModel: "" })
    property string pendingAiModePayload: ""
    property bool ollamaInstalled: false
    property bool ollamaRunning: false
    property string ollamaUrl: "http://127.0.0.1:11434"
    property var ollamaModels: []
    property bool ollamaPulling: false
    property string ollamaPullStatus: ""
    property int ollamaPullPct: -1
    property string aiName: "Sonara"
    property string aiBadge: "{S}"
    property string aiDaemon: "sonarad"
    property var nitraState: ({ state: "offline", model: "", paused: false, live: false })

    // =========================================================================
    // ЗАГРУЗКА И ДЕЙСТВИЯ
    // =========================================================================
    function reloadBootstrap() {
        if (bootProc.running) bootProc.running = false
        bootProc.running = true
    }

    function reloadWalls() {
        if (wallsProc.running) wallsProc.running = false
        wallsProc.running = true
    }

    function reloadVideos() {
        if (vidScanProc.running) vidScanProc.running = false
        vidScanProc.running = true
    }

    function reloadLocalCanvases() {
        if (localProc.running) localProc.running = false
        localProc.command = ["env", "SONARA_LANG=" + langCode, "python3", workshopTool, "list"]
        localProc.running = true
    }

    function reloadCatalog(force) {
        if (catalogProc.running) catalogProc.running = false
        catalogLoading = true
        const args = ["env", "SONARA_LANG=" + langCode, "python3", workshopTool, "catalog"]
        if (force) args.push("--refresh")
        catalogProc.command = args
        catalogProc.running = true
    }

    function reloadNet(mode) {
        if (netListProc.running) netListProc.running = false
        netLoading = true
        netListProc.reqMode = mode
        netListProc.command = ["python3", netTool, mode]
        netListProc.running = true
    }

    function runNetAction(args, label, passStr) {
        if (netBusy) return
        netBusy = true
        showStatus(label, false)
        pendingNetPass = passStr || ""
        pendingNetKind = args[0] || ""
        netActionProc.command = ["python3", netTool].concat(args)
        netActionProc.running = true
    }

    function openWifiPass(ssid) {
        wifiPassSsid = ssid
        showWifiPass = false
        wifiPassOpen = true
        wifiPassField.text = ""
        Qt.callLater(() => wifiPassField.forceActiveFocus())
    }

    function submitWifiPass() {
        const pw = wifiPassField.text
        if (!pw) return
        const ssid = wifiPassSsid
        wifiPassOpen = false
        wifiPassField.text = ""
        runNetAction(["wifi_connect", ssid, "--stdin-pass"], tr("net_connecting_to", "Подключение к {name}...", { name: ssid }), pw)
    }

    function reloadDevices() {
        if (devProc.running) devProc.running = false
        devProc.running = true
    }

    function reloadEnv() {
        if (envListProc.running) envListProc.running = false
        envListProc.running = true
    }

    function reloadOllama() {
        if (ollamaProc.running) ollamaProc.running = false
        ollamaProc.running = true
    }

    function ensureTabData() {
        if (activeTab === "visual") {
            if (visualSubTab === "img" && imgWallpapers.length === 0) reloadWalls()
            else if (visualSubTab === "vid" && vidWallpapers.length === 0) reloadVideos()
            else if (visualSubTab === "canvas") reloadLocalCanvases()
        } else if (activeTab === "workshop") {
            if (workshopSubTab === "canvases" && catalogItems.length === 0 && !catalogLoading) reloadCatalog(false)
        } else if (activeTab === "network") {
            reloadNet(netSubTab === "bt" ? "bt_list" : "wifi_list")
        } else if (activeTab === "devices") {
            reloadDevices()
        } else if (activeTab === "ai") {
            if (aiSubTab === "online") reloadEnv()
            else if (aiSubTab === "offline") reloadOllama()
        }
    }

    onActiveTabChanged: ensureTabData()
    onVisualSubTabChanged: if (activeTab === "visual") ensureTabData()
    onWorkshopSubTabChanged: if (activeTab === "workshop") ensureTabData()
    onNetSubTabChanged: if (activeTab === "network") ensureTabData()
    onAiSubTabChanged: if (activeTab === "ai") ensureTabData()

    function patchState(patch) {
        const next = Object.assign({}, sonaraState || {}, patch)
        sonaraState = next
        Quickshell.execDetached(["python3", settingsTool, "set-state", JSON.stringify(patch)])
    }


    Process {
        id: extProfileWatchProc
        running: true
        command: ["python3", "-u", "-c", "import json, os, time\np = os.path.expanduser('~/.config/sonara/state.json')\nlast = None\nwhile True:\n    try:\n        if os.path.isfile(p):\n            d = json.load(open(p, encoding='utf-8'))\n            prof = str(d.get('activeProfile') or '')\n            if prof and prof != last:\n                if last is not None:\n                    print(prof, flush=True)\n                last = prof\n    except Exception:\n        pass\n    time.sleep(0.25)\n"]
        stdout: SplitParser {
            onRead: line => {
                const p = line.trim()
                if (!p || p === win.activeProfile) return
                win.activeProfile = p
                win.sonaraState = Object.assign({}, win.sonaraState || ({}), { activeProfile: p })
            }
        }
    }

    function applyProfile(name) {
        if (!name || name === activeProfile) return
        activeProfile = name
        Quickshell.execDetached([
            "setsid", "-f", "env", "QS_NEXT_THEME=" + name,
            "sh", "-c", 'sleep 0.08; $HOME/.local/bin/sonara-theme "$QS_NEXT_THEME"'
        ])
        profileReloadTimer.restart()
    }

    function applyWallpaper(path) {
        if (!path) return
        activeCanvas = ""
        currentWpPath = path
        if (wpApplyProc.running) wpApplyProc.running = false
        wpApplyProc.command = ["python3", settingsTool, "apply-wall", path]
        wpApplyProc.running = true
    }

    function startImportDialog(kind) {
        if (importProc.running) return
        importProc.command = ["python3", settingsTool, "import-wall", kind]
        importProc.running = true
    }

    function submitImportPath(kind, rawPath) {
        const p = String(rawPath || "").trim()
        if (!p || importProc.running) return
        importModalOpen = false
        importProc.command = ["python3", settingsTool, "import-wall-path", kind, p]
        importProc.running = true
    }

    function toggleWpMute() {
        wpMuted = !wpMuted
        const flagOp = wpMuted ? "p.touch()" : "p.unlink(missing_ok=True)"
        const val = wpMuted ? "true" : "false"
        Quickshell.execDetached(["python3", "-c",
            "import pathlib,socket; p=pathlib.Path('/tmp/qs_wp_muted'); " + flagOp +
            "; s=socket.socket(socket.AF_UNIX); s.settimeout(0.3); " +
            "s.connect('/tmp/mpvpaper.sock'); s.sendall(b'{\"command\":[\"set_property\",\"mute\"," + val + "]}\\n'); s.close()"])
    }

    function toggleWpPause() {
        wpPaused = !wpPaused
        const val = wpPaused ? "true" : "false"
        Quickshell.execDetached(["python3", "-c",
            "import socket; s=socket.socket(socket.AF_UNIX); s.settimeout(0.3); " +
            "s.connect('/tmp/mpvpaper.sock'); s.sendall(b'{\"command\":[\"set_property\",\"pause\"," + val + "]}\\n'); s.close()"])
    }

    function toggleWpAuto() {
        wpAuto = !wpAuto
        const flagOp = wpAuto ? "p.touch()" : "p.unlink(missing_ok=True)"
        const loop = wpAuto ? "no" : "inf"
        Quickshell.execDetached(["python3", "-c",
            "import pathlib,socket; p=pathlib.Path('/tmp/qs_wp_auto'); " + flagOp +
            "; s=socket.socket(socket.AF_UNIX); s.settimeout(0.3); " +
            "s.connect('/tmp/mpvpaper.sock'); s.sendall(b'{\"command\":[\"set_property\",\"loop-file\",\"" + loop + "\"]}\\n'); s.close()"])
    }

    function applyCanvas(cid) {
        if (!cid) return
        activeCanvas = cid
        if (applyProc.running) applyProc.running = false
        applyProc.mode = "apply"
        applyProc.command = ["python3", workshopTool, "apply", cid]
        applyProc.running = true
    }

    function clearCanvas() {
        activeCanvas = ""
        if (applyProc.running) applyProc.running = false
        applyProc.mode = "clear"
        applyProc.command = ["python3", workshopTool, "clear"]
        applyProc.running = true
    }

    function runWorkshopAction(action, cid) {
        if (actionBusy) return
        actionBusy = true
        wsActionProc.command = ["env", "SONARA_LANG=" + langCode, "python3", workshopTool, action, cid]
        wsActionProc.running = true
    }

    function getSettingVal(cid, key, defVal) {
        if (canvasCfg && canvasCfg[cid] && canvasCfg[cid][key] !== undefined) return canvasCfg[cid][key]
        return defVal
    }

    function flushPendingCfg() {
        if (cfgSaveProc.running || !pendingCid || !pendingKey) return
        const c = pendingCid, k = pendingKey, v = pendingVal
        pendingCid = ""
        cfgSaveProc.command = ["python3", workshopTool, "set-cfg", c, k, JSON.stringify(v)]
        cfgSaveProc.running = true
    }

    function updateSetting(cid, key, val, immediate) {
        const nextAll = Object.assign({}, canvasCfg || {})
        const nextScene = Object.assign({}, nextAll[cid] || {})
        nextScene[key] = val
        nextAll[cid] = nextScene
        canvasCfg = nextAll
        pendingCid = cid; pendingKey = key; pendingVal = val
        if (immediate) { cfgFlushTimer.stop(); flushPendingCfg() }
        else if (!cfgFlushTimer.running) cfgFlushTimer.start()
    }

    function resetSceneCfg(cid) {
        if (!cid) return
        cfgFlushTimer.stop(); pendingCid = ""
        if (applyProc.running) applyProc.running = false
        applyProc.mode = "reset"
        applyProc.command = ["python3", workshopTool, "reset-cfg", cid]
        applyProc.running = true
    }

    function flushDevSlider() {
        if (devSetProc.running || !pendingDevKind) return
        const k = pendingDevKind, v = pendingDevVal
        pendingDevKind = ""
        if (k === "vol") devSetProc.command = ["python3", settingsTool, "set-vol", "sink", String(v)]
        else if (k === "mic") devSetProc.command = ["python3", settingsTool, "set-vol", "source", String(v)]
        else if (k === "bri") devSetProc.command = ["python3", settingsTool, "set-brightness", String(v)]
        devSetProc.running = true
    }

    function queueDevSlider(kind, val, immediate) {
        if (kind === "vol") volPct = val
        else if (kind === "mic") micPct = val
        else if (kind === "bri") briPct = val
        pendingDevKind = kind; pendingDevVal = val
        if (immediate) { devFlushTimer.stop(); flushDevSlider() }
        else if (!devFlushTimer.running) devFlushTimer.start()
    }

    property var availableLocales: [
        { code: "en", label: "English (en)" },
        { code: "uk", label: "Українська (uk)" },
        { code: "ru", label: "Русский (ru)" },
        { code: "pl", label: "Polski (pl)" },
        { code: "de", label: "Deutsch (de)" },
        { code: "es", label: "Español (es)" },
        { code: "pt_BR", label: "Português (BR)" },
        { code: "tr", label: "Türkçe (tr)" },
        { code: "zh_TW", label: "繁體中文 (臺灣)" },
        { code: "ja", label: "日本語 (ja)" },
        { code: "ko", label: "한국어 (ko)" }
    ]

    Process {
        id: localesScanProc
        running: true
        command: [
            "python3", "-c",
            "import json, pathlib\n" +
            "d = pathlib.Path.home() / '.local/share/sonara/locales'\n" +
            "order = ['en','uk','ru','pl','de','es','pt_BR','tr','zh_TW','ja','ko']\n" +
            "items = []\n" +
            "for p in sorted(d.glob('*.json')):\n" +
            "    try:\n" +
            "        obj = json.loads(p.read_text(encoding='utf-8'))\n" +
            "        if isinstance(obj, dict):\n" +
            "            items.append({'code': p.stem, 'label': str(obj.get('meta_lang_name') or p.stem)})\n" +
            "    except Exception:\n" +
            "        pass\n" +
            "items.sort(key=lambda x: (order.index(x['code']) if x['code'] in order else 999, x['code']))\n" +
            "print(json.dumps(items, ensure_ascii=False))\n"
        ]
        stdout: SplitParser {
            onRead: line => {
                const s = line.trim()
                if (!s) return
                try {
                    const arr = JSON.parse(s)
                    if (Array.isArray(arr) && arr.length > 0) win.availableLocales = arr
                } catch (e) {}
            }
        }
    }

    function setLanguage(code) {
        if (!code || code === langCode || !/^[A-Za-z0-9_-]{2,20}$/.test(code)) return
        langCode = code
        sh("mkdir -p ~/.config/sonara && printf '%s\\n' '" + code + "' > ~/.config/sonara/lang && printf 'refresh_lang' > /tmp/qs_bridge_cmd && (~/.config/hypr/scripts/sonara-lock-info sync-i18n >/dev/null 2>&1 || true)")
        langReloadTimer.restart()
    }

    function saveEnvVar(name, val) {
        if (!name.trim()) return
        pendingEnvPayload = JSON.stringify({ name: name.trim().toUpperCase(), value: val })
        if (envWriteProc.running) envWriteProc.running = false
        envWriteProc.command = ["python3", settingsTool, "env-set"]
        envWriteProc.running = true
    }

    function deleteEnvVar(name) {
        if (!name) return
        if (envDelProc.running) envDelProc.running = false
        envDelProc.command = ["python3", settingsTool, "env-del", name]
        envDelProc.running = true
    }

    function saveAiMode(patch) {
        const next = Object.assign({}, aiModeCfg || {}, patch)
        aiModeCfg = next
        pendingAiModePayload = JSON.stringify(patch)
        if (aiModeProc.running) aiModeProc.running = false
        aiModeProc.running = true
    }

    function startOllamaPull(modelName) {
        const m = String(modelName || "").trim()
        if (!m || ollamaPulling) return
        ollamaPulling = true
        ollamaPullPct = 0
        ollamaPullStatus = win.tr("ollama_requesting", "Запрос...")
        ollamaPullProc.command = ["python3", settingsTool, "ollama-pull", m]
        ollamaPullProc.running = true
    }

    function removeOllamaModel(modelName) {
        if (!modelName || ollamaPulling) return
        ollamaRmProc.command = ["python3", settingsTool, "ollama-rm", modelName]
        ollamaRmProc.running = true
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
        return "󰂯"
    }

    Component.onCompleted: {
        initTabFromEnv()
        reloadBootstrap()
    }

    // =========================================================================
    // ТАЙМЕРЫ И ПРОЦЕССЫ
    // =========================================================================
    Timer { id: statusClearTimer; interval: 4200; onTriggered: win.statusText = "" }
    Timer { id: cfgFlushTimer; interval: 55; onTriggered: win.flushPendingCfg() }
    Timer { id: devFlushTimer; interval: 60; onTriggered: win.flushDevSlider() }
    Timer { id: langReloadTimer; interval: 90; onTriggered: { win.reloadBootstrap(); if (win.catalogItems.length > 0) win.reloadCatalog(false) } }
    Timer { id: profileReloadTimer; interval: 700; onTriggered: win.reloadBootstrap() }
    Timer { id: aiToggleRefreshTimer; interval: 600; onTriggered: win.reloadBootstrap() }

    Process {
        id: bootProc
        command: ["python3", win.settingsTool, "bootstrap"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.colors) {
                        win.themeBg = d.colors.bg
                        win.accent = d.colors.accent
                        win.accentDim = d.colors.accentDim
                        win.dim = d.colors.dim
                    }
                    if (d.state) win.sonaraState = d.state
                    if (d.activeProfile) win.activeProfile = d.activeProfile
                    if (d.profiles) win.profilesList = d.profiles
                    if (d.lang) win.langCode = d.lang
                    if (d.i18n) { win.i18n = d.i18n; win.i18nRev++ }
                    if (d.aiMode) win.aiModeCfg = d.aiMode
                    if (d.colorScheme) { win.colorScheme = d.colorScheme; if (d.colorScheme.hex) { win.customHexDraft = d.colorScheme.hex; win.syncPickerFromHex(d.colorScheme.hex) } }
                    if (d.colorPresets) win.colorPresets = d.colorPresets
                    if (d.nitraState) win.nitraState = d.nitraState
                    if (d.aiIdentity) { win.aiName = d.aiIdentity.name || win.aiName; win.aiBadge = d.aiIdentity.badge || win.aiBadge; win.aiDaemon = d.aiIdentity.daemon || win.aiDaemon }
                    if (d.workshopUrl) win.catalogIndexUrl = d.workshopUrl
                    if (d.imgWallDir) win.imgWallDir = d.imgWallDir
                    if (d.vidWallDir) win.vidWallDir = d.vidWallDir
                    win.currentWpKind = d.currentWpKind || ""
                    win.currentWpPath = d.currentWpPath || ""
                    win.bridgedRunning = !!d.bridgedRunning
                    win.wpMuted = !!d.wpMuted
                    win.wpAuto = !!d.wpAuto
                    win.ensureTabData()
                } catch (e) {}
            }
        }
    }

    Process {
        id: wallsProc
        command: ["python3", win.settingsTool, "walls"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.items) win.imgWallpapers = d.items
                    if (d.currentPath !== undefined) win.currentWpPath = d.currentPath
                } catch (e) {}
            }
        }
    }

    Process {
        id: vidScanProc
        command: ["python3", win.scriptsDir + "/scan_video_wallpapers.py"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const items = JSON.parse(line)
                    if (Array.isArray(items)) win.vidWallpapers = items
                } catch (e) {}
            }
        }
    }

    Process {
        id: importProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.cancelled) return
                    if (d.ok) {
                        win.showStatus(win.tr("import_added", "Добавлено файлов: {n}", { n: (d.imported || []).length }), false)
                        if (d.kind === "vid") win.reloadVideos()
                        else win.reloadWalls()
                    } else if (d.code === "no_picker") {
                        win.importModalKind = win.visualSubTab === "vid" ? "vid" : "img"
                        win.importModalOpen = true
                        importPathField.text = ""
                        Qt.callLater(() => importPathField.forceActiveFocus())
                    } else {
                        win.showStatus(d.error || win.tr("import_err", "Ошибка импорта"), true)
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: wpApplyProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.colors) {
                        win.themeBg = d.colors.bg
                        win.accent = d.colors.accent
                        win.accentDim = d.colors.accentDim
                        win.dim = d.colors.dim
                    }
                    if (!d.ok && d.error) win.showStatus(d.error, true)
                    else win.showStatus(win.tr("wall_applied", "Обои применены"), false)
                } catch (e) {}
            }
        }
    }

    Process { id: cfgSaveProc; onExited: { if (win.pendingCid && win.pendingKey) win.flushPendingCfg() } }

    Process {
        id: applyProc
        property string mode: ""
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (!d.ok) {
                        let msg = win.tr(d.code || "common_error", "Ошибка")
                        if (d.issues && d.issues.length > 0) msg += ": " + win.tr(d.issues[0].code, d.issues[0].code)
                        win.showStatus(msg, true)
                    }
                } catch (e) {}
            }
        }
        onExited: if (mode === "reset") win.reloadLocalCanvases()
    }

    Process {
        id: localProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    win.localCanvases = d.items || []
                    win.activeCanvas = d.activeCanvas || ""
                    win.canvasCfg = d.canvasCfg || ({})
                    if (!win.selectedId) {
                        win.selectedId = win.activeCanvas || (win.localCanvases.length > 0 ? win.localCanvases[0].id : "")
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: catalogProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    win.catalogItems = d.items || []
                    win.catalogOffline = !!d.offline
                    win.catalogIndexUrl = d.indexUrl || win.catalogIndexUrl
                    if (!d.ok) win.showStatus(win.tr(d.code || "err_catalog_unavailable", "Каталог недоступен"), true)
                } catch (e) {}
            }
        }
        onExited: win.catalogLoading = false
    }

    Process {
        id: wsActionProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) win.showStatus(win.tr(d.code || "common_done", "Готово"), false)
                    else {
                        let msg = win.tr(d.code || "common_error", "Ошибка")
                        if (d.issues && d.issues.length > 0) msg += ": " + win.tr(d.issues[0].code, d.issues[0].code)
                        else if (d.detail) msg += " (" + d.detail + ")"
                        win.showStatus(msg, true)
                    }
                } catch (e) {}
            }
        }
        onExited: {
            win.actionBusy = false
            win.reloadLocalCanvases()
            if (win.catalogItems.length > 0) win.reloadCatalog(false)
        }
    }

    Process {
        id: netListProc
        property string reqMode: ""
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (netListProc.reqMode.startsWith("wifi")) {
                        win.wifiEnabled = !!d.enabled
                        win.wifiNetworks = d.networks || []
                    } else {
                        win.btPowered = !!d.powered
                        win.btDevices = d.devices || []
                    }
                } catch (e) {}
            }
        }
        onExited: win.netLoading = false
    }

    Process {
        id: netActionProc
        stdinEnabled: true
        onStarted: {
            if (win.pendingNetPass.length > 0) {
                netActionProc.write(win.pendingNetPass + "\n")
                win.pendingNetPass = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (win.pendingNetKind === "wifi_toggle") {
                        win.wifiEnabled = !!d.enabled; win.wifiNetworks = d.networks || []; return
                    }
                    if (win.pendingNetKind === "bt_toggle") {
                        win.btPowered = !!d.powered; win.btDevices = d.devices || []; return
                    }
                    if (d.ok) {
                        win.showStatus(d.msg_code ? win.tr(d.msg_code, d.msg || win.tr("common_done", "Готово"), { name: d.target || "" }) : (d.msg || win.tr("common_done", "Готово")), false)
                    } else {
                        win.showStatus(d.err_code ? win.tr(d.err_code, d.error || win.tr("common_error", "Ошибка"), { name: d.target || "" }) : (d.error || win.tr("common_error", "Ошибка")), true)
                        if (d.need_password && win.pendingNetKind === "wifi_connect") {
                            const ssid = netActionProc.command[3] || ""
                            if (ssid) win.openWifiPass(ssid)
                        }
                    }
                } catch (e) {}
            }
        }
        onExited: {
            win.netBusy = false
            win.pendingNetPass = ""
            if (win.netSubTab === "wifi" && win.pendingNetKind !== "wifi_toggle") win.reloadNet("wifi_list")
            else if (win.netSubTab === "bt" && win.pendingNetKind !== "bt_toggle") win.reloadNet("bt_list")
        }
    }

    Process {
        id: devProc
        command: ["python3", win.settingsTool, "devices"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    win.volPct = d.volPct !== undefined ? d.volPct : win.volPct
                    win.volMuted = !!d.volMuted
                    win.micPct = d.micPct !== undefined ? d.micPct : win.micPct
                    win.micMuted = !!d.micMuted
                    win.audioSinks = d.sinks || []
                    win.audioSources = d.sources || []
                    if (d.backlight) {
                        win.hasBacklight = !!d.backlight.hasBacklight
                        win.briPct = d.backlight.pct !== undefined ? d.backlight.pct : 100
                    }
                    if (d.battery) {
                        win.hasBattery = !!d.battery.hasBattery
                        win.batPct = d.battery.pct !== undefined ? d.battery.pct : 100
                        win.batStatus = d.battery.status || "AC"
                    }
                    if (d.powerProfile) win.powerProfile = d.powerProfile
                    if (d.powerPrefs) {
                        win.powerAdaptiveHz = d.powerPrefs.powerAdaptiveHz !== false
                        win.powerVrr = d.powerPrefs.powerVrr !== false
                        win.powerEcoEffects = d.powerPrefs.powerEcoEffects !== false
                        win.powerEcoPauseMedia = d.powerPrefs.powerEcoPauseMedia !== false
                    }
                    win.monitorsList = d.monitors || []
                } catch (e) {}
            }
        }
    }

    Process { id: devSetProc; onExited: { if (win.pendingDevKind) win.flushDevSlider() } }

    Process {
        id: envListProc
        command: ["python3", win.settingsTool, "env-list"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    win.envItems = d.items || []
                    if (!win._recApiTouched) win.recApiExpanded = (win.envItems.length < 2)
                    if (d.path) win.envPath = d.path
                } catch (e) {}
            }
        }
    }

    Process {
        id: envWriteProc
        stdinEnabled: true
        onStarted: {
            if (win.pendingEnvPayload.length > 0) {
                envWriteProc.write(win.pendingEnvPayload + "\n")
                win.pendingEnvPayload = ""
            }
        }
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) {
                        win.showStatus(win.tr("env_saved", "Сохранено в .env: {name}", { name: d.name }), false)
                        win.envAddOpen = false
                        win.reloadEnv()
                    } else win.showStatus(d.error || win.tr("env_write_err", "Ошибка записи .env"), true)
                } catch (e) {}
            }
        }
        
    }

    Process {
        id: envDelProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) { win.showStatus(win.tr("removed_named", "Удалено: {name}", { name: d.name }), false); win.reloadEnv() }
                    else win.showStatus(d.error || win.tr("remove_err", "Ошибка удаления"), true)
                } catch (e) {}
            }
        }
    }

    Process {
        id: aiModeProc
        command: ["python3", win.settingsTool, "ai-mode-set"]
        stdinEnabled: true
        onStarted: {
            if (win.pendingAiModePayload.length > 0) {
                aiModeProc.write(win.pendingAiModePayload + "\n")
                win.pendingAiModePayload = ""
            }
        }
        onExited: {
            win.showStatus(win.tr("ai_mode_saved", "Режим ИИ сохранён"), false)
        }
    }

    Process {
        id: ollamaProc
        command: ["python3", win.settingsTool, "ollama-status"]
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    win.ollamaInstalled = !!d.installed
                    win.ollamaRunning = !!d.running
                    win.ollamaUrl = d.url || win.ollamaUrl
                    win.ollamaModels = d.models || []
                    if (d.nitraState) win.nitraState = d.nitraState
                } catch (e) {}
            }
        }
    }

    Process {
        id: ollamaPullProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (!d.ok) {
                        win.showStatus(d.error || win.tr("ollama_pull_err", "Ошибка загрузки модели"), true)
                        win.ollamaPullStatus = d.error || win.tr("common_error", "Ошибка")
                    } else {
                        win.ollamaPullStatus = d.status || "..."
                        win.ollamaPullPct = d.pct !== undefined ? d.pct : -1
                        if (d.done) win.showStatus(win.tr("ollama_pulled", "Модель загружена"), false)
                    }
                } catch (e) {}
            }
        }
        onExited: {
            win.ollamaPulling = false
            win.reloadOllama()
        }
    }

    Process {
        id: ollamaRmProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) { win.showStatus(win.tr("ollama_removed", "Модель удалена"), false); win.reloadOllama() }
                    else win.showStatus(d.error || win.tr("ollama_remove_err", "Ошибка удаления модели"), true)
                } catch (e) {}
            }
        }
    }

    Process {
        id: workshopUrlProc
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim()) return
                try {
                    const d = JSON.parse(line)
                    if (d.ok) {
                        win.catalogIndexUrl = d.indexUrl
                        win.showStatus(win.tr("ws_url_saved", "Адрес Мастерской обновлён"), false)
                    } else win.showStatus(d.error || win.tr("ws_url_bad", "Неверный URL"), true)
                } catch (e) {}
            }
        }
    }

    // =========================================================================
    // ПЕРЕИСПОЛЬЗУЕМЫЕ КОМПОНЕНТЫ
    // =========================================================================
    component PillBtn: Rectangle {
        property string text: ""
        property bool active: false
        property bool danger: false
        property bool enabledBtn: true
        property int btnH: 30
        property int px: 12
        signal clicked()
        implicitHeight: btnH
        height: btnH
        implicitWidth: Math.max(btnH, btnLbl.implicitWidth + px * 2)
        radius: win.pillRadius
        opacity: enabledBtn ? 1.0 : 0.45
        color: danger
            ? (pMa.containsMouse && enabledBtn ? "#ccff4d6d" : "#3aff4d6d")
            : (active ? win.accent : (pMa.containsMouse && enabledBtn ? (win.isFlux ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.22) : win.accentDim) : (win.isCyber ? "#cc080b12" : (win.isFlux ? Qt.rgba(0.075, 0.088, 0.145, 0.88) : "#2e0b0e18"))))
        border.width: (win.isCyber || win.isFlux) && active ? 1.5 : 1
        border.color: danger ? "#ff4d6d" : (active ? (win.isFlux ? "#ffffff" : win.accent) : (win.isFlux && pMa.containsMouse && enabledBtn ? win.accent : win.cardBorderColor))
        Behavior on color { ColorAnimation { duration: 110 } }

        Text {
            id: btnLbl
            anchors.centerIn: parent
            text: parent.text
            color: (parent.active && !parent.danger) ? win.textOnAccent : win.textMain
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 12
            font.bold: true
        }
        MouseArea {
            id: pMa
            anchors.fill: parent
            enabled: parent.enabledBtn
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    component CardBox: Rectangle {
        radius: win.cardRadius
        color: win.cardFillColor
        border.width: 1
        border.color: win.cardBorderColor
    }

    component ToggleSwitch: Rectangle {
        property bool checked: false
        signal toggled(bool value)
        width: 46; height: 24; radius: 12
        color: checked ? win.accent : (win.isCyber ? "#240a0c12" : (win.isFlux ? Qt.rgba(0.045, 0.054, 0.092, 0.92) : "#26ffffff"))
        border.width: 1
        border.color: checked ? win.accent : (win.isCyber ? win.accentDim : (win.isFlux ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.36) : "#33ffffff"))
        Behavior on color { ColorAnimation { duration: 120 } }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: parent.checked ? (parent.width - width - 3) : 3
            width: 18; height: 18; radius: 9
            color: parent.checked ? win.textOnAccent : "#ffffff"
            Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.toggled(!parent.checked)
        }
    }

    component FlatSlider: Item {
        property real value: 0
        property real lo: 0
        property real hi: 100
        property real step: 1
        signal moved(real v, bool immediate)
        implicitHeight: 24
        height: 24

        readonly property real frac: Math.max(0, Math.min(1, (value - lo) / Math.max(0.0001, hi - lo)))

        function applyFromX(mx, imm) {
            const f = Math.max(0, Math.min(1, mx / Math.max(1, width)))
            let v = lo + f * (hi - lo)
            if (step > 0) v = Math.round((v - lo) / step) * step + lo
            v = Math.max(lo, Math.min(hi, v))
            v = (Math.abs(step - Math.round(step)) < 0.0001 && Math.abs(lo - Math.round(lo)) < 0.0001)
                ? Math.round(v) : Number(v.toFixed(4))
            moved(v, imm)
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3
            color: "#26ffffff"
            Rectangle {
                width: parent.width * parent.parent.frac
                height: parent.height; radius: parent.radius
                color: win.accent
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * parent.frac - width * 0.5))
            width: 16
            height: 16
            radius: 8
            color: "#ffffff"
            border.width: 2; border.color: win.accent
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => parent.applyFromX(mouse.x, false)
            onPositionChanged: mouse => { if (pressed) parent.applyFromX(mouse.x, false) }
            onReleased: mouse => parent.applyFromX(mouse.x, true)
        }
    }

    component SideNavItem: Rectangle {
        property string icon: ""
        property string label: ""
        property bool active: false
        signal clicked()
        Layout.fillWidth: true
        height: 40
        radius: win.isFlux ? 20 : (win.pillRadius === 999 ? 18 : win.pillRadius)
        color: active
            ? (win.isMaterial ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.24) : (win.isCyber ? win.accentDim : Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.22)))
            : (nMa.containsMouse ? (win.isFlux ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.12) : "#1affffff") : "transparent")
        border.width: (win.isCyber && active) ? 1.5 : (win.isFlux ? (active ? 1.4 : (nMa.containsMouse ? 1 : 0)) : 0)
        border.color: (win.isCyber || (win.isFlux && active)) ? win.accent : Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.32)
        Behavior on color { ColorAnimation { duration: 120 } }

        Rectangle {
            visible: parent.active && !win.isMaterial
            anchors.left: parent.left
            anchors.leftMargin: win.isFlux ? 7 : 4
            anchors.verticalCenter: parent.verticalCenter
            width: win.isFlux ? 6 : 3
            height: win.isFlux ? 6 : parent.height * 0.52
            radius: win.isFlux ? 3 : 2
            color: win.accent
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 10
            spacing: 10
            Text {
                text: parent.parent.icon
                color: parent.parent.active ? win.accent : win.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 15
                Layout.preferredWidth: 20
                horizontalAlignment: Text.AlignHCenter
            }
            Text {
                Layout.fillWidth: true
                text: parent.parent.label
                color: parent.parent.active ? win.textMain : win.dim
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                font.bold: parent.parent.active
                elide: Text.ElideRight
            }
        }
        MouseArea {
            id: nMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    // =========================================================================
    // КОРНЕВОЕ ОКНО
    // =========================================================================
    Rectangle {
        anchors.fill: parent
        color: win.isCyber ? "#52000000" : "#3a04060c"
        focus: !win.wifiPassOpen && !win.importModalOpen && !win.envAddOpen
        Keys.onEscapePressed: {
            if (win.wifiPassOpen) { win.wifiPassOpen = false; return }
            if (win.importModalOpen) { win.importModalOpen = false; return }
            if (win.envAddOpen) { win.envAddOpen = false; return }
            Qt.quit()
        }

        MouseArea { anchors.fill: parent; onClicked: Qt.quit() }

        // Внешнее орбитальное кольцо-ореол для flux-dial (вне clip mainCard)
        Rectangle {
            visible: win.isFlux
            anchors.fill: mainCard
            anchors.margins: -6
            radius: mainCard.radius + 6
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.34)
        }

        Rectangle {
            id: mainCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 72, 1020)
            height: Math.min(parent.height - 72, 650)
            radius: win.winRadius
            color: win.winBgColor
            border.width: 0
            clip: true

            // Выраженный градиент для 4-го Material-профиля
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                visible: win.isMaterial
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(win.accent.r * 0.20 + 0.06, win.accent.g * 0.20 + 0.06, win.accent.b * 0.20 + 0.06, 0.96) }
                    GradientStop { position: 0.55; color: Qt.rgba(win.themeBg.r * 0.76 + 0.04, win.themeBg.g * 0.76 + 0.04, win.themeBg.b * 0.76 + 0.04, 0.95) }
                    GradientStop { position: 1.0; color: Qt.rgba(win.themeBg.r * 0.56 + win.accent.r * 0.10 + 0.03, win.themeBg.g * 0.56 + win.accent.g * 0.10 + 0.03, win.themeBg.b * 0.56 + win.accent.b * 0.10 + 0.03, 0.97) }
                }
            }

            // Обсидианово-орбитальный фон и концентрические дуги для flux-dial
            Canvas {
                id: fluxSettingsCanvas
                visible: win.isFlux
                anchors.fill: parent
                antialiasing: true
                property color aCol: win.accent
                onAColChanged: if (visible && available) requestPaint()
                onVisibleChanged: if (visible && available) requestPaint()
                onAvailableChanged: if (available) requestPaint()
                onWidthChanged: if (visible && available) requestPaint()
                onHeightChanged: if (visible && available) requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset(); ctx.clearRect(0, 0, width, height)
                    const w = width, h = height
                    const r = Math.round(aCol.r * 255)
                    const g = Math.round(aCol.g * 255)
                    const b = Math.round(aCol.b * 255)

                    // 1. Мягкий радиальный рефлекс акцента
                    const rg = ctx.createRadialGradient(w * 0.56, 36, 12, w * 0.56, 36, w * 0.58)
                    rg.addColorStop(0.0, "rgba(" + r + "," + g + "," + b + ",0.16)")
                    rg.addColorStop(0.45, "rgba(" + r + "," + g + "," + b + ",0.05)")
                    rg.addColorStop(1.0, "rgba(0,0,0,0.0)")
                    ctx.fillStyle = rg
                    ctx.fillRect(0, 0, w, h)

                    // 2. Тонкие концентрические орбиты на фоне
                    ctx.save()
                    ctx.lineWidth = 1.0
                    ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.075)"
                    ctx.beginPath(); ctx.arc(w * 0.58, 36, 165, 0, Math.PI * 2); ctx.stroke()
                    ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.045)"
                    ctx.beginPath(); ctx.arc(w * 0.58, 36, 290, 0, Math.PI * 2); ctx.stroke()
                    ctx.strokeStyle = "rgba(" + r + "," + g + "," + b + ",0.030)"
                    ctx.beginPath(); ctx.arc(w * 0.58, 36, 430, 0, Math.PI * 2); ctx.stroke()
                    ctx.restore()

                    // 3. Световые дуги-нити вдоль верхней и нижней кромки
                    const gTop = ctx.createLinearGradient(w * 0.16, 0, w * 0.84, 0)
                    gTop.addColorStop(0.0, "rgba(" + r + "," + g + "," + b + ",0.0)")
                    gTop.addColorStop(0.5, "rgba(" + r + "," + g + "," + b + ",0.85)")
                    gTop.addColorStop(1.0, "rgba(" + r + "," + g + "," + b + ",0.0)")
                    ctx.fillStyle = gTop
                    ctx.fillRect(w * 0.16, 0, w * 0.68, 2.0)
                    ctx.fillRect(w * 0.24, h - 2.0, w * 0.52, 2.0)
                }
            }

            // Тонкий верхний блик для quad-frame (жидкое стекло)
            Rectangle {
                visible: win.isGlass
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                height: 1
                color: "#38ffffff"
            }

            // Чистая рамка поверх контента
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: win.winBorderW
                border.color: win.winBorderColor
                z: 50
            }

            MouseArea { anchors.fill: parent }

            RowLayout {
                anchors.fill: parent
                anchors.margins: Math.ceil(win.winBorderW)
                spacing: 0

                // ===== ЛЕВОЕ МЕНЮ (SIDEBAR) =====
                Rectangle {
                    Layout.preferredWidth: 218
                    Layout.fillHeight: true
                    color: win.sidebarBgColor
                    topLeftRadius: Math.max(0, win.winRadius - Math.ceil(win.winBorderW))
                    bottomLeftRadius: Math.max(0, win.winRadius - Math.ceil(win.winBorderW))

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: win.isFlux ? "transparent" : win.cardBorderColor
                        gradient: win.isFlux ? fluxSideDivGrad : null
                        Gradient {
                            id: fluxSideDivGrad; orientation: Gradient.Vertical
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.25; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.42) }
                            GradientStop { position: 0.75; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.42) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.bottomMargin: 8
                            spacing: 8
                            Rectangle {
                                width: win.isFlux ? 34 : 30; height: win.isFlux ? 34 : 30; radius: win.isFlux ? 17 : 8
                                color: win.isFlux ? Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.16) : win.accentDim
                                border.width: win.isFlux ? 1.5 : 1; border.color: win.accent
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒓"
                                    color: win.accent
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 16
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "SONARA"
                                    color: win.textMain
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 14; font.bold: true
                                }
                                Text {
                                    text: win.activeProfile
                                    color: win.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                            }
                        }

                        SideNavItem { icon: "󰸉"; label: win.tr("settings_nav_visual", "Визуал"); active: win.activeTab === "visual"; onClicked: win.activeTab = "visual" }
                        SideNavItem { icon: "󰏗"; label: win.tr("settings_tab_workshop", "Мастерская"); active: win.activeTab === "workshop"; onClicked: win.activeTab = "workshop" }
                        SideNavItem { icon: "󰤨"; label: win.tr("settings_nav_network", "Сеть и BT"); active: win.activeTab === "network"; onClicked: win.activeTab = "network" }
                        SideNavItem { icon: "󰕾"; label: win.tr("settings_nav_devices", "Устройства"); active: win.activeTab === "devices"; onClicked: win.activeTab = "devices" }
                        SideNavItem { icon: "󰚩"; label: win.tr("settings_nav_ai", win.tr("settings_hdr_ai", "AI & Memory")); active: win.activeTab === "ai"; onClicked: win.activeTab = "ai" }
                        SideNavItem { icon: "󰒓"; label: win.tr("settings_tab_system", "Система"); active: win.activeTab === "system"; onClicked: win.activeTab = "system" }

                        Item { Layout.fillHeight: true }

                        CardBox {
                            Layout.fillWidth: true
                            implicitHeight: 48
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8
                                Rectangle {
                                    width: 8; height: 8; radius: 4
                                    color: win.bridgedRunning ? "#50fa7b" : "#ff5555"
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: "sonara-bridged"
                                        color: win.textMain
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                    }
                                    Text {
                                        text: win.bridgedRunning ? win.tr("status_active", "Активен") : win.tr("status_stopped", "Остановлен")
                                        color: win.dim
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9
                                    }
                                }
                            }
                        }
                    }
                }

                // ===== ПРАВАЯ РАБОЧАЯ ОБЛАСТЬ =====
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    // Верхний заголовок раздела + кнопка закрытия
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 18; Layout.rightMargin: 16; Layout.topMargin: 14; Layout.bottomMargin: 10
                        spacing: 10

                        readonly property string sectionTitle: {
                            if (win.activeTab === "visual") return win.tr("settings_nav_visual", win.tr("settings_hdr_visual", "Visual & Appearance"))
                            if (win.activeTab === "workshop") return win.tr("settings_tab_workshop", "Мастерская")
                            if (win.activeTab === "network") return win.tr("settings_nav_network", win.tr("settings_hdr_net", "Network & Bluetooth"))
                            if (win.activeTab === "devices") return win.tr("settings_nav_devices", win.tr("settings_hdr_devices", "Devices & Sound"))
                            if (win.activeTab === "ai") return win.tr("settings_nav_ai", "ИИ, ключи и приватность")
                            return win.tr("settings_tab_system", "Система")
                        }

                        // Орбитальная пилюля-заголовок с градиентными лучами для flux-dial
                        Item {
                            visible: win.isFlux
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: fluxHdrPill.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                height: 1
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.55) }
                                }
                            }

                            Rectangle {
                                id: fluxHdrPill
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 28, fluxHdrLbl.implicitWidth + 28)
                                height: 26
                                radius: 13
                                color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.14)
                                border.width: 1
                                border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.52)

                                Text {
                                    id: fluxHdrLbl
                                    anchors.centerIn: parent
                                    text: parent.parent.parent.sectionTitle.toUpperCase()
                                    color: win.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 12; font.bold: true
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                anchors.left: fluxHdrPill.right
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 1
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.55) }
                                    GradientStop { position: 1.0; color: "transparent" }
                                }
                            }
                        }

                        Text {
                            visible: !win.isFlux
                            Layout.fillWidth: true
                            text: parent.sectionTitle
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 16; font.bold: true
                        }

                        PillBtn {
                            btnH: 30; px: 10
                            text: "󰅖"
                            onClicked: Qt.quit()
                        }
                    }

                    // Статусный баннер
                    Rectangle {
                        visible: win.statusText.length > 0
                        Layout.fillWidth: true
                        Layout.leftMargin: 18; Layout.rightMargin: 18; Layout.bottomMargin: 8
                        Layout.preferredHeight: 32
                        radius: win.ctrlRadius
                        color: win.statusError ? "#50ff4d6d" : win.accentDim
                        border.width: 1
                        border.color: win.statusError ? "#ff4d6d" : win.accent
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 12; anchors.rightMargin: 12
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: (win.statusError ? "󰀦 " : "󰄬 ") + win.statusText
                            color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                        }
                    }

                    Rectangle { visible: !win.isFlux; Layout.fillWidth: true; Layout.leftMargin: 18; Layout.rightMargin: 18; height: 1; color: win.cardBorderColor }

                    // Контентный контейнер
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.margins: 16

                        // =====================================================
                        // 1. ВИЗУАЛ (Фото | Видео | Канвас | Профили)
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === "visual"
                            anchors.fill: parent
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                PillBtn { text: "󰋩 " + win.tr("wall_tab_img", "Фото"); active: win.visualSubTab === "img"; onClicked: win.visualSubTab = "img" }
                                PillBtn { text: "󰕧 " + win.tr("wall_tab_vid", "Видео"); active: win.visualSubTab === "vid"; onClicked: win.visualSubTab = "vid" }
                                PillBtn { text: "󰘦 " + win.tr("wall_tab_canvas", "Канвас"); active: win.visualSubTab === "canvas"; onClicked: win.visualSubTab = "canvas" }
                                PillBtn { text: "󰔎 " + win.tr("profiles_title", "Профили"); active: win.visualSubTab === "profiles"; onClicked: win.visualSubTab = "profiles" }
                                PillBtn { text: "󰏘 " + win.tr("color_tab", "Цвета"); active: win.visualSubTab === "color"; onClicked: win.visualSubTab = "color" }
                                Item { Layout.fillWidth: true }
                                PillBtn {
                                    visible: win.visualSubTab === "img" || win.visualSubTab === "vid"
                                    active: true
                                    text: "󰐕 " + win.tr("common_add", "Добавить")
                                    onClicked: win.startImportDialog(win.visualSubTab === "vid" ? "vid" : "img")
                                }
                                PillBtn {
                                    visible: win.visualSubTab === "img" || win.visualSubTab === "vid"
                                    text: "󰉋"
                                    onClicked: win.sh("xdg-open " + JSON.stringify(win.visualSubTab === "vid" ? win.vidWallDir : win.imgWallDir))
                                }
                            }

                            // --- ФОТО ---
                            GridView {
                                visible: win.visualSubTab === "img"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                cellWidth: Math.max(170, Math.floor(width / 3))
                                cellHeight: 138
                                model: win.imgWallpapers
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                delegate: Item {
                                    id: imgCard
                                    required property var modelData
                                    readonly property bool isCur: win.activeCanvas === "" && win.currentWpPath === modelData.path
                                    width: GridView.view.cellWidth
                                    height: GridView.view.cellHeight
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 5
                                        radius: win.cardRadius
                                        color: win.cardFillColor
                                        border.width: imgCard.isCur ? 2 : 1
                                        border.color: imgCard.isCur ? win.accent : (iMa.containsMouse ? win.accentDim : win.cardBorderColor)
                                        clip: true
                                        Image {
                                            anchors.fill: parent
                                            anchors.bottomMargin: 26
                                            source: "file://" + imgCard.modelData.path
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            sourceSize.width: 320
                                        }
                                        Text {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            anchors.leftMargin: 8; anchors.rightMargin: 8
                                            height: 26; verticalAlignment: Text.AlignVCenter
                                            text: imgCard.modelData.shortName
                                            elide: Text.ElideRight
                                            color: imgCard.isCur ? win.accent : win.textMain
                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: imgCard.isCur
                                        }
                                        MouseArea {
                                            id: iMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: win.applyWallpaper(imgCard.modelData.path)
                                        }
                                    }
                                }
                            }

                            // --- ВИДЕО ---
                            ColumnLayout {
                                visible: win.visualSubTab === "vid"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    PillBtn { text: win.wpPaused ? "󰐊 " + win.tr("common_resume", "Продолжить") : "󰏤 " + win.tr("wall_pause", "Пауза"); active: win.wpPaused; onClicked: win.toggleWpPause() }
                                    PillBtn { text: win.wpMuted ? "󰝟 " + win.tr("common_muted", "Без звука") : "󰕾 " + win.tr("wall_sound_on", "Звук вкл"); active: win.wpMuted; onClicked: win.toggleWpMute() }
                                    PillBtn { text: win.wpAuto ? "󰑖 " + win.tr("wall_autoswitch_on", "Автосмена: ВКЛ") : "󰑖 " + win.tr("wall_autoswitch", "Автосмена"); active: win.wpAuto; onClicked: win.toggleWpAuto() }
                                    Item { Layout.fillWidth: true }
                                    PillBtn { text: "󰑓"; onClicked: win.reloadVideos() }
                                }

                                GridView {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    cellWidth: Math.max(170, Math.floor(width / 3))
                                    cellHeight: 138
                                    model: win.vidWallpapers
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                    delegate: Item {
                                        id: vidCard
                                        required property var modelData
                                        readonly property bool isCur: win.activeCanvas === "" && win.currentWpPath === modelData.path
                                        width: GridView.view.cellWidth
                                        height: GridView.view.cellHeight
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: 5
                                            radius: win.cardRadius
                                            color: win.cardFillColor
                                            border.width: vidCard.isCur ? 2 : 1
                                            border.color: vidCard.isCur ? win.accent : (vMa.containsMouse ? win.accentDim : win.cardBorderColor)
                                            clip: true
                                            Image {
                                                anchors.fill: parent; anchors.bottomMargin: 26
                                                source: vidCard.modelData.thumb ? ("file://" + vidCard.modelData.thumb) : ""
                                                fillMode: Image.PreserveAspectCrop; asynchronous: true
                                            }
                                            Text {
                                                visible: !vidCard.modelData.thumb
                                                anchors.centerIn: parent; anchors.verticalCenterOffset: -13
                                                text: "󰕧"; color: win.accent
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 28
                                            }
                                            Text {
                                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                anchors.leftMargin: 8; anchors.rightMargin: 8
                                                height: 26; verticalAlignment: Text.AlignVCenter
                                                text: vidCard.modelData.name
                                                elide: Text.ElideRight
                                                color: vidCard.isCur ? win.accent : win.textMain
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: vidCard.isCur
                                            }
                                            MouseArea {
                                                id: vMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: win.applyWallpaper(vidCard.modelData.path)
                                            }
                                        }
                                    }
                                }
                            }

                            // --- КАНВАС ---
                            RowLayout {
                                visible: win.visualSubTab === "canvas"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.minimumWidth: 226
                                    Layout.maximumWidth: 226
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: 226
                                    Layout.fillHeight: true
                                    spacing: 8

                                    ListView {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        clip: true; spacing: 8
                                        model: win.localCanvases
                                        delegate: Rectangle {
                                            id: scCard
                                            required property var modelData
                                            readonly property bool isSel: win.selectedId === modelData.id
                                            readonly property bool isAct: win.activeCanvas === modelData.id
                                            width: ListView.view.width; height: 64
                                            radius: win.cardRadius
                                            color: isSel ? win.accentDim : win.cardFillColor
                                            border.width: isSel ? 1.5 : 1
                                            border.color: !modelData.safe ? "#ff4d6d" : (isSel ? win.accent : win.cardBorderColor)
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: win.selectedId = scCard.modelData.id
                                                onDoubleClicked: if (scCard.modelData.safe) win.applyCanvas(scCard.modelData.id)
                                            }
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 8; spacing: 8
                                                Rectangle {
                                                    Layout.preferredWidth: 72; Layout.fillHeight: true; radius: win.ctrlRadius; clip: true; color: "#110d18"
                                                    Image { anchors.fill: parent; source: scCard.modelData.thumb ? ("file://" + scCard.modelData.thumb) : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                                    Text { visible: !scCard.modelData.thumb; anchors.centerIn: parent; text: "󰘦"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18 }
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { Layout.fillWidth: true; text: scCard.modelData.name; elide: Text.ElideRight; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                    Text { text: scCard.isAct ? "● " + win.tr("ws_active_badge", "Активна") : ("v" + (scCard.modelData.version || "1.0")); color: scCard.isAct ? win.accent : win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                                }
                                            }
                                        }
                                    }

                                    PillBtn {
                                        Layout.fillWidth: true
                                        visible: win.activeCanvas !== ""
                                        danger: true
                                        text: "󰅖 " + win.tr("canvas_off", "Выключить канвас")
                                        onClicked: win.clearCanvas()
                                    }
                                }

                                ColumnLayout {
                                    Layout.minimumWidth: 0
                                    Layout.preferredWidth: 0
                                    Layout.fillWidth: true

                                    RowLayout {
                                        Layout.fillWidth: true; visible: win.selectedScene !== null
                                        ColumnLayout {
                                            Layout.minimumWidth: 0
                                            Layout.preferredWidth: 0
                                            Layout.fillWidth: true
                                            Text { text: win.selectedScene ? win.selectedScene.name : ""; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14; font.bold: true }
                                            Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: win.selectedScene ? (win.selectedScene.description || "") : ""; wrapMode: Text.WordWrap; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                        }
                                        PillBtn {
                                            active: win.selectedScene && win.activeCanvas !== win.selectedScene.id
                                            enabledBtn: !!(win.selectedScene && win.selectedScene.safe)
                                            text: (win.selectedScene && win.activeCanvas === win.selectedScene.id) ? "󰄬 " + win.tr("ws_active_badge", "Активна") : win.tr("common_apply", "Применить")
                                            onClicked: if (win.selectedScene && win.selectedScene.safe) win.applyCanvas(win.selectedScene.id)
                                        }
                                        PillBtn {
                                            visible: win.selectedScene && (win.selectedScene.settings || []).length > 0
                                            text: "󰑓"
                                            onClicked: if (win.selectedScene) win.resetSceneCfg(win.selectedScene.id)
                                        }
                                        PillBtn {
                                            visible: win.selectedScene !== null
                                            enabledBtn: !win.colorBusy
                                            text: "󰏘"
                                            onClicked: if (win.selectedScene) win.applyColorScheme({ source: "canvas", canvasId: win.selectedScene.id })
                                        }
                                        PillBtn {
                                            visible: win.selectedScene !== null
                                            text: "󰏫  " + win.tr("settings_btn_studio", "Studio")
                                            onClicked: {
                                                const cid = win.selectedScene ? win.selectedScene.id : ""
                                                Quickshell.execDetached([win.homeDir + "/.local/bin/sonara-studio", cid])
                                                Qt.quit()
                                            }
                                        }
                                    }

                                    Flickable {
                                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                                        contentWidth: width; contentHeight: cfgCol.implicitHeight
                                        ColumnLayout {
                                            id: cfgCol; width: parent.width; spacing: 8
                                            Repeater {
                                                model: win.selectedScene ? (win.selectedScene.settings || []) : []
                                                delegate: Item {
                                                    id: ctrlWrap
                                                    required property var modelData
                                                    required property int index
                                                    readonly property bool isSection: modelData.type === "section"
                                                    readonly property string cid: win.selectedScene ? win.selectedScene.id : ""
                                                    readonly property var curVal: isSection ? null : win.getSettingVal(cid, modelData.key, modelData.default)
                                                    Layout.fillWidth: true
                                                    Layout.topMargin: (isSection && index > 0) ? 8 : 0
                                                    implicitHeight: isSection ? (secRow.implicitHeight + 4) : (ctrlInner.implicitHeight + 18)

                                                    RowLayout {
                                                        id: secRow
                                                        visible: ctrlWrap.isSection
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.leftMargin: 4
                                                        anchors.rightMargin: 4
                                                        spacing: 8
                                                        Text {
                                                            text: String(ctrlWrap.modelData.label || "").toUpperCase()
                                                            color: win.dim
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 10
                                                            font.bold: true
                                                        }
                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            height: 1
                                                            color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.24)
                                                        }
                                                    }

                                                    CardBox {
                                                        id: ctrlBox
                                                        visible: !ctrlWrap.isSection
                                                        anchors.fill: parent
                                                        readonly property var modelData: ctrlWrap.modelData
                                                        readonly property string cid: ctrlWrap.cid
                                                        readonly property var curVal: ctrlWrap.curVal
                                                        ColumnLayout {
                                                            id: ctrlInner; anchors.fill: parent; anchors.margins: 9; spacing: 6
                                                        RowLayout {
                                                            visible: ctrlBox.modelData.type === "slider"
                                                            Layout.fillWidth: true
                                                            Text { Layout.fillWidth: true; text: ctrlBox.modelData.label; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                            Text { text: String(ctrlBox.curVal); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                        }
                                                        FlatSlider {
                                                            visible: ctrlBox.modelData.type === "slider"
                                                            Layout.fillWidth: true
                                                            lo: Number(ctrlBox.modelData.min || 0); hi: Number(ctrlBox.modelData.max || 1); step: Number(ctrlBox.modelData.step || 0.1)
                                                            value: Number(ctrlBox.curVal)
                                                            onMoved: (v, imm) => win.updateSetting(ctrlBox.cid, ctrlBox.modelData.key, v, imm)
                                                        }
                                                        RowLayout {
                                                            visible: ctrlBox.modelData.type === "toggle"
                                                            Layout.fillWidth: true
                                                            Text { Layout.fillWidth: true; text: ctrlBox.modelData.label; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                            ToggleSwitch { checked: !!ctrlBox.curVal; onToggled: v => win.updateSetting(ctrlBox.cid, ctrlBox.modelData.key, v, true) }
                                                        }
                                                        ColumnLayout {
                                                            visible: ctrlBox.modelData.type === "select"
                                                            Layout.fillWidth: true; spacing: 6
                                                            Text { text: ctrlBox.modelData.label; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                            Flow {
                                                                Layout.fillWidth: true; spacing: 6
                                                                Repeater {
                                                                    model: ctrlBox.modelData.options || []
                                                                    delegate: PillBtn {
                                                                        required property var modelData
                                                                        btnH: 26; text: ctrlBox.modelData.key === "inputMode" ? win.tr("canvas_input_" + modelData.value, modelData.label || String(modelData.value)) : (typeof modelData.label === "object" && modelData.label !== null ? (modelData.label[win.langCode] || modelData.label.en || String(modelData.value)) : (modelData.label || String(modelData.value)))
                                                                        active: ctrlBox.curVal === modelData.value
                                                                        onClicked: win.updateSetting(ctrlBox.cid, ctrlBox.modelData.key, modelData.value, true)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // --- ПРОФИЛИ И ОПТИКА ---
                            Flickable {
                                visible: win.visualSubTab === "profiles"
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                                contentWidth: width; contentHeight: profCol.implicitHeight
                                ColumnLayout {
                                    id: profCol; width: parent.width; spacing: 12

                                    Text { text: win.tr("sys_active_profile", "АКТИВНЫЙ ПРОФИЛЬ ОБОЛОЧКИ"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }

                                    GridLayout {
                                        Layout.fillWidth: true; columns: 3; columnSpacing: 10; rowSpacing: 10
                                        Repeater {
                                            model: win.profilesList
                                            delegate: Rectangle {
                                                id: pCard
                                                required property var modelData
                                                readonly property bool isAct: win.activeProfile === modelData.name
                                                Layout.fillWidth: true; Layout.preferredHeight: 112
                                                radius: win.cardRadius
                                                color: isAct ? win.accentDim : win.cardFillColor
                                                border.width: isAct ? 2 : 1
                                                border.color: isAct ? win.accent : win.cardBorderColor
                                                clip: true
                                                Image {
                                                    anchors.fill: parent; anchors.bottomMargin: 28
                                                    source: pCard.modelData.thumb ? ("file://" + pCard.modelData.thumb) : ""
                                                    fillMode: Image.PreserveAspectCrop; asynchronous: true
                                                }
                                                Text {
                                                    visible: !pCard.modelData.thumb
                                                    anchors.centerIn: parent; anchors.verticalCenterOffset: -14
                                                    text: pCard.modelData.name === "cyber-hud" ? "󰚩" : (pCard.modelData.name === "flux-dial" ? "󰓅" : "󰕰")
                                                    color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 28
                                                }
                                                RowLayout {
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 10; anchors.rightMargin: 10; height: 28
                                                    Text { Layout.fillWidth: true; text: pCard.modelData.name; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                                    Text { visible: pCard.isAct; text: "●"; color: win.accent; font.pixelSize: 12 }
                                                }
                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.applyProfile(pCard.modelData.name) }
                                            }
                                        }
                                    }

                                    Text { text: win.tr("sys_behavior", "ПОВЕДЕНИЕ И ОПТИКА (state.json)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.topMargin: 6 }

                                    CardBox {
                                        Layout.fillWidth: true; implicitHeight: stCol.implicitHeight + 24
                                        ColumnLayout {
                                            id: stCol; anchors.fill: parent; anchors.margins: 12; spacing: 12

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: win.tr("sys_ws_mode", "Режим рабочих столов"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                PillBtn { btnH: 28; text: win.tr("ws_grid_short", "Сетка 3×3"); active: win.sonaraState.wsMode !== "strip"; onClicked: win.patchState({ wsMode: "grid" }) }
                                                PillBtn { btnH: 28; text: win.tr("ws_strip_short", "Лента 1..9"); active: win.sonaraState.wsMode === "strip"; onClicked: win.patchState({ wsMode: "strip" }) }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: win.tr("sys_frame_ambi", "Амбилайт периметра (frameAmbi)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                ToggleSwitch { checked: !!win.sonaraState.frameAmbi; onToggled: v => win.patchState({ frameAmbi: v }) }
                                            }

                                        RowLayout {
                                            visible: win.hasBattery
                                            Layout.fillWidth: true; spacing: 8
                                            Text { Layout.fillWidth: true; text: win.tr("sys_meter_mode", "Индикатор системы (meterMode)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            PillBtn {
                                                btnH: 28; text: win.tr("meter_battery_short", "Батарея")
                                                active: win.meterMode !== "sysload"
                                                onClicked: { win.meterMode = "battery"; win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-state " + JSON.stringify(JSON.stringify({ meterMode: "battery" }))) }
                                            }
                                            PillBtn {
                                                btnH: 28; text: "CPU / RAM"
                                                active: win.meterMode === "sysload"
                                                onClicked: { win.meterMode = "sysload"; win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-state " + JSON.stringify(JSON.stringify({ meterMode: "sysload" }))) }
                                            }
                                        }

                                            RowLayout {
                                                visible: win.activeProfile === "quad-frame"
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: win.tr("sys_corner_glue", "Склейка углов с окнами (cornerGlue)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                ToggleSwitch { checked: win.sonaraState.cornerGlueEnabled !== false; onToggled: v => win.patchState({ cornerGlueEnabled: v }) }
                                            }

                                            RowLayout {
                                                visible: win.activeProfile === "cyber-hud"
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: win.tr("sys_bar_pos", "Положение бара (cyber-hud)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                PillBtn { btnH: 28; text: win.tr("pos_bottom", "Снизу"); active: win.sonaraState.barPos !== "top"; onClicked: win.patchState({ barPos: "bottom" }) }
                                                PillBtn { btnH: 28; text: win.tr("pos_top", "Сверху"); active: win.sonaraState.barPos === "top"; onClicked: win.patchState({ barPos: "top" }) }
                                            }

                                            RowLayout {
                                                visible: win.activeProfile === "cyber-hud"
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: win.tr("sys_drawer_side", "Сторона шторки (cyber-hud)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                                PillBtn { btnH: 28; text: win.tr("pos_left", "Слева"); active: win.sonaraState.drawerSide === "left"; onClicked: win.patchState({ drawerSide: "left" }) }
                                                PillBtn { btnH: 28; text: win.tr("pos_right", "Справа"); active: win.sonaraState.drawerSide !== "left"; onClicked: win.patchState({ drawerSide: "right" }) }
                                            }
                                        }
                                    }
                                }
                            }

                            // --- ЦВЕТА (СВОЙ MATUGEN) ---
                            Flickable {
                                visible: win.visualSubTab === "color"
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                                contentWidth: width; contentHeight: clrPage.implicitHeight

                                ColumnLayout {
                                    id: clrPage; width: parent.width; spacing: 10

                                    CardBox {
                                        Layout.fillWidth: true; implicitHeight: clrCustCol.implicitHeight + 20
                                        ColumnLayout {
                                            id: clrCustCol; anchors.fill: parent; anchors.margins: 10; spacing: 8

                                            Text { text: "󰌁  " + win.tr("color_custom_hdr", "СВОЙ АКЦЕНТ (HEX)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }

                                            Flow {
                                                Layout.fillWidth: true; spacing: 8
                                                Repeater {
                                                    model: win.quickSwatches
                                                    delegate: Rectangle {
                                                        id: clrSwDot
                                                        required property string modelData
                                                        readonly property bool isSel: (win.colorScheme.source === "custom") && ((win.colorScheme.hex || "").toLowerCase() === modelData.toLowerCase())
                                                        width: 28; height: 28; radius: 14
                                                        color: modelData
                                                        border.width: isSel ? 3 : (clrSwMa.containsMouse ? 2 : 1)
                                                        border.color: isSel ? "#ffffff" : "#44ffffff"
                                                        MouseArea {
                                                            id: clrSwMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                            enabled: !win.colorBusy
                                                            onClicked: {
                                                                win.customHexDraft = clrSwDot.modelData
                                                                win.syncPickerFromHex(clrSwDot.modelData)
                                                                win.applyColorScheme({ source: "custom", hex: clrSwDot.modelData, scheme: "scheme-fidelity" })
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                Rectangle {
                                                    width: 30; height: 30; radius: 15
                                                    color: /^#[0-9a-fA-F]{6}$/.test(clrHexField.text.trim()) ? clrHexField.text.trim() : win.accent
                                                    border.width: 1; border.color: "#55ffffff"
                                                }
                                                TextField {
                                                    id: clrHexField
                                                    Layout.fillWidth: true; Layout.preferredHeight: 32
                                                    Component.onCompleted: text = win.customHexDraft
                                                    Connections {
                                                        target: win
                                                        function onCustomHexDraftChanged() {
                                                            if (clrHexField.text !== win.customHexDraft) clrHexField.text = win.customHexDraft
                                                        }
                                                    }
                                                    onTextEdited: {
                                                        win.customHexDraft = text
                                                        win.syncPickerFromHex(text)
                                                    }
                                                    placeholderText: "#d0bcfe"
                                                    placeholderTextColor: win.dim; color: win.textMain
                                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                                    leftPadding: 10; rightPadding: 10
                                                    background: Rectangle { radius: win.ctrlRadius; color: win.cardFillColor; border.width: 1; border.color: clrHexField.activeFocus ? win.accent : win.cardBorderColor }
                                                    onAccepted: win.applyColorScheme({ source: "custom", hex: text.trim(), scheme: "scheme-fidelity" })
                                                }
                                                PillBtn {
                                                    btnH: 32; active: true; enabledBtn: !win.colorBusy
                                                    text: win.colorBusy ? "󰑓 ..." : win.tr("common_apply", "Применить")
                                                    onClicked: win.applyColorScheme({ source: "custom", hex: clrHexField.text.trim(), scheme: "scheme-fidelity" })
                                                }
                                            }
                                        }
                                    }

                                    Text { text: win.tr("color_presets_hdr", "ГОТОВЫЕ ПРЕСЕТЫ"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }

                                    GridLayout {
                                        Layout.fillWidth: true; columns: 4; columnSpacing: 8; rowSpacing: 8
                                        Repeater {
                                            model: win.colorPresets
                                            delegate: Rectangle {
                                                id: clrPrCard
                                                required property var modelData
                                                readonly property bool isAct: win.colorScheme.source === "preset" && win.colorScheme.preset === modelData.id
                                                Layout.fillWidth: true; Layout.preferredHeight: 46
                                                radius: win.cardRadius
                                                color: isAct ? win.accentDim : win.cardFillColor
                                                border.width: isAct ? 2 : 1
                                                border.color: isAct ? win.accent : (clrPrMa.containsMouse ? win.accentDim : win.cardBorderColor)
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 9; spacing: 8
                                                    Rectangle {
                                                        width: 20; height: 20; radius: 10
                                                        color: clrPrCard.modelData.hex
                                                        border.width: 1; border.color: "#55ffffff"
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true; elide: Text.ElideRight
                                                        text: clrPrCard.modelData.name
                                                        color: win.textMain
                                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: clrPrCard.isAct
                                                    }
                                                }
                                                MouseArea {
                                                    id: clrPrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    enabled: !win.colorBusy
                                                    onClicked: win.applyColorScheme({ source: "preset", preset: clrPrCard.modelData.id, scheme: clrPrCard.modelData.scheme })
                                                }
                                            }
                                        }
                                    }

                                    CardBox {
                                        Layout.fillWidth: true; implicitHeight: clrHexRow.implicitHeight + 22
                                        RowLayout {
                                            id: clrHexRow
                                            anchors.fill: parent
                                            anchors.margins: 11
                                            spacing: 16

                                            // Шестиугольник светлой поверхности RGB-куба (белый в центре, max(R,G,B) = 255)
                                            Item {
                                                id: clrHexWrap
                                                Layout.preferredWidth: 244
                                                Layout.preferredHeight: 214
                                                readonly property real hexR: Math.min(width * 0.46, (height * 0.46) / 0.8660254037844386)

                                                Canvas {
                                                    id: clrHexCanvas
                                                    anchors.fill: parent
                                                    antialiasing: true
                                                    onWidthChanged: requestPaint()
                                                    onHeightChanged: requestPaint()
                                                    onAvailableChanged: if (available) requestPaint()
                                                    Component.onCompleted: requestPaint()

                                                    onPaint: {
                                                        const ctx = getContext("2d")
                                                        ctx.reset()
                                                        ctx.clearRect(0, 0, width, height)
                                                        if (width < 20 || height < 20) return

                                                        const cx = width * 0.5
                                                        const cy = height * 0.5
                                                        const R = clrHexWrap.hexR
                                                        const v = []
                                                        for (let k = 0; k < 6; k++) {
                                                            const ang = k * Math.PI / 3.0
                                                            v.push([Math.cos(ang) * R, Math.sin(ang) * R])
                                                        }

                                                        function paintFace(a, p, b, baseCol, colFromA, colFromB) {
                                                            ctx.save()
                                                            ctx.beginPath()
                                                            ctx.moveTo(cx, cy)
                                                            ctx.lineTo(cx + a[0], cy + a[1])
                                                            ctx.lineTo(cx + p[0], cy + p[1])
                                                            ctx.lineTo(cx + b[0], cy + b[1])
                                                            ctx.closePath()
                                                            ctx.clip()

                                                            ctx.globalCompositeOperation = "source-over"
                                                            ctx.fillStyle = baseCol
                                                            ctx.fillRect(0, 0, width, height)

                                                            ctx.globalCompositeOperation = "lighter"
                                                            const n1x = b[0] + 0.5 * a[0], n1y = b[1] + 0.5 * a[1]
                                                            const g1 = ctx.createLinearGradient(cx, cy, cx + n1x, cy + n1y)
                                                            g1.addColorStop(0.0, colFromA)
                                                            g1.addColorStop(1.0, "rgba(0,0,0,0)")
                                                            ctx.fillStyle = g1
                                                            ctx.fillRect(0, 0, width, height)

                                                            const n2x = a[0] + 0.5 * b[0], n2y = a[1] + 0.5 * b[1]
                                                            const g2 = ctx.createLinearGradient(cx, cy, cx + n2x, cy + n2y)
                                                            g2.addColorStop(0.0, colFromB)
                                                            g2.addColorStop(1.0, "rgba(0,0,0,0)")
                                                            ctx.fillStyle = g2
                                                            ctx.fillRect(0, 0, width, height)
                                                            ctx.restore()
                                                        }

                                                        // 3 грани RGB-куба с max(R,G,B) = 255
                                                        paintFace(v[5], v[0], v[1], "#ff0000", "rgba(0,0,255,1)", "rgba(0,255,0,1)")
                                                        paintFace(v[1], v[2], v[3], "#00ff00", "rgba(255,0,0,1)", "rgba(0,0,255,1)")
                                                        paintFace(v[3], v[4], v[5], "#0000ff", "rgba(0,255,0,1)", "rgba(255,0,0,1)")

                                                        // Убираем микрошвы антиалиасинга по 3 внутренним рёбрам (два канала = 255)
                                                        ctx.save()
                                                        ctx.beginPath()
                                                        for (let k = 0; k < 6; k++) {
                                                            if (k === 0) ctx.moveTo(cx + v[k][0], cy + v[k][1])
                                                            else ctx.lineTo(cx + v[k][0], cy + v[k][1])
                                                        }
                                                        ctx.closePath()
                                                        ctx.clip()

                                                        ctx.globalCompositeOperation = "source-over"
                                                        ctx.lineWidth = 1.6
                                                        const seams = [[v[1], "#ffff00"], [v[3], "#00ffff"], [v[5], "#ff00ff"]]
                                                        for (let s = 0; s < seams.length; s++) {
                                                            const pt = seams[s][0]
                                                            const gs = ctx.createLinearGradient(cx, cy, cx + pt[0], cy + pt[1])
                                                            gs.addColorStop(0.0, "#ffffff")
                                                            gs.addColorStop(1.0, seams[s][1])
                                                            ctx.beginPath()
                                                            ctx.moveTo(cx, cy)
                                                            ctx.lineTo(cx + pt[0], cy + pt[1])
                                                            ctx.strokeStyle = gs
                                                            ctx.stroke()
                                                        }
                                                        ctx.beginPath()
                                                        ctx.arc(cx, cy, 1.4, 0, Math.PI * 2)
                                                        ctx.fillStyle = "#ffffff"
                                                        ctx.fill()
                                                        ctx.restore()

                                                        // Тонкий внешний контур по 6 граням
                                                        ctx.beginPath()
                                                        for (let k = 0; k < 6; k++) {
                                                            if (k === 0) ctx.moveTo(cx + v[k][0], cy + v[k][1])
                                                            else ctx.lineTo(cx + v[k][0], cy + v[k][1])
                                                        }
                                                        ctx.closePath()
                                                        ctx.lineWidth = 1.4
                                                        ctx.strokeStyle = "rgba(255,255,255,0.28)"
                                                        ctx.stroke()
                                                    }
                                                }

                                                // Прицел выбранного цвета
                                                Rectangle {
                                                    width: 18; height: 18; radius: 9
                                                    x: clrHexWrap.width * 0.5 + win.hexNx * clrHexWrap.hexR - width * 0.5
                                                    y: clrHexWrap.height * 0.5 + win.hexNy * clrHexWrap.hexR - height * 0.5
                                                    color: win.hexPointToRgb(win.hexNx, win.hexNy).hex
                                                    border.width: 2.5
                                                    border.color: "#14141c"
                                                    Rectangle {
                                                        anchors.fill: parent; anchors.margins: -1.5; radius: width * 0.5
                                                        color: "transparent"; border.width: 1.2; border.color: "#ccffffff"
                                                    }
                                                }

                                                MouseArea {
                                                    id: clrHexMa
                                                    anchors.fill: parent
                                                    cursorShape: Qt.CrossCursor
                                                    function pickAt(mx, my, requireInside) {
                                                        const nx = (mx - width * 0.5) / Math.max(1.0, clrHexWrap.hexR)
                                                        const ny = (my - height * 0.5) / Math.max(1.0, clrHexWrap.hexR)
                                                        const probe = win.hexPointToRgb(nx, ny)
                                                        if (requireInside && probe.span > 1.06) return
                                                        win.updateFromHexPoint(nx, ny)
                                                    }
                                                    onPressed: mouse => pickAt(mouse.x, mouse.y, true)
                                                    onPositionChanged: mouse => { if (pressed) pickAt(mouse.x, mouse.y, false) }
                                                    onDoubleClicked: mouse => {
                                                        pickAt(mouse.x, mouse.y, true)
                                                        win.applyColorScheme({ source: "custom", hex: win.customHexDraft, scheme: "scheme-fidelity" })
                                                    }
                                                }
                                            }

                                            // Правая панель: живое превью и точные значения каналов R / G / B (0..255)
                                            ColumnLayout {
                                                id: clrHexInfoCol
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignVCenter
                                                spacing: 10
                                                readonly property var curRgb: win.parseDraftRgb()

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    Rectangle {
                                                        width: 44; height: 44; radius: win.ctrlRadius
                                                        color: /^#[0-9a-fA-F]{6}$/.test(win.customHexDraft.trim()) ? win.customHexDraft.trim() : win.accent
                                                        border.width: 1.5; border.color: "#55ffffff"
                                                    }
                                                    ColumnLayout {
                                                        Layout.fillWidth: true; spacing: 2
                                                        Text {
                                                            text: win.customHexDraft.toUpperCase()
                                                            color: win.textMain
                                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; font.bold: true
                                                        }
                                                        Text {
                                                            text: "RGB(" + clrHexInfoCol.curRgb.r + ", " + clrHexInfoCol.curRgb.g + ", " + clrHexInfoCol.curRgb.b + ")"
                                                            color: win.dim
                                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                                        }
                                                    }
                                                }

                                                Repeater {
                                                    model: [
                                                        { ch: "R", val: clrHexInfoCol.curRgb.r, col: "#ff4d6d" },
                                                        { ch: "G", val: clrHexInfoCol.curRgb.g, col: "#2ee6a6" },
                                                        { ch: "B", val: clrHexInfoCol.curRgb.b, col: "#60a5fa" }
                                                    ]
                                                    delegate: RowLayout {
                                                        required property var modelData
                                                        Layout.fillWidth: true; spacing: 8
                                                        Text {
                                                            text: modelData.ch
                                                            color: modelData.val === 255 ? modelData.col : win.dim
                                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                                            Layout.preferredWidth: 14
                                                        }
                                                        Rectangle {
                                                            Layout.fillWidth: true; height: 8; radius: 4
                                                            color: "#22ffffff"
                                                            Rectangle {
                                                                width: parent.width * (modelData.val / 255.0)
                                                                height: parent.height; radius: 4
                                                                color: modelData.col
                                                            }
                                                        }
                                                        Text {
                                                            text: String(modelData.val)
                                                            color: modelData.val === 255 ? win.textMain : win.dim
                                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: modelData.val === 255
                                                            Layout.preferredWidth: 28; horizontalAlignment: Text.AlignRight
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                    text: win.tr("color_hex_hint", "Веди по шестиугольнику (белый в центре, макс. яркость 255). Двойной клик — сразу применить.")
                                                    color: win.dim
                                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 2. МАСТЕРСКАЯ (Канвасы | Профили)
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === "workshop"
                            anchors.fill: parent
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                PillBtn { text: "󰘦 " + win.tr("ws_tab_canvases", "Канвасы"); active: win.workshopSubTab === "canvases"; onClicked: win.workshopSubTab = "canvases" }
                                PillBtn { text: "󰔎 " + win.tr("profiles_title", "Профили"); active: win.workshopSubTab === "profiles"; onClicked: win.workshopSubTab = "profiles" }
                                Item { Layout.fillWidth: true }
                                PillBtn { visible: win.workshopSubTab === "canvases"; enabledBtn: !win.catalogLoading; text: "󰑓 " + win.tr("common_refresh", "Обновить"); onClicked: win.reloadCatalog(true) }
                            }

                            ColumnLayout {
                                visible: win.workshopSubTab === "canvases"
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8

                                TextField {
                                    id: wsSearch
                                    Layout.fillWidth: true; Layout.preferredHeight: 34
                                    text: win.searchQuery; onTextChanged: win.searchQuery = text
                                    placeholderText: win.tr("ws_search", "Поиск канвасов...")
                                    placeholderTextColor: win.dim; color: win.textMain
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                    leftPadding: 10; rightPadding: 10
                                    background: Rectangle { radius: win.ctrlRadius; color: win.cardFillColor; border.width: 1; border.color: wsSearch.activeFocus ? win.accent : win.cardBorderColor }
                                }

                                Flow {
                                    visible: win.allCatalogTags.length > 0
                                    Layout.fillWidth: true; spacing: 6
                                    PillBtn { btnH: 24; px: 10; text: win.tr("pkg_filter_all", "All"); active: win.selectedTag === ""; onClicked: win.selectedTag = "" }
                                    Repeater {
                                        model: win.allCatalogTags
                                        delegate: PillBtn {
                                            required property string modelData
                                            btnH: 24; px: 10; text: "#" + modelData
                                            active: win.selectedTag === modelData
                                            onClicked: win.selectedTag = (win.selectedTag === modelData ? "" : modelData)
                                        }
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    Text {
                                        visible: win.filteredCatalog.length === 0
                                        anchors.centerIn: parent
                                        text: win.catalogLoading ? win.tr("ws_loading", "Загрузка каталога...") : win.tr("ws_empty_catalog", "Каталог пуст или недоступен")
                                        color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                    }
                                    GridView {
                                        visible: win.filteredCatalog.length > 0
                                        anchors.fill: parent; clip: true
                                        cellWidth: Math.floor(width / 2); cellHeight: 196
                                        model: win.filteredCatalog
                                        delegate: Item {
                                            id: catCard
                                            required property var modelData
                                            width: GridView.view.cellWidth; height: GridView.view.cellHeight
                                            CardBox {
                                                anchors.fill: parent; anchors.margins: 5
                                                border.color: catCard.modelData.installed ? win.accentDim : win.cardBorderColor
                                                ColumnLayout {
                                                    anchors.fill: parent; anchors.margins: 10; spacing: 6
                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 8
                                                        Rectangle {
                                                            Layout.preferredWidth: 104; Layout.preferredHeight: 62; radius: win.ctrlRadius; clip: true; color: "#110d18"
                                                            Image { anchors.fill: parent; source: catCard.modelData.previewUrl || ""; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                                            Text { visible: !catCard.modelData.previewUrl; anchors.centerIn: parent; text: "󰘦"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 20 }
                                                        }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true; spacing: 2
                                                            Text { Layout.fillWidth: true; text: catCard.modelData.name; elide: Text.ElideRight; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                                            Text { Layout.fillWidth: true; text: catCard.modelData.author + " · v" + catCard.modelData.version; elide: Text.ElideRight; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                                        }
                                                    }
                                                    Text { Layout.fillWidth: true; Layout.fillHeight: true; text: catCard.modelData.description || ""; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 6
                                                        PillBtn {
                                                            Layout.fillWidth: true; btnH: 28
                                                            enabledBtn: !win.actionBusy && (!catCard.modelData.installed || catCard.modelData.updateAvailable)
                                                            active: !catCard.modelData.installed || catCard.modelData.updateAvailable
                                                            text: !catCard.modelData.installed ? win.tr("common_install", "Установить") : (catCard.modelData.updateAvailable ? win.tr("common_refresh", "Обновить") : win.tr("ws_installed_badge", "Установлено"))
                                                            onClicked: win.runWorkshopAction("install", catCard.modelData.id)
                                                        }
                                                        PillBtn {
                                                            visible: catCard.modelData.installed; btnH: 28; danger: true; enabledBtn: !win.actionBusy
                                                            text: win.tr("common_remove", "Удалить")
                                                            onClicked: win.runWorkshopAction("remove", catCard.modelData.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            ColumnLayout {
                                visible: win.workshopSubTab === "profiles"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 10
                                onVisibleChanged: if (visible) win.reloadWorkshopProfiles()

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    PillBtn {
                                        btnH: 30; active: true; text: "󰋩 " + win.tr("prof_import", "Импорт профиля (.zip / .tar.gz)")
                                        onClicked: { profActProc.command = ["python3", win.settingsTool, "profile-import-dialog"]; profActProc.running = true }
                                    }
                                    PillBtn {
                                        btnH: 30; enabledBtn: !win.profBusy; text: "󰄀 " + win.tr("prof_capture_named", "Снять превью ({name})", { name: win.activeProfile })
                                        onClicked: win.captureActiveProfileThumb()
                                    }
                                    Item { Layout.fillWidth: true }
                                    PillBtn {
                                        btnH: 30; text: "󰑓 " + win.tr("common_refresh", "Обновить")
                                        onClicked: { win.profThumbRev++; win.reloadWorkshopProfiles() }
                                    }
                                }

                                GridView {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    cellWidth: Math.max(240, Math.floor(width / 2))
                                    cellHeight: 206
                                    model: win.workshopProfiles
                                    delegate: Item {
                                        id: profCardWrap
                                        required property var modelData
                                        width: GridView.view.cellWidth
                                        height: GridView.view.cellHeight

                                        CardBox {
                                            anchors.fill: parent
                                            anchors.margins: 5

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 8

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    radius: win.ctrlRadius
                                                    color: "#38070910"
                                                    clip: true

                                                    Image {
                                                        anchors.fill: parent
                                                        source: profCardWrap.modelData.thumb ? ("file://" + profCardWrap.modelData.thumb + "?v=" + win.profThumbRev) : ""
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                        cache: false
                                                    }

                                                    Text {
                                                        visible: !profCardWrap.modelData.thumb
                                                        anchors.centerIn: parent
                                                        text: "󰔎  " + win.tr("prof_no_preview", "Нет превью\n(нажми «Снять превью»)")
                                                        horizontalAlignment: Text.AlignHCenter
                                                        color: win.dim
                                                        font.family: "JetBrainsMono Nerd Font"
                                                        font.pixelSize: 11
                                                    }

                                                    Rectangle {
                                                        anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
                                                        width: bdgTxt.implicitWidth + 14; height: 20; radius: 10
                                                        color: profCardWrap.modelData.active ? win.accent : "#b80a0c14"
                                                        Text {
                                                            id: bdgTxt; anchors.centerIn: parent
                                                            text: profCardWrap.modelData.active ? win.tr("status_active", "Активен") : (profCardWrap.modelData.builtin ? win.tr("prof_builtin", "Встроенный") : win.tr("prof_custom", "Свой"))
                                                            color: profCardWrap.modelData.active ? win.textOnAccent : "#ffffff"
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 10; font.bold: true
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6

                                                    Column {
                                                        Layout.fillWidth: true; spacing: 1
                                                        Text {
                                                            text: profCardWrap.modelData.name
                                                            color: win.textMain
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 13; font.bold: true
                                                            elide: Text.ElideRight; width: parent.width
                                                        }
                                                        Text {
                                                            text: (profCardWrap.modelData.qmlCount || 0) + " QML · ~/.config/quickshell/profiles/" + profCardWrap.modelData.name
                                                            color: win.dim
                                                            font.family: "JetBrainsMono Nerd Font"
                                                            font.pixelSize: 9
                                                            elide: Text.ElideRight; width: parent.width
                                                        }
                                                    }

                                                    PillBtn {
                                                        btnH: 28
                                                        active: profCardWrap.modelData.active
                                                        enabledBtn: !profCardWrap.modelData.active
                                                        text: profCardWrap.modelData.active ? "󰄬 " + win.tr("status_active", "Активен") : win.tr("common_enable", "Включить")
                                                        onClicked: {
                                                            win.activeProfile = profCardWrap.modelData.name
                                                            profActProc.command = ["python3", win.settingsTool, "profile-apply", profCardWrap.modelData.name]
                                                            profActProc.running = true
                                                        }
                                                    }

                                                    PillBtn {
                                                        visible: !profCardWrap.modelData.builtin && !profCardWrap.modelData.active
                                                        btnH: 28
                                                        active: win.profConfirmDel === profCardWrap.modelData.name
                                                        text: win.profConfirmDel === profCardWrap.modelData.name ? win.tr("common_sure", "Точно?") : "󰆴"
                                                        onClicked: win.requestRemoveProfile(profCardWrap.modelData.name)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 3. СЕТЬ И BLUETOOTH
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === "network"
                            anchors.fill: parent
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                PillBtn { text: "󰤨 Wi-Fi"; active: win.netSubTab === "wifi"; onClicked: win.netSubTab = "wifi" }
                                PillBtn { text: "󰂯 Bluetooth"; active: win.netSubTab === "bt"; onClicked: win.netSubTab = "bt" }
                                Item { Layout.fillWidth: true }
                                PillBtn {
                                    text: win.netSubTab === "wifi"
                                        ? (win.wifiEnabled ? win.tr("net_adapter_on", "Адаптер: ВКЛ") : win.tr("net_adapter_off", "Адаптер: ВЫКЛ"))
                                        : (win.btPowered ? win.tr("net_adapter_on", "Адаптер: ВКЛ") : win.tr("net_adapter_off", "Адаптер: ВЫКЛ"))
                                    active: win.netSubTab === "wifi" ? win.wifiEnabled : win.btPowered
                                    onClicked: win.runNetAction(
                                        win.netSubTab === "wifi" ? ["wifi_toggle", win.wifiEnabled ? "off" : "on"] : ["bt_toggle", win.btPowered ? "off" : "on"],
                                        win.tr("net_toggling_adapter", "Переключение адаптера...")
                                    )
                                }
                                PillBtn {
                                    text: win.netLoading ? "󰑓 " + win.tr("net_scanning", "Поиск...") : "󰑓 " + win.tr("net_scan", "Сканировать")
                                    onClicked: win.reloadNet(win.netSubTab === "wifi" ? "wifi_scan" : "bt_scan")
                                }
                            }

                            ListView {
                                visible: win.netSubTab === "wifi" && win.wifiEnabled
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                                model: win.wifiNetworks
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                delegate: CardBox {
                                    id: wRow
                                    required property var modelData
                                    width: ListView.view.width; height: 54
                                    border.color: modelData.connected ? win.accent : win.cardBorderColor
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (wRow.modelData.connected) return
                                            if (wRow.modelData.saved || !wRow.modelData.secured)
                                                win.runNetAction(["wifi_connect", wRow.modelData.ssid], win.tr("net_connecting_to", "Подключение к {name}...", { name: wRow.modelData.ssid }))
                                            else win.openWifiPass(wRow.modelData.ssid)
                                        }
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        Text { text: win.wifiGlyph(wRow.modelData.signal); color: wRow.modelData.connected ? win.accent : win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18 }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { text: wRow.modelData.ssid + (wRow.modelData.secured ? "  󰌾" : ""); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                            Text { text: (wRow.modelData.connected ? win.tr("net_connected", "Подключено") : (wRow.modelData.saved ? win.tr("net_saved", "Сохранено") : (wRow.modelData.security || win.tr("net_open", "Открытая")))) + " · " + wRow.modelData.signal + "%"; color: wRow.modelData.connected ? win.accent : win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                        }
                                        PillBtn { visible: wRow.modelData.connected; btnH: 26; text: win.tr("net_disconnect_short", "Откл"); onClicked: win.runNetAction(["wifi_disconnect", wRow.modelData.ssid], win.tr("net_disconnecting", "Отключение...")) }
                                        PillBtn { visible: wRow.modelData.saved; btnH: 26; danger: true; text: "󰆴"; onClicked: win.runNetAction(["wifi_forget", wRow.modelData.ssid], win.tr("net_forgetting_wifi", "Удаление сети...")) }
                                    }
                                }
                            }

                            ListView {
                                visible: win.netSubTab === "bt" && win.btPowered
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                                model: win.btDevices
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                delegate: CardBox {
                                    id: bRow
                                    required property var modelData
                                    width: ListView.view.width; height: 54
                                    border.color: modelData.connected ? win.accent : win.cardBorderColor
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        Text { text: win.btGlyph(bRow.modelData.icon); color: bRow.modelData.connected ? win.accent : win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18 }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            Text { text: bRow.modelData.name; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                            Text { text: (bRow.modelData.connected ? win.tr("net_connected", "Подключено") : (bRow.modelData.paired ? win.tr("net_paired", "Сопряжено") : win.tr("net_new_short", "Новое"))) + (bRow.modelData.battery >= 0 ? (" · 󰁹 " + bRow.modelData.battery + "%") : ""); color: bRow.modelData.connected ? win.accent : win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                        }
                                        PillBtn {
                                            btnH: 26; active: !bRow.modelData.connected
                                            text: bRow.modelData.connected ? win.tr("net_disconnect_short", "Откл") : (bRow.modelData.paired ? win.tr("net_connect_short", "Подкл") : win.tr("net_pair_short", "Пара"))
                                            onClicked: win.runNetAction(bRow.modelData.connected ? ["bt_disconnect", bRow.modelData.mac] : ["bt_connect", bRow.modelData.mac], bRow.modelData.name)
                                        }
                                        PillBtn { visible: bRow.modelData.paired; btnH: 26; danger: true; text: "󰆴"; onClicked: win.runNetAction(["bt_remove", bRow.modelData.mac], win.tr("common_removing", "Удаление...")) }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 4. УСТРОЙСТВА И ЗВУК
                        // =====================================================
                        Flickable {
                            visible: win.activeTab === "devices"
                            anchors.fill: parent; clip: true
                            contentWidth: width; contentHeight: devCol.implicitHeight
                            ColumnLayout {
                                id: devCol; width: parent.width; spacing: 12

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: audCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: audCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                                        Text { text: "󰕾  " + win.tr("dev_audio", "ЗВУК И МИКРОФОН"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            PillBtn { btnH: 28; text: win.volMuted ? "󰝟" : "󰕾"; active: win.volMuted; onClicked: { win.volMuted = !win.volMuted; win.sh("python3 " + JSON.stringify(win.settingsTool) + " toggle-mute sink") } }
                                            Text { text: win.tr("dev_output", "Вывод"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 74 }
                                            FlatSlider { Layout.fillWidth: true; lo: 0; hi: 100; step: 1; value: win.volPct; onMoved: (v, imm) => win.queueDevSlider("vol", Math.round(v), imm) }
                                            Text { text: win.volPct + "%"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            PillBtn { btnH: 28; text: win.micMuted ? "󰍭" : "󰍬"; active: win.micMuted; onClicked: { win.micMuted = !win.micMuted; win.sh("python3 " + JSON.stringify(win.settingsTool) + " toggle-mute source") } }
                                            Text { text: win.tr("dev_mic", "Микр."); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 74 }
                                            FlatSlider { Layout.fillWidth: true; lo: 0; hi: 100; step: 1; value: win.micPct; onMoved: (v, imm) => win.queueDevSlider("mic", Math.round(v), imm) }
                                            Text { text: win.micPct + "%"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight }
                                        }

                                        Flow {
                                            visible: win.audioSinks.length > 0
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: win.audioSinks
                                                delegate: PillBtn {
                                                    required property var modelData
                                                    btnH: 26; text: modelData.desc; active: !!modelData.default
                                                    onClicked: { win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-default-audio sink " + JSON.stringify(modelData.name)); win.reloadDevices() }
                                                }
                                            }
                                        }
                                    }
                                }

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: pwrCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: pwrCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                                        Text { text: "󰃠  " + win.tr("dev_display_power", "ЭКРАН И ПИТАНИЕ"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }

                                        RowLayout {
                                            visible: win.hasBacklight
                                            Layout.fillWidth: true; spacing: 8
                                            Text { text: win.tr("dev_brightness", "Яркость"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 80 }
                                            FlatSlider { Layout.fillWidth: true; lo: 5; hi: 100; step: 1; value: win.briPct; onMoved: (v, imm) => win.queueDevSlider("bri", Math.round(v), imm) }
                                            Text { text: win.briPct + "%"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true; Layout.preferredWidth: 42; horizontalAlignment: Text.AlignRight }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Text { Layout.fillWidth: true; text: win.tr("dev_power_profile", "Профиль питания") + (win.hasBattery ? (" · " + win.tr("dev_battery_status", "Батарея {pct}% ({status})", { pct: win.batPct, status: win.batStatus })) : " · " + win.tr("dev_ac", "Сеть (AC)")); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            PillBtn { btnH: 28; text: win.tr("power_eco", "Эко"); active: win.powerProfile === "power-saver"; onClicked: { win.powerProfile = "power-saver"; win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-power power-saver"); pwrRefreshTimer.restart() } }
                                            PillBtn { btnH: 28; text: win.tr("power_balanced", "Баланс"); active: win.powerProfile === "balanced"; onClicked: { win.powerProfile = "balanced"; win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-power balanced"); pwrRefreshTimer.restart() } }
                                            PillBtn { btnH: 28; text: win.tr("power_perf", "Макс"); active: win.powerProfile === "performance"; onClicked: { win.powerProfile = "performance"; win.sh("python3 " + JSON.stringify(win.settingsTool) + " set-power performance"); pwrRefreshTimer.restart() } }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: win.isMaterial ? "transparent" : "#1effffff" }

                                        Repeater {
                                            model: [
                                                { key: "powerAdaptiveHz",    lbl: win.tr("dev_adaptive_hz", "Адаптивная герцовка (Эко / Баланс / Макс)"), val: win.powerAdaptiveHz },
                                                { key: "powerVrr",           lbl: win.tr("dev_vrr", "Переменная частота (VRR / Adaptive-Sync)"),  val: win.powerVrr },
                                                { key: "powerEcoEffects",    lbl: win.tr("dev_eco_effects", "Отключать блюр и тени в режиме Эко"),        val: win.powerEcoEffects },
                                                { key: "powerEcoPauseMedia", lbl: win.tr("dev_eco_pause", "Пауза видеообоев в режиме Эко"),             val: win.powerEcoPauseMedia }
                                            ]
                                            delegate: RowLayout {
                                                id: pwrOptRow
                                                required property var modelData
                                                Layout.fillWidth: true
                                                spacing: 10

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: pwrOptRow.modelData.lbl
                                                    color: win.textMain
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                }

                                                Rectangle {
                                                    Layout.preferredWidth: 44
                                                    Layout.preferredHeight: 24
                                                    radius: 12
                                                    color: pwrOptRow.modelData.val ? win.accent : (win.isMaterial ? win.mixOpaque(0.54, 0.10) : "#2effffff")
                                                    Behavior on color { ColorAnimation { duration: 140 } }

                                                    Rectangle {
                                                        width: 18; height: 18; radius: 9
                                                        y: 3
                                                        x: pwrOptRow.modelData.val ? (parent.width - width - 3) : 3
                                                        color: pwrOptRow.modelData.val ? win.textOnAccent : "#ffffff"
                                                        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.setPowerPref(pwrOptRow.modelData.key, !pwrOptRow.modelData.val)
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: win.isMaterial ? "transparent" : "#1effffff" }

                                        Repeater {
                                            model: win.monitorsList
                                            delegate: Text {
                                                required property var modelData
                                                text: "󰍹 " + modelData.name + "  ·  " + modelData.width + "×" + modelData.height + "@" + modelData.refreshRate + "Hz  ·  scale " + modelData.scale
                                                color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                            }
                                        }
                                    }
                                }

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: inpCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: inpCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                                        Text { text: "󰌌  " + win.tr("dev_input", "КЛАВИАТУРА, МЫШЬ И ТАЧПАД"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            Text { text: win.tr("input_layout", "Раскладка"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 116 }
                                            TextField {
                                                id: kbLayoutField
                                                Layout.fillWidth: true; Layout.preferredHeight: 30
                                                text: win.inputCfg.kbLayout || "us,ua,ru"
                                                Binding { target: kbLayoutField; property: "text"; value: win.inputCfg.kbLayout || "us,ua,ru"; when: !kbLayoutField.activeFocus }
                                                color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                                leftPadding: 10; rightPadding: 10
                                                background: Rectangle { radius: win.ctrlRadius; color: "#320a0c12"; border.width: win.isMaterial ? 0 : 1; border.color: kbLayoutField.activeFocus ? win.accent : win.cardBorderColor }
                                                onAccepted: win.saveInputCfg({ kbLayout: kbLayoutField.text })
                                            }
                                            PillBtn { btnH: 30; active: true; text: win.tr("common_apply", "Применить"); onClicked: win.saveInputCfg({ kbLayout: kbLayoutField.text }) }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            Text { text: win.tr("input_switch", "Переключение"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 116 }
                                            PillBtn { Layout.fillWidth: true; btnH: 28; text: "Alt + Shift"; active: (win.inputCfg.kbOptions || "").indexOf("alt_shift") >= 0; onClicked: win.saveInputCfg({ kbOptions: "grp:alt_shift_toggle" }) }
                                            PillBtn { Layout.fillWidth: true; btnH: 28; text: "Win + Space"; active: (win.inputCfg.kbOptions || "").indexOf("win_space") >= 0; onClicked: win.saveInputCfg({ kbOptions: "grp:win_space_toggle" }) }
                                            PillBtn { Layout.fillWidth: true; btnH: 28; text: "Caps Lock"; active: (win.inputCfg.kbOptions || "").indexOf("caps_toggle") >= 0; onClicked: win.saveInputCfg({ kbOptions: "grp:caps_toggle" }) }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Text { text: win.tr("input_sensitivity", "Чувств. мыши"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; Layout.preferredWidth: 116 }
                                            FlatSlider {
                                                Layout.fillWidth: true; lo: -100; hi: 100; step: 5
                                                value: Math.round((Number(win.inputCfg.sensitivity) || 0) * 100)
                                                onMoved: (v, imm) => {
                                                    const sVal = Math.round(v) / 100.0
                                                    const nxt = Object.assign({}, win.inputCfg, { sensitivity: sVal })
                                                    win.inputCfg = nxt
                                                    if (imm) win.saveInputCfg({ sensitivity: sVal })
                                                }
                                            }
                                            Text {
                                                text: ((Number(win.inputCfg.sensitivity) || 0) > 0 ? "+" : "") + (Number(win.inputCfg.sensitivity) || 0).toFixed(2)
                                                color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                                Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight
                                            }
                                            PillBtn { btnH: 26; text: "0"; onClicked: win.saveInputCfg({ sensitivity: 0.0 }) }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 10
                                            Text { Layout.fillWidth: true; text: win.tr("input_natural", "Естественная прокрутка тачпада (natural_scroll)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            ToggleSwitch { checked: win.inputCfg.naturalScroll !== false; onToggled: v => win.saveInputCfg({ naturalScroll: v }) }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 10
                                            Text { Layout.fillWidth: true; text: win.tr("input_follow", "Фокус окна следует за курсором (follow_mouse)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            ToggleSwitch { checked: (win.inputCfg.followMouse !== 0); onToggled: v => win.saveInputCfg({ followMouse: v ? 1 : 0 }) }
                                        }
                                    }
                                }
                            }
                        }

                        // =====================================================
                        // 5. ИИ (Онлайн .env | Офлайн Ollama | Приватность)
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === "ai"
                            anchors.fill: parent
                            spacing: 10

                            CardBox {
                                id: aiMasterToggleCard
                                Layout.fillWidth: true; implicitHeight: aiMasterRow.implicitHeight + 20
                                RowLayout {
                                    id: aiMasterRow; anchors.fill: parent; anchors.margins: 10; spacing: 10
                                    Text { text: win.sonaraState.aiEnabled !== false ? "󰚩" : "󰅌"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18 }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 2
                                        Text { text: win.tr("ai_master_title", "ИИ-ассистент") + " · " + win.aiName + " (" + win.aiDaemon + ")"; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                        Text {
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                            text: win.sonaraState.aiEnabled !== false
                                                ? win.tr("ai_master_on_desc", "Включён · Буфер обмена и заметки доступны рядом с ИИ")
                                                : win.tr("ai_master_off_desc", "Выключен (демон остановлен) · Вместо ИИ открываются Буфер и Заметки")
                                            color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                        }
                                    }
                                    ToggleSwitch {
                                        checked: win.sonaraState.aiEnabled !== false
                                        onToggled: v => {
                                            win.patchState({ aiEnabled: v })
                                            win.showStatus(v ? win.tr("ai_turned_on", "ИИ-ассистент включён") : win.tr("ai_turned_off", "ИИ-ассистент выключен (вместо него — Буфер и Заметки)"), false)
                                            aiToggleRefreshTimer.restart()
                                        }
                                    }
                                }
                            }

                            CardBox {
                                visible: win.sonaraState.aiEnabled === false
                                Layout.fillWidth: true; implicitHeight: aiOffCol.implicitHeight + 24
                                ColumnLayout {
                                    id: aiOffCol; anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    Text { text: "󰅌  " + win.tr("ai_off_card_hdr", "Режим без ИИ активен"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                    Text {
                                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                                        text: win.tr("ai_off_card_body", "Фоновый демон ИИ остановлен и не запускается при входе в систему. Во всех 4 профилях его место занимают история буфера обмена (cliphist) и быстрые заметки. Включить ИИ обратно можно в любой момент переключателем выше.")
                                        color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                    }
                                }
                            }
                            Item { visible: win.sonaraState.aiEnabled === false; Layout.fillHeight: true }

                            RowLayout {
                                visible: win.sonaraState.aiEnabled !== false
                                Layout.fillWidth: true; spacing: 6
                                PillBtn { text: "󰌋 " + win.tr("ai_tab_online", "Онлайн (.env)"); active: win.aiSubTab === "online"; onClicked: win.aiSubTab = "online" }
                                PillBtn { text: "󰒋 " + win.tr("ai_tab_offline", "Офлайн (Ollama)"); active: win.aiSubTab === "offline"; onClicked: win.aiSubTab = "offline" }
                                PillBtn { text: "󰒃 " + win.tr("ai_tab_privacy", "Приватность"); active: win.aiSubTab === "privacy"; onClicked: win.aiSubTab = "privacy" }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: win.aiDaemon + ": " + (win.nitraState.state || "offline")
                                    color: (win.nitraState.state && win.nitraState.state !== "offline") ? "#50fa7b" : win.dim
                                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                }
                            }

                            // --- ОНЛАЙН (.env) ---
                            ColumnLayout {
                                visible: (win.sonaraState.aiEnabled !== false) && win.aiSubTab === "online"
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { Layout.fillWidth: true; text: win.envPath + "  " + win.tr("env_perms", "(права 0600, ключи скрыты)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; elide: Text.ElideMiddle }
                                    PillBtn { btnH: 28; active: true; text: "󰐕 " + win.tr("env_add_key", "Добавить ключ"); onClicked: { win.envAddOpen = true; envNameField.text = ""; envValField.text = ""; win.envRevealInput = false; Qt.callLater(() => envNameField.forceActiveFocus()) } }
                                    PillBtn { btnH: 28; text: "󰑓"; onClicked: win.reloadEnv() }
                                }

                                CardBox {
                                    id: recApiCard
                                    Layout.fillWidth: true
                                    implicitHeight: recApiCol.implicitHeight + 18

                                    ColumnLayout {
                                        id: recApiCol
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Text {
                                                text: "󰌆"
                                                color: win.accent
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: win.tr("api_rec_title", "Рекомендуемые бесплатные API-ключи (резерв от 429)")
                                                color: win.textMain
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                                elide: Text.ElideRight
                                            }
                                            PillBtn {
                                                btnH: 24; px: 10
                                                text: win.recApiExpanded ? ("󰅃 " + win.tr("common_hide", "Свернуть")) : ("󰅀 " + win.tr("common_show", "Показать"))
                                                onClicked: { win._recApiTouched = true; win.recApiExpanded = !win.recApiExpanded }
                                            }
                                        }

                                        ColumnLayout {
                                            visible: win.recApiExpanded
                                            Layout.fillWidth: true
                                            spacing: 5

                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: win.tr("api_rec_hint", "Добавь 2–3 ключа разных провайдеров: при лимите 429 демон автоматически переключится на резервный без пауз.")
                                                color: win.dim
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                            }

                                            Repeater {
                                                model: win.recApiProviders
                                                delegate: Rectangle {
                                                    id: recApiRow
                                                    required property var modelData
                                                    readonly property bool hasKey: win.hasEnvKey(modelData.envKey)
                                                    Layout.fillWidth: true
                                                    implicitHeight: 38
                                                    radius: win.ctrlRadius
                                                    color: win.isMaterial ? win.mixOpaque(0.76, 0.14) : "#220a0c12"
                                                    border.width: win.isMaterial ? 0 : 1
                                                    border.color: hasKey ? win.accentDim : win.cardBorderColor

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 10; anchors.rightMargin: 8
                                                        spacing: 8

                                                        Text {
                                                            text: recApiRow.hasKey ? "󰄬" : "○"
                                                            color: recApiRow.hasKey ? "#50fa7b" : win.dim
                                                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true; spacing: 0
                                                            Text {
                                                                Layout.fillWidth: true; elide: Text.ElideRight
                                                                text: recApiRow.modelData.name + "  ·  " + recApiRow.modelData.envKey
                                                                color: win.textMain
                                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true; elide: Text.ElideRight
                                                                text: win.tr(recApiRow.modelData.noteKey, recApiRow.modelData.noteEn)
                                                                color: win.dim
                                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9
                                                            }
                                                        }

                                                        PillBtn {
                                                            btnH: 24; px: 9
                                                            text: win.tr("api_get_btn", "Получить ↗")
                                                            onClicked: win.sh("xdg-open " + JSON.stringify(recApiRow.modelData.url) + " >/dev/null 2>&1 &")
                                                        }

                                                        PillBtn {
                                                            btnH: 24; px: 9
                                                            active: !recApiRow.hasKey
                                                            text: recApiRow.hasKey ? win.tr("common_edit", "Изменить") : ("+ " + win.tr("common_add", "Добавить"))
                                                            onClicked: win.openAddEnvModal(recApiRow.modelData.envKey)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                ListView {
                                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                                    model: win.envItems
                                    delegate: CardBox {
                                        id: eRow
                                        required property var modelData
                                        width: ListView.view.width; height: 50
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                            Text { text: eRow.modelData.isSecret ? "󰌋" : "󰘦"; color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 16 }
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 1
                                                Text { text: eRow.modelData.name; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                Text {
                                                    text: eRow.modelData.isSecret
                                                        ? ("••••••••••  (" + win.tr("chars_count", "{n} симв.", { n: eRow.modelData.length }) + ")")
                                                        : (eRow.modelData.value || win.tr("common_empty_value", "(пусто)"))
                                                    color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                                }
                                            }
                                            PillBtn {
                                                btnH: 26; text: win.tr("common_edit", "Изменить")
                                                onClicked: {
                                                    win.envAddOpen = true
                                                    envNameField.text = eRow.modelData.name
                                                    envValField.text = eRow.modelData.isSecret ? "" : (eRow.modelData.value || "")
                                                    win.envRevealInput = !eRow.modelData.isSecret
                                                    Qt.callLater(() => envValField.forceActiveFocus())
                                                }
                                            }
                                            PillBtn { btnH: 26; danger: true; text: "󰆴"; onClicked: win.deleteEnvVar(eRow.modelData.name) }
                                        }
                                    }
                                }
                            }

                            // --- ОФЛАЙН (OLLAMA) ---
                            ColumnLayout {
                                visible: (win.sonaraState.aiEnabled !== false) && win.aiSubTab === "offline"
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: 46
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        Rectangle { width: 8; height: 8; radius: 4; color: win.ollamaRunning ? "#50fa7b" : (win.ollamaInstalled ? "#ffcc66" : "#ff5555") }
                                        Text {
                                            Layout.fillWidth: true
                                            text: win.ollamaRunning
                                                ? (win.tr("ollama_running", "Ollama активна · {url}", { url: win.ollamaUrl }))
                                                : (win.ollamaInstalled ? win.tr("ollama_no_server", "Ollama установлена, но сервер не отвечает") : win.tr("ollama_missing", "Ollama не установлена (yay -S ollama / ollama-cuda)"))
                                            color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        }
                                        PillBtn { btnH: 26; text: "󰑓"; onClicked: win.reloadOllama() }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    TextField {
                                        id: ollamaPullField
                                        Layout.fillWidth: true; Layout.preferredHeight: 34
                                        placeholderText: win.tr("ollama_model_hint", "Имя модели для загрузки (напр. qwen2.5:7b, llama3.2-vision:11b)")
                                        placeholderTextColor: win.dim; color: win.textMain
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        leftPadding: 10; rightPadding: 10
                                        background: Rectangle { radius: win.ctrlRadius; color: win.cardFillColor; border.width: 1; border.color: ollamaPullField.activeFocus ? win.accent : win.cardBorderColor }
                                    }
                                    PillBtn {
                                        active: true; enabledBtn: win.ollamaRunning && !win.ollamaPulling
                                        text: win.ollamaPulling ? win.tr("common_loading", "Загрузка...") : "󰇚 " + win.tr("common_download", "Скачать")
                                        onClicked: win.startOllamaPull(ollamaPullField.text)
                                    }
                                }

                                CardBox {
                                    visible: win.ollamaPulling || win.ollamaPullStatus.length > 0
                                    Layout.fillWidth: true; implicitHeight: 40
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        Text { Layout.fillWidth: true; text: win.ollamaPullStatus + (win.ollamaPullPct >= 0 ? (" · " + win.ollamaPullPct + "%") : ""); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; elide: Text.ElideRight }
                                    }
                                }

                                ListView {
                                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                                    model: win.ollamaModels
                                    delegate: CardBox {
                                        id: omRow
                                        required property var modelData
                                        width: ListView.view.width; height: 50
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 1
                                                Text { text: omRow.modelData.name; color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                Text { text: omRow.modelData.sizeGb + " GB" + (omRow.modelData.quant ? (" · " + omRow.modelData.quant) : ""); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                            }
                                            PillBtn {
                                                btnH: 26; text: win.tr("ai_role_text", "Текст")
                                                active: win.aiModeCfg.ollamaTextModel === omRow.modelData.name
                                                onClicked: win.saveAiMode({ ollamaTextModel: omRow.modelData.name })
                                            }
                                            PillBtn {
                                                btnH: 26; text: "Vision"
                                                active: win.aiModeCfg.ollamaVisionModel === omRow.modelData.name
                                                onClicked: win.saveAiMode({ ollamaVisionModel: omRow.modelData.name })
                                            }
                                            PillBtn { btnH: 26; danger: true; text: "󰆴"; onClicked: win.removeOllamaModel(omRow.modelData.name) }
                                        }
                                    }
                                }
                            }

                            // --- ПРИВАТНОСТЬ И РЕЖИМЫ (ИИ-демон) ---
                            ColumnLayout {
                                visible: (win.sonaraState.aiEnabled !== false) && win.aiSubTab === "privacy"
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: privCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: privCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                                        Text { text: win.tr("ai_mode_title", "РЕЖИМ РАБОТЫ ПАМЯТИ И ТЕЛЕМЕТРИИ (ai_mode.json)"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            PillBtn { text: win.tr("ai_mode_normal", "Обычный (облако + локалка)"); active: win.aiModeCfg.mode === "normal"; onClicked: win.saveAiMode({ mode: "normal" }) }
                                            PillBtn { text: win.tr("ai_mode_cloud", "Только облако (без Ollama)"); active: win.aiModeCfg.mode === "cloud_only"; onClicked: win.saveAiMode({ mode: "cloud_only" }) }
                                            PillBtn { text: win.tr("ai_mode_private", "Приватный (гибрид)"); active: win.aiModeCfg.mode === "private"; onClicked: win.saveAiMode({ mode: "private" }) }
                                            PillBtn { text: win.tr("ai_mode_offline", "Только офлайн"); active: win.aiModeCfg.mode === "offline"; onClicked: win.saveAiMode({ mode: "offline" }) }
                                        }
                                        Text {
                                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                            text: {
                                                if (win.aiModeCfg.mode === "private") return win.tr("ai_desc_private", win.tr("ai_desc_private", "Telemetry, local records and [LOOK] stay local."))
                                                if (win.aiModeCfg.mode === "cloud_only") return win.tr("ai_desc_cloud", win.tr("ai_desc_cloud", "Cloud only, Ollama disabled."))
                                                if (win.aiModeCfg.mode === "offline") return win.tr("ai_desc_offline", win.tr("ai_desc_offline", "Offline only."))
                                                return win.tr("ai_desc_normal", win.tr("ai_desc_normal", "General telemetry and shared memory are available to both sides."))
                                            }
                                        }
                                        Rectangle { Layout.fillWidth: true; height: 1; color: win.cardBorderColor }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { Layout.fillWidth: true; text: win.tr("ai_unload_batt", "Выгружать локальную модель от батареи / power-saver (keep_alive: 0)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12 }
                                            ToggleSwitch { checked: win.aiModeCfg.unloadOnBattery !== false; onToggled: v => win.saveAiMode({ unloadOnBattery: v }) }
                                        }
                                    }
                                }

                                CardBox {
                                    Layout.fillWidth: true; implicitHeight: memCol.implicitHeight + 24
                                    onVisibleChanged: if (visible) win.reloadMemoryStats()
                                    ColumnLayout {
                                        id: memCol; anchors.fill: parent; anchors.margins: 12; spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Text {
                                                Layout.fillWidth: true
                                                text: "󰍛  " + win.tr("mem_title", "ПАМЯТЬ {name} (memory.db · {size} KB)", { name: win.aiName.toUpperCase(), size: win.memSizeKb.toFixed(1) })
                                                color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true
                                            }
                                            PillBtn { btnH: 26; enabledBtn: !win.memLoading; text: "󰑓 " + win.tr("common_refresh", "Обновить"); onClicked: win.reloadMemoryStats() }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                Column {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: "󰌾  " + win.tr("mem_local", "Локальная память (local)"); color: "#ffd166"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                    Text {
                                                        readonly property var ls: (win.memStats && win.memStats.local) ? win.memStats.local : ({ facts: 0, messages: 0, events: 0, game: 0 })
                                                        text: win.tr("mem_stats", "Факты: {facts}  ·  Сообщения: {messages}  ·  События: {events}  ·  Игры: {games}", { facts: ls.facts, messages: ls.messages, events: ls.events, games: ls.game })
                                                        color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                                    }
                                                }
                                                PillBtn {
                                                    btnH: 28; active: win.memClearScope === "local"
                                                    text: "󰆴 " + win.tr("notif_clear", "Очистить") + (win.memClearScope === "local" ? " ▾" : " ▸")
                                                    onClicked: win.memClearScope = (win.memClearScope === "local" ? "" : "local")
                                                }
                                            }
                                            RowLayout {
                                                visible: win.memClearScope === "local"
                                                Layout.fillWidth: true; spacing: 6
                                                Text { text: "󰆴 " + win.tr("notif_clear", "Очистить") + ":"; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                                PillBtn {
                                                    btnH: 26; px: 10; active: win.memConfirmKey === "local:facts"
                                                    text: win.memConfirmKey === "local:facts" ? win.tr("common_sure", "Точно?") : win.tr("mem_facts", "Факты")
                                                    onClicked: win.requestMemoryClear("local", "facts")
                                                }
                                                PillBtn {
                                                    btnH: 26; px: 10; active: win.memConfirmKey === "local:messages"
                                                    text: win.memConfirmKey === "local:messages" ? win.tr("common_sure", "Точно?") : win.tr("mem_messages", "Сообщения")
                                                    onClicked: win.requestMemoryClear("local", "messages")
                                                }
                                                PillBtn {
                                                    btnH: 26; px: 10; danger: true; active: win.memConfirmKey === "local:all"
                                                    text: win.memConfirmKey === "local:all" ? win.tr("common_sure", "Точно?") : win.tr("pkg_filter_all", "Все")
                                                    onClicked: win.requestMemoryClear("local", "all")
                                                }
                                                Item { Layout.fillWidth: true }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: win.cardBorderColor }

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                Column {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: "󰅟  " + win.tr("mem_shared", "Общая память (shared)"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; font.bold: true }
                                                    Text {
                                                        readonly property var ss: (win.memStats && win.memStats.shared) ? win.memStats.shared : ({ facts: 0, messages: 0, events: 0, game: 0 })
                                                        text: win.tr("mem_stats", "Факты: {facts}  ·  Сообщения: {messages}  ·  События: {events}  ·  Игры: {games}", { facts: ss.facts, messages: ss.messages, events: ss.events, games: ss.game })
                                                        color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                                                    }
                                                }
                                                PillBtn {
                                                    btnH: 28; active: win.memClearScope === "shared"
                                                    text: "󰆴 " + win.tr("notif_clear", "Очистить") + (win.memClearScope === "shared" ? " ▾" : " ▸")
                                                    onClicked: win.memClearScope = (win.memClearScope === "shared" ? "" : "shared")
                                                }
                                            }
                                            RowLayout {
                                                visible: win.memClearScope === "shared"
                                                Layout.fillWidth: true; spacing: 6
                                                Text { text: "󰆴 " + win.tr("notif_clear", "Очистить") + ":"; color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                                PillBtn {
                                                    btnH: 26; px: 10; active: win.memConfirmKey === "shared:facts"
                                                    text: win.memConfirmKey === "shared:facts" ? win.tr("common_sure", "Точно?") : win.tr("mem_facts", "Факты")
                                                    onClicked: win.requestMemoryClear("shared", "facts")
                                                }
                                                PillBtn {
                                                    btnH: 26; px: 10; active: win.memConfirmKey === "shared:messages"
                                                    text: win.memConfirmKey === "shared:messages" ? win.tr("common_sure", "Точно?") : win.tr("mem_messages", "Сообщения")
                                                    onClicked: win.requestMemoryClear("shared", "messages")
                                                }
                                                PillBtn {
                                                    btnH: 26; px: 10; danger: true; active: win.memConfirmKey === "shared:all"
                                                    text: win.memConfirmKey === "shared:all" ? win.tr("common_sure", "Точно?") : win.tr("pkg_filter_all", "Все")
                                                    onClicked: win.requestMemoryClear("shared", "all")
                                                }
                                                Item { Layout.fillWidth: true }
                                            }
                                        }
                                    }
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }

                        // =====================================================
                        // 6. СИСТЕМА
                        // =====================================================
                        ColumnLayout {
                            visible: win.activeTab === "system"
                            anchors.fill: parent
                            spacing: 12

                            CardBox {
                                Layout.fillWidth: true; implicitHeight: langCol.implicitHeight + 24
                                ColumnLayout {
                                    id: langCol; anchors.fill: parent; anchors.margins: 12; spacing: 10
                                    Text { text: "󰗊  " + win.tr("settings_language", "Язык интерфейса"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        Repeater {
                                            model: win.availableLocales
                                            delegate: PillBtn {
                                                required property var modelData
                                                text: modelData.label
                                                active: win.langCode === modelData.code
                                                onClicked: win.setLanguage(modelData.code)
                                            }
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: win.tr("meta_greeting", "")
                                        visible: text.length > 0
                                        color: win.accent
                                        opacity: 0.88
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                    }
                                }
                            }

                            CardBox {
                                Layout.fillWidth: true; implicitHeight: srcCol.implicitHeight + 24
                                ColumnLayout {
                                    id: srcCol; anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    Text { text: "󰏗  " + win.tr("ws_source", "Источник каталога Мастерской"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField {
                                            id: wsUrlField
                                            Layout.fillWidth: true; Layout.preferredHeight: 32
                                            text: win.catalogIndexUrl
                                            Binding { target: wsUrlField; property: "text"; value: win.catalogIndexUrl; when: !wsUrlField.activeFocus }
                                            color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                            background: Rectangle { radius: win.ctrlRadius; color: "#320a0c12"; border.width: 1; border.color: wsUrlField.activeFocus ? win.accent : win.cardBorderColor }
                                        }
                                        PillBtn { btnH: 32; active: true; text: win.tr("common_save", "Сохранить"); onClicked: { workshopUrlProc.command = ["python3", win.settingsTool, "set-workshop-url", wsUrlField.text]; workshopUrlProc.running = true } }
                                        PillBtn { btnH: 32; text: win.tr("common_reset", "Сброс"); onClicked: { workshopUrlProc.command = ["python3", win.settingsTool, "set-workshop-url", ""]; workshopUrlProc.running = true } }
                                    }
                                }
                            }

                            CardBox {
                                Layout.fillWidth: true; implicitHeight: infoCol.implicitHeight + 24
                                ColumnLayout {
                                    id: infoCol; anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    Text { text: "󰋼  " + win.tr("sys_paths", "Пути Sonara"); color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                                    Text { text: win.tr("sys_path_shell", "Оболочка: ~/.config/quickshell/ (core/ + profiles/)"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                                    Text { text: win.tr("sys_path_state", "Состояние: ~/.config/sonara/state.json  ·  Палитра: ~/.cache/sonara/colors.scss"); color: win.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11 }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }

            // ===== МОДАЛКА ПАРОЛЯ WI-FI =====
            Rectangle {
                visible: win.wifiPassOpen; anchors.fill: parent; radius: win.winRadius; color: "#cc05060c"; z: 30
                MouseArea { anchors.fill: parent; onClicked: win.wifiPassOpen = false }
                CardBox {
                    anchors.centerIn: parent; width: 380; height: wpCol.implicitHeight + 28
                    border.color: win.accent; border.width: 1.5
                    MouseArea { anchors.fill: parent }
                    ColumnLayout {
                        id: wpCol; anchors.fill: parent; anchors.margins: 14; spacing: 10
                        Text { text: "󰌾  " + win.tr("net_pass_for", "Пароль для {name}", { name: win.wifiPassSsid }); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            TextField {
                                id: wifiPassField; Layout.fillWidth: true; Layout.preferredHeight: 34
                                echoMode: win.showWifiPass ? TextInput.Normal : TextInput.Password
                                color: win.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                background: Rectangle { radius: win.ctrlRadius; color: "#440a0c12"; border.width: 1; border.color: wifiPassField.activeFocus ? win.accent : win.cardBorderColor }
                                onAccepted: win.submitWifiPass()
                            }
                            PillBtn { btnH: 34; text: win.showWifiPass ? "󰈉" : "󰈈"; onClicked: win.showWifiPass = !win.showWifiPass }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            PillBtn { Layout.fillWidth: true; text: win.tr("common_cancel", "Отмена"); onClicked: win.wifiPassOpen = false }
                            PillBtn { Layout.fillWidth: true; active: true; text: win.tr("net_connect", "Подключить"); onClicked: win.submitWifiPass() }
                        }
                    }
                }
            }

            // ===== МОДАЛКА ДОБАВЛЕНИЯ / РЕДАКТИРОВАНИЯ КЛЮЧА .env =====
            Rectangle {
                visible: win.envAddOpen; anchors.fill: parent; radius: win.winRadius; color: "#cc05060c"; z: 30
                MouseArea { anchors.fill: parent; onClicked: win.envAddOpen = false }
                CardBox {
                    anchors.centerIn: parent; width: 440; height: evCol.implicitHeight + 28
                    border.color: win.accent; border.width: 1.5
                    MouseArea { anchors.fill: parent }
                    ColumnLayout {
                        id: evCol; anchors.fill: parent; anchors.margins: 14; spacing: 10
                        Text { text: "󰌋  " + win.tr("env_var_title", "Переменная в ~/.local/share/nitra/.env"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                        TextField {
                            id: envNameField; Layout.fillWidth: true; Layout.preferredHeight: 34
                            placeholderText: win.tr("env_name_hint", "Имя (напр. GOOGLE_API_KEY, GROQ_API_KEY)")
                            placeholderTextColor: win.dim; color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                            background: Rectangle { radius: win.ctrlRadius; color: "#440a0c12"; border.width: 1; border.color: envNameField.activeFocus ? win.accent : win.cardBorderColor }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            TextField {
                                id: envValField; Layout.fillWidth: true; Layout.preferredHeight: 34
                                echoMode: win.envRevealInput ? TextInput.Normal : TextInput.Password
                                placeholderText: win.tr("env_value_hint", "Новое значение ключа...")
                                placeholderTextColor: win.dim; color: win.textMain
                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                background: Rectangle { radius: win.ctrlRadius; color: "#440a0c12"; border.width: 1; border.color: envValField.activeFocus ? win.accent : win.cardBorderColor }
                                onAccepted: win.saveEnvVar(envNameField.text, envValField.text)
                            }
                            PillBtn { btnH: 34; text: win.envRevealInput ? "󰈉" : "󰈈"; onClicked: win.envRevealInput = !win.envRevealInput }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            PillBtn { Layout.fillWidth: true; text: win.tr("common_cancel", "Отмена"); onClicked: win.envAddOpen = false }
                            PillBtn { Layout.fillWidth: true; active: true; text: win.tr("common_save", "Сохранить"); onClicked: win.saveEnvVar(envNameField.text, envValField.text) }
                        }
                    }
                }
            }

            // ===== РЕЗЕРВНАЯ МОДАЛКА ИМПОРТА ОБОЕВ (если нет kdialog/zenity) =====
            Rectangle {
                visible: win.importModalOpen; anchors.fill: parent; radius: win.winRadius; color: "#cc05060c"; z: 30
                MouseArea { anchors.fill: parent; onClicked: win.importModalOpen = false }
                CardBox {
                    anchors.centerIn: parent; width: 460; height: impCol.implicitHeight + 28
                    border.color: win.accent; border.width: 1.5
                    MouseArea { anchors.fill: parent }
                    ColumnLayout {
                        id: impCol; anchors.fill: parent; anchors.margins: 14; spacing: 10
                        Text { text: win.importModalKind === "vid" ? "󰕧  " + win.tr("import_path_vid", "Путь к видеофайлу") : "󰋩  " + win.tr("import_path_img", "Путь к изображению"); color: win.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true }
                        TextField {
                            id: importPathField; Layout.fillWidth: true; Layout.preferredHeight: 34
                            placeholderText: win.tr("import_path_hint", "/home/.../file.png или .mp4")
                            placeholderTextColor: win.dim; color: win.textMain
                            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                            background: Rectangle { radius: win.ctrlRadius; color: "#440a0c12"; border.width: 1; border.color: importPathField.activeFocus ? win.accent : win.cardBorderColor }
                            onAccepted: win.submitImportPath(win.importModalKind, importPathField.text)
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            PillBtn { Layout.fillWidth: true; text: win.tr("common_cancel", "Отмена"); onClicked: win.importModalOpen = false }
                            PillBtn { Layout.fillWidth: true; active: true; text: win.tr("common_import", "Импортировать"); onClicked: win.submitImportPath(win.importModalKind, importPathField.text) }
                        }
                    }
                }
            }
        }
    }
}
