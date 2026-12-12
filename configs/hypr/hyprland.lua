-- ~/.config/hypr/hyprland.lua (Sonara)

local HOME = os.getenv("HOME") or ""
local RUNTIME_DIR = os.getenv("XDG_RUNTIME_DIR") or "/tmp"

local I18N = {}
do
    local function json_unescape(s)
        s = s:gsub("\\n", "\n"):gsub("\\r", "\r"):gsub("\\t", "\t"):gsub('\\"', '"'):gsub("\\\\", "\\")
        return s
    end
    local function load_json_file(path)
        if not (io and io.open) then return false end
        local f = io.open(path, "r")
        if not f then return false end
        local raw = f:read("*a")
        f:close()
        if not raw or raw == "" then return false end
        for k, v in raw:gmatch('"([^"]+)"%s*:%s*"((?:\\.|[^"\\])*)"') do
            I18N[k] = json_unescape(v)
        end
        return true
    end
    local function load_json_simple(path)
        if not (io and io.open) then return false end
        local f = io.open(path, "r")
        if not f then return false end
        for line in f:lines() do
            local k, v = line:match('^%s*"([^"]+)"%s*:%s*"(.*)"%s*,?%s*$')
            if k and v then
                I18N[k] = json_unescape(v)
            end
        end
        f:close()
        return true
    end

    local lang = os.getenv("SONARA_LANG") or ""
    if lang == "" and io and io.open then
        local pf = io.open(HOME .. "/.local/share/sonara/persona.json", "r")
        if pf then
            local ptxt = pf:read("*a") or ""
            pf:close()
            lang = ptxt:match('"lang"%s*:%s*"([^"]+)"') or ""
        end
    end
    if lang == "" then
        lang = os.getenv("LC_ALL") or os.getenv("LANG") or "en"
    end
    local code = lang:match("^([a-zA-Z]+)") or "en"
    code = code:lower()

    local base = os.getenv("SONARA_LOCALE_DIR") or (HOME .. "/.local/share/sonara/locales")
    load_json_simple(base .. "/en.json")
    if code ~= "en" then
        load_json_simple(base .. "/" .. code .. ".json")
    end
end

local function tr(key, fallback, vars)
    local s = I18N[key] or fallback
    if vars then
        for k, v in pairs(vars) do
            s = s:gsub("{" .. k .. "}", tostring(v))
        end
    end
    return s
end

--------------------------------------------------------------------------------
-- 0. ЦВЕТА И ОФОРМЛЕНИЕ
--------------------------------------------------------------------------------
local colors_ok, matugen = pcall(require, "colors")
local col_primary = (colors_ok and matugen.primary) or "#00ffcc"
local col_secondary = (colors_ok and matugen.secondary) or "#ff0055"
local col_inactive = (colors_ok and matugen.inactive_border) or "#595959"
local col_shadow = (colors_ok and matugen.shadow_color) or "rgba(00000099)"

--------------------------------------------------------------------------------
-- 1. МОНИТОРЫ
--------------------------------------------------------------------------------
hl.monitor({
    output = "",
    mode = "preferred",
    position = "auto",
    scale = 1,
})

--------------------------------------------------------------------------------
-- 2. ПЕРЕМЕННЫЕ И ПРОГРАММЫ
--------------------------------------------------------------------------------
local mainMod = "SUPER"
local terminal = "kitty"
local file_manager = "dolphin"
local menu = "rofi -show drun"

local hud_seq = 0
local function hud_send(kind, a, b)
    hud_seq = hud_seq + 1
    local payload = string.format("%d|%s|%s|%s", hud_seq, kind, a or "", b or "")
    if io and io.open then
        local f = io.open("/tmp/qs_hud", "w")
        if f then
            f:write(payload .. "\n")
            f:close()
            return
        end
    end
    hl.exec_cmd(string.format("printf '%%s\\n' '%s' > /tmp/qs_hud", payload))
end

local function hud_key(combo, desc, fn)
    return function()
        hud_send("key", combo, desc)
        if fn then fn() end
    end
end

--------------------------------------------------------------------------------
-- 3. ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ (ENV)
--------------------------------------------------------------------------------
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("GTK_THEME", "adw-gtk3-dark")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("KDE_FULL_SESSION", "true")
hl.env("KDE_SESSION_VERSION", "6")
hl.env("QT_LOGGING_RULES", "qt.qpa.wayland.textinput=false")

