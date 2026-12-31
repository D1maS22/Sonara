import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    id: pane

    property alias text: codeEdit.text
    readonly property bool editorFocused: codeEdit.activeFocus || findInput.activeFocus || replaceInput.activeFocus
    function clearFocus() { findOpen = false; defOpen = false; codeEdit.focus = false; findInput.focus = false; replaceInput.focus = false }
    readonly property int lineCount: Math.max(1, codeEdit.lineCount)

    property string fileName: "main.qml"
    property bool sandboxSafe: true
    property bool autoReload: false
    property bool syntaxEnabled: true
    property int fontSize: 12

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
    property color accentDim: "#40d8a6ff"
    property color dim: "#c5c6d0"
    property color textMain: "#e6e8f2"
    property color textOnAccent: "#0d0f16"
    property color borderColor: "#28ffffff"

    signal codeEdited()
    signal reloadRequested()
    signal saveRequested()

    property string editorMode: "vscode"       // "vscode" | "vim"
    property string vimState: "NORMAL"         // "NORMAL" | "INSERT" | "VISUAL" | "V-LINE" | "CMD"
    property string vimPending: ""
    property string vimCountBuf: ""
    property bool vimWaitingReplace: false
    property string vimYank: ""
    property bool vimYankLinewise: false
    property int vimVisualAnchor: 0
    property int vimVisualCursor: 0
    property string vimCmdText: ""
    readonly property bool isVim: editorMode === "vim"
    readonly property bool vimBlockCursor: isVim && (vimState === "NORMAL" || vimState === "VISUAL" || vimState === "V-LINE")

    signal openExternalNvim()

    // === DEFINITION ENGINE (Go to Definition / Peek Definition / Jump Back) ===
    property bool defOpen: false
    property string defTitle: ""
    property string defKind: ""
    property string defSource: ""
    property int defLine: -1
    property string defBody: ""
    property var jumpStack: []

    readonly property var _apiDefs: ({
        bars:              { kind: "CANVAS_API", sig: "property var bars: []", desc: tr("studio_capi_bars", "Array of 32 CAVA audio spectrum bars in 0.0 .. 1.0 range (~40–60 FPS).") },
        accent:            { kind: "CANVAS_API", sig: "property color accent", desc: tr("studio_capi_accent", "Current Matugen / Sonara palette accent color.") },
        bg:                { kind: "CANVAS_API", sig: "property color bg", desc: tr("studio_capi_bg", "Base dark background color of the active Matugen theme.") },
        cursorX:           { kind: "CANVAS_API", sig: "property real cursorX", desc: tr("studio_capi_cursorX", "Cursor X coordinate on canvas (0 .. width).") },
        cursorY:           { kind: "CANVAS_API", sig: "property real cursorY", desc: tr("studio_capi_cursorY", "Cursor Y coordinate on canvas (0 .. height).") },
        cursorActive:      { kind: "CANVAS_API", sig: "property bool cursorActive", desc: tr("studio_capi_cursorActive", "true when the cursor is over the canvas and inputMode !== 'off'.") },
        clickX:            { kind: "CANVAS_API v1.1", sig: "property real clickX", desc: tr("studio_capi_clickX", "X coordinate of the last click on canvas (in Hover + clicks mode).") },
        clickY:            { kind: "CANVAS_API v1.1", sig: "property real clickY", desc: tr("studio_capi_clickY", "Y coordinate of the last click on canvas.") },
        clickButton:       { kind: "CANVAS_API v1.1", sig: "property int clickButton", desc: tr("studio_capi_clickButton", "Mouse button: 1 = LMB, 2 = RMB, 3 = MMB.") },
        clickSeq:          { kind: "CANVAS_API v1.1", sig: "property int clickSeq", desc: tr("studio_capi_clickSeq", "Monotonic click counter. Subscribe via onClickSeqChanged: { ... }.") },
        inputMode:         { kind: "CANVAS_API v1.1", sig: "property string inputMode", desc: tr("studio_capi_inputMode", "Canvas cursor mode: 'off' | 'hover' | 'clicks' (from canvas settings).") },
        winRects:          { kind: "CANVAS_API", sig: "property var winRects: []", desc: tr("studio_capi_winRects", "Array of open windows on the current workspace: [{ x, y, w, h, title, focused }].") },
        worldX:            { kind: "CANVAS_API", sig: "property real worldX", desc: tr("studio_capi_worldX", "Smooth X position in the 3×3 workspace grid (-1 .. +1) for parallax.") },
        worldY:            { kind: "CANVAS_API", sig: "property real worldY", desc: tr("studio_capi_worldY", "Smooth Y position in the 3×3 workspace grid (-1 .. +1) for parallax.") },
        frameInsets:       { kind: "CANVAS_API", sig: "property var frameInsets", desc: tr("studio_capi_frameInsets", "Active profile panel insets: { l, r, t, b }.") },
        perches:           { kind: "CANVAS_API v1.1", sig: "property var perches: []", desc: tr("studio_capi_perches", "Shell landing perches: [{ id, xStart, xEnd, y, kind }].") },
        profileName:       { kind: "CANVAS_API v1.1", sig: "property string profileName", desc: tr("studio_capi_profileName", "Active profile name: 'chroma-stack' | 'quad-frame' | 'flux-dial' | 'cyber-hud'.") },
        activeWin:         { kind: "CANVAS_API v1.1", sig: "property string activeWin", desc: tr("studio_capi_activeWin", "Active window title (e.g. to react to YouTube/video).") },
        inFullscreen:      { kind: "CANVAS_API v1.1", sig: "property bool inFullscreen", desc: tr("studio_capi_inFullscreen", "true when a fullscreen window is active.") },
        aiState:           { kind: "CANVAS_API v1.1", sig: "property var aiState", desc: tr("studio_capi_aiState", "AI daemon <hostname>d state: { state, live, event, event_seq }.") },
        aiEnabled:         { kind: "CANVAS_API v1.1", sig: "property bool aiEnabled", desc: tr("studio_capi_aiEnabled", "false in --no-ai mode (hides AI elements).") },
        cfg:               { kind: "CANVAS_API", sig: "property var cfg: ({})", desc: tr("studio_capi_cfg", "User scene settings values from manifest.json.") },
        paused:            { kind: "CANVAS_API", sig: "property bool paused", desc: tr("studio_capi_paused", "true during eco-pause / occlusion — stop timers to save battery.") },
        onBattery:         { kind: "CANVAS_API", sig: "property bool onBattery", desc: tr("studio_capi_onBattery", "true when running on battery power.") },
        powerProfile:      { kind: "CANVAS_API", sig: "property string powerProfile", desc: tr("studio_capi_powerProfile", "Power profile: 'power-saver' | 'balanced' | 'performance'.") },
        foregroundOverlay: { kind: "CANVAS_API v1.1", sig: "property Component foregroundOverlay", desc: tr("studio_capi_fgOverlay", "QML Component rendered above windows (e.g. chibi on window roof).") },
        foregroundHitRect: { kind: "CANVAS_API v1.1", sig: "property rect foregroundHitRect", desc: tr("studio_capi_fgHitRect", "Interactive click area for foregroundOverlay (Wayland mask).") }
    })

    function wordAtPosition(pos) {
        const s = codeEdit.text
        if (!s || s.length === 0) return ""
        let p = Math.max(0, Math.min(s.length - 1, pos))
        if (!/[A-Za-z0-9_]/.test(s[p]) && p > 0 && /[A-Za-z0-9_]/.test(s[p - 1])) p -= 1
        if (!/[A-Za-z0-9_]/.test(s[p])) return ""
        let a = p, b = p + 1
        while (a > 0 && /[A-Za-z0-9_]/.test(s[a - 1])) a--
        while (b < s.length && /[A-Za-z0-9_]/.test(s[b])) b++
        return s.slice(a, b)
    }

    function extractDefSnippet(lines, startIdx) {
        const out = []
        let depth = 0
        let seenBrace = false
        const maxLines = Math.min(lines.length, startIdx + 12)
        for (let i = startIdx; i < maxLines; i++) {
            const ln = lines[i]
            out.push((i + 1) + " | " + ln)
            for (let k = 0; k < ln.length; k++) {
                if (ln[k] === "{") { depth++; seenBrace = true }
                else if (ln[k] === "}") depth--
            }
            if (seenBrace && depth <= 0) break
            if (!seenBrace && i >= startIdx + 2) break
        }
        return out.join("\n")
    }

    function findDefinition(sym) {
        if (!sym || sym.length === 0) return null
        const lines = codeEdit.text.split("\n")
        const esc = sym.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
        const patterns = [
            { kind: "function",  re: new RegExp("^\\s*function\\s+" + esc + "\\s*\\(") },
            { kind: "component", re: new RegExp("^\\s*component\\s+" + esc + "\\s*:") },
            { kind: "signal",    re: new RegExp("^\\s*signal\\s+" + esc + "\\b") },
            { kind: "property",  re: new RegExp("^\\s*(?:readonly\\s+|required\\s+|default\\s+)?property\\s+[A-Za-z0-9_.<>]+\\s+" + esc + "\\s*:") },
            { kind: "id",        re: new RegExp("^\\s*id\\s*:\\s*" + esc + "\\b") },
            { kind: "variable",  re: new RegExp("^\\s*(?:const|let|var)\\s+" + esc + "\\b") }
        ]

        let localHit = null
        for (let p = 0; p < patterns.length && !localHit; p++) {
            for (let i = 0; i < lines.length; i++) {
                if (patterns[p].re.test(lines[i])) {
                    const snippetStart = (patterns[p].kind === "id" && i > 0) ? (i - 1) : i
                    localHit = {
                        name: sym,
                        kind: patterns[p].kind,
                        line: i + 1,
                        source: pane.fileName + ":" + (i + 1),
                        body: extractDefSnippet(lines, snippetStart)
                    }
                    break
                }
            }
        }

        const api = _apiDefs[sym]
        if (localHit && api) {
            localHit.kind = localHit.kind + " · " + api.kind
            localHit.body = "// " + api.desc + "\n" + localHit.body
            return localHit
        }
        if (localHit) return localHit
        if (api) {
            return {
                name: sym,
                kind: api.kind,
                line: -1,
                source: "CANVAS_API.md",
                body: api.sig + "\n// " + api.desc
            }
        }
        return null
    }

    function peekDefinitionAt(pos, explicitSym) {
        const sym = explicitSym || wordAtPosition(pos)
        if (!sym) {
            defTitle = pane.tr("studio_def_no_sym", "No symbol under cursor")
            defKind = "info"
            defSource = ""
            defLine = -1
            defBody = pane.tr("studio_def_hint", "// Place the cursor on a function, property, or CANVAS_API variable and press F12 / Alt+F12 / K")
            defOpen = true
            return
        }
        const hit = findDefinition(sym)
        if (!hit) {
            defTitle = sym
            defKind = pane.tr("studio_def_not_found", "not found")
            defSource = pane.fileName
            defLine = -1
            defBody = pane.tr("studio_def_missing", "// Definition for '{sym}' not found in this file or CANVAS_API v1.1", { sym: sym })
            defOpen = true
            return
        }
        defTitle = hit.name
        defKind = hit.kind
        defSource = hit.source
        defLine = hit.line
        defBody = hit.body
        defOpen = true
    }

    function gotoDefinitionAt(pos, explicitSym) {
        const sym = explicitSym || wordAtPosition(pos)
        const hit = findDefinition(sym)
        if (!hit) {
            peekDefinitionAt(pos, sym)
            return
        }
        if (hit.line > 0 && hit.line !== curLine) {
            const st = jumpStack.slice(-19)
            st.push(codeEdit.cursorPosition)
            jumpStack = st
            gotoLineNumber(hit.line)
            defOpen = false
        } else {
            defTitle = hit.name
            defKind = hit.kind
            defSource = hit.source
            defLine = hit.line
            defBody = hit.body
            defOpen = true
        }
    }

    function jumpBack() {
        if (!jumpStack || jumpStack.length === 0) return
        const st = jumpStack.slice(0)
        const prevPos = st.pop()
        jumpStack = st
        codeEdit.cursorPosition = Math.max(0, Math.min(codeEdit.text.length, prevPos))
        ensureCursorVisible()
    }

    function setEditorMode(mode) {
        editorMode = (mode === "vim") ? "vim" : "vscode"
        vimState = "NORMAL"
        vimPending = ""
        vimCountBuf = ""
        vimWaitingReplace = false
        vimCmdText = ""
        if (editorMode === "vim") codeEdit.deselect()
        codeEdit.forceActiveFocus()
    }

    function handleEscape() {
        if (defOpen) { defOpen = false; codeEdit.forceActiveFocus(); return true }
        if (findOpen) { findOpen = false; codeEdit.forceActiveFocus(); return true }
        if (!isVim) return false
        if (vimState === "CMD") {
            vimState = "NORMAL"; vimCmdText = ""; vimPending = ""; vimCountBuf = ""; vimWaitingReplace = false
            codeEdit.forceActiveFocus()
            return true
        }
        if (vimState === "INSERT") {
            vimState = "NORMAL"; vimPending = ""; vimCountBuf = ""; vimWaitingReplace = false
            if (codeEdit.cursorPosition > 0 && curCol > 1) codeEdit.cursorPosition -= 1
            codeEdit.deselect()
            codeEdit.forceActiveFocus()
            return true
        }
        if (vimState === "VISUAL" || vimState === "V-LINE") {
            vimState = "NORMAL"; vimPending = ""; vimCountBuf = ""; vimWaitingReplace = false
            codeEdit.deselect()
            codeEdit.cursorPosition = Math.max(0, Math.min(codeEdit.text.length, vimVisualCursor))
            codeEdit.forceActiveFocus()
            return true
        }
        if (vimPending !== "" || vimCountBuf !== "" || vimWaitingReplace) {
            vimPending = ""; vimCountBuf = ""; vimWaitingReplace = false
            return true
        }
        return false
    }

    function gotoLineNumber(lineNum) {
        const lines = codeEdit.text.split("\n")
        const target = Math.max(1, Math.min(lines.length, lineNum))
        let pos = 0
        for (let i = 0; i < target - 1; i++) pos += lines[i].length + 1
        vimMovePos(pos)
    }

    function vimLineBoundsForRange(posA, posB) {
        const s = codeEdit.text
        const lo = Math.min(posA, posB)
        const hi = Math.max(posA, posB)
        const b1 = lineBoundsAt(lo)
        const b2 = lineBoundsAt(hi)
        const endIncl = (b2.end < s.length && s[b2.end] === "\n") ? (b2.end + 1) : b2.end
        return { start: b1.start, end: endIncl, endNoNl: b2.end }
    }

    function vimUpdateVisualSelection(curPos) {
        const s = codeEdit.text
        const c = Math.max(0, Math.min(s.length, curPos))
        vimVisualCursor = c
        if (vimState === "V-LINE") {
            const rg = vimLineBoundsForRange(vimVisualAnchor, c)
            codeEdit.select(rg.start, rg.end)
        } else if (vimState === "VISUAL") {
            if (c >= vimVisualAnchor) {
                codeEdit.select(vimVisualAnchor, Math.min(s.length, c + 1))
            } else {
                codeEdit.select(c, Math.min(s.length, vimVisualAnchor + 1))
            }
        }
    }

    function vimMovePos(nextPos) {
        const clamped = Math.max(0, Math.min(codeEdit.text.length, nextPos))
        if (vimState === "VISUAL" || vimState === "V-LINE") {
            vimUpdateVisualSelection(clamped)
        } else {
            codeEdit.deselect()
            codeEdit.cursorPosition = clamped
        }
        ensureCursorVisible()
    }

    function vimCurrentPos() {
        return (vimState === "VISUAL" || vimState === "V-LINE") ? vimVisualCursor : codeEdit.cursorPosition
    }

    function vimLineColOf(pos) {
        const s = codeEdit.text
        const p = Math.max(0, Math.min(s.length, pos))
        const before = s.slice(0, p)
        const nl = before.lastIndexOf("\n")
        let lineIdx = 0
        for (let i = 0; i < before.length; i++) if (before[i] === "\n") lineIdx++
        return { lineIdx: lineIdx, colIdx: (nl < 0 ? p : (p - nl - 1)) }
    }

    function vimMoveVertical(delta) {
        const lines = codeEdit.text.split("\n")
        const lc = vimLineColOf(vimCurrentPos())
        const target = Math.max(0, Math.min(lines.length - 1, lc.lineIdx + delta))
        const maxCol = (vimState === "INSERT") ? lines[target].length : Math.max(0, lines[target].length - 1)
        const col = Math.min(lc.colIdx, maxCol)
        let pos = 0
        for (let i = 0; i < target; i++) pos += lines[i].length + 1
        vimMovePos(pos + col)
    }

    function _vimCharClass(c) {
        if (!c || /\s/.test(c)) return 0
        if (/[A-Za-z0-9_А-Яа-яЁёІіЇїЄєҐґ]/.test(c)) return 1
        return 2
    }

    function vimNextWordPos(pos) {
        const s = codeEdit.text
        const n = s.length
        let i = Math.max(0, Math.min(n, pos))
        if (i >= n) return n
        const cls = _vimCharClass(s[i])
        if (cls !== 0) {
            while (i < n && _vimCharClass(s[i]) === cls) i++
        }
        while (i < n && /\s/.test(s[i])) i++
        return i
    }

    function vimWordEndPos(pos) {
        const s = codeEdit.text
        const n = s.length
        let i = Math.min(n - 1, pos + 1)
        if (i < 0) return 0
        while (i < n && /\s/.test(s[i])) i++
        if (i >= n) return Math.max(0, n - 1)
        const cls = _vimCharClass(s[i])
        while (i + 1 < n && _vimCharClass(s[i + 1]) === cls) i++
        return i
    }

    function vimPrevWordPos(pos) {
        const s = codeEdit.text
        let i = Math.max(0, pos - 1)
        while (i > 0 && /\s/.test(s[i])) i--
        if (i <= 0) return 0
        const cls = _vimCharClass(s[i])
        while (i > 0 && _vimCharClass(s[i - 1]) === cls) i--
        return i
    }

    function vimMatchBracket(pos) {
        const s = codeEdit.text
        const b = lineBoundsAt(pos)
        const pairsOpen = { "(": ")", "[": "]", "{": "}" }
        const pairsClose = { ")": "(", "]": "[", "}": "{" }
        let start = pos
        while (start < b.end && !pairsOpen[s[start]] && !pairsClose[s[start]]) start++
        if (start >= b.end) return -1
        const ch = s[start]
        if (pairsOpen[ch]) {
            const target = pairsOpen[ch]
            let depth = 0
            for (let i = start; i < s.length; i++) {
                if (s[i] === ch) depth++
                else if (s[i] === target) { depth--; if (depth === 0) return i }
            }
        } else if (pairsClose[ch]) {
            const target = pairsClose[ch]
            let depth = 0
            for (let i = start; i >= 0; i--) {
                if (s[i] === ch) depth++
                else if (s[i] === target) { depth--; if (depth === 0) return i }
            }
        }
        return -1
    }

    function vimDeleteLines(count, yankOnly, enterInsert) {
        const s = codeEdit.text
        const cnt = Math.max(1, count || 1)
        const b1 = lineBoundsAt(vimCurrentPos())
        let endPos = b1.end
        let rem = cnt - 1
        while (rem > 0 && endPos < s.length) {
            const nxt = lineBoundsAt(Math.min(s.length, endPos + 1))
            endPos = nxt.end
            rem--
        }
        vimYank = s.slice(b1.start, endPos) + "\n"
        vimYankLinewise = true
        if (yankOnly) {
            codeEdit.deselect()
            return
        }
        if (enterInsert) {
            const m = s.slice(b1.start, b1.end).match(/^(\s*)/)
            const ind = m ? m[1] : ""
            codeEdit.remove(b1.start, endPos)
            if (ind.length > 0) codeEdit.insert(b1.start, ind)
            codeEdit.cursorPosition = b1.start + ind.length
            vimState = "INSERT"
            ensureCursorVisible()
            return
        }
        let delStart = b1.start
        let delEnd = endPos
        if (delEnd < s.length && s[delEnd] === "\n") delEnd += 1
        else if (delStart > 0 && s[delStart - 1] === "\n") delStart -= 1
        codeEdit.remove(delStart, delEnd)
        const ns = codeEdit.text
        const nextPos = Math.min(b1.start, Math.max(0, ns.length - 1))
        const nb = lineBoundsAt(nextPos)
        const m2 = ns.slice(nb.start, nb.end).match(/^(\s*)/)
        codeEdit.cursorPosition = Math.min(nb.end, nb.start + (m2 ? m2[1].length : 0))
        ensureCursorVisible()
    }

    function vimDeleteLine(yankOnly) {
        vimDeleteLines(1, yankOnly, false)
    }

    function vimPaste(before) {
        if (!vimYank) return
        const s = codeEdit.text
        const pos = vimCurrentPos()
        if (vimYankLinewise || vimYank.endsWith("\n")) {
            const payload = vimYank.endsWith("\n") ? vimYank.slice(0, -1) : vimYank
            const b = lineBoundsAt(pos)
            if (before) {
                codeEdit.insert(b.start, payload + "\n")
                const m = payload.match(/^(\s*)/)
                codeEdit.cursorPosition = b.start + (m ? m[1].length : 0)
            } else {
                codeEdit.insert(b.end, "\n" + payload)
                const m = payload.match(/^(\s*)/)
                codeEdit.cursorPosition = b.end + 1 + (m ? m[1].length : 0)
            }
        } else {
            const insAt = before ? pos : Math.min(s.length, (pos < s.length && s[pos] !== "\n") ? (pos + 1) : pos)
            codeEdit.insert(insAt, vimYank)
            codeEdit.cursorPosition = Math.max(insAt, insAt + vimYank.length - 1)
        }
        ensureCursorVisible()
    }

    function vimIndentRange(posA, posB, unindent) {
        const rg = vimLineBoundsForRange(posA, posB)
        const chunk = codeEdit.text.slice(rg.start, rg.endNoNl)
        const lines = chunk.split("\n")
        for (let i = 0; i < lines.length; i++) {
            if (unindent) {
                lines[i] = lines[i].replace(/^(?: {1,4}|\t)/, "")
            } else {
                lines[i] = "    " + lines[i]
            }
        }
        codeEdit.remove(rg.start, rg.endNoNl)
        codeEdit.insert(rg.start, lines.join("\n"))
        codeEdit.deselect()
        codeEdit.cursorPosition = rg.start
        ensureCursorVisible()
    }

    function vimJoinLines(count) {
        const n = Math.max(1, count || 1)
        for (let k = 0; k < n; k++) {
            const s = codeEdit.text
            const b = lineBoundsAt(codeEdit.cursorPosition)
            if (b.end >= s.length) break
            const nextStart = b.end + 1
            const nb = lineBoundsAt(nextStart)
            const lead = s.slice(nextStart, nb.end).match(/^(\s*)/)
            const leadLen = lead ? lead[1].length : 0
            codeEdit.remove(b.end, nextStart + leadLen)
            codeEdit.insert(b.end, " ")
            codeEdit.cursorPosition = b.end
        }
        ensureCursorVisible()
    }

    function execVimCommand(raw) {
        const cmd = String(raw || "").trim()
        vimState = "NORMAL"
        vimCmdText = ""
        vimPending = ""
        vimCountBuf = ""
        if (!cmd) return
        if (/^\d+$/.test(cmd)) { gotoLineNumber(parseInt(cmd, 10)); return }
        if (cmd === "w" || cmd === "write") { saveRequested(); return }
        if (cmd === "wq" || cmd === "x") { saveRequested(); clearFocus(); return }
        if (cmd === "r" || cmd === "reload") { reloadRequested(); return }
        if (cmd === "wr" || cmd === "rw") { saveRequested(); reloadRequested(); return }
        if (cmd === "nvim" || cmd === "term" || cmd === "e") { openExternalNvim(); return }
        if (cmd === "q" || cmd === "q!") { clearFocus(); return }
        if (cmd === "vscode") { setEditorMode("vscode"); return }
        if (cmd === "def") { peekDefinitionAt(codeEdit.cursorPosition, ""); return }
        if (cmd.startsWith("def ")) { peekDefinitionAt(codeEdit.cursorPosition, cmd.slice(4).trim()); return }
    }

    function _vimLangMap(ch) {
        if (!ch || ch.length !== 1) return ch
        const map = {
            "й":"q","ц":"w","у":"e","к":"r","е":"t","н":"y","г":"u","ш":"i","щ":"o","з":"p","х":"[","ъ":"]","ї":"]",
            "ф":"a","ы":"s","і":"s","в":"d","а":"f","п":"g","р":"h","о":"j","л":"k","д":"l","ж":";","э":"'","є":"'",
            "я":"z","ч":"x","с":"c","м":"v","и":"b","т":"n","ь":"m","б":",","ю":".",
            "Й":"Q","Ц":"W","У":"E","К":"R","Е":"T","Н":"Y","Г":"U","Ш":"I","Щ":"O","З":"P","Х":"{","Ъ":"}","Ї":"}",
            "Ф":"A","Ы":"S","І":"S","В":"D","А":"F","П":"G","Р":"H","О":"J","Л":"K","Д":"L","Ж":":","Э":"\"","Є":"\"",
            "Я":"Z","Ч":"X","С":"C","М":"V","И":"B","Т":"N","Ь":"M","Б":"<","Ю":">"
        }
        return map[ch] !== undefined ? map[ch] : ch
    }

    function handleVimKey(event) {
        const key = event.key
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        const alt = (event.modifiers & Qt.AltModifier) !== 0

        if (key === Qt.Key_Shift || key === Qt.Key_Control || key === Qt.Key_Alt || key === Qt.Key_Meta || key === Qt.Key_AltGr || key === Qt.Key_CapsLock) {
            return false
        }

        const rawCh = event.text || ""
        const ch = (vimState === "INSERT" || vimState === "CMD") ? rawCh : _vimLangMap(rawCh)

        if (key === Qt.Key_Escape || (ctrl && (key === Qt.Key_BracketLeft || rawCh === "\x1b"))) {
            handleEscape()
            event.accepted = true
            return true
        }

        if (vimState === "CMD") {
            if (key === Qt.Key_Return || key === Qt.Key_Enter) { execVimCommand(vimCmdText); event.accepted = true; return true }
            if (key === Qt.Key_Backspace) {
                if (vimCmdText.length > 0) vimCmdText = vimCmdText.slice(0, -1)
                else vimState = "NORMAL"
                event.accepted = true; return true
            }
            if (!ctrl && !alt && rawCh.length === 1 && rawCh >= " ") { vimCmdText += rawCh; event.accepted = true; return true }
            event.accepted = true
            return true
        }

        if (vimState === "INSERT") {
            return false
        }

        if (ctrl && key === Qt.Key_D) { vimMoveVertical(15); event.accepted = true; return true }
        if (ctrl && key === Qt.Key_U) { vimMoveVertical(-15); event.accepted = true; return true }
        if (ctrl && key === Qt.Key_R) { codeEdit.redo(); ensureCursorVisible(); event.accepted = true; return true }
        if (ctrl && key === Qt.Key_O) { jumpBack(); event.accepted = true; return true }
        if (ctrl || alt) return false

        if (vimWaitingReplace) {
            vimWaitingReplace = false
            vimCountBuf = ""
            if (rawCh.length === 1 && rawCh >= " ") {
                const p = codeEdit.cursorPosition
                if (p < codeEdit.text.length && codeEdit.text[p] !== "\n") {
                    codeEdit.remove(p, p + 1)
                    codeEdit.insert(p, rawCh)
                    codeEdit.cursorPosition = p
                }
            }
            event.accepted = true
            return true
        }

        const pos = vimCurrentPos()
        const b = lineBoundsAt(pos)

        if (vimPending === "" && ((ch >= "1" && ch <= "9") || (ch === "0" && vimCountBuf !== ""))) {
            if (vimCountBuf.length < 4) vimCountBuf += ch
            event.accepted = true
            return true
        }

        const count = vimCountBuf !== "" ? Math.max(1, parseInt(vimCountBuf, 10) || 1) : 1

        if (vimPending !== "") {
            const op = vimPending
            const combo = op + ch
            vimPending = ""
            vimCountBuf = ""

            if (combo === "gg") { gotoLineNumber(count > 1 ? count : 1); event.accepted = true; return true }
            if (combo === "gd") { gotoDefinitionAt(pos, ""); event.accepted = true; return true }
            if (combo === "dd") { vimDeleteLines(count, false, false); event.accepted = true; return true }
            if (combo === "yy") { vimDeleteLines(count, true, false); event.accepted = true; return true }
            if (combo === "cc") { vimDeleteLines(count, false, true); event.accepted = true; return true }
            if (combo === ">>") {
                const lines = codeEdit.text.split("\n")
                const lc = vimLineColOf(pos)
                const endLine = Math.min(lines.length - 1, lc.lineIdx + count - 1)
                let endP = 0
                for (let i = 0; i < endLine; i++) endP += lines[i].length + 1
                vimIndentRange(pos, endP, false)
                event.accepted = true; return true
            }
            if (combo === "<<") {
                const lines = codeEdit.text.split("\n")
                const lc = vimLineColOf(pos)
                const endLine = Math.min(lines.length - 1, lc.lineIdx + count - 1)
                let endP = 0
                for (let i = 0; i < endLine; i++) endP += lines[i].length + 1
                vimIndentRange(pos, endP, true)
                event.accepted = true; return true
            }
            if (op === "d" || op === "c" || op === "y") {
                let targetPos = -1
                let linewise = false
                if (ch === "w") {
                    targetPos = pos
                    for (let k = 0; k < count; k++) targetPos = vimNextWordPos(targetPos)
                } else if (ch === "e") {
                    targetPos = pos
                    for (let k = 0; k < count; k++) targetPos = vimWordEndPos(targetPos)
                    targetPos = Math.min(codeEdit.text.length, targetPos + 1)
                } else if (ch === "b") {
                    targetPos = pos
                    for (let k = 0; k < count; k++) targetPos = vimPrevWordPos(targetPos)
                } else if (ch === "$") {
                    targetPos = b.end
                } else if (ch === "0") {
                    targetPos = b.start
                } else if (ch === "^") {
                    const m = codeEdit.text.slice(b.start, b.end).match(/^(\s*)/)
                    targetPos = b.start + (m ? m[1].length : 0)
                } else if (ch === "G") {
                    targetPos = codeEdit.text.length
                    linewise = true
                } else if (ch === "j" || ch === "k") {
                    const lines = codeEdit.text.split("\n")
                    const lc = vimLineColOf(pos)
                    const tLine = Math.max(0, Math.min(lines.length - 1, lc.lineIdx + (ch === "j" ? count : -count)))
                    let tPos = 0
                    for (let i = 0; i < tLine; i++) tPos += lines[i].length + 1
                    targetPos = tPos
                    linewise = true
                }
                if (targetPos >= 0) {
                    if (linewise) {
                        const rg = vimLineBoundsForRange(pos, targetPos)
                        vimYank = codeEdit.text.slice(rg.start, rg.end)
                        if (!vimYank.endsWith("\n")) vimYank += "\n"
                        vimYankLinewise = true
                        if (op !== "y") {
                            codeEdit.remove(rg.start, rg.end)
                            codeEdit.cursorPosition = Math.min(rg.start, codeEdit.text.length)
                            if (op === "c") vimState = "INSERT"
                        }
                    } else {
                        const a = Math.min(pos, targetPos)
                        const e = Math.max(pos, targetPos)
                        vimYank = codeEdit.text.slice(a, e)
                        vimYankLinewise = false
                        if (op !== "y" && e > a) {
                            codeEdit.remove(a, e)
                            codeEdit.cursorPosition = a
                            if (op === "c") vimState = "INSERT"
                        }
                    }
                    ensureCursorVisible()
                }
                event.accepted = true; return true
            }
            event.accepted = true
            return true
        }

        if (ch === "h" || key === Qt.Key_Left) {
            vimCountBuf = ""
            vimMovePos(Math.max(b.start, pos - count))
            event.accepted = true; return true
        }
        if (ch === "l" || key === Qt.Key_Right) {
            vimCountBuf = ""
            const maxX = (vimState === "VISUAL") ? b.end : Math.max(b.start, b.end - 1)
            vimMovePos(Math.min(maxX, pos + count))
            event.accepted = true; return true
        }
        if (ch === "j" || key === Qt.Key_Down) {
            vimCountBuf = ""
            vimMoveVertical(count)
            event.accepted = true; return true
        }
        if (ch === "k" || key === Qt.Key_Up) {
            vimCountBuf = ""
            vimMoveVertical(-count)
            event.accepted = true; return true
        }
        if (ch === "0") { vimCountBuf = ""; vimMovePos(b.start); event.accepted = true; return true }
        if (ch === "^") {
            vimCountBuf = ""
            const m = codeEdit.text.slice(b.start, b.end).match(/^(\s*)/)
            vimMovePos(b.start + (m ? m[1].length : 0))
            event.accepted = true; return true
        }
        if (ch === "$") { vimCountBuf = ""; vimMovePos(Math.max(b.start, b.end - (vimState === "NORMAL" ? 1 : 0))); event.accepted = true; return true }
        if (ch === "w") {
            vimCountBuf = ""
            let np = pos
            for (let k = 0; k < count; k++) np = vimNextWordPos(np)
            vimMovePos(np); event.accepted = true; return true
        }
        if (ch === "e") {
            vimCountBuf = ""
            let np = pos
            for (let k = 0; k < count; k++) np = vimWordEndPos(np)
            vimMovePos(np); event.accepted = true; return true
        }
        if (ch === "b") {
            vimCountBuf = ""
            let np = pos
            for (let k = 0; k < count; k++) np = vimPrevWordPos(np)
            vimMovePos(np); event.accepted = true; return true
        }
        if (ch === "%") {
            vimCountBuf = ""
            const mp = vimMatchBracket(pos)
            if (mp >= 0) vimMovePos(mp)
            event.accepted = true; return true
        }
        if (ch === "G") {
            const hadCount = vimCountBuf !== ""
            vimCountBuf = ""
            if (hadCount) gotoLineNumber(count)
            else vimMovePos(Math.max(0, codeEdit.text.length - 1))
            event.accepted = true; return true
        }
        if (ch === "g") { vimPending = "g"; event.accepted = true; return true }
        if (ch === "K") { vimCountBuf = ""; peekDefinitionAt(pos, ""); event.accepted = true; return true }

        if (ch === "v") {
            vimCountBuf = ""
            if (vimState === "VISUAL") {
                vimState = "NORMAL"; codeEdit.deselect(); codeEdit.cursorPosition = pos
            } else {
                const anchor = (vimState === "V-LINE") ? vimVisualAnchor : pos
                vimState = "VISUAL"
                vimVisualAnchor = anchor
                vimUpdateVisualSelection(pos)
            }
            event.accepted = true; return true
        }
        if (ch === "V") {
            vimCountBuf = ""
            if (vimState === "V-LINE") {
                vimState = "NORMAL"; codeEdit.deselect(); codeEdit.cursorPosition = pos
            } else {
                const anchor = (vimState === "VISUAL") ? vimVisualAnchor : pos
                vimState = "V-LINE"
                vimVisualAnchor = anchor
                vimUpdateVisualSelection(pos)
            }
            event.accepted = true; return true
        }

        if (vimState === "VISUAL" || vimState === "V-LINE") {
            vimCountBuf = ""
            if (ch === "o") {
                const tmp = vimVisualAnchor
                vimVisualAnchor = vimVisualCursor
                vimUpdateVisualSelection(tmp)
                event.accepted = true; return true
            }
            if (ch === "d" || ch === "x" || ch === "c" || ch === "s") {
                const a = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
                const e = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)
                const wasLine = (vimState === "V-LINE")
                vimYank = codeEdit.text.slice(a, e)
                if (wasLine && !vimYank.endsWith("\n")) vimYank += "\n"
                vimYankLinewise = wasLine
                if (e > a) codeEdit.remove(a, e)
                vimState = (ch === "c" || ch === "s") ? "INSERT" : "NORMAL"
                codeEdit.deselect()
                codeEdit.cursorPosition = Math.min(a, codeEdit.text.length)
                ensureCursorVisible()
                event.accepted = true; return true
            }
            if (ch === "y") {
                const a = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
                const e = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)
                const wasLine = (vimState === "V-LINE")
                vimYank = codeEdit.text.slice(a, e)
                if (wasLine && !vimYank.endsWith("\n")) vimYank += "\n"
                vimYankLinewise = wasLine
                vimState = "NORMAL"
                codeEdit.deselect()
                codeEdit.cursorPosition = a
                event.accepted = true; return true
            }
            if (ch === "p") {
                const a = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
                const e = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)
                const rep = vimYank
                if (e > a) codeEdit.remove(a, e)
                if (rep) codeEdit.insert(a, rep)
                vimState = "NORMAL"
                codeEdit.deselect()
                codeEdit.cursorPosition = Math.min(a + Math.max(0, rep.length - 1), codeEdit.text.length)
                ensureCursorVisible()
                event.accepted = true; return true
            }
            if (ch === ">" || ch === "<") {
                vimIndentRange(vimVisualAnchor, vimVisualCursor, ch === "<")
                vimState = "NORMAL"
                event.accepted = true; return true
            }
            event.accepted = true
            return true
        }

        if (ch === "i") { vimCountBuf = ""; vimState = "INSERT"; codeEdit.deselect(); event.accepted = true; return true }
        if (ch === "a") {
            vimCountBuf = ""
            vimState = "INSERT"; codeEdit.deselect()
            codeEdit.cursorPosition = (pos < codeEdit.text.length && codeEdit.text[pos] !== "\n") ? (pos + 1) : pos
            event.accepted = true; return true
        }
        if (ch === "I") {
            vimCountBuf = ""
            const m = codeEdit.text.slice(b.start, b.end).match(/^(\s*)/)
            vimState = "INSERT"; codeEdit.deselect(); codeEdit.cursorPosition = b.start + (m ? m[1].length : 0)
            event.accepted = true; return true
        }
        if (ch === "A") { vimCountBuf = ""; vimState = "INSERT"; codeEdit.deselect(); codeEdit.cursorPosition = b.end; event.accepted = true; return true }
        if (ch === "o") {
            vimCountBuf = ""
            const m = codeEdit.text.slice(b.start, b.end).match(/^(\s*)/)
            const ind = m ? m[1] : ""
            codeEdit.insert(b.end, "\n" + ind)
            codeEdit.cursorPosition = b.end + 1 + ind.length
            vimState = "INSERT"; ensureCursorVisible(); event.accepted = true; return true
        }
        if (ch === "O") {
            vimCountBuf = ""
            const m = codeEdit.text.slice(b.start, b.end).match(/^(\s*)/)
            const ind = m ? m[1] : ""
            codeEdit.insert(b.start, ind + "\n")
            codeEdit.cursorPosition = b.start + ind.length
            vimState = "INSERT"; ensureCursorVisible(); event.accepted = true; return true
        }
        if (ch === "s") {
            vimCountBuf = ""
            const delEnd = Math.min(b.end, pos + count)
            if (delEnd > pos) {
                vimYank = codeEdit.text.slice(pos, delEnd); vimYankLinewise = false
                codeEdit.remove(pos, delEnd)
            }
            vimState = "INSERT"; codeEdit.cursorPosition = pos; event.accepted = true; return true
        }
        if (ch === "S") { vimCountBuf = ""; vimDeleteLines(count, false, true); event.accepted = true; return true }

        if (ch === "x") {
            vimCountBuf = ""
            const delEnd = Math.min(b.end, pos + count)
            if (delEnd > pos) {
                vimYank = codeEdit.text.slice(pos, delEnd); vimYankLinewise = false
                codeEdit.remove(pos, delEnd)
                codeEdit.cursorPosition = Math.min(pos, Math.max(b.start, lineBoundsAt(pos).end - 1))
            }
            event.accepted = true; return true
        }
        if (ch === "X") {
            vimCountBuf = ""
            const delStart = Math.max(b.start, pos - count)
            if (pos > delStart) {
                vimYank = codeEdit.text.slice(delStart, pos); vimYankLinewise = false
                codeEdit.remove(delStart, pos)
                codeEdit.cursorPosition = delStart
            }
            event.accepted = true; return true
        }
        if (ch === "D") {
            vimCountBuf = ""
            if (b.end > pos) {
                vimYank = codeEdit.text.slice(pos, b.end); vimYankLinewise = false
                codeEdit.remove(pos, b.end)
                codeEdit.cursorPosition = Math.max(b.start, pos - 1)
            }
            event.accepted = true; return true
        }
        if (ch === "C") {
            vimCountBuf = ""
            if (b.end > pos) {
                vimYank = codeEdit.text.slice(pos, b.end); vimYankLinewise = false
                codeEdit.remove(pos, b.end)
            }
            vimState = "INSERT"; codeEdit.cursorPosition = pos; event.accepted = true; return true
        }
        if (ch === "Y") { vimCountBuf = ""; vimDeleteLines(count, true, false); event.accepted = true; return true }
        if (ch === "r") { vimWaitingReplace = true; event.accepted = true; return true }
        if (ch === "J") { vimCountBuf = ""; vimJoinLines(count); event.accepted = true; return true }
        if (ch === "d" || ch === "y" || ch === "c" || ch === ">" || ch === "<") {
            vimPending = ch
            event.accepted = true; return true
        }
        if (ch === "p") { vimCountBuf = ""; for (let k = 0; k < count; k++) vimPaste(false); event.accepted = true; return true }
        if (ch === "P") { vimCountBuf = ""; for (let k = 0; k < count; k++) vimPaste(true); event.accepted = true; return true }
        if (ch === "u") { vimCountBuf = ""; for (let k = 0; k < count; k++) codeEdit.undo(); ensureCursorVisible(); event.accepted = true; return true }
        if (ch === "/") { vimCountBuf = ""; openFind(false); event.accepted = true; return true }
        if (ch === "*") {
            vimCountBuf = ""
            const w = wordAtPosition(pos)
            if (w && w.length > 0) {
                findOpen = true
                findInput.text = w
                updateMatches(true)
            }
            event.accepted = true; return true
        }
        if (ch === "n") { vimCountBuf = ""; jumpToMatch(matchIdx + 1); event.accepted = true; return true }
        if (ch === "N") { vimCountBuf = ""; jumpToMatch(matchIdx - 1); event.accepted = true; return true }
        if (ch === ":") { vimCountBuf = ""; vimState = "CMD"; vimCmdText = ""; event.accepted = true; return true }

        if (rawCh.length > 0 || key === Qt.Key_Backspace || key === Qt.Key_Delete || key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Tab) {
            event.accepted = true
            return true
        }
        return false
    }


    property int curLine: 1
    property int curCol: 1
    property bool findOpen: false
    property bool replaceOpen: false
    property var matchOffsets: []
    property int matchIdx: -1
    property bool _internalUpdate: false

    readonly property var _hlRegex: new RegExp(
        "(\\/\\/[^\\n]*|\\/\\*[\\s\\S]*?\\*\\/|" +
        "\\x22(?:\\\\.|[^\\x22\\\\])*\\x22|" +
        "\\x27(?:\\\\.|[^\\x27\\\\])*\\x27|" +
        "\\x60(?:\\\\.|[^\\x60\\\\])*\\x60|" +
        "\\b(?:import|property|readonly|required|default|alias|signal|component|function|return|const|let|var|if|else|for|while|do|switch|case|break|continue|try|catch|finally|throw|new|typeof|in|of|true|false|null|undefined|as|on)\\b|" +
        "\\b(?:int|real|bool|string|color|url|list|point|rect|size|date|Qt|Math|JSON|Object|Array|Number|String|Boolean|console)\\b|" +
        "\\b[A-Z][A-Za-z0-9_]*\\b|\\b0x[0-9a-fA-F]+\\b|\\b\\d+(?:\\.\\d+)?\\b)",
        "g"
    )

    function setCode(src) {
        _internalUpdate = true
        codeEdit.text = src || ""
        codeEdit.cursorPosition = 0
        editorFlick.contentX = 0
        editorFlick.contentY = 0
        _internalUpdate = false
        rebuildGutter()
        rebuildHighlight()
        updateCursorCoords()
        if (findOpen && findInput.text.length > 0) updateMatches(false)
    }

    function escapeHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    function highlightQml(src) {
        if (!src || src.length === 0) return ""
        const re = _hlRegex
        re.lastIndex = 0
        let out = ""
        let last = 0
        let m
        while ((m = re.exec(src)) !== null) {
            if (m.index > last) out += escapeHtml(src.slice(last, m.index))
            const tok = m[0]
            let col = ""
            let italic = false
            if (tok.startsWith("//") || tok.startsWith("/*")) {
                col = "#6c7086"; italic = true
            } else if (tok.startsWith('"') || tok.startsWith("'") || tok.startsWith("`")) {
                col = "#a6e3a1"
            } else if (/^(?:0x|\d)/.test(tok)) {
                col = "#fab387"
            } else if (/^[A-Z]/.test(tok)) {
                col = (tok === "Qt" || tok === "Math" || tok === "JSON" || tok === "Object" || tok === "Array" || tok === "Number" || tok === "String" || tok === "Boolean")
                    ? "#89dceb" : "#f9e2af"
            } else if (/^(?:int|real|bool|string|color|url|list|point|rect|size|date|console)$/.test(tok)) {
                col = "#89dceb"
            } else {
                col = "#cba6f7"
            }
            const esc = escapeHtml(tok)
            out += italic
                ? ('<span style="color:' + col + ';font-style:italic;">' + esc + "</span>")
                : ('<span style="color:' + col + ';">' + esc + "</span>")
            last = re.lastIndex
        }
        if (last < src.length) out += escapeHtml(src.slice(last))
        if (src.endsWith("\n")) out += " "
        return '<p style="margin:0;white-space:pre;">' + out + "</p>"
    }

    function rebuildHighlight() {
        if (!syntaxEnabled) { hlEdit.text = ""; return }
        hlEdit.text = highlightQml(codeEdit.text)
    }

    function rebuildGutter() {
        const n = Math.max(1, codeEdit.text.split("\n").length)
        const arr = new Array(n)
        for (let i = 0; i < n; i++) arr[i] = String(i + 1)
        gutterEdit.text = arr.join("\n")
    }

    function updateCursorCoords() {
        const pos = Math.max(0, Math.min(codeEdit.cursorPosition, codeEdit.text.length))
        const before = codeEdit.text.slice(0, pos)
        const nl = before.lastIndexOf("\n")
        curLine = before.split("\n").length
        curCol = (nl < 0) ? (pos + 1) : (pos - nl)
    }

    function ensureCursorVisible() {
        const r = codeEdit.cursorRectangle
        if (r.y < editorFlick.contentY + 24) {
            editorFlick.contentY = Math.max(0, r.y - 24)
        } else if (r.y + r.height > editorFlick.contentY + editorFlick.height - 24) {
            editorFlick.contentY = Math.max(0, r.y + r.height - editorFlick.height + 24)
        }
        if (r.x < editorFlick.contentX + 28) {
            editorFlick.contentX = Math.max(0, r.x - 28)
        } else if (r.x + r.width > editorFlick.contentX + editorFlick.width - 28) {
            editorFlick.contentX = Math.max(0, r.x + r.width - editorFlick.width + 28)
        }
    }

    function lineBoundsAt(pos) {
        const s = codeEdit.text
        const start = s.lastIndexOf("\n", Math.max(0, pos - 1)) + 1
        let end = s.indexOf("\n", pos)
        if (end < 0) end = s.length
        return { start: start, end: end }
    }

    function indentSelection(unindent) {
        const s = codeEdit.text
        const hasSel = codeEdit.selectionStart !== codeEdit.selectionEnd
        const selA = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
        const selB = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)

        if (!hasSel && !unindent) {
            codeEdit.insert(codeEdit.cursorPosition, "    ")
            return
        }

        const startLine = s.lastIndexOf("\n", Math.max(0, selA - 1)) + 1
        let endLine = s.indexOf("\n", selB)
        if (endLine < 0) endLine = s.length
        const lines = s.slice(startLine, endLine).split("\n")
        let firstDelta = 0
        let totalDelta = 0

        for (let i = 0; i < lines.length; i++) {
            if (!unindent) {
                lines[i] = "    " + lines[i]
                if (i === 0) firstDelta = 4
                totalDelta += 4
            } else {
                let rm = 0
                if (lines[i].startsWith("    ")) rm = 4
                else if (lines[i].startsWith("\t")) rm = 1
                else { while (rm < 4 && rm < lines[i].length && lines[i][rm] === " ") rm++ }
                lines[i] = lines[i].slice(rm)
                if (i === 0) firstDelta = -rm
                totalDelta -= rm
            }
        }

        const replaced = lines.join("\n")
        codeEdit.remove(startLine, endLine)
        codeEdit.insert(startLine, replaced)
        if (hasSel) codeEdit.select(Math.max(startLine, selA + firstDelta), Math.max(startLine, selB + totalDelta))
        else codeEdit.cursorPosition = Math.max(startLine, selA + firstDelta)
    }

    function toggleComment() {
        const s = codeEdit.text
        const selA = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
        const selB = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)
        const startLine = s.lastIndexOf("\n", Math.max(0, selA - 1)) + 1
        let endLine = s.indexOf("\n", selB)
        if (endLine < 0) endLine = s.length
        const lines = s.slice(startLine, endLine).split("\n")

        let allCommented = true
        for (let i = 0; i < lines.length; i++) {
            if (lines[i].trim().length === 0) continue
            if (!/^\s*\/\//.test(lines[i])) { allCommented = false; break }
        }
        for (let i = 0; i < lines.length; i++) {
            if (lines[i].trim().length === 0) continue
            lines[i] = allCommented
                ? lines[i].replace(/^(\s*)\/\/\s?/, "$1")
                : lines[i].replace(/^(\s*)/, "$1// ")
        }
        const replaced = lines.join("\n")
        codeEdit.remove(startLine, endLine)
        codeEdit.insert(startLine, replaced)
        codeEdit.cursorPosition = startLine + replaced.length
    }

    function duplicateLine() {
        const b = lineBoundsAt(codeEdit.cursorPosition)
        const lineTxt = codeEdit.text.slice(b.start, b.end)
        const colOff = codeEdit.cursorPosition - b.start
        codeEdit.insert(b.end, "\n" + lineTxt)
        codeEdit.cursorPosition = b.end + 1 + colOff
    }

    function moveLine(dir) {
        const lines = codeEdit.text.split("\n")
        const idx = curLine - 1
        const target = idx + dir
        if (target < 0 || target >= lines.length) return
        const colOff = curCol - 1
        const tmp = lines[idx]
        lines[idx] = lines[target]
        lines[target] = tmp
        codeEdit.text = lines.join("\n")
        let pos = 0
        for (let i = 0; i < target; i++) pos += lines[i].length + 1
        codeEdit.cursorPosition = pos + Math.min(colOff, lines[target].length)
    }

    function handleSmartEnter() {
        const pos = codeEdit.cursorPosition
        const s = codeEdit.text
        const b = lineBoundsAt(pos)
        const m = s.slice(b.start, pos).match(/^(\s*)/)
        const indent = m ? m[1] : ""
        const prevCh = pos > 0 ? s[pos - 1] : ""
        const nextCh = pos < s.length ? s[pos] : ""

        if (prevCh === "{" && nextCh === "}") {
            const ins = "\n" + indent + "    \n" + indent
            codeEdit.insert(pos, ins)
            codeEdit.cursorPosition = pos + 1 + indent.length + 4
        } else if (prevCh === "{") {
            const ins = "\n" + indent + "    "
            codeEdit.insert(pos, ins)
            codeEdit.cursorPosition = pos + ins.length
        } else {
            const ins = "\n" + indent
            codeEdit.insert(pos, ins)
            codeEdit.cursorPosition = pos + ins.length
        }
    }

    function openFind(withReplace) {
        findOpen = true
        if (withReplace) replaceOpen = true
        const sel = codeEdit.selectedText
        if (sel && sel.length > 0 && sel.indexOf("\n") < 0) findInput.text = sel
        findInput.forceActiveFocus()
        findInput.selectAll()
        updateMatches(true)
    }

    function updateMatches(jumpNearest) {
        const q = findInput.text
        if (!q || q.length === 0) { matchOffsets = []; matchIdx = -1; return }
        const hay = codeEdit.text.toLowerCase()
        const ndl = q.toLowerCase()
        const res = []
        let idx = 0
        while (res.length < 2000) {
            const f = hay.indexOf(ndl, idx)
            if (f < 0) break
            res.push(f)
            idx = f + Math.max(1, ndl.length)
        }
        matchOffsets = res
        if (res.length === 0) { matchIdx = -1; return }
        if (jumpNearest) {
            let best = 0
            for (let i = 0; i < res.length; i++) {
                if (res[i] >= codeEdit.cursorPosition) { best = i; break }
            }
            jumpToMatch(best)
        } else if (matchIdx >= res.length) {
            matchIdx = 0
        }
    }

    function jumpToMatch(i) {
        if (!matchOffsets || matchOffsets.length === 0) return
        const n = matchOffsets.length
        matchIdx = ((i % n) + n) % n
        const off = matchOffsets[matchIdx]
        codeEdit.select(off, off + findInput.text.length)
        ensureCursorVisible()
    }

    function replaceCurrent() {
        if (matchIdx < 0 || matchIdx >= matchOffsets.length) return
        const off = matchOffsets[matchIdx]
        codeEdit.remove(off, off + findInput.text.length)
        codeEdit.insert(off, replaceInput.text)
        updateMatches(true)
    }

    function replaceAllMatches() {
        const q = findInput.text
        if (!q || q.length === 0) return
        const parts = codeEdit.text.split(q)
        if (parts.length <= 1) return
        codeEdit.text = parts.join(replaceInput.text)
        updateMatches(false)
    }

    Timer { id: hlTimer; interval: 28; onTriggered: pane.rebuildHighlight() }
    Timer { id: autoReloadTimer; interval: 650; onTriggered: if (pane.autoReload) pane.reloadRequested() }

    component MiniBtn: Rectangle {
        id: mb
        property string text: ""
        property bool active: false
        signal clicked()
        implicitHeight: 22
        implicitWidth: Math.max(24, mbLbl.implicitWidth + 12)
        radius: 6
        color: active ? pane.accent : (mbMa.containsMouse ? "#28ffffff" : "#14ffffff")
        border.width: active ? 0 : 1
        border.color: pane.borderColor
        Text {
            id: mbLbl
            anchors.centerIn: parent
            text: mb.text
            color: mb.active ? pane.textOnAccent : pane.textMain
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 10
            font.bold: mb.active
        }
        MouseArea {
            id: mbMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mb.clicked()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ШАПКА РЕДАКТОРА
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            color: "#14ffffff"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 6

                Text {
                    text: pane.fileName
                    color: pane.accent
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.bold: true
                    elide: Text.ElideMiddle
                    Layout.maximumWidth: 180
                }
                RowLayout {
                    spacing: 3
                    MiniBtn { text: "VS Code"; active: pane.editorMode === "vscode"; onClicked: pane.setEditorMode("vscode") }
                    MiniBtn { text: "Vim"; active: pane.editorMode === "vim"; onClicked: pane.setEditorMode("vim") }
                    MiniBtn { text: "󰆍 Nvim"; onClicked: pane.openExternalNvim() }
                }
                Item { Layout.fillWidth: true }

                MiniBtn { text: pane.tr("studio_ce_def", "Def"); active: pane.defOpen; onClicked: pane.defOpen ? (pane.defOpen = false) : pane.peekDefinitionAt(codeEdit.cursorPosition, "") }
                MiniBtn { text: "󰍉"; active: pane.findOpen; onClicked: pane.findOpen ? (pane.findOpen = false) : pane.openFind(false) }
                MiniBtn { text: "Auto"; active: pane.autoReload; onClicked: pane.autoReload = !pane.autoReload }
                Rectangle {
                    radius: 999
                    color: pane.sandboxSafe ? "#2822c55e" : "#38ff4d6d"
                    border.width: 1
                    border.color: pane.sandboxSafe ? "#8822c55e" : "#ccff4d6d"
                    implicitHeight: 20
                    implicitWidth: sbText.implicitWidth + 10
                    Text {
                        id: sbText
                        anchors.centerIn: parent
                        text: pane.sandboxSafe ? ("✓ " + pane.tr("studio_ce_safe_ok", "Safe")) : ("⚠ " + pane.tr("studio_ce_safe_warn", "Unsafe"))
                        color: pane.sandboxSafe ? "#86efac" : "#fda4af"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
                MiniBtn { text: "Ctrl+R"; active: true; onClicked: pane.reloadRequested() }
            }
        }

        // ПАНЕЛЬ PEEK DEFINITION (Alt+F12 / K / Def)
        Rectangle {
            visible: pane.defOpen
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(220, defCol.implicitHeight + 14)
            color: "#ee090d1a"
            border.width: 1.5
            border.color: pane.accent
            clip: true

            ColumnLayout {
                id: defCol
                anchors.fill: parent
                anchors.margins: 7
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "󰊕 " + pane.defTitle
                        color: pane.accent
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Rectangle {
                        radius: 999
                        color: pane.accentDim
                        implicitHeight: 16
                        implicitWidth: dkLbl.implicitWidth + 10
                        Text {
                            id: dkLbl
                            anchors.centerIn: parent
                            text: pane.defKind
                            color: pane.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 8
                            font.bold: true
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: pane.defSource
                        elide: Text.ElideLeft
                        color: pane.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                    }
                    MiniBtn {
                        visible: pane.defLine > 0
                        text: pane.tr("studio_ce_jump", "Jump ↵")
                        active: true
                        onClicked: {
                            const st = pane.jumpStack.slice(-19)
                            st.push(codeEdit.cursorPosition)
                            pane.jumpStack = st
                            pane.gotoLineNumber(pane.defLine)
                            pane.defOpen = false
                            codeEdit.forceActiveFocus()
                        }
                    }
                    MiniBtn { text: "✕"; onClicked: { pane.defOpen = false; codeEdit.forceActiveFocus() } }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    implicitHeight: Math.min(165, defBodyTxt.implicitHeight + 10)
                    radius: 6
                    color: "#cc060810"
                    border.width: 1
                    border.color: "#2489dceb"
                    clip: true

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 5
                        contentWidth: Math.max(width, defBodyTxt.implicitWidth + 8)
                        contentHeight: defBodyTxt.implicitHeight + 4
                        TextEdit {
                            id: defBodyTxt
                            readOnly: true
                            selectByMouse: true
                            text: pane.defBody
                            color: "#cdd6f4"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }

        // ПОИСК И ЗАМЕНА (Ctrl+F / Ctrl+H)
        Rectangle {
            visible: pane.findOpen
            Layout.fillWidth: true
            Layout.preferredHeight: pane.replaceOpen ? 64 : 34
            color: "#22101422"
            border.width: 1
            border.color: pane.borderColor

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 4
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    MiniBtn { text: pane.replaceOpen ? "▾" : "▸"; onClicked: pane.replaceOpen = !pane.replaceOpen }
                    TextField {
                        id: findInput
                        Layout.fillWidth: true
                        implicitHeight: 24
                        placeholderText: pane.tr("studio_ce_find_ph", "Find... (Enter / Shift+Enter)")
                        color: pane.textMain
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        topPadding: 2; bottomPadding: 2
                        background: Rectangle { radius: 5; color: "#1cffffff"; border.width: 1; border.color: findInput.activeFocus ? pane.accent : pane.borderColor }
                        onTextChanged: pane.updateMatches(true)
                        Keys.onReturnPressed: event => pane.jumpToMatch(pane.matchIdx + ((event.modifiers & Qt.ShiftModifier) ? -1 : 1))
                        Keys.onEscapePressed: { pane.findOpen = false; codeEdit.forceActiveFocus() }
                    }
                    Text {
                        text: pane.matchOffsets.length > 0 ? ((pane.matchIdx + 1) + "/" + pane.matchOffsets.length) : "0/0"
                        color: pane.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 10
                    }
                    MiniBtn { text: "↑"; onClicked: pane.jumpToMatch(pane.matchIdx - 1) }
                    MiniBtn { text: "↓"; onClicked: pane.jumpToMatch(pane.matchIdx + 1) }
                    MiniBtn { text: "✕"; onClicked: { pane.findOpen = false; codeEdit.forceActiveFocus() } }
                }

                RowLayout {
                    visible: pane.replaceOpen
                    Layout.fillWidth: true
                    spacing: 4
                    Item { width: 24 }
                    TextField {
                        id: replaceInput
                        Layout.fillWidth: true
                        implicitHeight: 24
                        placeholderText: pane.tr("studio_ce_replace_ph", "Replace with...")
                        color: pane.textMain
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 11
                        topPadding: 2; bottomPadding: 2
                        background: Rectangle { radius: 5; color: "#1cffffff"; border.width: 1; border.color: replaceInput.activeFocus ? pane.accent : pane.borderColor }
                        Keys.onEscapePressed: { pane.findOpen = false; codeEdit.forceActiveFocus() }
                    }
                    MiniBtn { text: pane.tr("studio_ce_one", "One"); onClicked: pane.replaceCurrent() }
                    MiniBtn { text: pane.tr("studio_ce_all", "All"); onClicked: pane.replaceAllMatches() }
                }
            }
        }

        // НОМЕРА СТРОК + ПОДСВЕТКА + ТЕКСТОВОЕ ПОЛЕ
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Rectangle {
                Layout.preferredWidth: 46
                Layout.fillHeight: true
                color: "#0cffffff"
                clip: true

                Rectangle { anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 1; color: "#18ffffff" }
                Rectangle {
                    x: 0
                    y: codeEdit.cursorRectangle.y - editorFlick.contentY
                    width: parent.width - 1
                    height: Math.max(16, codeEdit.cursorRectangle.height)
                    color: Qt.rgba(pane.accent.r, pane.accent.g, pane.accent.b, 0.16)
                }

                TextEdit {
                    id: gutterEdit
                    x: 0
                    y: -editorFlick.contentY
                    width: parent.width - 8
                    readOnly: true
                    selectByMouse: false
                    activeFocusOnPress: false
                    horizontalAlignment: TextEdit.AlignRight
                    topPadding: codeEdit.topPadding
                    bottomPadding: codeEdit.bottomPadding
                    color: "#66c5c6d0"
                    font: codeEdit.font
                    text: "1"
                }
            }

            Flickable {
                id: editorFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalAndVerticalFlick
                contentWidth: Math.max(width, codeEdit.paintedWidth + 40)
                contentHeight: Math.max(height, codeEdit.paintedHeight + 48)

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                Rectangle {
                    x: 0
                    y: codeEdit.cursorRectangle.y
                    width: Math.max(editorFlick.width, editorFlick.contentWidth)
                    height: Math.max(16, codeEdit.cursorRectangle.height)
                    color: Qt.rgba(pane.accent.r, pane.accent.g, pane.accent.b, 0.09)
                }

                TextEdit {
                    id: hlEdit
                    visible: pane.syntaxEnabled
                    x: 0; y: 0
                    width: Math.max(editorFlick.width, codeEdit.paintedWidth + 36)
                    height: Math.max(editorFlick.height, codeEdit.paintedHeight + 36)
                    readOnly: true
                    selectByMouse: false
                    activeFocusOnPress: false
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.NoWrap
                    tabStopDistance: codeEdit.tabStopDistance
                    leftPadding: codeEdit.leftPadding
                    rightPadding: codeEdit.rightPadding
                    topPadding: codeEdit.topPadding
                    bottomPadding: codeEdit.bottomPadding
                    color: pane.textMain
                    font: codeEdit.font
                }

                TextEdit {
                    id: codeEdit
                    x: 0; y: 0
                    width: Math.max(editorFlick.width, paintedWidth + 36)
                    height: Math.max(editorFlick.height, paintedHeight + 36)
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.NoWrap
                    selectByMouse: true
                    persistentSelection: true
                    tabStopDistance: 28
                    leftPadding: 10
                    rightPadding: 16
                    topPadding: 8
                    bottomPadding: 18
                    color: pane.syntaxEnabled ? "transparent" : pane.textMain
                    selectionColor: Qt.rgba(pane.accent.r, pane.accent.g, pane.accent.b, 0.36)
                    selectedTextColor: pane.syntaxEnabled ? "transparent" : "#ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: pane.fontSize

                    MouseArea {
                        anchors.fill: parent
                        z: 5
                        acceptedButtons: Qt.LeftButton
                        propagateComposedEvents: true
                        onPressed: mouse => {
                            if (mouse.modifiers & Qt.ControlModifier) {
                                const pos = codeEdit.positionAt(mouse.x, mouse.y)
                                pane.gotoDefinitionAt(pos, "")
                                mouse.accepted = true
                            } else {
                                mouse.accepted = false
                            }
                        }
                    }

                    cursorDelegate: Rectangle {
                        width: pane.vimBlockCursor ? 8 : 2
                        radius: pane.vimBlockCursor ? 2 : 0
                        color: pane.vimBlockCursor
                            ? Qt.rgba(pane.accent.r, pane.accent.g, pane.accent.b, 0.58)
                            : pane.accent
                        visible: codeEdit.activeFocus && (pane.vimBlockCursor || blinkTmr.on)
                        Timer {
                            id: blinkTmr
                            property bool on: true
                            interval: 530
                            repeat: true
                            running: codeEdit.activeFocus
                            onTriggered: on = !on
                        }
                        Connections {
                            target: codeEdit
                            function onCursorPositionChanged() { blinkTmr.on = true; blinkTmr.restart() }
                        }
                    }

                    onTextChanged: {
                        if (pane._internalUpdate) return
                        pane.rebuildGutter()
                        hlTimer.restart()
                        pane.codeEdited()
                        if (pane.autoReload) autoReloadTimer.restart()
                        if (pane.findOpen && findInput.text.length > 0) pane.updateMatches(false)
                    }

                    onCursorPositionChanged: pane.updateCursorCoords()
                    onCursorRectangleChanged: if (activeFocus) pane.ensureCursorVisible()

                    Keys.onPressed: event => {
                        if (pane.isVim && pane.handleVimKey(event)) return
                        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                        const alt = (event.modifiers & Qt.AltModifier) !== 0

                        if (event.key === Qt.Key_Escape && pane.defOpen) { pane.defOpen = false; event.accepted = true; return }
                        if (event.key === Qt.Key_F12) { if (alt) pane.peekDefinitionAt(codeEdit.cursorPosition, ""); else pane.gotoDefinitionAt(codeEdit.cursorPosition, ""); event.accepted = true; return }
                        if (alt && event.key === Qt.Key_Left) { pane.jumpBack(); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_F) { pane.openFind(false); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_H) { pane.openFind(true); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_Slash) { pane.toggleComment(); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_D) { pane.duplicateLine(); event.accepted = true; return }
                        if (ctrl && (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus)) { pane.fontSize = Math.min(20, pane.fontSize + 1); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_Minus) { pane.fontSize = Math.max(9, pane.fontSize - 1); event.accepted = true; return }
                        if (ctrl && event.key === Qt.Key_0) { pane.fontSize = 12; event.accepted = true; return }
                        if (alt && event.key === Qt.Key_Up) { pane.moveLine(-1); event.accepted = true; return }
                        if (alt && event.key === Qt.Key_Down) { pane.moveLine(1); event.accepted = true; return }
                        if (event.key === Qt.Key_Tab && !ctrl) { pane.indentSelection(false); event.accepted = true; return }
                        if (event.key === Qt.Key_Backtab) { pane.indentSelection(true); event.accepted = true; return }
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !ctrl) { pane.handleSmartEnter(); event.accepted = true; return }

                        if (!ctrl && !alt && event.text.length === 1) {
                            const pairs = { "{": "}", "(": ")", "[": "]", '"': '"', "'": "'" }
                            const ch = event.text
                            const pos = codeEdit.cursorPosition
                            const s = codeEdit.text
                            const nextCh = pos < s.length ? s[pos] : ""

                            if ((ch === "}" || ch === ")" || ch === "]" || ch === '"' || ch === "'") && nextCh === ch && codeEdit.selectionStart === codeEdit.selectionEnd) {
                                codeEdit.cursorPosition = pos + 1
                                event.accepted = true
                                return
                            }
                            if (pairs[ch]) {
                                if (codeEdit.selectionStart !== codeEdit.selectionEnd) {
                                    const a = Math.min(codeEdit.selectionStart, codeEdit.selectionEnd)
                                    const b = Math.max(codeEdit.selectionStart, codeEdit.selectionEnd)
                                    const sel = s.slice(a, b)
                                    codeEdit.remove(a, b)
                                    codeEdit.insert(a, ch + sel + pairs[ch])
                                    codeEdit.select(a + 1, a + 1 + sel.length)
                                    event.accepted = true
                                    return
                                } else if (nextCh === "" || " \t\n\r)]},;:".indexOf(nextCh) >= 0) {
                                    codeEdit.insert(pos, ch + pairs[ch])
                                    codeEdit.cursorPosition = pos + 1
                                    event.accepted = true
                                    return
                                }
                            }
                        }

                        if (event.key === Qt.Key_Backspace && !ctrl && codeEdit.selectionStart === codeEdit.selectionEnd) {
                            const pos = codeEdit.cursorPosition
                            const s = codeEdit.text
                            if (pos > 0 && pos < s.length) {
                                const pair = s[pos - 1] + s[pos]
                                if (pair === "{}" || pair === "()" || pair === "[]" || pair === '""' || pair === "''") {
                                    codeEdit.remove(pos - 1, pos + 1)
                                    event.accepted = true
                                    return
                                }
                            }
                        }
                    }
                }
            }
        }

        // СТАТУС-БАР РЕДАКТОРА
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 24
            color: "#12ffffff"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 10
                Rectangle {
                    visible: pane.isVim
                    radius: 4
                    implicitHeight: 16
                    implicitWidth: vimBadgeLbl.implicitWidth + 10
                    color: pane.vimState === "INSERT"
                        ? "#38a6e3a1"
                        : (pane.vimState === "VISUAL" ? "#38fab387" : (pane.vimState === "V-LINE" ? "#38f9e2af" : (pane.vimState === "CMD" ? "#3889dceb" : pane.accentDim)))
                    Text {
                        id: vimBadgeLbl
                        anchors.centerIn: parent
                        text: pane.vimState + ((pane.vimCountBuf || pane.vimPending || pane.vimWaitingReplace) ? (" " + pane.vimCountBuf + (pane.vimWaitingReplace ? "r" : pane.vimPending)) : "")
                        color: pane.vimState === "INSERT"
                            ? "#a6e3a1"
                            : (pane.vimState === "VISUAL" ? "#fab387" : (pane.vimState === "V-LINE" ? "#f9e2af" : (pane.vimState === "CMD" ? "#89dceb" : pane.accent)))
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
                Text {
                    visible: pane.isVim && pane.vimState === "CMD"
                    text: ":" + pane.vimCmdText + "▌"
                    color: "#89dceb"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 10
                    font.bold: true
                }
                Text { visible: !(pane.isVim && pane.vimState === "CMD"); text: pane.tr("studio_ce_ln", "Ln ") + pane.curLine + pane.tr("studio_ce_col", ", Col ") + pane.curCol; color: pane.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                Text { text: pane.lineCount + pane.tr("studio_ce_lines", " lines"); color: pane.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                Item { Layout.fillWidth: true }
                Text { text: pane.isVim ? "gd / K (Def) · Ctrl+O · :w :nvim" : "F12 / Ctrl+Click (Def) · Alt+← · Ctrl+F"; color: "#77c5c6d0"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                MiniBtn { text: pane.syntaxEnabled ? "QML HL" : pane.tr("studio_ce_plain", "Plain"); active: pane.syntaxEnabled; onClicked: { pane.syntaxEnabled = !pane.syntaxEnabled; pane.rebuildHighlight() } }
            }
        }
    }
}
