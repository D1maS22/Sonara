import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    id: dock

    property var objects: []
    property var canvasAssets: []
    property int selectedIdx: -1
    property var selectedIndices: []
    function isIdxSelected(idx) {
        if (selectedIndices && selectedIndices.length > 0) return selectedIndices.indexOf(idx) >= 0
        return idx === selectedIdx
    }
    property string activeTrigger: "onBeat"
    property string scalePivot: "center"
    property bool colorPickerOpen: false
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
    property color textMain: "#f5f5fa"
    property color textOnAccent: "#0d0f16"
    property color borderColor: "#28ffffff"
    property color cardBg: "#20ffffff"

    signal addObject(string kind)
    signal selectObject(int idx)
    signal toggleSelectObject(int idx)
    signal removeObject(int idx)
    signal reorderObject(int idx, int delta)
    signal updateObjectProp(int idx, string prop, var val)
    signal updateObjectTrigger(int idx, string trigKey, string code)
    signal clearObjectPath(int idx)
    signal updatePathParams(int idx, real speedPx, string mode)
    signal updatePrintParams(int idx, string valExpr, string fontName)
    signal updateTimeParams(int idx, real val, string unit, string mode)
    signal updateTimeConfig(int idx, var cfg)
    signal resetSceneTimeRequested()
    signal compileRequested()
    signal resetScaleRequested(int idx)
    signal applyCavaPresetRequested(int idx, string presetId)
    signal applyPartPresetRequested(int idx, string presetId)
    signal importAssetRequested(int idx)
    signal importAssetPathRequested(int idx, string srcPath)
    signal selectAssetForLayerRequested(int idx, string relPath, string fileName)
    signal deleteAssetRequested(string fileName)
    signal refreshAssetsRequested()
    signal importSoundRequested()
    signal genBuiltinSoundRequested(string preset)
    signal previewSoundRequested(string relPath, real vol)
    property real canvasW: 1920
    property real canvasH: 1080
    property string coordYMode: "math" // "math" (+Y вверх) | "screen" (+Y вниз)
    signal setCoordYModeRequested(string mode)
    signal setPosRequested(int idx, real xPx, real yPx)

    readonly property real unitPx: Math.max(0.01, canvasH / 100.0)
    readonly property real maxXUnits: Number(((canvasW * 0.5) / unitPx).toFixed(1))
    readonly property real maxYUnits: 50.0

    function dispX(px) {
        return Number(((Number(px !== undefined ? px : canvasW * 0.5) - canvasW * 0.5) / unitPx).toFixed(1))
    }
    function dispY(py) {
        const ys = coordYMode === "math" ? -1 : 1
        return Number((((Number(py !== undefined ? py : canvasH * 0.5) - canvasH * 0.5) * ys) / unitPx).toFixed(1))
    }


    property string dockTab: "layers"
    property string apiCat: "all"
    property string apiQuery: ""
    property int expandedApiIdx: 0

    readonly property var selObj: (selectedIdx >= 0 && selectedIdx < objects.length) ? objects[selectedIdx] : null

    readonly property var apiDocs: [
        // --- Потоки / Корутины (std::this_thread) ---
        { name: "sleep_for", cat: "thread", trig: "any", clickOnly: false, sig: "sleep_for(time, s | ms | m)", example: "sleep_for(2, s);", desc: tr("studio_api_sleep_for", "Pauses this layer's thread for the given duration (like std::this_thread::sleep_for). Background animations (orbit, follow_path) keep running."), def: "_th.wakeT = t + sec;\n_th.pc = nextStep; break;" },
        { name: "sleep_until", cat: "thread", trig: "any", clickOnly: false, sig: 'sleep_until(sec, s)  |  sleep_until("HH:MM:SS")', example: "sleep_until(10, s);", desc: tr("studio_api_sleep_until", "Pauses the layer thread until a specific scene timer second or system clock time (like std::this_thread::sleep_until)."), def: "if (root.t < targetSec) break;\n// or Qt.formatTime(...) < \"12:00:00\"" },
        { name: "wait_until", cat: "thread", trig: "any", clickOnly: false, sig: "wait_until(anim_done | clicked | prox(cursor, 25) > 0.5)", example: "wait_until(anim_done);", desc: tr("studio_api_wait_until", "Waits until a condition becomes true: anim_done, clicked, bass > 0.6, cursor_active, has_windows, or prox(target, radius) > 0.5."), def: "if (!(cond)) break;\n_th.pc = nextStep; continue;" },
        { name: "loop", cat: "thread", trig: "any", clickOnly: false, sig: "loop(N) { ... }  |  loop() { ... }", example: "loop(5) {\n    set_color(#38bdf8);\n    sleep_for(500, ms);\n    set_color(#f472b6);\n    sleep_for(500, ms);\n}", desc: tr("studio_api_loop", "Repeats ONLY the enclosed { ... } block N times (or infinitely), then continues after }. Without loop, a thread runs once."), def: "_th.lc[id] = 0; ... if (++_th.lc[id] < N) goto bodyStart;" },
        { name: "on", cat: "hitbox", trig: "onHitbox", clickOnly: false, sig: "on(zone[, sense]) { ... }", example: "on(center) {\n    loop(4) {\n        play_sound(Click, 1);\n        wait(1, s);\n    }\n}", desc: tr("studio_api_on", "Runs continuously while the object is touching hitbox zone. Optional sense: object | cursor | click | window."), def: "if (_hb.now) { ... }" },
        { name: "on_pass", cat: "hitbox", trig: "onHitbox", clickOnly: false, sig: "on_pass(zone[, sense]) { ... }", example: "on_pass(center) {\n    play_sound(Click, 1);\n    set_color(#38bdf8);\n}", desc: tr("studio_api_on_pass", "Fires once on first enter/collision with hitbox zone. A coroutine (loop/wait) finishes even after leaving."), def: "if (_hb.enter) { startCoroutine(); }" },
        { name: "on_way", cat: "hitbox", trig: "onHitbox", clickOnly: false, sig: "on_way(zone[, sense]) { ... }", example: "on_way(center) {\n    play_sound(Pop, 0.8);\n    set_color(#f472b6);\n}", desc: tr("studio_api_on_way", "Fires once each time the object exits hitbox zone."), def: "if (_hb.exit) { startCoroutine(); }" },
        { name: "wait", cat: "thread", trig: "any", clickOnly: false, sig: "wait(time, s | ms | m)", example: "wait(1, s);", desc: tr("studio_api_wait", "Short alias for sleep_for(time, unit) — pauses a thread/loop."), def: "_th.wakeT = t + sec;" },
        { name: "if", cat: "thread", trig: "any", clickOnly: false, sig: "if (cond) { ... }", example: "if (bass > 0.6) {\n    play_sound(Kick, 0.75);\n}", desc: tr("studio_api_if", "Executes the { ... } block when condition is true (bass > 0.6, cursor_active, has_windows, clicked, anim_done, prox(...), max/min/clamp)."), def: "if (cond) goto bodyStart; else goto after;" },
        { name: "spawn", cat: "thread", trig: "any", clickOnly: false, sig: "spawn(shape | layer | asset) { ... }", example: "spawn(ring) {\n    start_pos[x=0, y=0, size=100, col=#38bdf8, life_time=2.5];\n    breathe(0.4, 3);\n}", desc: tr("studio_api_spawn", "Dynamically spawns a new object (shape, layer copy by name, or asset) with its own independent script inside { ... }."), def: "root.spawnObj(id, ox, oy, col, zLayer);" },
        { name: "start_pos", cat: "form", trig: "any", clickOnly: false, sig: "start_pos[x=0, y=0, size=140, scale_x=1, scale_y=1, rot=0, alpha=0.9, col=#38bdf8, life_time=-1]", example: "start_pos[\n    x=0, y=10,\n    size=160, col=#f472b6,\n    life_time=4\n];", desc: tr("studio_api_start_pos", "Sets initial parameters on first appearance (or inside spawn). Any keys can be omitted or written in any order."), def: "_th.ox=...; _th.oy=...; _th.lifeTime=...;" },
        { name: "stop_loop", cat: "thread", trig: "any", clickOnly: false, sig: "stop_loop;", example: "loop() {\n    play_sound(Click, 0.8);\n    wait(0.5, s);\n    if (bass > 0.7) { stop_loop; }\n}", desc: tr("studio_api_stop_loop", "Immediately exits the current loop { ... } block to the next statement after }."), def: "_th.pc = loopAfterPc; continue;" },
        { name: "despawn", cat: "thread", trig: "any", clickOnly: false, sig: "despawn();", example: "wait(2, s);\ndespawn();", desc: tr("studio_api_despawn", "Instantly removes a spawned object (or hides a layer)."), def: "_sp.dead = true; _th.done = true; break;" },
        { name: "stop_anim", cat: "thread", trig: "any", clickOnly: false, sig: "stop_anim()", example: "stop_anim();", desc: tr("studio_api_stop_anim", "Stops active background animations (orbit, follow_path, spin...) inside this layer's thread."), def: "_th.anims = []; _th.pathCfg = null;" },

        // --- Текст & Звуки & Ассеты ---
        { name: "print", cat: "text", trig: "any", clickOnly: false, sig: "print(value, font_name)", example: 'print(time, "JetBrainsMono Nerd Font");', desc: tr("studio_api_print", "Displays text or a live variable (time, clock, date, day, timer, bass, win, profile, cursor_x/y) in the given font."), def: "txt = value; fontFam = font_name;" },
        { name: "println", cat: "text", trig: "any", clickOnly: false, sig: "println(value, font_name)", example: 'println("Hello World!", "monospace");', desc: tr("studio_api_println", "Same as print(), appending a newline \n. Multiple print/println calls concatenate."), def: 'txt += value + "\\n";' },
        { name: "play_sound", cat: "audio", trig: "any", clickOnly: false, sig: "play_sound(Name, vol = 0.75, cd_ms)", example: "play_sound(Click, 0.75);", desc: tr("studio_api_play_sound", "Plays a sound from the SFX tab (Click, Pop, Chime, Laser, Kick, Sparkle or custom file from assets/)."), def: 'root.play_sound("assets/sfx_click.wav", vol, cd_ms);' },
        { name: "cava_gain", cat: "audio", trig: "any", clickOnly: false, sig: "cava_gain(mult = 1.5)", example: "cava_gain(1.0 + bass);", desc: tr("studio_api_cava_gain", "Multiplies sensitivity of a CAVA layer."), def: "cavaGainMul = Math.max(0.1, mult);" },
        { name: "cava_spin", cat: "audio", trig: "any", clickOnly: false, sig: "cava_spin(speed = 0.6)", example: "cava_spin(bass * 1.4);", desc: tr("studio_api_cava_spin", "Adds rotation speed to a radial CAVA layer."), def: "cavaSpinAdd += speed;" },
        { name: "cava_mode", cat: "audio", trig: "any", clickOnly: false, sig: 'cava_mode("bars"|"mirror"|"led"|"peaks"|"wave"|"radial")', example: 'cava_mode("led");', desc: tr("studio_api_cava_mode", "Switches CAVA layer geometry mode."), def: 'cavaModeOv = mode;' },
        { name: "part_speed", cat: "part", trig: "any", clickOnly: false, sig: "part_speed(mult = 1.6)", example: "part_speed(1.0 + bass * 2.0);", desc: tr("studio_api_part_speed", "Dynamically multiplies particle stream speed."), def: "partSpeedMul = Math.max(0.05, mult);" },
        { name: "part_wind", cat: "part", trig: "any", clickOnly: false, sig: "part_wind(force = 160)", example: "part_wind(root.worldX * 260);", desc: tr("studio_api_part_wind", "Adds horizontal wind force to particles."), def: "partWindAdd += force;" },
        { name: "part_gravity", cat: "part", trig: "any", clickOnly: false, sig: "part_gravity(force = 240)", example: "part_gravity(-bass * 350);", desc: tr("studio_api_part_gravity", "Changes particle gravity force."), def: "partGravAdd += force;" },
        { name: "set_asset", cat: "obj", trig: "any", clickOnly: false, sig: 'set_asset("file.png")', example: 'set_asset("sprite.png");', desc: tr("studio_api_set_asset", "Changes image/GIF of a '+ Obj' layer from assets/."), def: 'assetRel = "assets/file.png";' },
        { name: "flip", cat: "obj", trig: "any", clickOnly: false, sig: "flip(x = true, y = false)", example: "flip(true, false);", desc: tr("studio_api_flip", "Mirrors a '+ Obj' layer horizontally and/or vertically."), def: "flipX = x; flipY = y;" },

        // --- Движение & Форма & Цвет & Реакции ---
        { name: "follow_path", cat: "move", trig: "onTick", clickOnly: false, sig: 'follow_path([[x,y],...], speed_u = 24, mode)', example: 'follow_path([[-35,0],[35,0]], 24, "once");', desc: tr("studio_api_follow_path", "Moves object along a polyline in %H units at speed (%H/s). Syncs with canvas nodes! mode: loop | pingpong | once."), def: "const _fp = root.samplePathDist(pts, t * speed_px, mode);\nox = _fp[0]; oy = _fp[1];" },
        { name: "move", cat: "move", trig: "any", clickOnly: false, sig: "move(dx, dy)", example: "move(10, -5);", desc: tr("studio_api_move", "Offsets object from current position by (dx, dy) in %H units (10 = 10% of screen height)."), def: "ox += dx; oy += dy;" },
        { name: "move_to", cat: "move", trig: "any", clickOnly: false, sig: "move_to(x, y)", example: "move_to(0, 0);", desc: tr("studio_api_move_to", "Moves object to coordinate (x, y) in %H units from screen center (Y: -50..+50)."), def: "ox = x; oy = y;" },
        { name: "orbit", cat: "move", trig: "onTick", clickOnly: false, sig: "orbit(radius = 10, speed = 1.2)", example: "orbit(12, 1.4);", desc: tr("studio_api_orbit", "Orbits object in a circle around its base position."), def: "ox += Math.cos(t * speed) * radius;\noy += Math.sin(t * speed) * radius;" },
        { name: "float_y", cat: "move", trig: "onTick", clickOnly: false, sig: "float_y(amp = 3, speed = 1.6)", example: "float_y(4, 1.8);", desc: tr("studio_api_float_y", "Smooth vertical sine wave floating."), def: "oy += Math.sin(t * speed) * amp;" },
        { name: "float_x", cat: "move", trig: "onTick", clickOnly: false, sig: "float_x(amp = 3, speed = 1.6)", example: "float_x(5, 1.2);", desc: tr("studio_api_float_x", "Smooth horizontal cosine wave floating."), def: "ox += Math.cos(t * speed) * amp;" },
        { name: "wobble", cat: "move", trig: "onTick", clickOnly: false, sig: "wobble(amp = 2, speed = 2.2)", example: "wobble(2.5, 2.5);", desc: tr("studio_api_wobble", "Organic Lissajous wobble (different X and Y frequencies)."), def: "ox += Math.sin(t * speed) * amp;\noy += Math.cos(t * speed * 1.3) * amp;" },
        { name: "shake", cat: "move", trig: "onBeat", clickOnly: false, sig: "shake(amp = 1.5)", example: "shake(2);", desc: tr("studio_api_shake", "Fast micro-shake amplified by bass."), def: "ox += Math.sin(t * 47) * amp * bass;" },
        { name: "set_scale", cat: "form", trig: "any", clickOnly: false, sig: "set_scale(sx = 1.0, sy = sx)", example: "set_scale(1.8, 0.7);", desc: tr("studio_api_set_scale", "Sets X and Y scale independently from center."), def: "sx = Math.max(0.05, sx); sy = Math.max(0.05, sy);" },
        { name: "set_layer", cat: "form", trig: "any", clickOnly: false, sig: "set_layer(id = 0)", example: "set_layer(1);", desc: tr("studio_api_set_layer", "Moves object to Z-layer id (negative below 0, positive above 0; list order breaks ties)."), def: "zLayer = Math.round(id);" },
        { name: "set_size", cat: "form", trig: "any", clickOnly: false, sig: "set_size(px = 180)", example: "set_size(240);", desc: tr("studio_api_set_size", "Sets base object size in pixels (scaled by screen height)."), def: "rad = Math.max(16, px);" },
        { name: "breathe", cat: "form", trig: "onTick", clickOnly: false, sig: "breathe(amp = 0.18, speed = 2.0)", example: "breathe(0.22, 1.8);", desc: tr("studio_api_breathe", "Smooth scale breathing animation."), def: "sc += Math.sin(t * speed) * amp;" },
        { name: "spin", cat: "form", trig: "onTick", clickOnly: false, sig: "spin(speed = 1.2)", example: "spin(1.5);", desc: tr("studio_api_spin", "Continuous rotation around its own axis."), def: "rot += t * speed;" },
        { name: "pulse", cat: "form", trig: "onBeat", clickOnly: false, sig: "pulse(amp = 0.45)", example: "pulse(0.55);", desc: tr("studio_api_pulse", "Scales up proportionally to CAVA bass."), def: "sc += bass * amp;" },
        { name: "flicker", cat: "form", trig: "onTick", clickOnly: false, sig: "flicker(amp = 0.35)", example: "flicker(0.35);", desc: tr("studio_api_flicker", "Neon opacity flicker."), def: "al *= (1 - amp * (0.5 + 0.5 * Math.sin(t * 19)));" },
        { name: "set_color", cat: "color", trig: "any", clickOnly: false, sig: "set_color(#RRGGBB)", example: "set_color(#38bdf8);", desc: tr("studio_api_set_color", "Instantly recolors object to the given HEX color."), def: 'mixCol = Qt.color("#38bdf8"); mixAmt = 1.0;' },
        { name: "color_mix", cat: "color", trig: "any", clickOnly: false, sig: "color_mix(#RRGGBB, amt = 0.5)", example: "color_mix(#ff4d6d, bass);", desc: tr("studio_api_color_mix", "Blends object color with target HEX by strength amt (0..1)."), def: 'mixCol = Qt.color(hex); mixAmt = amt;' },
        { name: "hue_shift", cat: "color", trig: "any", clickOnly: false, sig: "hue_shift(speed = 0.2)", example: "hue_shift(t * 0.25);", desc: tr("studio_api_hue_shift", "Shifts object Hue around the color wheel."), def: "hueOff += speed;" },
        { name: "attract", cat: "cursor", trig: "onCursor", clickOnly: false, sig: "attract(strength = 0.18)", example: "attract(0.22);", desc: tr("studio_api_attract", "Smoothly pulls object toward the mouse cursor."), def: "ox += (root.cursorX - ox) * strength;" },
        { name: "repel", cat: "cursor", trig: "onCursor", clickOnly: false, sig: "repel(radius = 22, strength = 8)", example: "repel(24, 9);", desc: tr("studio_api_repel", "Pushes object away from the cursor within radius."), def: "if (dist < radius) ox += (dx/dist) * force;" },
        { name: "proximity", cat: "cursor", trig: "any", clickOnly: false, sig: "proximity(target, radius = 25, curve = smooth) { ... }", example: "proximity(cursor, 25) {\n    alpha = 0.1 + p * 0.9;\n}", desc: tr("studio_api_proximity", "Distance sensor block (0.0 far -> 1.0 close via `p`). Target: cursor, window, LayerName/HitboxTag, or (x, y). Curves: smooth, linear, ease_in, ease_out, step."), def: "const p = root.calcProx(target, radius, curve, ox, oy); /* 0..1 */" },
        { name: "prox", cat: "cursor", trig: "any", clickOnly: false, sig: "prox(target, radius = 25, curve = smooth)", example: "alpha = max(prox(cursor, 25), prox(Orb_1, 20));", desc: tr("studio_api_prox", "Inline distance sensor returning 0.0 .. 1.0 for formulas and if(). Target: cursor, window, LayerName/HitboxTag, or (x, y)."), def: "root.calcProx(target, radius, curve, ox, oy)  // 0.0 .. 1.0" },
        { name: "parallax", cat: "cursor", trig: "onWorld", clickOnly: false, sig: "parallax(strength = 6)", example: "parallax(7);", desc: tr("studio_api_parallax", "Shifts object during 3×3 workspace transitions."), def: "ox -= root.worldX * strength;" },
        { name: "orbit_window", cat: "cursor", trig: "onWindow", clickOnly: false, sig: "orbit_window(pad = 5, speed = 0.8)", example: "orbit_window(6, 0.9);", desc: tr("studio_api_orbit_window", "Orbits object around an open Hyprland window."), def: "ox = w.cx + Math.cos(t * speed) * (w.w/2 + pad);" },
        { name: "avoid_window", cat: "cursor", trig: "onWindow", clickOnly: false, sig: "avoid_window(pad = 6)", example: "avoid_window(7);", desc: tr("studio_api_avoid_window", "Moves object clear of the active window area."), def: "if (insideWindow) oy = Math.max(40, w.y - pad);" },
        { name: "ripple", cat: "click", trig: "onClick", clickOnly: true, sig: "ripple(power = 1.0)", example: "ripple(1.4);", desc: tr("studio_api_ripple", "Emits a neon ripple wave (onClick / onHitbox)."), def: "root.spawnRipple(clickX, clickY, power, clickButton);" },
        { name: "burst", cat: "click", trig: "onClick", clickOnly: true, sig: "burst(count = 12)", example: "burst(18);", desc: tr("studio_api_burst", "Spawns a particle burst (onClick / onHitbox)."), def: "root.spawnBurst(clickX, clickY, count);" },

        // --- Переменные ---
        { name: "scale", cat: "var", trig: "any", clickOnly: false, sig: "scale  (= += -= *=)", example: "scale += bass * 0.4;", desc: tr("studio_api_var_scale", "Uniform object scale multiplier."), def: "sc += bass * 0.4;" },
        { name: "scale_x / scale_y", cat: "var", trig: "any", clickOnly: false, sig: "scale_x / scale_y  (= += -= *=)", example: "scale_x += bass * 0.5;", desc: tr("studio_api_var_scalexy", "Independent X and Y scale from center."), def: "sx += bass * 0.5;" },
        { name: "alpha", cat: "var", trig: "any", clickOnly: false, sig: "alpha  (= += -= *=)", example: "alpha = 0.35 + bass * 0.65;", desc: tr("studio_api_var_alpha", "Object opacity (0.0 .. 1.0)."), def: "al = 0.35 + bass * 0.65;" },
        { name: "rot", cat: "var", trig: "any", clickOnly: false, sig: "rot  (= += -= *=)", example: "rot += bass * 0.8;", desc: tr("studio_api_var_rot", "Rotation angle in radians."), def: "rot += bass * 0.8;" },
        { name: "cursor_x / cursor_y", cat: "var", trig: "any", clickOnly: false, sig: "cursor_x / cursor_y (read-only %H)", example: "move_to(cursor_x, cursor_y);", desc: tr("studio_api_var_cursorxy", "Mouse cursor coordinates in centered isotropic %H grid (0,0 at center, respects Y↑/Y↓)."), def: "root.cursorUX / root.cursorUY" },
        { name: "click_x / click_y", cat: "var", trig: "any", clickOnly: false, sig: "click_x / click_y (read-only %H)", example: "move_to(click_x, click_y);", desc: tr("studio_api_var_clickxy", "Last mouse click coordinates in centered isotropic %H grid."), def: "root.clickUX / root.clickUY" },
        { name: "ox / oy", cat: "var", trig: "any", clickOnly: false, sig: "ox / oy  (= += -= *=)", example: "oy += bass * 5;", desc: tr("studio_api_var_oxoy", "Object center coordinates in %H units from screen center (Y: -50..+50)."), def: "oy -= bass * 50;" },
        { name: "radius", cat: "var", trig: "any", clickOnly: false, sig: "radius  (= += -= *=)", example: "radius += bass * 40;", desc: tr("studio_api_var_radius", "Base object size in pixels."), def: "rad += bass * 40;" },
        { name: "layer", cat: "var", trig: "any", clickOnly: false, sig: "layer  (= += -=)", example: "layer = 1;", desc: tr("studio_api_var_layer", "Object Z-layer (integer: -1 below 0, +1 above 0)."), def: "zLayer = 1;" },
        { name: "hue", cat: "var", trig: "any", clickOnly: false, sig: "hue  (= += -= *=)", example: "hue += t * 0.1;", desc: tr("studio_api_var_hue", "Color hue shift (0.0 .. 1.0)."), def: "hueOff += t * 0.1;" },
        { name: "p", cat: "var", trig: "any", clickOnly: false, sig: "p  (read-only 0.0 .. 1.0 in proximity)", example: "scale = 1.0 + p * 0.5;", desc: tr("studio_api_var_p", "Proximity strength (0.0 far -> 1.0 close) available inside a proximity(...) { ... } block."), def: "const p = root.calcProx(target, radius, curve, ox, oy);" },
        { name: "life_time", cat: "var", trig: "any", clickOnly: false, sig: "life_time  (= -1 | sec)", example: "life_time = 4.5;", desc: tr("studio_api_var_life_time", "Object lifetime in seconds (-1 = infinite)."), def: "lifeTime = 4.5; // -1 = ∞" }
    ]

    readonly property var presetsCatalog: [
        { name: "Audio Dancer", trig: "onBeat", desc: tr("studio_pre_audio_dancer", "Pulse + subtle shake on bass beats"), dsl: "scale += bass * 0.42;\nshake(1.6);" },
        { name: "Rainbow Satellite", trig: "onBeat", desc: tr("studio_pre_rainbow_sat", "Orbital flight with HSV color cycling"), dsl: "orbit(14, 1.1);\nhue_shift(0.16);" },
        { name: "Floating Spirit", trig: "onBeat", desc: tr("studio_pre_floating", "Calm vertical float + gentle breathing"), dsl: "float_y(4.5, 1.4);\nbreathe(0.16, 2.0);" },
        { name: "Magnetic Cursor", trig: "onCursor", desc: tr("studio_pre_mag_cursor", "Smooth pull toward mouse cursor"), dsl: "attract(0.24);" },
        { name: "Shy Orb", trig: "onCursor", desc: tr("studio_pre_shy_orb", "Runs away when cursor gets close"), dsl: "repel(24, 9);" },
        { name: "Click Explosion", trig: "onClick", desc: tr("studio_pre_click_boom", "Shockwave + burst of 16 sparks on click"), dsl: "ripple(1.35);\nburst(16);" },
        { name: "Spatial Parallax", trig: "onWorld", desc: tr("studio_pre_parallax", "Depth shift on 3×3 workspace transitions"), dsl: "parallax(8);" },
        { name: "Proximity Reveal", trig: "onTick", desc: tr("studio_pre_prox_reveal", "Smooth fade-in & zoom as cursor approaches"), dsl: "proximity(cursor, 28, smooth) {\n    alpha = 0.1 + p * 0.9;\n    scale = 1.0 + p * 0.25;\n}" }
    ]

    readonly property var filteredApi: {
        const q = String(apiQuery || "").trim().toLowerCase()
        const out = []
        for (let i = 0; i < apiDocs.length; i++) {
            const it = apiDocs[i]
            if (apiCat !== "all" && it.cat !== apiCat) continue
            if (q && it.name.toLowerCase().indexOf(q) < 0 && it.desc.toLowerCase().indexOf(q) < 0 && it.sig.toLowerCase().indexOf(q) < 0) continue
            out.push(it)
        }
        return out
    }

    readonly property var _legacyAliasMapV2: ({
        followPath: "follow_path", moveTo: "move_to", floatY: "float_y", floatX: "float_x",
        orbitWindow: "orbit_window", avoidWindow: "avoid_window", setScale: "set_scale",
        setSize: "set_size", setLayer: "set_layer", setColor: "set_color", colorMix: "color_mix", hueShift: "hue_shift",
        playSound: "play_sound", cavaGain: "cava_gain", cavaSpin: "cava_spin", cavaMode: "cava_mode",
        partSpeed: "part_speed", partWind: "part_wind", partGravity: "part_gravity",
        setAsset: "set_asset", wait: "sleep_for", sleep: "sleep_for", sleepUntil: "sleep_until",
        waitAnim: "wait_until", waitWhile: "wait_until", waitAfter: "wait_until", waitUntil: "wait_until",
        stopAnim: "stop_anim"
    })

    function currentTypingWord() {
        if (typeof trigArea === "undefined" || !trigArea || !trigArea.activeFocus) return ""
        const pos = Math.max(0, Math.min(trigArea.cursorPosition, trigArea.text.length))
        const left = trigArea.text.slice(0, pos)
        const m = left.match(/([A-Za-z_][A-Za-z0-9_]*)$/)
        return m ? m[1] : ""
    }

    function computeDslSuggestions(word) {
        const w = String(word || "").trim().toLowerCase()
        if (w.length < 1) return []
        const exact = []
        const pref = []
        const sub = []
        for (let i = 0; i < apiDocs.length; i++) {
            const d = apiDocs[i]
            if (!d || d.cat === "var") continue
            const nm = String(d.name || "").toLowerCase()
            if (nm === w) continue
            if (nm.indexOf(w) === 0) pref.push(d)
            else if (nm.indexOf(w) > 0) sub.push(d)
        }
        return exact.concat(pref).concat(sub).slice(0, 5)
    }

    function applyAutocompleteDoc(doc) {
        if (!doc || typeof trigArea === "undefined" || !trigArea) return
        const txt = trigArea.text
        const pos = Math.max(0, Math.min(trigArea.cursorPosition, txt.length))
        const left = txt.slice(0, pos)
        const right = txt.slice(pos)
        const m = left.match(/([A-Za-z_][A-Za-z0-9_]*)$/)
        const start = m ? (pos - m[1].length) : pos
        const snippet = doc.example ? String(doc.example) : (doc.name + "();")
        const nextTxt = txt.slice(0, start) + snippet + right
        trigArea.text = nextTxt
        trigArea.cursorPosition = start + snippet.length
        if (dock.selectedIdx >= 0) dock.updateTrigger(dock.selectedIdx, dock.activeTrigger, nextTxt)
    }

    function lookupApiByName(fnName) {
        if (!fnName) return null
        const canon = _legacyAliasMapV2[fnName] || fnName
        for (let i = 0; i < apiDocs.length; i++) {
            if (apiDocs[i].name === canon) return apiDocs[i]
            if ((canon === "ox" || canon === "oy") && apiDocs[i].name === "ox / oy") return apiDocs[i]
            if ((canon === "scale_x" || canon === "scale_y" || canon === "scaleX" || canon === "scaleY") && apiDocs[i].name === "scale_x / scale_y") return apiDocs[i]
        }
        return null
    }

    function validateTriggerDsl(codeStr, tkey) {
        const errs = []
        if (!codeStr || !String(codeStr).trim()) return errs
        const validVars = { scale: 1, scale_x: 1, scale_y: 1, scaleX: 1, scaleY: 1, alpha: 1, rot: 1, ox: 1, oy: 1, radius: 1, hue: 1, layer: 1, zLayer: 1, life_time: 1, lifeTime: 1 }
        const validStartKeys = { x: 1, ox: 1, y: 1, oy: 1, size: 1, radius: 1, scale: 1, scale_x: 1, scalex: 1, scale_y: 1, scaley: 1, rot: 1, alpha: 1, opacity: 1, col: 1, color: 1, layer: 1, zlayer: 1, z: 1, life_time: 1, lifetime: 1, life: 1, text: 1, txt: 1, font: 1, style: 1 }

        const src = String(codeStr).replace(/\/\/[^\n]*/g, "")
        let i = 0
        const n = src.length
        let braceDepth = 0
        let buf = ""
        let inStr = ""
        let esc = false
        let paren = 0
        let bracket = 0

        function checkStmt(rawS) {
            const s = rawS.trim()
            if (!s) return
            if (s === "stop_loop" || s === "stop_loop()" || s === "break" || s === "break()" || s === "despawn" || s === "despawn()") return
            const mSp = s.match(/^start_pos\s*\[([\s\S]*)\]$/)
            if (mSp) {
                const items = mSp[1].split(/[,;\n\r]+/)
                for (let k = 0; k < items.length; k++) {
                    const it = items[k].trim()
                    if (!it) continue
                    const eq = it.indexOf("=")
                    if (eq < 0) { errs.push(dock.tr("studio_dsl_start_pos_kv", "start_pos expects key=value, got '{val}'", { val: it })); continue }
                    const key = it.slice(0, eq).trim().toLowerCase()
                    if (!validStartKeys[key]) errs.push(dock.tr("studio_dsl_start_pos_key", "Unknown start_pos key '{key}'", { key: key }))
                }
                return
            }
            const mAsg = s.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*(\+=|-=|\*=|=)\s*(.+)$/)
            if (mAsg) {
                if (!validVars[mAsg[1]]) errs.push(dock.tr("studio_dsl_unknown_var", "Unknown var '{name}' (use: scale, scale_x, scale_y, alpha, rot, ox, oy, radius, hue, layer, life_time)", { name: mAsg[1] }))
                return
            }
            const mCall = s.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)$/)
            if (mCall) {
                const fn = mCall[1]
                if (fn === "spawn") {
                    if (!mCall[2].trim()) errs.push(dock.tr("studio_dsl_spawn_req", "spawn(name) requires a shape, layer name or asset"))
                    return
                }
                const doc = lookupApiByName(fn)
                if (!doc) {
                    errs.push(dock.tr("studio_dsl_unknown_fn", "Unknown function '{name}()' — open API tab", { name: fn }))
                } else if (doc.clickOnly && tkey !== "onClick" && tkey !== "onHitbox") {
                    errs.push(dock.tr("studio_dsl_click_only", "{name}() works only in onClick / onHitbox", { name: doc.name }))
                }
                return
            }
            errs.push(dock.tr("studio_dsl_syntax_err", "Syntax error in '{stmt}'", { stmt: s }))
        }

        function checkBlockHeader(rawHdr) {
            const hdr = rawHdr.trim()
            if (/^loop(?:\s*\(\s*\d*\s*\))?$/.test(hdr)) return
            if (/^if\s*\(.+\)$/.test(hdr)) return
            const mProx = hdr.match(/^proximity\s*\((.+)\)$/)
            if (mProx) {
                if (!mProx[1].trim()) errs.push(dock.tr("studio_dsl_proximity_args", "proximity expects (target, radius[, curve]), e.g. proximity(cursor, 25) { ... }"))
                return
            }
            const mSpawn = hdr.match(/^spawn\s*\(([^)]*)\)$/)
            if (mSpawn) {
                if (!mSpawn[1].trim()) errs.push(dock.tr("studio_dsl_spawn_req", "spawn(name) requires a shape, layer name or asset"))
                return
            }
            const mHb = hdr.match(/^(on|on_pass|on_way)\s*\((.+)\)$/)
            if (mHb) {
                const kind = mHb[1]
                const parts = mHb[2].split(",").map(p => p.trim().replace(/^['"]|['"]$/g, ""))
                const zTag = parts[0] || ""
                const zSense = (parts[1] || "").toLowerCase()
                if (!zTag) {
                    errs.push(dock.tr("studio_dsl_hb_req", "{kind}(name) requires a hitbox tag name", { kind: kind }))
                    return
                }
                if (zSense && ["object", "cursor", "click", "window"].indexOf(zSense) < 0) {
                    errs.push(dock.tr("studio_dsl_hb_sense", "Unknown hitbox sense '{sense}' (use: object, cursor, click, window)", { sense: zSense }))
                    return
                }
                if (dock.selObj && dock.selObj.type === "hitbox") {
                    const selfTag = String(dock.selObj.hbTag || "")
                    const selfSense = String(dock.selObj.hbSense || "object").toLowerCase()
                    const effSense = zSense || selfSense
                    if (selfTag && zTag === selfTag && effSense === "object") {
                        errs.push(dock.tr("studio_dsl_hb_self", "Hitbox '{tag}' (Sense: Obj) cannot collide with itself — attach {kind}({tag}) to another object or switch Sense to Cursor / Click / Win", { tag: zTag, kind: kind }))
                    }
                }
                return
            }
            errs.push(dock.tr("studio_dsl_unknown_block", "Unknown block '{hdr} { ... }' (use: loop, if, proximity, on, on_pass, on_way, spawn)", { hdr: hdr }))
        }

        while (i < n) {
            const ch = src[i]
            if (inStr) {
                buf += ch
                if (esc) esc = false
                else if (ch === "\\") esc = true
                else if (ch === inStr) inStr = ""
                i++
                continue
            }
            if (ch === '"' || ch === "'") {
                inStr = ch
                buf += ch
                i++
                continue
            }
            if (ch === "(") { paren++; buf += ch; i++; continue }
            if (ch === ")") { paren = Math.max(0, paren - 1); buf += ch; i++; continue }
            if (ch === "[") { bracket++; buf += ch; i++; continue }
            if (ch === "]") { bracket = Math.max(0, bracket - 1); buf += ch; i++; continue }
            if (paren === 0 && bracket === 0) {
                if (ch === ";" || ch === "\n") {
                    const cur = buf.trim()
                    if (cur && /^(?:loop(?:\s*\(.*\))?|if\s*\(.+\)|(?:on|on_pass|on_way|spawn|proximity)\s*\(.+\))$/.test(cur)) {
                        let j = i + 1
                        while (j < n && (src[j] === " " || src[j] === "\t" || src[j] === "\r" || src[j] === "\n")) j++
                        if (j < n && src[j] === "{") { i++; continue }
                    }
                    checkStmt(buf)
                    buf = ""
                    i++
                    continue
                }
                if (ch === "{") {
                    checkBlockHeader(buf)
                    buf = ""
                    braceDepth++
                    i++
                    continue
                }
                if (ch === "}") {
                    checkStmt(buf)
                    buf = ""
                    if (braceDepth <= 0) errs.push(dock.tr("studio_dsl_extra_brace", "Extra closing '}'"))
                    else braceDepth--
                    i++
                    continue
                }
            }
            buf += ch
            i++
        }
        checkStmt(buf)
        if (braceDepth > 0) errs.push(dock.tr("studio_dsl_unclosed_brace", "Unclosed '{' block ({n})", { n: braceDepth }))
        return errs
    }

    readonly property var currentDslErrors: validateTriggerDsl(trigArea.text, activeTrigger)

    function focusTrigger(tkey) { activeTrigger = tkey; trigArea.text = currentTrigCode() }

    property real uiTimeVal: 3
    property string uiTimeUnit: "s"
    property string uiTimeMode: "after"

    function syncTimeUiFromSel() {
        if (!selObj) return
        uiTimeVal = (selObj.timeValue !== undefined) ? Number(selObj.timeValue) : 3
        uiTimeUnit = selObj.timeUnit ? String(selObj.timeUnit) : "s"
        uiTimeMode = selObj.timeMode ? String(selObj.timeMode) : "after"
        if (typeof timeValField !== "undefined" && timeValField && !timeValField.activeFocus) {
            timeValField.text = String(uiTimeVal)
        }
    }

    function applyTimeUi(v, u, m) {
        const nv = Math.max(0, Number(v))
        const nu = (u === "ms" || u === "m") ? u : "s"
        const nm = (m === "every") ? "every" : "after"
        uiTimeVal = nv
        uiTimeUnit = nu
        uiTimeMode = nm
        if (selectedIdx >= 0) {
            updateTimeConfig(selectedIdx, { timeValue: nv, timeUnit: nu, timeMode: nm })
        }
    }

    function formatTimeSec(val, unit) {
        const v = Math.max(0, Number(val || 0))
        const sec = unit === "ms" ? (v / 1000.0) : (unit === "m" ? (v * 60.0) : v)
        if (sec < 1.0) return sec.toFixed(3) + "s"
        if (sec < 60.0) return sec.toFixed(2) + "s"
        const m = Math.floor(sec / 60)
        const r = (sec - m * 60).toFixed(1)
        return m + "m " + r + "s (" + sec.toFixed(1) + "s)"
    }

    function currentTrigCode() {
        if (!selObj || !selObj.triggers) return ""
        return String(selObj.triggers[activeTrigger] || "")
    }

    function previewDefAtCursor(raw, pos) {
        const s = String(raw || "")
        if (!s.trim()) return "// Trigger is sleeping — open 'API / Defs' to see all 20 functions"
        let p = Math.max(0, Math.min(s.length - 1, pos))
        if (p > 0 && !/[A-Za-z0-9_]/.test(s[p]) && /[A-Za-z0-9_]/.test(s[p - 1])) p -= 1
        if (/[A-Za-z0-9_]/.test(s[p])) {
            let a = p, b = p + 1
            while (a > 0 && /[A-Za-z0-9_]/.test(s[a - 1])) a--
            while (b < s.length && /[A-Za-z0-9_]/.test(s[b])) b++
            const doc = lookupApiByName(s.slice(a, b))
            if (doc) return doc.sig + "\n// " + doc.desc + "\n" + doc.def
        }
        const stmts = s.split(/[;\n]+/)
        const lines = []
        for (let i = 0; i < stmts.length; i++) {
            const st = stmts[i].trim()
            if (!st || st.startsWith("//")) continue
            const mc = st.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*\(/)
            if (mc) {
                const d = lookupApiByName(mc[1])
                if (d) { lines.push("// " + d.sig + "\n" + d.def); continue }
            }
            lines.push(st + ";")
        }
        return lines.length > 0 ? lines.join("\n") : "// Trigger is sleeping"
    }

    function insertDslSnippet(codeStr, preferredTrig, replaceMode) {
        if (selectedIdx < 0 || selectedIdx >= objects.length) {
            addObject("orb")
            return
        }
        const targetTrig = (preferredTrig && preferredTrig !== "any") ? preferredTrig : activeTrigger
        activeTrigger = targetTrig
        const cur = (selObj && selObj.triggers && selObj.triggers[targetTrig]) ? String(selObj.triggers[targetTrig]).trim() : ""
        let nextCode = codeStr
        if (!replaceMode && cur.length > 0) {
            nextCode = (cur.indexOf(codeStr) >= 0) ? cur : (cur + "\n" + codeStr)
        }
        trigArea.text = nextCode
        updateObjectTrigger(selectedIdx, targetTrig, nextCode)
        dockTab = "layers"
    }

    onSelObjChanged: { trigArea.text = currentTrigCode(); if (selObj && !timeValField.activeFocus) timeValField.text = String(selObj.timeValue !== undefined ? selObj.timeValue : 3) }
    onActiveTriggerChanged: trigArea.text = currentTrigCode()

    component DockBtn: Rectangle {
        id: db
        property string text: ""
        property bool active: false
        property bool danger: false
        property int btnH: 24
        signal clicked()

        readonly property bool cyberAct: active && !danger && dock.isCyber
        readonly property bool fluxAct: active && !danger && dock.isFlux
        readonly property bool hasMark: (cyberAct || fluxAct) && dbLbl.implicitWidth > 16

        implicitHeight: btnH
        implicitWidth: Math.max(btnH, dbLbl.implicitWidth + (hasMark ? 18 : 10))
        radius: dock.pillRadius === 999 ? Math.round(btnH / 2) : dock.ctrlRadius
        color: danger
            ? "#28ff4d6d"
            : (cyberAct
                ? dock.accentDim
                : (fluxAct
                    ? Qt.rgba(dock.accent.r, dock.accent.g, dock.accent.b, 0.22)
                    : (active ? dock.accent : (dbMa.containsMouse ? "#28ffffff" : "#14ffffff"))))
        border.width: danger
            ? 1
            : ((cyberAct || fluxAct) ? 1.3 : (dock.isMaterial ? 0 : (active ? 0 : 1)))
        border.color: danger ? "#aaff4d6d" : ((cyberAct || fluxAct) ? dock.accent : dock.borderColor)

        Rectangle {
            visible: db.cyberAct && db.hasMark
            anchors.left: parent.left
            anchors.leftMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            width: 2.5
            height: Math.round(parent.height * 0.52)
            radius: 1
            color: dock.accent
        }

        Rectangle {
            visible: db.fluxAct && db.hasMark
            anchors.left: parent.left
            anchors.leftMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            width: 4
            height: 4
            radius: 2
            color: dock.accent
        }

        Text {
            id: dbLbl
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: db.hasMark ? 3 : 0
            text: db.text
            color: db.danger
                ? "#ffd6df"
                : ((db.cyberAct || db.fluxAct) ? dock.textMain : (db.active ? dock.textOnAccent : dock.textMain))
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 10
            font.bold: db.active
        }
        MouseArea { id: dbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: db.clicked() }
    }

    component DockSlider: Item {
        id: ds
        property real lo: 0
        property real hi: 1
        property real step: 0.05
        property real value: 0.5
        property bool showInput: true
        property int inputWidth: 56
        property real hardMin: -1e9
        property real hardMax: 1e9
        signal moved(real v)
        implicitHeight: showInput ? 22 : 18
        readonly property int autoDec: (step >= 1) ? 0 : (step >= 0.1 ? 1 : 2)
        readonly property real trackW: Math.max(24, width - (showInput ? (inputWidth + 6) : 0))
        readonly property real frac: Math.max(0, Math.min(1, (value - lo) / Math.max(0.0001, hi - lo)))

        function fmtVal(v) {
            const num = Number(v)
            if (isNaN(num)) return "0"
            if (autoDec === 0) return String(Math.round(num))
            return String(Number(num.toFixed(autoDec)))
        }

        function applyX(mx) {
            const f = Math.max(0, Math.min(1, mx / Math.max(1, trackW)))
            let v = lo + f * (hi - lo)
            if (step > 0) v = Math.round((v - lo) / step) * step + lo
            moved(Number(Math.max(lo, Math.min(hi, v)).toFixed(3)))
        }

        function commitInput() {
            const raw = String(valInput.text || "").trim().replace(",", ".")
            if (!raw) return
            const v = parseFloat(raw)
            if (!isNaN(v)) {
                const clamped = Number(Math.max(hardMin, Math.min(hardMax, v)).toFixed(3))
                if (Math.abs(clamped - Number(ds.value)) > 0.0001) {
                    moved(clamped)
                }
            }
        }

        Item {
            id: trackWrap
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: ds.trackW
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 4; radius: 2; color: "#28ffffff"
                Rectangle { width: parent.width * ds.frac; height: parent.height; radius: 2; color: dock.accent }
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(parent.width - width, parent.width * ds.frac - width * 0.5))
                width: 12; height: 12; radius: 6; color: "#ffffff"; border.width: 2; border.color: dock.accent
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onPressed: m => ds.applyX(m.x)
                onPositionChanged: m => { if (pressed) ds.applyX(m.x) }
            }
        }

        TextField {
            id: valInput
            visible: ds.showInput
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: ds.inputWidth
            height: 22
            color: dock.textMain
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 10
            horizontalAlignment: Text.AlignRight
            topPadding: 1; bottomPadding: 1; leftPadding: 4; rightPadding: 6
            background: Rectangle {
                radius: 5
                color: "#1cffffff"
                border.width: 1
                border.color: valInput.activeFocus ? dock.accent : dock.borderColor
            }
            Binding {
                target: valInput
                property: "text"
                when: !valInput.activeFocus
                value: ds.fmtVal(ds.value)
            }
            onEditingFinished: ds.commitInput()
            onAccepted: {
                ds.commitInput()
                dock.forceActiveFocus()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 5
            Text { Layout.fillWidth: true; text: "󱐋 " + dock.tr("studio_ul_title", "UNDERLAYER 2D"); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.bold: true }
            DockBtn { text: "󱐋 " + dock.tr("studio_ul_compile", "Compile"); active: true; btnH: 24; onClicked: dock.compileRequested() }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            DockBtn { Layout.fillWidth: true; btnH: 25; text: dock.tr("studio_ul_tab_layers", "Layers") + " (" + dock.objects.length + ")"; active: dock.dockTab === "layers"; onClicked: dock.dockTab = "layers" }
            DockBtn { Layout.fillWidth: true; btnH: 25; text: "󰕾 " + dock.tr("studio_ul_tab_sfx", "SFX"); active: dock.dockTab === "sfx"; onClicked: dock.dockTab = "sfx" }
            DockBtn { Layout.fillWidth: true; btnH: 25; text: "󰊕 " + dock.tr("studio_ul_tab_api", "API"); active: dock.dockTab === "api"; onClicked: dock.dockTab = "api" }
            DockBtn { Layout.fillWidth: true; btnH: 25; text: dock.tr("studio_ul_tab_presets", "Presets"); active: dock.dockTab === "presets"; onClicked: dock.dockTab = "presets" }
        }

        // ВКЛАДКА 1: LAYERS & INSPECTOR
        ColumnLayout {
            visible: dock.dockTab === "layers"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7

            Flow {
                Layout.fillWidth: true
                spacing: 4
                DockBtn { text: "+ Orb"; onClicked: dock.addObject("orb") }
                DockBtn { text: "+ Ring"; onClicked: dock.addObject("ring") }
                DockBtn { text: "+ Rect"; onClicked: dock.addObject("rect") }
                DockBtn { text: "+ Tri"; onClicked: dock.addObject("tri") }
                DockBtn { text: "+ Hex"; onClicked: dock.addObject("hex") }
                DockBtn { text: "+ Star"; onClicked: dock.addObject("star") }
                DockBtn { text: "+ Diam"; onClicked: dock.addObject("diamond") }
                DockBtn { text: "+ Line"; onClicked: dock.addObject("line") }
                DockBtn { text: "+ Arc"; onClicked: dock.addObject("arc") }
                DockBtn { text: "+ CAVA"; onClicked: dock.addObject("cava_ring") }
                DockBtn { text: "+ Part."; onClicked: dock.addObject("particles") }
                DockBtn { text: "+ Text"; onClicked: dock.addObject("text") }
                DockBtn { text: "+ Obj"; active: true; onClicked: dock.addObject("asset") }
                DockBtn { text: "+ Hitbox"; onClicked: dock.addObject("hitbox") }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 116
                radius: 10; color: "#14ffffff"; border.width: 1; border.color: dock.borderColor; clip: true
                Flickable {
                    anchors.fill: parent; anchors.margins: 6
                    contentWidth: width; contentHeight: layerCol.implicitHeight
                    ColumnLayout {
                        id: layerCol; width: parent.width; spacing: 4
                        Text { visible: dock.objects.length === 0; text: dock.tr("studio_ul_no_layers", "No visual layers yet.\nClick + Orb or + CAVA above."); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        Repeater {
                            model: dock.objects
                            delegate: Rectangle {
                                id: lRow
                                required property var modelData
                                required property int index
                                readonly property bool isSel: dock.isIdxSelected(index)
                                readonly property bool isPrimary: index === dock.selectedIdx
                                Layout.fillWidth: true; height: 28; radius: 7
                                color: isPrimary ? dock.accentDim : (isSel ? Qt.rgba(dock.accent.r, dock.accent.g, dock.accent.b, 0.16) : "#12ffffff")
                                border.width: 1; border.color: isPrimary ? dock.accent : (isSel ? Qt.rgba(dock.accent.r, dock.accent.g, dock.accent.b, 0.65) : "#18ffffff")
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 5; spacing: 4
                                    Rectangle {
                                        readonly property int zv: (lRow.modelData && lRow.modelData.zLayer !== undefined) ? Math.round(Number(lRow.modelData.zLayer)) : 0
                                        implicitHeight: 18; implicitWidth: Math.max(24, zTagTxt.implicitWidth + 8); radius: 4
                                        color: zv < 0 ? "#2838bdf8" : (zv > 0 ? "#30c084fc" : "#18ffffff")
                                        border.width: 1; border.color: zv < 0 ? "#6638bdf8" : (zv > 0 ? "#88c084fc" : "#26ffffff")
                                        Text { id: zTagTxt; anchors.centerIn: parent; text: (lRow.modelData && lRow.modelData.type === "hitbox") ? "⬚" : ("L" + (parent.zv > 0 ? "+" + parent.zv : String(parent.zv))); color: parent.zv < 0 ? "#7dd3fc" : (parent.zv > 0 ? "#e9d5ff" : dock.dim); font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                                    }
                                    Text { Layout.fillWidth: true; text: (lRow.modelData.name || lRow.modelData.type) + ((lRow.modelData.path && lRow.modelData.path.length > 1) ? " 󰑔" : ""); elide: Text.ElideRight; color: lRow.modelData.visible === false ? "#66ffffff" : dock.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: lRow.isSel }
                                    DockBtn { btnH: 20; text: "↑"; opacity: lRow.index > 0 ? 1.0 : 0.35; onClicked: if (lRow.index > 0) dock.reorderObject(lRow.index, -1) }
                                    DockBtn { btnH: 20; text: "↓"; opacity: lRow.index < dock.objects.length - 1 ? 1.0 : 0.35; onClicked: if (lRow.index < dock.objects.length - 1) dock.reorderObject(lRow.index, 1) }
                                    DockBtn { btnH: 20; text: lRow.modelData.visible === false ? "󰈉" : "󰈈"; onClicked: dock.updateObjectProp(lRow.index, "visible", lRow.modelData.visible === false) }
                                    DockBtn { btnH: 20; danger: true; text: "✕"; onClicked: dock.removeObject(lRow.index) }
                                }
                                MouseArea { anchors.fill: parent; anchors.rightMargin: 108; cursorShape: Qt.PointingHandCursor; onClicked: m => { dock.forceActiveFocus(); if (m.modifiers & (Qt.ShiftModifier | Qt.ControlModifier)) dock.toggleSelectObject(lRow.index); else dock.selectObject(lRow.index) } }
                            }
                        }
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                contentWidth: width; contentHeight: inspCol.implicitHeight
                ColumnLayout {
                    id: inspCol; width: parent.width; spacing: 7; visible: dock.selObj !== null

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: dock.tr("studio_ul_layer_lbl", "LAYER:"); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        TextField {
                            id: nameEditField
                            Layout.fillWidth: true
                            implicitHeight: 22
                            text: dock.selObj ? String(dock.selObj.name || "") : ""
                            color: dock.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                            font.bold: true
                            topPadding: 1; bottomPadding: 1
                            background: Rectangle { radius: 5; color: "#18ffffff"; border.width: 1; border.color: nameEditField.activeFocus ? dock.accent : "#22ffffff" }
                            onTextEdited: if (dock.selectedIdx >= 0) dock.updateObjectProp(dock.selectedIdx, "name", text)
                        }
                        DockBtn { visible: !!(dock.selObj && dock.selObj.path && dock.selObj.path.length > 1); btnH: 20; danger: true; text: dock.tr("studio_ul_clear_path", "Clear Path"); onClicked: dock.clearObjectPath(dock.selectedIdx) }
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { text: dock.tr("studio_ul_layer_z", "Layer ID (Z):"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        Text {
                            Layout.fillWidth: true
                            text: {
                                const zv = (dock.selObj && dock.selObj.zLayer !== undefined) ? Math.round(Number(dock.selObj.zLayer)) : 0
                                return zv < 0 ? (dock.tr("studio_ul_z_bg", "bg") + " (" + zv + ")") : (zv > 0 ? (dock.tr("studio_ul_z_front", "front") + " (+" + zv + ")") : dock.tr("studio_ul_z_base", "base (0)"))
                            }
                            color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9
                        }
                        DockBtn {
                            btnH: 20; text: "−"
                            onClicked: if (dock.selectedIdx >= 0 && dock.selObj) dock.updateObjectProp(dock.selectedIdx, "zLayer", Math.round(Number(dock.selObj.zLayer || 0)) - 1)
                        }
                        TextField {
                            id: zLayerField
                            Layout.preferredWidth: 44
                            implicitHeight: 20
                            horizontalAlignment: Text.AlignHCenter
                            color: dock.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            topPadding: 1; bottomPadding: 1; leftPadding: 3; rightPadding: 3
                            background: Rectangle { radius: 5; color: "#18ffffff"; border.width: 1; border.color: zLayerField.activeFocus ? dock.accent : "#22ffffff" }
                            Binding {
                                target: zLayerField
                                property: "text"
                                when: !zLayerField.activeFocus
                                value: dock.selObj ? String(Math.round(Number(dock.selObj.zLayer || 0))) : "0"
                            }
                            onAccepted: {
                                const nv = Math.round(Number(text.trim()))
                                if (text.trim().length > 0 && !isNaN(nv) && dock.selectedIdx >= 0) {
                                    dock.updateObjectProp(dock.selectedIdx, "zLayer", Math.max(-99, Math.min(99, nv)))
                                }
                                dock.forceActiveFocus()
                            }
                        }
                        DockBtn {
                            btnH: 20; text: "+"
                            onClicked: if (dock.selectedIdx >= 0 && dock.selObj) dock.updateObjectProp(dock.selectedIdx, "zLayer", Math.round(Number(dock.selObj.zLayer || 0)) + 1)
                        }
                        DockBtn {
                            btnH: 20; text: "0"
                            onClicked: if (dock.selectedIdx >= 0) dock.updateObjectProp(dock.selectedIdx, "zLayer", 0)
                        }
                    }


                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.type === "text")
                        Layout.fillWidth: true
                        implicitHeight: txtCardCol.implicitHeight + 12
                        radius: 8
                        color: "#18141e2e"
                        border.width: 1
                        border.color: "#44a6e3a1"

                        ColumnLayout {
                            id: txtCardCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5

                            readonly property string curExpr: (dock.selObj && dock.selObj.printExpr !== undefined) ? String(dock.selObj.printExpr) : ('"' + ((dock.selObj && dock.selObj.text) ? dock.selObj.text : "SONARA") + '"')
                            readonly property string curFont: (dock.selObj && dock.selObj.font) ? String(dock.selObj.font) : "JetBrainsMono Nerd Font"

                            Text { text: "󰊄 " + dock.tr("studio_ul_text_hdr", "TEXT & FONT (SYNCED WITH print())"); color: "#a6e3a1"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }

                            TextField {
                                id: textValField
                                Layout.fillWidth: true
                                implicitHeight: 25
                                text: txtCardCol.curExpr
                                placeholderText: dock.tr("studio_ul_text_ph", '"Hello" or time / clock / date / bass / win')
                                color: dock.textMain
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                topPadding: 2; bottomPadding: 2
                                background: Rectangle { radius: 5; color: "#20ffffff"; border.width: 1; border.color: textValField.activeFocus ? "#a6e3a1" : dock.borderColor }
                                onTextEdited: if (dock.selectedIdx >= 0) dock.updatePrintParams(dock.selectedIdx, text, txtCardCol.curFont)
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 3
                                Repeater {
                                    model: ["time", "clock", "date", "timer", "bass", "win"]
                                    delegate: DockBtn {
                                        required property string modelData
                                        btnH: 19
                                        text: modelData
                                        active: txtCardCol.curExpr.trim() === modelData
                                        onClicked: {
                                            textValField.text = modelData
                                            dock.updatePrintParams(dock.selectedIdx, modelData, txtCardCol.curFont)
                                        }
                                    }
                                }
                            }

                            TextField {
                                id: fontValField
                                Layout.fillWidth: true
                                implicitHeight: 24
                                text: txtCardCol.curFont
                                placeholderText: dock.tr("studio_ul_font_ph", "Font family...")
                                color: dock.textMain
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                topPadding: 2; bottomPadding: 2
                                background: Rectangle { radius: 5; color: "#20ffffff"; border.width: 1; border.color: fontValField.activeFocus ? dock.accent : dock.borderColor }
                                onTextEdited: if (dock.selectedIdx >= 0) dock.updatePrintParams(dock.selectedIdx, txtCardCol.curExpr, text)
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 3
                                Repeater {
                                    model: [
                                        { id: "JetBrainsMono Nerd Font", lbl: "JetBrains" },
                                        { id: "sans-serif", lbl: "Sans" },
                                        { id: "serif", lbl: "Serif" },
                                        { id: "monospace", lbl: "Mono" }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        btnH: 19
                                        text: modelData.lbl
                                        active: txtCardCol.curFont === modelData.id
                                        onClicked: {
                                            fontValField.text = modelData.id
                                            dock.updatePrintParams(dock.selectedIdx, txtCardCol.curExpr, modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Конструктор CAVA-эквалайзера (6 режимов, физика, частоты, цвет, пресеты)
                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.type === "cava_ring")
                        Layout.fillWidth: true
                        implicitHeight: cavaCardCol.implicitHeight + 14
                        radius: 9
                        color: "#1a141028"
                        border.width: 1
                        border.color: "#55c084fc"

                        ColumnLayout {
                            id: cavaCardCol
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 6

                            readonly property string curMode: (dock.selObj && dock.selObj.cavaMode) ? String(dock.selObj.cavaMode) : "bars"
                            readonly property int curCount: (dock.selObj && dock.selObj.cavaCount !== undefined) ? Number(dock.selObj.cavaCount) : 32
                            readonly property real curGain: (dock.selObj && dock.selObj.cavaGain !== undefined) ? Number(dock.selObj.cavaGain) : 1.2
                            readonly property real curSmooth: (dock.selObj && dock.selObj.cavaSmooth !== undefined) ? Number(dock.selObj.cavaSmooth) : 0.68
                            readonly property real curGap: (dock.selObj && dock.selObj.cavaGap !== undefined) ? Number(dock.selObj.cavaGap) : 0.28
                            readonly property string curBand: (dock.selObj && dock.selObj.cavaBand) ? String(dock.selObj.cavaBand) : "full"
                            readonly property string curSym: (dock.selObj && dock.selObj.cavaSym) ? String(dock.selObj.cavaSym) : "center"
                            readonly property string curCMode: (dock.selObj && dock.selObj.cavaColorMode) ? String(dock.selObj.cavaColorMode) : "grad"
                            readonly property real curSpin: (dock.selObj && dock.selObj.cavaSpin !== undefined) ? Number(dock.selObj.cavaSpin) : 0.0
                            readonly property real curArc: (dock.selObj && dock.selObj.cavaArc !== undefined) ? Number(dock.selObj.cavaArc) : 360
                            readonly property string curDir: (dock.selObj && dock.selObj.cavaDir) ? String(dock.selObj.cavaDir) : "out"
                            readonly property bool curGlow: dock.selObj ? (dock.selObj.cavaGlow !== false) : true

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "󰎆 " + dock.tr("studio_ul_cava_hdr", "CAVA ENGINE"); color: "#c084fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                DockBtn {
                                    btnH: 19
                                    text: cavaCardCol.curGlow ? dock.tr("studio_ul_glow_on", "✦ Glow ON") : dock.tr("studio_ul_glow_off", "Glow OFF")
                                    active: cavaCardCol.curGlow
                                    onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaGlow", !cavaCardCol.curGlow)
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 3
                                Repeater {
                                    model: [
                                        { id: "club",  lbl: "Club Bars" },
                                        { id: "led",   lbl: "LED Meter" },
                                        { id: "wave",  lbl: "Liquid Wave" },
                                        { id: "sound", lbl: "Soundwave" },
                                        { id: "arc",   lbl: "Arc 180°" },
                                        { id: "ring",  lbl: "Cyber Ring" }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        btnH: 19
                                        text: modelData.lbl
                                        onClicked: dock.applyCavaPresetRequested(dock.selectedIdx, modelData.id)
                                    }
                                }
                            }

                            Text { text: dock.tr("studio_ul_cava_geom", "GEOMETRY"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 3
                                Repeater {
                                    model: [
                                        { id: "bars",   lbl: dock.tr("studio_ul_cava_bars", "Bars") },
                                        { id: "mirror", lbl: dock.tr("studio_ul_cava_mirror", "Mirror") },
                                        { id: "led",    lbl: "LED" },
                                        { id: "peaks",  lbl: dock.tr("studio_ul_cava_peaks", "Peaks") },
                                        { id: "wave",   lbl: dock.tr("studio_ul_cava_wave", "Wave") },
                                        { id: "radial", lbl: dock.tr("studio_ul_cava_radial", "Radial") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        btnH: 21
                                        text: modelData.lbl
                                        active: cavaCardCol.curMode === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaMode", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "full", lbl: dock.tr("studio_ul_cava_full", "Full") },
                                        { id: "bass", lbl: dock.tr("studio_ul_cava_bass", "Bass") },
                                        { id: "mid",  lbl: dock.tr("studio_ul_cava_mid", "Mid") },
                                        { id: "high", lbl: dock.tr("studio_ul_cava_high", "High") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: cavaCardCol.curBand === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaBand", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "center", lbl: dock.tr("studio_ul_cava_center", "Center") },
                                        { id: "lr",     lbl: "L → R" },
                                        { id: "rl",     lbl: "R → L" }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: cavaCardCol.curSym === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaSym", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "solid",    lbl: dock.tr("studio_ul_cava_solid", "Solid") },
                                        { id: "grad",     lbl: dock.tr("studio_ul_cava_grad", "Grad") },
                                        { id: "rainbow",  lbl: dock.tr("studio_ul_cava_rainbow", "Rainbow") },
                                        { id: "reactive", lbl: dock.tr("studio_ul_cava_reactive", "Reactive") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: cavaCardCol.curCMode === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaColorMode", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_bars", "Bars"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: String(cavaCardCol.curCount); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 8; hi: 64; step: 2; hardMin: 2; hardMax: 256
                                value: cavaCardCol.curCount
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaCount", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_gain", "Gain (Sensitivity)"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: cavaCardCol.curGain.toFixed(2) + "×"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0.3; hi: 3.0; step: 0.05; hardMin: 0.05
                                value: cavaCardCol.curGain
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaGain", v)
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_smooth", "Smoothness"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(cavaCardCol.curSmooth * 100) + "%"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0.0; hi: 0.92; step: 0.02; hardMin: 0.0; hardMax: 0.99
                                value: cavaCardCol.curSmooth
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaSmooth", v)
                            }

                            RowLayout {
                                visible: cavaCardCol.curMode !== "wave"
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_gap", "Bar Gap"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(cavaCardCol.curGap * 100) + "%"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                visible: cavaCardCol.curMode !== "wave"
                                Layout.fillWidth: true; lo: 0.05; hi: 0.75; step: 0.05; hardMin: 0.0; hardMax: 0.95
                                value: cavaCardCol.curGap
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaGap", v)
                            }

                            ColumnLayout {
                                visible: cavaCardCol.curMode === "radial"
                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 3
                                    Repeater {
                                        model: [
                                            { id: "out",  lbl: dock.tr("studio_ul_cava_out", "Out") },
                                            { id: "both", lbl: dock.tr("studio_ul_cava_both", "Both") },
                                            { id: "in",   lbl: dock.tr("studio_ul_cava_in", "In") }
                                        ]
                                        delegate: DockBtn {
                                            required property var modelData
                                            Layout.fillWidth: true; btnH: 19
                                            text: modelData.lbl
                                            active: cavaCardCol.curDir === modelData.id
                                            onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaDir", modelData.id)
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_arc", "Arc Angle"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                    Text { text: Math.round(cavaCardCol.curArc) + "°"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                }
                                DockSlider {
                                    Layout.fillWidth: true; lo: 60; hi: 360; step: 15; hardMin: 10; hardMax: 360
                                    value: cavaCardCol.curArc
                                    onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaArc", Math.round(v))
                                }

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 4
                                    Text { Layout.fillWidth: true; text: dock.tr("studio_ul_cava_spin", "Radial Spin"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                    Text { text: cavaCardCol.curSpin.toFixed(2); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                    DockBtn { btnH: 18; text: "0"; onClicked: dock.updateObjectProp(dock.selectedIdx, "cavaSpin", 0.0) }
                                }
                                DockSlider {
                                    Layout.fillWidth: true; lo: -2.5; hi: 2.5; step: 0.05
                                    value: cavaCardCol.curSpin
                                    onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cavaSpin", v)
                                }
                            }
                        }
                    }

                    // Настройки вольного хитбокса (Trigger Zone)
                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.type === "hitbox")
                        Layout.fillWidth: true
                        implicitHeight: hbCardCol.implicitHeight + 14
                        radius: 9
                        color: "#1a0b1d24"
                        border.width: 1
                        border.color: "#6622d3ee"

                        ColumnLayout {
                            id: hbCardCol
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 6

                            readonly property string curTag: (dock.selObj && dock.selObj.hbTag) ? String(dock.selObj.hbTag) : "center"
                            readonly property string curShape: (dock.selObj && dock.selObj.hbShape) ? String(dock.selObj.hbShape) : "rect"
                            readonly property string curSense: (dock.selObj && dock.selObj.hbSense) ? String(dock.selObj.hbSense) : "object"

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "⬚ " + dock.tr("studio_ul_hb_hdr", "HITBOX ZONE (INVISIBLE ON DESKTOP)"); color: "#22d3ee"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 5
                                Text { text: dock.tr("studio_ul_hb_tag", "Tag:"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                TextField {
                                    id: hbTagField
                                    Layout.fillWidth: true
                                    implicitHeight: 23
                                    placeholderText: "center"
                                    color: "#cffafe"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                    font.bold: true
                                    topPadding: 2; bottomPadding: 2; leftPadding: 6; rightPadding: 6
                                    background: Rectangle { radius: 5; color: "#22ffffff"; border.width: 1; border.color: hbTagField.activeFocus ? "#22d3ee" : "#3322d3ee" }
                                    Binding {
                                        target: hbTagField
                                        property: "text"
                                        when: !hbTagField.activeFocus
                                        value: hbCardCol.curTag
                                    }
                                    onTextEdited: {
                                        const clean = text.replace(/[^a-zA-Z0-9_-]/g, "")
                                        if (clean.length > 0 && dock.selectedIdx >= 0) {
                                            dock.updateObjectProp(dock.selectedIdx, "hbTag", clean)
                                        }
                                    }
                                    onAccepted: dock.forceActiveFocus()
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 4
                                Text { text: dock.tr("studio_ul_hb_shape", "Shape:"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Repeater {
                                    model: [
                                        { id: "rect",   lbl: dock.tr("studio_ul_hb_rect", "▭ Rect") },
                                        { id: "circle", lbl: dock.tr("studio_ul_hb_circle", "◯ Circle") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 20
                                        text: modelData.lbl
                                        active: hbCardCol.curShape === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "hbShape", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: dock.tr("studio_ul_hb_sense", "Sense:"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Repeater {
                                    model: [
                                        { id: "object", lbl: dock.tr("studio_ul_hb_obj", "Obj") },
                                        { id: "cursor", lbl: dock.tr("studio_ul_hb_cursor", "Cursor") },
                                        { id: "click",  lbl: dock.tr("studio_ul_hb_click", "Click") },
                                        { id: "window", lbl: dock.tr("studio_ul_hb_win", "Win") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 20
                                        text: modelData.lbl
                                        active: hbCardCol.curSense === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "hbSense", modelData.id)
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: "DSL: on(" + hbCardCol.curTag + "){} · on_pass(" + hbCardCol.curTag + "){} · on_way(" + hbCardCol.curTag + "){}"
                                color: "#a5f3fc"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 8
                            }
                        }
                    }

                    // Конструктор частиц (4 эмиттера, 5 форм, физика, отскок от окон, 6 пресетов)
                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.type === "particles")
                        Layout.fillWidth: true
                        implicitHeight: partCardCol.implicitHeight + 14
                        radius: 9
                        color: "#1a0e1b26"
                        border.width: 1
                        border.color: "#5538bdf8"

                        ColumnLayout {
                            id: partCardCol
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 6

                            readonly property string curEmit: (dock.selObj && dock.selObj.partEmitter) ? String(dock.selObj.partEmitter) : "box"
                            readonly property string curShape: (dock.selObj && dock.selObj.partShape) ? String(dock.selObj.partShape) : "glow"
                            readonly property int curCount: (dock.selObj && dock.selObj.partCount !== undefined) ? Number(dock.selObj.partCount) : 65
                            readonly property real curSpeed: (dock.selObj && dock.selObj.partSpeed !== undefined) ? Number(dock.selObj.partSpeed) : 70
                            readonly property real curDir: (dock.selObj && dock.selObj.partDir !== undefined) ? Number(dock.selObj.partDir) : 270
                            readonly property real curSpread: (dock.selObj && dock.selObj.partSpread !== undefined) ? Number(dock.selObj.partSpread) : 360
                            readonly property real curGrav: (dock.selObj && dock.selObj.partGravity !== undefined) ? Number(dock.selObj.partGravity) : -12
                            readonly property real curWind: (dock.selObj && dock.selObj.partWind !== undefined) ? Number(dock.selObj.partWind) : 0
                            readonly property real curLife: (dock.selObj && dock.selObj.partLife !== undefined) ? Number(dock.selObj.partLife) : 4.2
                            readonly property real curPSize: (dock.selObj && dock.selObj.partSize !== undefined) ? Number(dock.selObj.partSize) : 7.0
                            readonly property string curCMode: (dock.selObj && dock.selObj.partColorMode) ? String(dock.selObj.partColorMode) : "hue"
                            readonly property bool curWinBounce: dock.selObj ? (dock.selObj.partWinBounce !== false) : true
                            readonly property real curAudio: (dock.selObj && dock.selObj.partAudioReact !== undefined) ? Number(dock.selObj.partAudioReact) : 0.55
                            readonly property string curCursor: (dock.selObj && dock.selObj.partCursorMode) ? String(dock.selObj.partCursorMode) : "repel"

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "󱐌 " + dock.tr("studio_ul_part_hdr", "PARTICLE ENGINE"); color: "#38bdf8"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                DockBtn {
                                    btnH: 19
                                    text: partCardCol.curWinBounce ? dock.tr("studio_ul_part_splash_on", "Win Splash ON") : dock.tr("studio_ul_part_splash_off", "Win Splash OFF")
                                    active: partCardCol.curWinBounce
                                    onClicked: dock.updateObjectProp(dock.selectedIdx, "partWinBounce", !partCardCol.curWinBounce)
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 3
                                Repeater {
                                    model: [
                                        { id: "rain",      lbl: "Rain" },
                                        { id: "snow",      lbl: "Snow" },
                                        { id: "fireflies", lbl: "Fireflies" },
                                        { id: "embers",    lbl: "Embers" },
                                        { id: "fountain",  lbl: "Fountain" },
                                        { id: "warp",      lbl: "Warp Stars" }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        btnH: 19
                                        text: modelData.lbl
                                        onClicked: dock.applyPartPresetRequested(dock.selectedIdx, modelData.id)
                                    }
                                }
                            }

                            Text { text: dock.tr("studio_ul_part_emit_hdr", "EMITTER & SHAPE"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "box",    lbl: dock.tr("studio_ul_part_box", "Box") },
                                        { id: "point",  lbl: dock.tr("studio_ul_part_point", "Point") },
                                        { id: "ring",   lbl: dock.tr("studio_ul_part_ring", "Ring") },
                                        { id: "screen", lbl: dock.tr("studio_ul_part_screen", "Screen") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 20
                                        text: modelData.lbl
                                        active: partCardCol.curEmit === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "partEmitter", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "dot",    lbl: dock.tr("studio_ul_part_dot", "Dot") },
                                        { id: "glow",   lbl: dock.tr("studio_ul_part_glow", "Glow") },
                                        { id: "streak", lbl: dock.tr("studio_ul_part_streak", "Streak") },
                                        { id: "star",   lbl: dock.tr("studio_ul_part_star", "Star") },
                                        { id: "ring",   lbl: dock.tr("studio_ul_part_ring", "Ring") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 20
                                        text: modelData.lbl
                                        active: partCardCol.curShape === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "partShape", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "solid",   lbl: dock.tr("studio_ul_cava_solid", "Solid") },
                                        { id: "hue",     lbl: "Hue" },
                                        { id: "rainbow", lbl: dock.tr("studio_ul_cava_rainbow", "Rainbow") },
                                        { id: "fade",    lbl: dock.tr("studio_ul_part_hotcore", "Hot Core") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: partCardCol.curCMode === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "partColorMode", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: dock.tr("studio_ul_part_cursor", "Cursor:"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8 }
                                Repeater {
                                    model: [
                                        { id: "off",     lbl: dock.tr("studio_opt_off", "Off") },
                                        { id: "repel",   lbl: dock.tr("studio_ul_part_repel", "Repel") },
                                        { id: "attract", lbl: dock.tr("studio_ul_part_attract", "Attract") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: partCardCol.curCursor === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "partCursorMode", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_count", "Count"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: String(partCardCol.curCount); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 10; hi: 200; step: 5; hardMin: 1; hardMax: 1000
                                value: partCardCol.curCount
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partCount", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_speed", "Speed"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(partCardCol.curSpeed) + " px/s"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 10; hi: 900; step: 10; hardMin: 0
                                value: partCardCol.curSpeed
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partSpeed", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_size", "Particle Size"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: partCardCol.curPSize.toFixed(1) + "px"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 1.5; hi: 22; step: 0.5; hardMin: 0.5
                                value: partCardCol.curPSize
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partSize", v)
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_life", "Lifetime"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: partCardCol.curLife.toFixed(1) + "s"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0.5; hi: 8.0; step: 0.1; hardMin: 0.05
                                value: partCardCol.curLife
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partLife", v)
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_dir", "Direction / Spread"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(partCardCol.curDir) + "° / ±" + Math.round(partCardCol.curSpread * 0.5) + "°"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0; hi: 360; step: 5
                                value: partCardCol.curDir
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partDir", Math.round(v))
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0; hi: 360; step: 5
                                value: partCardCol.curSpread
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partSpread", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 4
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_grav", "Gravity"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(partCardCol.curGrav); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                DockBtn { btnH: 18; text: "0"; onClicked: dock.updateObjectProp(dock.selectedIdx, "partGravity", 0) }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: -300; hi: 800; step: 10
                                value: partCardCol.curGrav
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partGravity", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 4
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_wind", "Wind"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(partCardCol.curWind); color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                DockBtn { btnH: 18; text: "0"; onClicked: dock.updateObjectProp(dock.selectedIdx, "partWind", 0) }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: -300; hi: 300; step: 10
                                value: partCardCol.curWind
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partWind", Math.round(v))
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: dock.tr("studio_ul_part_bass", "Bass Boost"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Text { text: Math.round(partCardCol.curAudio * 100) + "%"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 0.0; hi: 2.0; step: 0.05; hardMin: 0
                                value: partCardCol.curAudio
                                onMoved: v => dock.updateObjectProp(dock.selectedIdx, "partAudioReact", v)
                            }
                        }
                    }

                    // Менеджер ассетов для слоя `+ Obj` (PNG / WebP / SVG / GIF)
                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.type === "asset")
                        Layout.fillWidth: true
                        implicitHeight: assetCardCol.implicitHeight + 14
                        radius: 9
                        color: "#1a181224"
                        border.width: 1
                        border.color: "#55f472b6"

                        ColumnLayout {
                            id: assetCardCol
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 6

                            readonly property string curFile: (dock.selObj && dock.selObj.assetFile) ? String(dock.selObj.assetFile) : ""
                            readonly property string curFit: (dock.selObj && dock.selObj.assetFit) ? String(dock.selObj.assetFit) : "fit"
                            readonly property bool curFlipX: !!(dock.selObj && dock.selObj.assetFlipX)
                            readonly property bool curFlipY: !!(dock.selObj && dock.selObj.assetFlipY)
                            readonly property bool curPixel: !!(dock.selObj && dock.selObj.assetPixelArt)
                            readonly property bool curGlow: !!(dock.selObj && dock.selObj.assetGlow)
                            property bool pathInputOpen: false

                            readonly property var imageAssets: {
                                const out = []
                                const all = dock.canvasAssets || []
                                for (let i = 0; i < all.length; i++) {
                                    if (all[i] && (all[i].kind === "image" || all[i].kind === "gif")) out.push(all[i])
                                }
                                return out
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text { Layout.fillWidth: true; text: "󰋩 " + dock.tr("studio_ul_asset_hdr", "OBJECT ASSET"); color: "#f472b6"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                DockBtn { btnH: 20; active: true; text: dock.tr("studio_ul_asset_import", "+ Import"); onClicked: dock.importAssetRequested(dock.selectedIdx) }
                                DockBtn { btnH: 20; text: dock.tr("studio_ul_asset_path", "Path"); active: assetCardCol.pathInputOpen; onClicked: assetCardCol.pathInputOpen = !assetCardCol.pathInputOpen }
                                DockBtn { btnH: 20; text: "󰑓"; onClicked: dock.refreshAssetsRequested() }
                            }

                            RowLayout {
                                visible: assetCardCol.pathInputOpen
                                Layout.fillWidth: true
                                spacing: 4
                                TextField {
                                    id: assetPathField
                                    Layout.fillWidth: true
                                    implicitHeight: 24
                                    placeholderText: "~/Pictures/sprite.png (or .gif/.svg)"
                                    color: dock.textMain
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9
                                    topPadding: 2; bottomPadding: 2
                                    background: Rectangle { radius: 5; color: "#20ffffff"; border.width: 1; border.color: assetPathField.activeFocus ? "#f472b6" : dock.borderColor }
                                    onAccepted: {
                                        if (text.trim().length > 0) {
                                            dock.importAssetPathRequested(dock.selectedIdx, text.trim())
                                            text = ""
                                            assetCardCol.pathInputOpen = false
                                        }
                                    }
                                }
                                DockBtn {
                                    btnH: 24; active: true; text: dock.tr("studio_ul_asset_add", "Add")
                                    onClicked: {
                                        if (assetPathField.text.trim().length > 0) {
                                            dock.importAssetPathRequested(dock.selectedIdx, assetPathField.text.trim())
                                            assetPathField.text = ""
                                            assetCardCol.pathInputOpen = false
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: assetCardCol.imageAssets.length === 0 ? 44 : Math.min(138, assetGrid.implicitHeight + 12)
                                radius: 7
                                color: "#cc070910"
                                border.width: 1
                                border.color: "#24ffffff"
                                clip: true

                                Text {
                                    visible: assetCardCol.imageAssets.length === 0
                                    anchors.centerIn: parent
                                    horizontalAlignment: Text.AlignHCenter
                                    text: dock.tr("studio_ul_asset_empty", "No assets in canvas/assets/ yet.\nClick '+ Import' to add PNG / WebP / SVG / GIF.")
                                    color: dock.dim
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 8
                                }

                                Flickable {
                                    visible: assetCardCol.imageAssets.length > 0
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    contentWidth: width
                                    contentHeight: assetGrid.implicitHeight
                                    clip: true

                                    Flow {
                                        id: assetGrid
                                        width: parent.width
                                        spacing: 5

                                        Repeater {
                                            model: assetCardCol.imageAssets
                                            delegate: Rectangle {
                                                id: aTile
                                                required property var modelData
                                                readonly property bool isCur: assetCardCol.curFile === modelData.rel
                                                width: Math.max(66, Math.floor((assetGrid.width - 10) / 3))
                                                height: 62
                                                radius: 6
                                                color: isCur ? dock.accentDim : "#18ffffff"
                                                border.width: isCur ? 1.8 : 1
                                                border.color: isCur ? "#f472b6" : "#26ffffff"
                                                clip: true

                                                Image {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.margins: 4
                                                    height: 36
                                                    source: aTile.modelData.url
                                                    fillMode: Image.PreserveAspectFit
                                                    smooth: true
                                                    asynchronous: true
                                                }

                                                Text {
                                                    anchors.bottom: parent.bottom
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.margins: 3
                                                    horizontalAlignment: Text.AlignHCenter
                                                    elide: Text.ElideMiddle
                                                    text: aTile.modelData.name
                                                    color: aTile.isCur ? "#ffffff" : dock.dim
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 8
                                                    font.bold: aTile.isCur
                                                }

                                                Rectangle {
                                                    visible: aTile.modelData.kind === "gif"
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.margins: 3
                                                    radius: 3
                                                    color: "#cc941dff"
                                                    implicitWidth: 20; implicitHeight: 11
                                                    Text { anchors.centerIn: parent; text: "GIF"; color: "#ffffff"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 7; font.bold: true }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: dock.selectAssetForLayerRequested(dock.selectedIdx, aTile.modelData.rel, aTile.modelData.name)
                                                }

                                                Rectangle {
                                                    anchors.top: parent.top
                                                    anchors.right: parent.right
                                                    anchors.margins: 2
                                                    width: 14; height: 14; radius: 4
                                                    color: delAMa.containsMouse ? "#eeff4d6d" : "#99090b12"
                                                    Text { anchors.centerIn: parent; text: "✕"; color: "#ffd6df"; font.pixelSize: 8; font.bold: true }
                                                    MouseArea {
                                                        id: delAMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: dock.deleteAssetRequested(aTile.modelData.name)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                Repeater {
                                    model: [
                                        { id: "fit",     lbl: dock.tr("studio_ul_asset_fit", "Fit") },
                                        { id: "stretch", lbl: dock.tr("studio_ul_asset_stretch", "Stretch") },
                                        { id: "cover",   lbl: dock.tr("studio_ul_asset_crop", "Crop") }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 19
                                        text: modelData.lbl
                                        active: assetCardCol.curFit === modelData.id
                                        onClicked: dock.updateObjectProp(dock.selectedIdx, "assetFit", modelData.id)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                DockBtn { Layout.fillWidth: true; btnH: 19; text: dock.tr("studio_ul_asset_flipx", "Flip X"); active: assetCardCol.curFlipX; onClicked: dock.updateObjectProp(dock.selectedIdx, "assetFlipX", !assetCardCol.curFlipX) }
                                DockBtn { Layout.fillWidth: true; btnH: 19; text: dock.tr("studio_ul_asset_flipy", "Flip Y"); active: assetCardCol.curFlipY; onClicked: dock.updateObjectProp(dock.selectedIdx, "assetFlipY", !assetCardCol.curFlipY) }
                                DockBtn { Layout.fillWidth: true; btnH: 19; text: dock.tr("studio_ul_asset_pixel", "Pixel"); active: assetCardCol.curPixel; onClicked: dock.updateObjectProp(dock.selectedIdx, "assetPixelArt", !assetCardCol.curPixel) }
                                DockBtn { Layout.fillWidth: true; btnH: 19; text: dock.tr("studio_ul_asset_glow", "✦ Glow"); active: assetCardCol.curGlow; onClicked: dock.updateObjectProp(dock.selectedIdx, "assetGlow", !assetCardCol.curGlow) }
                            }
                        }
                    }

                    // Позиция центра объекта в изотропных единицах %H (1 ед. = 1% высоты, 0,0 = центр экрана)
                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { text: dock.tr("studio_ul_pos", "Position"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        Text {
                            Layout.fillWidth: true
                            text: dock.selObj ? ("(" + dock.dispX(dock.selObj.x).toFixed(1) + ", " + dock.dispY(dock.selObj.y).toFixed(1) + ") %H") : ""
                            color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                        }
                        DockBtn {
                            btnH: 19
                            text: dock.coordYMode === "math" ? dock.tr("studio_ul_y_math", "Y↑ Math") : dock.tr("studio_ul_y_screen", "Y↓ Screen")
                            active: dock.coordYMode === "math"
                            onClicked: dock.setCoordYModeRequested(dock.coordYMode === "math" ? "screen" : "math")
                        }
                        DockBtn {
                            btnH: 19
                            text: "0, 0"
                            onClicked: if (dock.selectedIdx >= 0) dock.setPosRequested(dock.selectedIdx, Math.round(dock.canvasW * 0.5), Math.round(dock.canvasH * 0.5))
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { text: "X"; color: "#7dd3fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.preferredWidth: 12 }
                        DockSlider {
                            Layout.fillWidth: true
                            showInput: false
                            lo: -dock.maxXUnits
                            hi: dock.maxXUnits
                            step: 0.5
                            value: dock.selObj ? dock.dispX(dock.selObj.x) : 0
                            onMoved: v => {
                                if (dock.selectedIdx >= 0 && dock.selObj) {
                                    dock.updateObjectProp(dock.selectedIdx, "x", Math.round(dock.canvasW * 0.5 + v * dock.unitPx))
                                }
                            }
                        }
                        TextField {
                            id: posXField
                            Layout.preferredWidth: 56
                            implicitHeight: 21
                            horizontalAlignment: Text.AlignRight
                            color: dock.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            topPadding: 1; bottomPadding: 1; leftPadding: 4; rightPadding: 4
                            background: Rectangle { radius: 5; color: "#18ffffff"; border.width: 1; border.color: posXField.activeFocus ? "#7dd3fc" : "#22ffffff" }
                            Binding {
                                target: posXField
                                property: "text"
                                when: !posXField.activeFocus
                                value: dock.selObj ? String(dock.dispX(dock.selObj.x)) : "0"
                            }
                            onAccepted: {
                                const nv = Number(text.trim().replace(",", "."))
                                if (text.trim().length > 0 && !isNaN(nv) && dock.selectedIdx >= 0) {
                                    dock.updateObjectProp(dock.selectedIdx, "x", Math.round(dock.canvasW * 0.5 + nv * dock.unitPx))
                                }
                                dock.forceActiveFocus()
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { text: "Y"; color: "#86efac"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true; Layout.preferredWidth: 12 }
                        DockSlider {
                            Layout.fillWidth: true
                            showInput: false
                            lo: -dock.maxYUnits
                            hi: dock.maxYUnits
                            step: 0.5
                            value: dock.selObj ? dock.dispY(dock.selObj.y) : 0
                            onMoved: v => {
                                if (dock.selectedIdx >= 0 && dock.selObj) {
                                    const ys = dock.coordYMode === "math" ? -1 : 1
                                    dock.updateObjectProp(dock.selectedIdx, "y", Math.round(dock.canvasH * 0.5 + v * dock.unitPx * ys))
                                }
                            }
                        }
                        TextField {
                            id: posYField
                            Layout.preferredWidth: 56
                            implicitHeight: 21
                            horizontalAlignment: Text.AlignRight
                            color: dock.textMain
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            topPadding: 1; bottomPadding: 1; leftPadding: 4; rightPadding: 4
                            background: Rectangle { radius: 5; color: "#18ffffff"; border.width: 1; border.color: posYField.activeFocus ? "#86efac" : "#22ffffff" }
                            Binding {
                                target: posYField
                                property: "text"
                                when: !posYField.activeFocus
                                value: dock.selObj ? String(dock.dispY(dock.selObj.y)) : "0"
                            }
                            onAccepted: {
                                const nv = Number(text.trim().replace(",", "."))
                                if (text.trim().length > 0 && !isNaN(nv) && dock.selectedIdx >= 0) {
                                    const ys = dock.coordYMode === "math" ? -1 : 1
                                    dock.updateObjectProp(dock.selectedIdx, "y", Math.round(dock.canvasH * 0.5 + nv * dock.unitPx * ys))
                                }
                                dock.forceActiveFocus()
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: dock.tr("studio_ul_size", "Size"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        Text { text: dock.selObj ? Math.round(dock.selObj.size || 160) + "px" : ""; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                    }
                    DockSlider { Layout.fillWidth: true; lo: 40; hi: 640; step: 8; hardMin: 1; value: dock.selObj ? Number(dock.selObj.size !== undefined ? dock.selObj.size : 160) : 160; onMoved: v => dock.updateObjectProp(dock.selectedIdx, "size", v) }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { text: dock.tr("studio_ul_scale_x", "Scale X"); color: "#7dd3fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        Text {
                            Layout.fillWidth: true
                            text: (dock.selObj ? Number(dock.selObj.scaleX !== undefined ? dock.selObj.scaleX : 1.0).toFixed(2) : "1.00") + "×"
                            color: dock.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                        }
                        DockBtn {
                            btnH: 19
                            text: dock.scalePivot === "center" ? dock.tr("studio_ul_piv_center", "⊕ Center") : dock.tr("studio_ul_piv_edge", "◰ Edge")
                            active: dock.scalePivot === "center"
                            onClicked: dock.scalePivot = (dock.scalePivot === "center" ? "edge" : "center")
                        }
                        DockBtn {
                            btnH: 19
                            text: "1:1"
                            onClicked: if (dock.selectedIdx >= 0) dock.resetScaleRequested(dock.selectedIdx)
                        }
                    }
                    DockSlider {
                        Layout.fillWidth: true; lo: 0.2; hi: 4.0; step: 0.05; hardMin: 0.01
                        value: dock.selObj ? Number(dock.selObj.scaleX !== undefined ? dock.selObj.scaleX : 1.0) : 1.0
                        onMoved: v => dock.updateObjectProp(dock.selectedIdx, "scaleX", v)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: dock.tr("studio_ul_scale_y", "Scale Y"); color: "#86efac"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                        Text {
                            text: (dock.selObj ? Number(dock.selObj.scaleY !== undefined ? dock.selObj.scaleY : 1.0).toFixed(2) : "1.00") + "×"
                            color: dock.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10
                        }
                    }
                    DockSlider {
                        Layout.fillWidth: true; lo: 0.2; hi: 4.0; step: 0.05; hardMin: 0.01
                        value: dock.selObj ? Number(dock.selObj.scaleY !== undefined ? dock.selObj.scaleY : 1.0) : 1.0
                        onMoved: v => dock.updateObjectProp(dock.selectedIdx, "scaleY", v)
                    }

                    RowLayout {
                        Layout.fillWidth: true; spacing: 4
                        Text { Layout.fillWidth: true; text: dock.tr("studio_ul_rot", "Rotation"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        Text { text: (dock.selObj ? Math.round(Number(dock.selObj.baseRot || 0)) : 0) + "°"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        DockBtn { btnH: 18; text: "0°"; onClicked: if (dock.selectedIdx >= 0) dock.updateObjectProp(dock.selectedIdx, "baseRot", 0) }
                    }
                    DockSlider {
                        Layout.fillWidth: true; lo: 0; hi: 360; step: 5
                        value: dock.selObj ? Number(dock.selObj.baseRot || 0) : 0
                        onMoved: v => dock.updateObjectProp(dock.selectedIdx, "baseRot", v)
                    }

                    ColumnLayout {
                        visible: !!(dock.selObj && ["rect","tri","hex","star","diamond","line","arc","ring"].indexOf(String(dock.selObj.type || "")) >= 0)
                        Layout.fillWidth: true
                        spacing: 5

                        RowLayout {
                            visible: !!(dock.selObj && ["rect","tri","hex","star","diamond","line","arc"].indexOf(String(dock.selObj.type || "")) >= 0)
                            Layout.fillWidth: true; spacing: 4
                            Repeater {
                                model: [
                                    { id: "fill", label: dock.tr("studio_ul_style_fill", "Fill") },
                                    { id: "outline", label: dock.tr("studio_ul_style_outline", "Outline") },
                                    { id: "glow", label: dock.tr("studio_ul_style_glow", "Neon Glow") }
                                ]
                                delegate: DockBtn {
                                    required property var modelData
                                    Layout.fillWidth: true; btnH: 21
                                    text: modelData.label
                                    active: ((dock.selObj && dock.selObj.shapeStyle) ? String(dock.selObj.shapeStyle) : "fill") === modelData.id
                                    onClicked: dock.updateObjectProp(dock.selectedIdx, "shapeStyle", modelData.id)
                                }
                            }
                        }

                        RowLayout {
                            visible: !!(dock.selObj && (String(dock.selObj.type || "") === "ring" || String(dock.selObj.type || "") === "line" || String(dock.selObj.type || "") === "arc" || String(dock.selObj.shapeStyle || "fill") !== "fill"))
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: dock.tr("studio_ul_stroke_w", "Stroke Width"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                            Text { text: (dock.selObj ? Number(dock.selObj.strokeWidth !== undefined ? dock.selObj.strokeWidth : 4).toFixed(1) : "4.0") + "px"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        }
                        DockSlider {
                            visible: !!(dock.selObj && (String(dock.selObj.type || "") === "ring" || String(dock.selObj.type || "") === "line" || String(dock.selObj.type || "") === "arc" || String(dock.selObj.shapeStyle || "fill") !== "fill"))
                            Layout.fillWidth: true; lo: 1.5; hi: 28; step: 0.5; hardMin: 0.5
                            value: dock.selObj ? Number(dock.selObj.strokeWidth !== undefined ? dock.selObj.strokeWidth : 4) : 4
                            onMoved: v => dock.updateObjectProp(dock.selectedIdx, "strokeWidth", v)
                        }

                        RowLayout {
                            visible: !!(dock.selObj && String(dock.selObj.type || "") === "rect")
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: dock.tr("studio_ul_corner_r", "Corner Round"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                            Text { text: (dock.selObj ? Math.round(Number(dock.selObj.cornerRadius !== undefined ? dock.selObj.cornerRadius : 0.18) * 100) : 18) + "%"; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        }
                        DockSlider {
                            visible: !!(dock.selObj && String(dock.selObj.type || "") === "rect")
                            Layout.fillWidth: true; lo: 0.0; hi: 0.90; step: 0.05; hardMin: 0.0; hardMax: 1.0
                            value: dock.selObj ? Number(dock.selObj.cornerRadius !== undefined ? dock.selObj.cornerRadius : 0.18) : 0.18
                            onMoved: v => dock.updateObjectProp(dock.selectedIdx, "cornerRadius", v)
                        }
                    }



                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: dock.tr("studio_ul_opacity", "Opacity"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                        Text { text: dock.selObj ? Math.round((dock.selObj.opacity !== undefined ? dock.selObj.opacity : 0.85) * 100) + "%" : ""; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                    }
                    DockSlider { Layout.fillWidth: true; lo: 0.0; hi: 1.0; step: 0.05; hardMin: 0.0; hardMax: 1.0; value: dock.selObj ? Number(dock.selObj.opacity !== undefined ? dock.selObj.opacity : 0.85) : 0.85; onMoved: v => dock.updateObjectProp(dock.selectedIdx, "opacity", v) }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            DockBtn {
                                btnH: 23; text: "Matugen"
                                active: !dock.selObj || dock.selObj.colorMode === "accent"
                                onClicked: dock.updateObjectProp(dock.selectedIdx, "colorMode", "accent")
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                height: 23; radius: 6
                                color: dock.colorPickerOpen ? dock.accentDim : "#18ffffff"
                                border.width: 1
                                border.color: dock.colorPickerOpen ? dock.accent : dock.borderColor
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 5; anchors.rightMargin: 6; spacing: 5
                                    Rectangle {
                                        width: 14; height: 14; radius: 4
                                        color: (dock.selObj && dock.selObj.colorMode === "custom" && dock.selObj.color) ? dock.selObj.color : dock.accent
                                        border.width: 1; border.color: "#ccffffff"
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: "󰏘 RGB Hex " + (dock.colorPickerOpen ? "▴" : "▾")
                                        color: dock.textMain
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 9
                                        font.bold: true
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: dock.colorPickerOpen = !dock.colorPickerOpen
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            Repeater {
                                model: ["#ffffff", "#f598d8", "#38bdf8", "#4ade80", "#fbbf24", "#fb7185", "#941dff", "#000000"]
                                delegate: Rectangle {
                                    required property string modelData
                                    Layout.fillWidth: true; height: 18; radius: 5; color: modelData
                                    border.width: (dock.selObj && dock.selObj.colorMode === "custom" && String(dock.selObj.color || "").toLowerCase() === modelData) ? 2 : 1
                                    border.color: modelData === "#000000" ? "#66ffffff" : "#aaffffff"
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            dock.updateObjectProp(dock.selectedIdx, "colorMode", "custom")
                                            dock.updateObjectProp(dock.selectedIdx, "color", modelData)
                                        }
                                    }
                                }
                            }
                        }

                        HexColorPicker {
                            i18n: dock.i18n
                            i18nRev: dock.i18nRev
                            visible: dock.colorPickerOpen
                            Layout.fillWidth: true
                            accent: dock.accent
                            dim: dock.dim
                            textMain: dock.textMain
                            borderColor: dock.borderColor
                            currentHex: (dock.selObj && dock.selObj.colorMode === "custom" && dock.selObj.color) ? String(dock.selObj.color) : String(dock.accent)
                            onColorPicked: hx => {
                                if (dock.selectedIdx < 0) return
                                if (!dock.selObj || dock.selObj.colorMode !== "custom") dock.updateObjectProp(dock.selectedIdx, "colorMode", "custom")
                                dock.updateObjectProp(dock.selectedIdx, "color", hx)
                            }
                        }
                    }

                    Rectangle {
                        visible: !!(dock.selObj && dock.selObj.path && dock.selObj.path.length >= 2)
                        Layout.fillWidth: true
                        implicitHeight: pmCol.implicitHeight + 12
                        radius: 8
                        color: "#180c1828"
                        border.width: 1
                        border.color: "#4438bdf8"

                        ColumnLayout {
                            id: pmCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "󰑔 " + dock.tr("studio_ul_path_spd", "PATH SPEED (%H/S)"); color: "#7dd3fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                                Text {
                                    text: (dock.selObj ? Math.round(Number(dock.selObj.pathSpeedPx !== undefined ? dock.selObj.pathSpeedPx : 260)) : 260) + " %H/s"
                                    color: dock.accent
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                            }
                            DockSlider {
                                Layout.fillWidth: true; lo: 2; hi: 120; step: 1; hardMin: 0.1
                                value: dock.selObj ? Number(dock.selObj.pathSpeedPx !== undefined ? dock.selObj.pathSpeedPx : 260) : 260
                                onMoved: v => dock.updatePathParams(dock.selectedIdx, v, (dock.selObj && dock.selObj.pathMode) ? dock.selObj.pathMode : "loop")
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 4
                                Repeater {
                                    model: [
                                        { id: "loop", label: "Loop" },
                                        { id: "pingpong", label: "Ping-Pong" },
                                        { id: "once", label: "Once" }
                                    ]
                                    delegate: DockBtn {
                                        required property var modelData
                                        Layout.fillWidth: true; btnH: 20
                                        text: modelData.label
                                        active: ((dock.selObj && dock.selObj.pathMode) ? dock.selObj.pathMode : "loop") === modelData.id
                                        onClicked: dock.updatePathParams(dock.selectedIdx, dock.selObj ? Number(dock.selObj.pathSpeedPx !== undefined ? dock.selObj.pathSpeedPx : 260) : 260, modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // Время жизни слоя (life_time: -1 = бесконечно)
                    RowLayout {
                        id: lifeTimeRow
                        Layout.fillWidth: true; spacing: 5
                        readonly property real curLt: (dock.selObj && dock.selObj.lifeTime !== undefined) ? Number(dock.selObj.lifeTime) : -1
                        Text { text: dock.tr("studio_ul_life_time", "Life (s):"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        TextField {
                            id: lifeTimeField
                            Layout.fillWidth: true
                            implicitHeight: 22
                            color: lifeTimeRow.curLt < 0 ? dock.dim : "#f9e2af"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 10
                            font.bold: lifeTimeRow.curLt >= 0
                            horizontalAlignment: Text.AlignHCenter
                            topPadding: 1; bottomPadding: 1
                            background: Rectangle { radius: 5; color: "#1cffffff"; border.width: 1; border.color: lifeTimeField.activeFocus ? dock.accent : dock.borderColor }
                            Binding {
                                target: lifeTimeField
                                property: "text"
                                when: !lifeTimeField.activeFocus
                                value: lifeTimeRow.curLt < 0 ? "-1" : String(Number(lifeTimeRow.curLt.toFixed(2)))
                            }
                            onEditingFinished: {
                                const v = parseFloat(text.replace(",", "."))
                                if (!isNaN(v) && dock.selectedIdx >= 0) {
                                    dock.updateObjectProp(dock.selectedIdx, "lifeTime", v < 0 ? -1 : v)
                                }
                            }
                            onAccepted: dock.forceActiveFocus()
                        }
                        DockBtn {
                            btnH: 22; text: "∞ (-1)"
                            active: lifeTimeRow.curLt < 0
                            onClicked: if (dock.selectedIdx >= 0) dock.updateObjectProp(dock.selectedIdx, "lifeTime", -1)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: dock.tr("studio_ul_trig_hdr", "SLEEPING TRIGGERS"); color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                        DockBtn { btnH: 20; text: "󰊕 " + dock.tr("studio_ul_funcs_btn", "Functions ▸"); onClicked: dock.dockTab = "api" }
                    }

                    Flow {
                        Layout.fillWidth: true; spacing: 4
                        Repeater {
                            model: ["onTick", "onTime", "onBeat", "onCursor", "onClick", "onWorld", "onWindow", "onHitbox"]
                            delegate: DockBtn {
                                required property string modelData
                                readonly property bool hasCode: !!(dock.selObj && dock.selObj.triggers && String(dock.selObj.triggers[modelData] || "").trim().length > 0)
                                btnH: 22; text: (hasCode ? "● " : "") + modelData; active: dock.activeTrigger === modelData
                                onClicked: dock.activeTrigger = modelData
                            }
                        }
                    }

                    Rectangle {
                        visible: dock.activeTrigger === "onHitbox"
                        Layout.fillWidth: true
                        implicitHeight: hbHelperCol.implicitHeight + 12
                        radius: 8
                        color: "#1a0b1d24"
                        border.width: 1
                        border.color: "#5522d3ee"

                        ColumnLayout {
                            id: hbHelperCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5

                            readonly property var hbZonesList: {
                                const out = []
                                const arr = dock.objects || []
                                for (let i = 0; i < arr.length; i++) {
                                    if (arr[i] && arr[i].type === "hitbox") {
                                        out.push({ tag: String(arr[i].hbTag || "zone_" + (i + 1)), sense: String(arr[i].hbSense || "object") })
                                    }
                                }
                                return out
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "⬚ " + dock.tr("studio_ul_hb_ev_hdr", "HITBOX EVENTS (on / on_pass / on_way)"); color: "#22d3ee"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                                DockBtn { btnH: 18; text: "+ Hitbox"; onClicked: dock.addObject("hitbox") }
                            }

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: hbHelperCol.hbZonesList.length === 0
                                    ? dock.tr("studio_ul_hb_ev_empty", "No hitboxes in scene yet. Click '+ Hitbox' to place a zone (e.g. center).")
                                    : dock.tr("studio_ul_hb_ev_hint", "on(z): while touching · on_pass(z): on enter · on_way(z): on exit. Click a zone to insert:")
                                color: dock.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 8
                            }

                            Flow {
                                visible: hbHelperCol.hbZonesList.length > 0
                                Layout.fillWidth: true
                                spacing: 4
                                Repeater {
                                    model: hbHelperCol.hbZonesList
                                    delegate: RowLayout {
                                        required property var modelData
                                        spacing: 3
                                        DockBtn {
                                            btnH: 19; text: "on(" + modelData.tag + ")"
                                            onClicked: {
                                                const cur = (dock.selObj && dock.selObj.triggers && dock.selObj.triggers.onHitbox) ? String(dock.selObj.triggers.onHitbox) : ""
                                                const snip = "on(" + modelData.tag + ") {\n    set_color(#38bdf8);\n}"
                                                dock.updateObjectTrigger(dock.selectedIdx, "onHitbox", cur.trim().length > 0 ? (cur.trim() + "\n" + snip) : snip)
                                            }
                                        }
                                        DockBtn {
                                            btnH: 19; text: "on_pass"
                                            onClicked: {
                                                const cur = (dock.selObj && dock.selObj.triggers && dock.selObj.triggers.onHitbox) ? String(dock.selObj.triggers.onHitbox) : ""
                                                const snip = "on_pass(" + modelData.tag + ") {\n    play_sound(Click, 1);\n}"
                                                dock.updateObjectTrigger(dock.selectedIdx, "onHitbox", cur.trim().length > 0 ? (cur.trim() + "\n" + snip) : snip)
                                            }
                                        }
                                        DockBtn {
                                            btnH: 19; text: "on_way"
                                            onClicked: {
                                                const cur = (dock.selObj && dock.selObj.triggers && dock.selObj.triggers.onHitbox) ? String(dock.selObj.triggers.onHitbox) : ""
                                                const snip = "on_way(" + modelData.tag + ") {\n    play_sound(Pop, 0.8);\n}"
                                                dock.updateObjectTrigger(dock.selectedIdx, "onHitbox", cur.trim().length > 0 ? (cur.trim() + "\n" + snip) : snip)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: dock.activeTrigger === "onTime"
                        Layout.fillWidth: true
                        implicitHeight: timeCardCol.implicitHeight + 12
                        radius: 8
                        color: "#1a201b0c"
                        border.width: 1
                        border.color: "#55f9e2af"

                        ColumnLayout {
                            id: timeCardCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Text {
                                    Layout.fillWidth: true
                                    text: "󰔛 " + dock.tr("studio_ul_time_hdr", "TIME TRIGGER") + " (" + dock.formatTimeSec(dock.uiTimeVal, dock.uiTimeUnit) + ")"
                                    color: "#f9e2af"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 8
                                    font.bold: true
                                }
                                DockBtn {
                                    btnH: 19
                                    text: "↺ t=0"
                                    onClicked: dock.resetSceneTimeRequested()
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                TextField {
                                    id: timeValField
                                    Layout.preferredWidth: 74
                                    implicitHeight: 24
                                    text: String(dock.uiTimeVal)
                                    color: dock.textMain
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    topPadding: 2; bottomPadding: 2
                                    background: Rectangle { radius: 5; color: "#22ffffff"; border.width: 1; border.color: timeValField.activeFocus ? "#f9e2af" : dock.borderColor }
                                    onTextEdited: {
                                        const v = parseFloat(text.replace(",", "."))
                                        if (!isNaN(v) && v >= 0) dock.applyTimeUi(v, dock.uiTimeUnit, dock.uiTimeMode)
                                    }
                                }
                                DockBtn {
                                    Layout.fillWidth: true; btnH: 24; text: "ms"
                                    active: dock.uiTimeUnit === "ms"
                                    onClicked: dock.applyTimeUi(dock.uiTimeVal, "ms", dock.uiTimeMode)
                                }
                                DockBtn {
                                    Layout.fillWidth: true; btnH: 24; text: dock.tr("studio_ul_sec", "sec")
                                    active: dock.uiTimeUnit === "s"
                                    onClicked: dock.applyTimeUi(dock.uiTimeVal, "s", dock.uiTimeMode)
                                }
                                DockBtn {
                                    Layout.fillWidth: true; btnH: 24; text: dock.tr("studio_ul_min", "min")
                                    active: dock.uiTimeUnit === "m"
                                    onClicked: dock.applyTimeUi(dock.uiTimeVal, "m", dock.uiTimeMode)
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                DockBtn {
                                    Layout.fillWidth: true; btnH: 20
                                    text: dock.tr("studio_ul_from_t", "From T (start at)")
                                    active: dock.uiTimeMode === "after"
                                    onClicked: dock.applyTimeUi(dock.uiTimeVal, dock.uiTimeUnit, "after")
                                }
                                DockBtn {
                                    Layout.fillWidth: true; btnH: 20
                                    text: dock.tr("studio_ul_every_t", "Every T (repeat)")
                                    active: dock.uiTimeMode === "every"
                                    onClicked: dock.applyTimeUi(dock.uiTimeVal, dock.uiTimeUnit, "every")
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 96
                        radius: 8
                        color: "#e6070910"
                        border.width: 1.2
                        border.color: dock.currentDslErrors.length > 0 ? "#ff4d6d" : (trigArea.activeFocus ? dock.accent : dock.borderColor)
                        clip: true

                        Flickable {
                            id: trigFlick
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            contentWidth: width
                            contentHeight: Math.max(height, trigArea.implicitHeight)
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            TextArea {
                                id: trigArea
                                Keys.onTabPressed: ev => {
                                    if (typeof dslAcBar !== "undefined" && dslAcBar.items.length > 0) {
                                        dock.applyAutocompleteDoc(dslAcBar.items[0])
                                        ev.accepted = true
                                    }
                                }
                                width: trigFlick.width
                                height: Math.max(trigFlick.height, implicitHeight)
                                wrapMode: TextEdit.Wrap
                                selectByMouse: true
                                color: "#e6e8f2"
                                selectionColor: dock.accentDim
                                selectedTextColor: "#ffffff"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11
                                leftPadding: 7
                                rightPadding: 10
                                topPadding: 6
                                bottomPadding: 6
                                placeholderText: "follow_path([[300,500],[960,300]], 260, \"once\"); wait_until(anim_done); play_sound(Sparkle, 0.75);"
                                background: Rectangle { color: "transparent" }
                                onCursorRectangleChanged: {
                                    if (!activeFocus) return
                                    const r = cursorRectangle
                                    if (r.y < trigFlick.contentY + 6) {
                                        trigFlick.contentY = Math.max(0, r.y - 6)
                                    } else if (r.y + r.height > trigFlick.contentY + trigFlick.height - 6) {
                                        trigFlick.contentY = Math.max(0, r.y + r.height - trigFlick.height + 6)
                                    }
                                }
                                onTextChanged: {
                                    if (activeFocus && dock.selectedIdx >= 0) {
                                        dock.updateObjectTrigger(dock.selectedIdx, dock.activeTrigger, text)
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: dock.currentDslErrors.length > 0
                        Layout.fillWidth: true; implicitHeight: errTxt.implicitHeight + 10; radius: 7
                        color: "#36ff4d6d"; border.width: 1; border.color: "#ccff4d6d"
                        Text {
                            id: errTxt; anchors.fill: parent; anchors.margins: 5; wrapMode: Text.WordWrap
                            text: "⚠ " + dock.currentDslErrors.join("\n⚠ ")
                            color: "#ffe4e6"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true
                        }
                    }

                    // Живое автодополнение snake_case (клик или Tab в поле кода)
                    Rectangle {
                        id: dslAcBar
                        readonly property string curWord: (trigArea.activeFocus && trigArea.text.length >= 0 && trigArea.cursorPosition >= 0) ? dock.currentTypingWord() : ""
                        readonly property var items: dock.computeDslSuggestions(curWord)
                        visible: items.length > 0
                        Layout.fillWidth: true
                        implicitHeight: acFlow.implicitHeight + 10
                        radius: 7
                        color: "#ee0c1020"
                        border.width: 1
                        border.color: dock.accent

                        Flow {
                            id: acFlow
                            anchors.fill: parent
                            anchors.margins: 5
                            spacing: 4

                            Text {
                                height: 20
                                verticalAlignment: Text.AlignVCenter
                                text: "Tab ⇥"
                                color: dock.dim
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 8
                                font.bold: true
                            }

                            Repeater {
                                model: dslAcBar.items
                                delegate: DockBtn {
                                    required property var modelData
                                    required property int index
                                    btnH: 20
                                    active: index === 0
                                    text: modelData.name + "()"
                                    onClicked: dock.applyAutocompleteDoc(modelData)
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: underCol.implicitHeight + 12; radius: 8
                        color: "#16090d18"; border.width: 1; border.color: "#2689dceb"
                        ColumnLayout {
                            id: underCol; anchors.fill: parent; anchors.margins: 6; spacing: 3
                            Text { text: dock.tr("studio_ul_peek_def", "DEFINITION (PEEK AT CURSOR)"); color: "#89dceb"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                            Text { Layout.fillWidth: true; text: dock.previewDefAtCursor(trigArea.text, trigArea.cursorPosition); wrapMode: Text.Wrap; color: "#cdd6f4"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                        }
                    }
                }
            }
        }

        // ВКЛАДКА SFX: ЗВУКИ КАНВАСА (импорт + встроенный синтезатор WAV + прослушка + чистый синтаксис)
        ColumnLayout {
            id: sfxTabCol
            visible: dock.dockTab === "sfx"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7

            property bool sfxPathOpen: false
            readonly property var audioAssets: {
                const out = []
                const all = dock.canvasAssets || []
                for (let i = 0; i < all.length; i++) {
                    if (all[i] && all[i].kind === "audio") out.push(all[i])
                }
                return out
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                DockBtn { Layout.fillWidth: true; btnH: 24; active: true; text: dock.tr("studio_ul_sfx_import", "+ Import Audio"); onClicked: dock.importSoundRequested() }
                DockBtn { btnH: 24; text: dock.tr("studio_ul_asset_path", "Path"); active: sfxTabCol.sfxPathOpen; onClicked: sfxTabCol.sfxPathOpen = !sfxTabCol.sfxPathOpen }
                DockBtn { btnH: 24; text: "󰑓"; onClicked: dock.refreshAssetsRequested() }
            }

            RowLayout {
                visible: sfxTabCol.sfxPathOpen
                Layout.fillWidth: true
                spacing: 4
                TextField {
                    id: sfxPathField
                    Layout.fillWidth: true
                    implicitHeight: 24
                    placeholderText: "~/Music/click.wav (or .ogg / .mp3)"
                    color: dock.textMain
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 9
                    topPadding: 2; bottomPadding: 2
                    background: Rectangle { radius: 5; color: "#20ffffff"; border.width: 1; border.color: sfxPathField.activeFocus ? dock.accent : dock.borderColor }
                    onAccepted: {
                        if (text.trim().length > 0) {
                            dock.importAssetPathRequested(-1, text.trim())
                            text = ""
                            sfxTabCol.sfxPathOpen = false
                        }
                    }
                }
                DockBtn {
                    btnH: 24; active: true; text: dock.tr("studio_ul_asset_add", "Add")
                    onClicked: {
                        if (sfxPathField.text.trim().length > 0) {
                            dock.importAssetPathRequested(-1, sfxPathField.text.trim())
                            sfxPathField.text = ""
                            sfxTabCol.sfxPathOpen = false
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: synCol.implicitHeight + 12
                radius: 8
                color: "#18101c28"
                border.width: 1
                border.color: "#4438bdf8"

                ColumnLayout {
                    id: synCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 5
                    Text { text: "󰎈 " + dock.tr("studio_ul_sfx_synth_hdr", "BUILT-IN SYNTH SFX (CREATES .WAV IN assets/)"); color: "#7dd3fc"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: [
                                { id: "click",   lbl: "+ Click" },
                                { id: "pop",     lbl: "+ Pop" },
                                { id: "chime",   lbl: "+ Chime" },
                                { id: "laser",   lbl: "+ Laser" },
                                { id: "kick",    lbl: "+ Kick" },
                                { id: "sparkle", lbl: "+ Sparkle" }
                            ]
                            delegate: DockBtn {
                                required property var modelData
                                btnH: 21
                                text: modelData.lbl
                                onClicked: dock.genBuiltinSoundRequested(modelData.id)
                            }
                        }
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: sfxListCol.implicitHeight

                ColumnLayout {
                    id: sfxListCol
                    width: parent.width
                    spacing: 5

                    Text {
                        visible: sfxTabCol.audioAssets.length === 0
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: dock.tr("studio_ul_sfx_empty", "No sound files in canvas/assets/ yet.\nImport .wav/.ogg/.mp3 or generate a Built-in Synth SFX above.")
                        color: dock.dim
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 9
                    }

                    Repeater {
                        model: sfxTabCol.audioAssets
                        delegate: Rectangle {
                            id: sRow
                            required property var modelData
                            readonly property string dispName: modelData.alias ? String(modelData.alias) : String(modelData.name || "").replace(/\.[^.]+$/, "")
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 8
                            color: "#16ffffff"
                            border.width: 1
                            border.color: dock.borderColor

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 7; anchors.rightMargin: 6
                                spacing: 4

                                DockBtn {
                                    btnH: 22; active: true; text: "▶"
                                    onClicked: dock.previewSoundRequested(sRow.modelData.rel, 0.8)
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        text: sRow.dispName
                                        elide: Text.ElideRight
                                        color: dock.textMain
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideMiddle
                                        text: "play_sound(" + sRow.dispName + ", 0.75) · " + sRow.modelData.sizeKB + "KB"
                                        color: dock.dim
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 8
                                    }
                                }

                                DockBtn {
                                    btnH: 21; text: "+ Click"
                                    onClicked: dock.insertDslSnippet("play_sound(" + sRow.dispName + ", 0.75);", "onClick", false)
                                }
                                DockBtn {
                                    btnH: 21; text: "+ Time"
                                    onClicked: dock.insertDslSnippet("play_sound(" + sRow.dispName + ", 0.75);", "onTime", false)
                                }
                                DockBtn {
                                    btnH: 21; danger: true; text: "✕"
                                    onClicked: dock.deleteAssetRequested(sRow.modelData.name)
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: hkTxt.implicitHeight + 10
                radius: 7
                color: "#14ffffff"
                border.width: 1
                border.color: "#22ffffff"
                Text {
                    id: hkTxt
                    anchors.fill: parent; anchors.margins: 5
                    wrapMode: Text.WordWrap
                    color: dock.dim
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 8
                    text: dock.tr("studio_ul_sfx_hint", "Syntax: play_sound(Click, 0.75);  play_sound(Pop, 0.8); — works in onClick, onTime (fires at T) & onBeat.")
                }
            }
        }

        // ВКЛАДКА 2: API / DEFS
        ColumnLayout {
            visible: dock.dockTab === "api"
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6

            TextField {
                Layout.fillWidth: true; implicitHeight: 26
                placeholderText: dock.tr("studio_ul_api_search", "Search function (move, color, orbit...)")
                color: dock.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; topPadding: 3; bottomPadding: 3
                text: dock.apiQuery
                onTextChanged: { dock.apiQuery = text; dock.expandedApiIdx = 0 }
                background: Rectangle { radius: 6; color: "#1cffffff"; border.width: 1; border.color: parent.activeFocus ? dock.accent : dock.borderColor }
            }

            Flow {
                Layout.fillWidth: true; spacing: 4
                Repeater {
                    model: [
                        { id: "all", label: dock.tr("studio_api_cat_all", "All") },
                        { id: "thread", label: dock.tr("studio_api_cat_thread", "Thread") },
                        { id: "hitbox", label: dock.tr("studio_api_cat_hitbox", "Hitbox") },
                        { id: "text", label: dock.tr("studio_api_cat_text", "Text") },
                        { id: "audio", label: dock.tr("studio_api_cat_audio", "Audio") },
                        { id: "part", label: dock.tr("studio_api_cat_part", "Part") },
                        { id: "obj", label: dock.tr("studio_api_cat_obj", "Obj") },
                        { id: "move", label: dock.tr("studio_api_cat_move", "Move") },
                        { id: "color", label: dock.tr("studio_api_cat_color", "Color") },
                        { id: "form", label: dock.tr("studio_api_cat_form", "Form") },
                        { id: "cursor", label: dock.tr("studio_api_cat_cursor", "Cursor/Win") },
                        { id: "click", label: dock.tr("studio_api_cat_click", "Click") },
                        { id: "var", label: dock.tr("studio_api_cat_var", "Vars") }
                    ]
                    delegate: DockBtn {
                        required property var modelData
                        btnH: 21; text: modelData.label; active: dock.apiCat === modelData.id
                        onClicked: { dock.apiCat = modelData.id; dock.expandedApiIdx = 0 }
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                contentWidth: width; contentHeight: apiCol.implicitHeight
                ColumnLayout {
                    id: apiCol; width: parent.width; spacing: 5
                    Repeater {
                        model: dock.filteredApi
                        delegate: Rectangle {
                            id: apiCard
                            required property var modelData
                            required property int index
                            readonly property bool expanded: index === dock.expandedApiIdx
                            Layout.fillWidth: true; implicitHeight: apiInner.implicitHeight + 12; radius: 8
                            color: expanded ? "#26141b2d" : "#14ffffff"
                            border.width: expanded ? 1.5 : 1; border.color: expanded ? dock.accent : dock.borderColor

                            ColumnLayout {
                                id: apiInner; anchors.fill: parent; anchors.margins: 6; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 5
                                    Text { Layout.fillWidth: true; text: apiCard.modelData.sig; elide: Text.ElideRight; color: "#a6e3a1"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                    Rectangle {
                                        radius: 999; color: apiCard.modelData.clickOnly ? "#38f472b6" : dock.accentDim
                                        implicitHeight: 15; implicitWidth: tgL.implicitWidth + 8
                                        Text { id: tgL; anchors.centerIn: parent; text: apiCard.modelData.trig; color: apiCard.modelData.clickOnly ? "#fbcfe8" : dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                                    }
                                }
                                Text { Layout.fillWidth: true; text: apiCard.modelData.desc; wrapMode: Text.WordWrap; color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                ColumnLayout {
                                    visible: apiCard.expanded; Layout.fillWidth: true; spacing: 4
                                    Text { text: dock.tr("studio_ul_def_hdr", "DEFINITION:"); color: "#89dceb"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 8; font.bold: true }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: defCodeT.implicitHeight + 8; radius: 5
                                        color: "#ee060810"; border.width: 1; border.color: "#3389dceb"
                                        Text { id: defCodeT; anchors.fill: parent; anchors.margins: 4; text: apiCard.modelData.def; wrapMode: Text.Wrap; color: "#cdd6f4"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                    }
                                    DockBtn { Layout.fillWidth: true; btnH: 22; active: true; text: dock.tr("studio_ul_insert_btn", "+ Insert: ") + apiCard.modelData.example; onClicked: dock.insertDslSnippet(apiCard.modelData.example, apiCard.modelData.trig, false) }
                                }
                            }
                            MouseArea { anchors.fill: parent; z: -1; cursorShape: Qt.PointingHandCursor; onClicked: dock.expandedApiIdx = apiCard.index }
                        }
                    }
                }
            }
        }

        // ВКЛАДКА 3: PRESETS
        ColumnLayout {
            visible: dock.dockTab === "presets"
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
            Flickable {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                contentWidth: width; contentHeight: preCol.implicitHeight
                ColumnLayout {
                    id: preCol; width: parent.width; spacing: 6
                    Repeater {
                        model: dock.presetsCatalog
                        delegate: Rectangle {
                            id: pCard
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true; implicitHeight: pInner.implicitHeight + 12; radius: 8
                            color: "#14ffffff"; border.width: 1; border.color: dock.borderColor
                            ColumnLayout {
                                id: pInner; anchors.fill: parent; anchors.margins: 6; spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: pCard.modelData.name; color: dock.textMain; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true }
                                    Text { text: pCard.modelData.trig; color: dock.accent; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9; font.bold: true }
                                }
                                Text { Layout.fillWidth: true; text: pCard.modelData.desc; wrapMode: Text.WordWrap; color: dock.dim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: pDsl.implicitHeight + 8; radius: 5; color: "#cc070910"
                                    Text { id: pDsl; anchors.fill: parent; anchors.margins: 4; text: pCard.modelData.dsl; color: "#a6e3a1"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 9 }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 4
                                    DockBtn { Layout.fillWidth: true; btnH: 22; active: true; text: dock.tr("studio_ul_add_btn", "+ Add"); onClicked: dock.insertDslSnippet(pCard.modelData.dsl, pCard.modelData.trig, false) }
                                    DockBtn { btnH: 22; text: dock.tr("studio_ul_replace_btn", "Replace"); onClicked: dock.insertDslSnippet(pCard.modelData.dsl, pCard.modelData.trig, true) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