--------------------------------------------------------------------------------
-- 4. АВТОЗАПУСК (AUTOSTART)
--------------------------------------------------------------------------------
hl.on("hyprland.start", function()
    hl.exec_cmd(
        "systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORM PATH XDG_DATA_DIRS"
    )
    hl.exec_cmd(
        "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORM PATH XDG_DATA_DIRS"
    )

    -- Панель и виджеты (Quickshell запускает sonara-ambi сам)
    hl.exec_cmd("quickshell")

    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'")

    hl.exec_cmd("awww-daemon")
    hl.exec_cmd("mako")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("wl-paste --type text --watch cliphist store -max-items 100")
    hl.exec_cmd("wl-paste --type image --watch cliphist store -max-items 100")
    hl.exec_cmd("bash -c 'command -v sonara-daemon >/dev/null 2>&1 && exec sonara-daemon'")
end)

--------------------------------------------------------------------------------
-- 5. ОФОРМЛЕНИЕ (LOOK AND FEEL)
--------------------------------------------------------------------------------
hl.config({
    general = {
        gaps_in = 5,
        gaps_out = 16,
        border_size = 2,
        col = {
            active_border = { colors = { col_primary, col_secondary }, angle = 45 },
            inactive_border = col_inactive,
        },
        layout = "dwindle",
    },
    decoration = {
        rounding = 12,
        rounding_power = 3,
        blur = {
            enabled = true,
            size = 7,
            passes = 3,
            new_optimizations = true,
            ignore_opacity = true,
            xray = false,
            noise = 0.015,
            contrast = 1.15,
            brightness = 1.08,
            vibrancy = 0.45,
            vibrancy_darkness = 0.1,
            popups = true,
        },
        shadow = {
            enabled = true,
            range = 20,
            render_power = 3,
            color = col_shadow,
        },
    },
    animations = {
        enabled = true,
    },
    dwindle = {
        preserve_split = true,
    },
    master = {
        new_status = "slave",
    },
    misc = {
        force_default_wallpaper = -1,
        disable_hyprland_logo = false,
    },
    input = {
        kb_layout = "us",
        kb_options = "grp:alt_shift_toggle",
        follow_mouse = 1,
        sensitivity = 0,
        touchpad = {
            natural_scroll = true,
        },
    },
})

hl.curve("sleek", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
hl.curve("linear", { type = "bezier", points = { { 0.0, 0.0 }, { 1.0, 1.0 } } })

hl.animation({ leaf = "layersIn", enabled = true, speed = 1.5, bezier = "linear", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 6, bezier = "sleek", style = "fade" })
hl.animation({ leaf = "windows", enabled = true, speed = 5, bezier = "sleek", style = "slide" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 5, bezier = "sleek", style = "slide" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 5, bezier = "sleek" })
hl.animation({ leaf = "border", enabled = true, speed = 6, bezier = "linear" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 100, bezier = "linear", style = "loop" })
hl.animation({ leaf = "fade", enabled = true, speed = 5, bezier = "sleek" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "sleek", style = "fade" })

--------------------------------------------------------------------------------
-- 6. ПРАВИЛА ОКОН (WINDOW RULES)
--------------------------------------------------------------------------------
hl.window_rule({
    name = "float-screenshare-notice",
    match = { title = "^(.*is sharing your screen.*)$" },
    float = true,
    move = "200% 200%",
})
hl.window_rule({
    name = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})
hl.window_rule({
    name = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true },
    no_focus = true,
})
hl.window_rule({
    name = "no-anim-slurp",
    match = { class = "^(slurp)$" },
    float = true,
    no_anim = true,
})

hl.layer_rule({
    name = "qs-popup-no-anim",
    match = { namespace = "^(qs-popup|qs-hud.*)$" },
    no_anim = true,
})

hl.layer_rule({
    name = "mako-blur",
    match = { namespace = "^notifications$" },
    blur = true,
    blur_popups = true,
})

hl.window_rule({
    name = "dolphin-translucent",
    match = { class = "^(org\\.kde\\.dolphin|dolphin)$" },
    opacity = "0.94 0.88",
})

hl.layer_rule({
    name = "qs-quad-glass-blur",
    match = { namespace = "^(qs-quad-frame|qs-quad-hub|qs-quad-cava|qs-quad-hud.*)$" },
    blur = true,
    ignore_alpha = 0.08,
    no_anim = true,
})

--------------------------------------------------------------------------------
-- 7. РАБОЧИЕ СТОЛЫ: СЕТКА 3x3 (NUMPAD) И ЛЕНТА 1..9 (ВЕРХНИЙ РЯД)
--------------------------------------------------------------------------------
local ws_mode_file = HOME .. "/.cache/qs_ws_mode"

local function get_ws_mode()
    if io and io.open then
        local f = io.open(ws_mode_file, "r")
        if f then
            local val = (f:read("*l") or ""):match("^%s*(.-)%s*$")
            f:close()
            if val == "strip" or val == "grid" then
                return val
            end
        end
    end
    return "grid"
end

local grid_map = {
    ["0,0"] = 1,
    ["-1,0"] = 2,
    ["1,0"] = 3,
    ["0,1"] = 4,
    ["-1,1"] = 5,
    ["1,1"] = 6,
    ["0,-1"] = 7,
    ["-1,-1"] = 8,
    ["1,-1"] = 9,
}

local rev_grid = {
    [1] = { x = 0, y = 0 },
    [2] = { x = -1, y = 0 },
    [3] = { x = 1, y = 0 },
    [4] = { x = 0, y = 1 },
    [5] = { x = -1, y = 1 },
    [6] = { x = 1, y = 1 },
    [7] = { x = 0, y = -1 },
    [8] = { x = -1, y = -1 },
    [9] = { x = 1, y = -1 },
}

local cur_id = 1
local cur_x = 0
local cur_y = 0

hl.on("workspace.active", function(ws)
    local id = tonumber(ws.name or ws.id)
    if id and id >= 1 and id <= 9 then
        cur_id = id
        if rev_grid[id] then
            cur_x = rev_grid[id].x
            cur_y = rev_grid[id].y
        end
    end
end)

local function jump_to_ws(target_id, move_window, combo_label, with_coords)
    local pos = rev_grid[target_id]
    if not move_window then
        cur_id = target_id
        if pos then
            cur_x = pos.x
            cur_y = pos.y
        end
    end
    local desc
    if move_window then
        desc = (with_coords and pos)
            and tr("ws.win_to_ws_coords", "Окно -> Стол {ws} [{x}, {y}]", { ws = target_id, x = pos.x, y = pos.y })
            or tr("ws.win_to_ws", "Окно -> Стол {ws}", { ws = target_id })
    else
        desc = (with_coords and pos)
            and tr("ws.ws_coords", "Стол {ws} [{x}, {y}]", { ws = target_id, x = pos.x, y = pos.y })
            or tr("ws.ws_num", "Стол {ws}", { ws = target_id })
    end
    if combo_label then
        hud_send("key", combo_label, desc)
    end
    if move_window then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(target_id) }))
    else
        hl.dispatch(hl.dsp.focus({ workspace = tostring(target_id) }))
    end
end

local function navigate_ws(dx, dy, move_window, combo_label)
    local mode = get_ws_mode()
    if mode == "strip" then
        local step = (dx ~= 0) and dx or (dy > 0 and -1 or (dy < 0 and 1 or 0))
        if step == 0 then return end
        local target_id = ((cur_id - 1 + step) % 9) + 1
        jump_to_ws(target_id, move_window, combo_label, false)
    else
        local nx = cur_x + dx
        if nx < -1 then nx = 1 elseif nx > 1 then nx = -1 end
        local ny = cur_y + dy
        if ny < -1 then ny = 1 elseif ny > 1 then ny = -1 end
        local target_id = grid_map[nx .. "," .. ny]
        if target_id then
            jump_to_ws(target_id, move_window, combo_label, true)
        end
    end
end

hl.bind(mainMod .. " + left", function() navigate_ws(-1, 0, false, "SUPER + ←") end)
hl.bind(mainMod .. " + right", function() navigate_ws(1, 0, false, "SUPER + →") end)
hl.bind(mainMod .. " + up", function() navigate_ws(0, 1, false, "SUPER + ↑") end)
hl.bind(mainMod .. " + down", function() navigate_ws(0, -1, false, "SUPER + ↓") end)

hl.bind(mainMod .. " + SHIFT + left", function() navigate_ws(-1, 0, true, "SUPER + SHIFT + ←") end)
hl.bind(mainMod .. " + SHIFT + right", function() navigate_ws(1, 0, true, "SUPER + SHIFT + →") end)
hl.bind(mainMod .. " + SHIFT + up", function() navigate_ws(0, 1, true, "SUPER + SHIFT + ↑") end)
hl.bind(mainMod .. " + SHIFT + down", function() navigate_ws(0, -1, true, "SUPER + SHIFT + ↓") end)

hl.gesture({ fingers = 3, direction = "left", action = function() navigate_ws(1, 0, false) end })
hl.gesture({ fingers = 3, direction = "right", action = function() navigate_ws(-1, 0, false) end })
hl.gesture({ fingers = 3, direction = "up", action = function() navigate_ws(0, -1, false) end })
hl.gesture({ fingers = 3, direction = "down", action = function() navigate_ws(0, 1, false) end })

-- Режим ЛЕНТА: верхний ряд цифр 1..9 над QWERTY
for id = 1, 9 do
    hl.bind(mainMod .. " + " .. id, function()
        if get_ws_mode() ~= "strip" then return end
        jump_to_ws(id, false, "SUPER + " .. id, false)
    end)
    hl.bind(mainMod .. " + SHIFT + " .. id, function()
        if get_ws_mode() ~= "strip" then return end
        jump_to_ws(id, true, "SUPER + SHIFT + " .. id, false)
    end)
end

-- Режим СЕТКА 3x3: Numpad по физическому расположению (5 = центр [0, 0], 9 = верх-право [1, 1] и т.д.)
local numpad_grid = {
    { num = "7", alt = "KP_Home",  ws = 5 }, -- [-1,  1]
    { num = "8", alt = "KP_Up",    ws = 4 }, -- [ 0,  1]
    { num = "9", alt = "KP_Prior", ws = 6 }, -- [ 1,  1]
    { num = "4", alt = "KP_Left",  ws = 2 }, -- [-1,  0]
    { num = "5", alt = "KP_Begin", ws = 1 }, -- [ 0,  0]
    { num = "6", alt = "KP_Right", ws = 3 }, -- [ 1,  0]
    { num = "1", alt = "KP_End",   ws = 8 }, -- [-1, -1]
    { num = "2", alt = "KP_Down",  ws = 7 }, -- [ 0, -1]
    { num = "3", alt = "KP_Next",  ws = 9 }, -- [ 1, -1]
}

for _, np in ipairs(numpad_grid) do
    for _, key in ipairs({ "KP_" .. np.num, np.alt }) do
        hl.bind(mainMod .. " + " .. key, function()
            if get_ws_mode() ~= "grid" then return end
            jump_to_ws(np.ws, false, tr("hud.num_label", "SUPER + NUM {num}", { num = np.num }), true)
        end)
        hl.bind(mainMod .. " + SHIFT + " .. key, function()
            if get_ws_mode() ~= "grid" then return end
            jump_to_ws(np.ws, true, "SHIFT + " .. tr("hud.num_label", "SUPER + NUM {num}", { num = np.num }), true)
        end)
    end
end

--------------------------------------------------------------------------------
-- 8. БИНДЫ ПРИЛОЖЕНИЙ И СИСТЕМЫ
--------------------------------------------------------------------------------
hl.bind(mainMod .. " + Q", hud_key("SUPER + Q", tr("bind.terminal", "Терминал Kitty"), function() hl.exec_cmd(terminal) end))
hl.bind(mainMod .. " + C", hud_key("SUPER + C", tr("bind.close_win", "Закрыть окно"), function() hl.dispatch(hl.dsp.window.close()) end))
hl.bind(mainMod .. " + E", hud_key("SUPER + E", tr("bind.files", "Файлы Dolphin"), function() hl.exec_cmd(file_manager) end))
hl.bind(mainMod .. " + V",
    hud_key("SUPER + V", tr("bind.float", "Плавающий режим"), function() hl.dispatch(hl.dsp.window.float({ action = "toggle" })) end))
hl.bind(mainMod .. " + R", hud_key("SUPER + R", tr("bind.launcher", "Лаунчер Rofi"), function() hl.exec_cmd(menu) end))
hl.bind(mainMod .. " + P",
    hud_key("SUPER + P", tr("bind.pseudo", "Псевдотайлинг"), function() hl.dispatch(hl.dsp.window.pseudo({ action = "toggle" })) end))
hl.bind(mainMod .. " + J",
    hud_key("SUPER + J", tr("bind.togglesplit", "Поворот сплита"), function() hl.dispatch(hl.dsp.layout("togglesplit")) end))
hl.bind(mainMod .. " + W", hud_key("SUPER + W", tr("bind.browser", "Браузер"), function() hl.exec_cmd("zen-browser") end))
hl.bind(mainMod .. " + SHIFT + S", hud_key("SUPER + SHIFT + S", tr("bind.screenshot", "Скриншот области"), function()
    hl.exec_cmd("bash -c 'geom=$(slurp) && [ -n \"$geom\" ] && grim -g \"$geom\" - | wl-copy -t image/png'")
end))

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind(mainMod .. " + mouse_down", function() navigate_ws(1, 0, false, "SUPER + Scroll ↓") end)
hl.bind(mainMod .. " + mouse_up", function() navigate_ws(-1, 0, false, "SUPER + Scroll ↑") end)

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl s +5%"), { repeating = true, locked = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl s 5%-"), { repeating = true, locked = true })

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Голосовая связь Sonara (универсальный SUPER + N и спецклавиша XF86Presentation)
local voice_script = HOME .. "/.config/hypr/scripts/sonara_voice.sh"

local function trigger_voice_menu()
    local f_ptt = io.open(RUNTIME_DIR .. "/sonara_voice.pid", "r")
    if f_ptt then
        f_ptt:close()
        hl.exec_cmd(voice_script .. " ptt_stop")
        return
    end

    local f_live = io.open(RUNTIME_DIR .. "/sonara_live_active", "r")
    if f_live then
        f_live:close()
        hl.exec_cmd(voice_script .. " stop_live")
        return
    end

    hud_send("submap_enter", "sonara_voice", "{S}:" .. tr("voice.menu_title", "Голосовая связь"))
    hl.dispatch(hl.dsp.submap("sonara_voice"))
end

hl.bind(mainMod .. " + N", trigger_voice_menu, { locked = true })
hl.bind("XF86Presentation", trigger_voice_menu, { locked = true })

hl.define_submap("sonara_voice", function()
    hl.bind("T", function()
        hud_send("submap_pick", "sonara_voice", "T:" .. tr("voice.live_starting", "Живой разговор..."))
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd(voice_script .. " start_live")
    end)

    local function pick_ptt()
        hud_send("submap_pick", "sonara_voice", "{S}:" .. tr("voice.listening", "Слушаю..."))
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd(voice_script .. " ptt_start")
    end

    hl.bind("N", pick_ptt, { locked = true })
    hl.bind("XF86Presentation", pick_ptt, { locked = true })

    hl.bind("escape", function()
        hud_send("submap_exit", "sonara_voice", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("catchall", function()
        hud_send("submap_exit", "sonara_voice", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
end)

-- Меню питания (Power Submap)
local function power_pick(key, label, cmd)
    return function()
        hud_send("submap_pick", "sys_power", key .. ":" .. label)
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd("bash -c 'sleep 0.35; " .. cmd .. "'")
    end
end

hl.bind(mainMod .. " + S", function()
    hud_send("submap_enter", "sys_power", "SUPER + S:" .. tr("power.system_title", "Питание системы"))
    hl.dispatch(hl.dsp.submap("sys_power"))
end)

hl.define_submap("sys_power", function()
    hl.bind("D", power_pick("D", tr("power.shutdown", "Выключение"), "systemctl poweroff"))
    hl.bind("S", power_pick("S", tr("power.sleep", "Сон"), "systemctl suspend"))
    hl.bind("R", power_pick("R", tr("power.reboot", "Перезагрузка"), "systemctl reboot"))
    hl.bind("L", power_pick("L", tr("power.lock", "Блокировка"), "hyprlock"))
    hl.bind("escape", function()
        hud_send("submap_exit", "sys_power", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("catchall", function()
        hud_send("submap_exit", "sys_power", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
end)
