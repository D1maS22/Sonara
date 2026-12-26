-- ~/.config/hypr/hyprland.lua

--------------------------------------------------------------------------------
-- 0. ЦВЕТА И ОФОРМЛЕНИЕ
--------------------------------------------------------------------------------
local colors_ok, matugen = pcall(require, "colors")
package.loaded["power_override"] = nil
local power_ok, power_ov = pcall(require, "power_override")
local pwr_blur = (not power_ok) or (power_ov.blur ~= false)
local pwr_shadow = (not power_ok) or (power_ov.shadow ~= false)
local pwr_borderangle = (not power_ok) or (power_ov.borderangle ~= false)
local pwr_vrr = (power_ok and power_ov.vrr) or 0
package.loaded["input_override"] = nil
local input_ok, input_ov = pcall(require, "input_override")
local inp_kb_layout = (input_ok and type(input_ov.kb_layout) == "string" and input_ov.kb_layout ~= "") and input_ov.kb_layout or "us,ua,ru"
local inp_kb_options = (input_ok and type(input_ov.kb_options) == "string") and input_ov.kb_options or "grp:alt_shift_toggle"
local inp_follow = (input_ok and type(input_ov.follow_mouse) == "number") and input_ov.follow_mouse or 1
local inp_sens = (input_ok and type(input_ov.sensitivity) == "number") and input_ov.sensitivity or 0
local inp_nat_scroll = (not input_ok) or (input_ov.natural_scroll ~= false)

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
local scripts_dir = (os.getenv("HOME") or "/tmp") .. "/.config/hypr/scripts"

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

-- Неоновый глоу по периметру (cyber-hud) при удержании Win (XKB: Super_L=133, Super_R=134)
local super_keys_down = {}
local super_was_held = false

local function any_super_down()
    for _, down in pairs(super_keys_down) do
        if down then return true end
    end
    return false
end

hl.on("input.keyboard.key", function(keycode, _ts, state)
    if keycode ~= 133 and keycode ~= 134 then return end
    if state == 2 then return end
    if state == 1 then
        super_keys_down[keycode] = true
    elseif state == 0 then
        super_keys_down[keycode] = false
    else
        return
    end

    local held = any_super_down()
    if held ~= super_was_held then
        super_was_held = held
        hud_send(held and "super_down" or "super_up", "", "")
    end
end)

hl.on("config.unload", function()
    if super_was_held then
        super_was_held = false
        super_keys_down = {}
        hud_send("super_up", "", "")
    end
end)

--------------------------------------------------------------------------------
-- 3. ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ (ENV)
--------------------------------------------------------------------------------
hl.env("XDG_SESSION_TYPE", "wayland")
pcall(require, "gpu")
hl.env("PATH", (os.getenv("HOME") or "") .. "/.local/bin:" .. (os.getenv("PATH") or ""))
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
local function sonara_ai_daemon()
    local home = os.getenv("HOME") or ""
    local d = ""
    if io and io.open then
        local pf = io.open(home .. "/.local/share/nitra/persona.json", "r")
        if pf then
            local body = pf:read("*a") or ""
            pf:close()
            local m = body:match('"daemon_name"%s*:%s*"([^"]+)"')
            if m and m ~= "" and m ~= "auto" then d = m end
        end
        if d == "" then
            local hf = io.open("/etc/hostname", "r")
            if hf then
                local h = (hf:read("*l") or ""):match("^%s*([%w_-]+)")
                hf:close()
                if h then
                    local low = h:lower()
                    if low ~= "" and low ~= "localhost" and low ~= "archlinux" and low ~= "archiso" and low ~= "arch" and low ~= "linux" and low ~= "unknown" then
                        d = (low:sub(-1) == "d") and low or (low .. "d")
                    end
                end
            end
        end
    end
    if d == "" then d = "sonarad" end
    for _, p in ipairs({ home .. "/.local/bin/" .. d, scripts_dir .. "/" .. d, scripts_dir .. "/sonarad" }) do
        local tf = io and io.open and io.open(p, "r")
        if tf then tf:close(); return p end
    end
    return d
end

local function sonara_ai_enabled()
    if io and io.open then
        local f = io.open((os.getenv("HOME") or "") .. "/.config/sonara/state.json", "r")
        if f then
            local body = f:read("*a") or ""
            f:close()
            if body:match(string.char(34) .. "aiEnabled" .. string.char(34) .. "%s*:%s*false") then
                return false
            end
        end
    end
    return true
end

hl.on("hyprland.start", function()
    hl.exec_cmd(
        "systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORM PATH XDG_DATA_DIRS"
    )
    hl.exec_cmd(
        "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORM PATH XDG_DATA_DIRS"
    )


    hl.exec_cmd("mako")
    hl.exec_cmd("awww-daemon")

    -- Панель и виджеты (Quickshell запускает sonara-bridged сам)
    hl.exec_cmd("quickshell")

    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("wl-paste --type text --watch cliphist store -max-items 100")
    hl.exec_cmd("wl-paste --type image --watch cliphist store -max-items 100")
    if sonara_ai_enabled() then hl.exec_cmd(sonara_ai_daemon()) end
end)

--------------------------------------------------------------------------------
-- 5. ОФОРМЛЕНИЕ (LOOK AND FEEL)
--------------------------------------------------------------------------------
if power_ok and type(power_ov.monitors) == 'table' then
  for _, m in ipairs(power_ov.monitors) do
    hl.monitor(m)
  end
end

hl.config({
    general = {
        gaps_in = 10,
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
            enabled = pwr_blur,
            size = 5,
            passes = 2,
            new_optimizations = true,
            ignore_opacity = true,
            xray = false,
            noise = 0.01,
            contrast = 1.12,
            brightness = 1.06,
            vibrancy = 0.35,
            vibrancy_darkness = 0.1,
            popups = false,
        },
        shadow = {
            enabled = pwr_shadow,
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
    vrr = pwr_vrr,
        force_default_wallpaper = -1,
        disable_hyprland_logo = false,
    },
    input = {
    kb_layout = inp_kb_layout,
    kb_options = inp_kb_options,
    follow_mouse = inp_follow,
    sensitivity = inp_sens,
    touchpad = {
      natural_scroll = inp_nat_scroll,
    },
  },
})

hl.curve("sleek", { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } })
hl.curve("linear", { type = "bezier", points = { { 0.0, 0.0 }, { 1.0, 1.0 } } })
hl.curve("wsOut", { type = "bezier", points = { { 0.20, 0.0 }, { 0.40, 1.0 } } })
hl.curve("wsIn", { type = "bezier", points = { { 0.90, 0.0 }, { 0.95, 0.02 } } })

hl.animation({ leaf = "layersIn", enabled = true, speed = 1.5, bezier = "linear", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 5, bezier = "sleek", style = "fade" })
hl.animation({ leaf = "windows", enabled = false, speed = 1, bezier = "linear" })
hl.animation({ leaf = "windowsIn", enabled = false, speed = 1, bezier = "linear" })
hl.animation({ leaf = "windowsOut", enabled = false, speed = 1, bezier = "linear" })
hl.animation({ leaf = "windowsMove", enabled = false, speed = 1, bezier = "linear" })
hl.animation({ leaf = "fade", enabled = true, speed = 3.5, bezier = "sleek" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 3.5, bezier = "sleek" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 3.5, bezier = "sleek" })
hl.animation({ leaf = "fadeShadow", enabled = true, speed = 3.5, bezier = "sleek" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 4, bezier = "sleek" })
hl.animation({ leaf = "border", enabled = true, speed = 6, bezier = "linear" })
hl.animation({ leaf = "borderangle", enabled = pwr_borderangle, speed = 100, bezier = "linear", style = "loop" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 8.2, bezier = "linear", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.8, bezier = "wsOut", style = "fade" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 8.2, bezier = "wsIn", style = "fade" })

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
    match = { namespace = "^(qs-popup|qs-hud.*|qs-nitra-aura|qs-chroma-.*)$" },
    no_anim = true,
})

hl.layer_rule({
    name = "mako-blur",
    match = { namespace = "^notifications$" },
    blur = true,
    blur_popups = true,
    ignore_alpha = 0.05,
})

hl.window_rule({
    name = "dolphin-cyberpunk",
    match = { class = "^(org\\.kde\\.dolphin|dolphin)$" },
    opacity = "0.94 0.88",
})

hl.layer_rule({
    name = "qs-quad-glass-blur",
    match = { namespace = "^(qs-quad-frame|qs-quad-hud.*|qs-flux-hub|sonara-settings|qs-ws-transition|qs-nitra-pill)$" },
    blur = true,
    ignore_alpha = 0.08,
    no_anim = true,
})

hl.layer_rule({
    name = "qs-nitra-look-blur",
    match = { namespace = "^qs-nitra-look$" },
    blur = true,
})

--------------------------------------------------------------------------------
-- 7. РАБОЧИЕ СТОЛЫ: СЕТКА 3x3 И ЛЕНТА 1..9 (ПЕРЕКЛЮЧЕНИЕ НА ЛЕТУ ИЗ pop0)
--------------------------------------------------------------------------------
local ws_mode_file = (os.getenv("HOME") or "/tmp") .. "/.cache/qs_ws_mode"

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

local function navigate_ws(dx, dy, move_window, combo_label)
    local mode = get_ws_mode()
    local target_id = nil
    local desc = nil
    local prefix = move_window and "Окно -> Стол " or "Стол "

    if mode == "strip" then
        local step = (dx ~= 0) and dx or (dy > 0 and -1 or (dy < 0 and 1 or 0))
        if step == 0 then return end
        target_id = ((cur_id - 1 + step) % 9) + 1
        desc = string.format("%s%d", prefix, target_id)
    else
        local nx = cur_x + dx
        if nx < -1 then nx = 1 elseif nx > 1 then nx = -1 end
        local ny = cur_y + dy
        if ny < -1 then ny = 1 elseif ny > 1 then ny = -1 end
        target_id = grid_map[nx .. "," .. ny]
        if target_id then
            desc = string.format("%s%d [%d, %d]", prefix, target_id, nx, ny)
        end
    end

    if target_id then
        cur_id = target_id
        if rev_grid[target_id] then
            cur_x = rev_grid[target_id].x
            cur_y = rev_grid[target_id].y
        end
        if combo_label and desc then
            hud_send("key", combo_label, desc)
        end
        if move_window then
            hl.dispatch(hl.dsp.window.move({ workspace = tostring(target_id) }))
        else
            hl.dispatch(hl.dsp.focus({ workspace = tostring(target_id) }))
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

local function jump_to_ws(id, move_window, combo_label, show_coords)
    local pos = rev_grid[id]
    if not move_window then
        cur_id = id
        if pos then
            cur_x = pos.x
            cur_y = pos.y
        end
    end
    local prefix = move_window and "Окно -> Стол " or "Стол "
    local desc = (show_coords and pos)
        and string.format("%s%d [%d, %d]", prefix, id, pos.x, pos.y)
        or string.format("%s%d", prefix, id)
    hud_send("key", combo_label, desc)
    if move_window then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(id) }))
    else
        hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
    end
end

-- Набор 1: Режим ЛЕНТЫ (цифры 1..9 над основной раскладкой)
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

-- Набор 2: Режим СЕТКИ 3x3 (Numpad по физическому расположению)
-- 7[-1, 1]=5 | 8[0, 1]=4 | 9[1, 1]=6
-- 4[-1, 0]=2 | 5[0, 0]=1 | 6[1, 0]=3
-- 1[-1,-1]=8 | 2[0,-1]=7 | 3[1,-1]=9
local numpad_grid = {
    { keys = { "KP_7", "KP_Home" },  label = "KP7", id = 5 },
    { keys = { "KP_8", "KP_Up" },    label = "KP8", id = 4 },
    { keys = { "KP_9", "KP_Prior" }, label = "KP9", id = 6 },
    { keys = { "KP_4", "KP_Left" },  label = "KP4", id = 2 },
    { keys = { "KP_5", "KP_Begin" }, label = "KP5", id = 1 },
    { keys = { "KP_6", "KP_Right" }, label = "KP6", id = 3 },
    { keys = { "KP_1", "KP_End" },   label = "KP1", id = 8 },
    { keys = { "KP_2", "KP_Down" },  label = "KP2", id = 7 },
    { keys = { "KP_3", "KP_Next" },  label = "KP3", id = 9 },
}

for _, item in ipairs(numpad_grid) do
    for _, key in ipairs(item.keys) do
        hl.bind(mainMod .. " + " .. key, function()
            if get_ws_mode() ~= "grid" then return end
            jump_to_ws(item.id, false, "SUPER + " .. item.label, true)
        end)
        hl.bind(mainMod .. " + SHIFT + " .. key, function()
            if get_ws_mode() ~= "grid" then return end
            jump_to_ws(item.id, true, "SUPER + SHIFT + " .. item.label, true)
        end)
    end
end

--------------------------------------------------------------------------------
-- 8. БИНДЫ ПРИЛОЖЕНИЙ И СИСТЕМЫ
--------------------------------------------------------------------------------
hl.bind(mainMod .. " + Q", hud_key("SUPER + Q", "Терминал Kitty", function() hl.exec_cmd(terminal) end))
hl.bind(mainMod .. " + C", hud_key("SUPER + C", "Закрыть окно", function() hl.dispatch(hl.dsp.window.close()) end))
hl.bind(mainMod .. " + E", hud_key("SUPER + E", "Файлы Dolphin", function() hl.exec_cmd(file_manager) end))
hl.bind(mainMod .. " + V",
    hud_key("SUPER + V", "Плавающий режим", function() hl.dispatch(hl.dsp.window.float({ action = "toggle" })) end))
hl.bind(mainMod .. " + R", hud_key("SUPER + R", "Лаунчер Rofi", function() hl.exec_cmd(menu) end))
hl.bind(mainMod .. " + D", hud_key("SUPER + D", "Discord", function() hl.exec_cmd("discord") end))
hl.bind(mainMod .. " + P",
    hud_key("SUPER + P", "Псевдотайлинг", function() hl.dispatch(hl.dsp.window.pseudo({ action = "toggle" })) end))
hl.bind(mainMod .. " + J",
    hud_key("SUPER + J", "Поворот сплита", function() hl.dispatch(hl.dsp.layout("togglesplit")) end))
hl.bind(mainMod .. " + G", hud_key("SUPER + G", "Steam", function() hl.exec_cmd("steam") end))
hl.bind(mainMod .. " + W", hud_key("SUPER + W", "Zen Browser", function() hl.exec_cmd("zen-browser") end))
-- sonara-theme-picker
hl.bind(mainMod .. " + T", function()
    hud_send("submap_enter", "themes", "SUPER + T:Выбор профиля")
end)
hl.bind(mainMod .. " + SHIFT + S", hud_key("SUPER + SHIFT + S", "Скриншот области", function()
    hl.exec_cmd("bash -c 'geom=$(slurp) && [ -n \"$geom\" ] && grim -g \"$geom\" - | wl-copy -t image/png'")
end))

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind(mainMod .. " + mouse_down", function() navigate_ws(1, 0, false, "SUPER + Scroll ↓") end)
hl.bind(mainMod .. " + mouse_up", function() navigate_ws(-1, 0, false, "SUPER + Scroll ↑") end)

hl.bind("XF86AudioRaiseVolume",
    hl.dsp.exec_cmd("bash -c 'wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; printf refresh_fast > /tmp/qs_bridge_cmd'"),
    { repeating = true })
hl.bind("XF86AudioLowerVolume",
    hl.dsp.exec_cmd("bash -c 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; printf refresh_fast > /tmp/qs_bridge_cmd'"),
    { repeating = true })
hl.bind("XF86AudioMute",
    hl.dsp.exec_cmd("bash -c 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle; printf refresh_fast > /tmp/qs_bridge_cmd'"),
    { locked = true })
hl.bind("XF86AudioMicMute",
    hl.dsp.exec_cmd("bash -c 'wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; printf refresh_fast > /tmp/qs_bridge_cmd'"),
    { locked = true })

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("bash -c 'brightnessctl s +5%; printf refresh_fast > /tmp/qs_bridge_cmd'"), { repeating = true, locked = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("bash -c 'brightnessctl s 5%-; printf refresh_fast > /tmp/qs_bridge_cmd'"), { repeating = true, locked = true })

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Голосовая связь Nitra (кнопка NitroSense / XF86Presentation)
-- Без дублирующих hud_send: статус остановки отдают nitra_voice.sh и ИИ-демон
local function toggle_voice_submap()
    local f_ptt = io.open("/tmp/nitra_voice.pid", "r")
    if f_ptt then f_ptt:close(); hl.exec_cmd(scripts_dir .. "/nitra_voice.sh ptt_stop"); return end
    local f_live = io.open("/tmp/nitra_live_active", "r")
    if f_live then f_live:close(); hl.exec_cmd(scripts_dir .. "/nitra_voice.sh stop_live"); return end
    hud_send("submap_enter", "nitra_voice", "{S}:Sonara Voice")
    hl.dispatch(hl.dsp.submap("nitra_voice"))
end
hl.bind(mainMod .. " + N", toggle_voice_submap, { locked = true })
hl.bind("XF86Presentation", function()
    if not sonara_ai_enabled() then return end
    local f_ptt = io.open("/tmp/nitra_voice.pid", "r")
    if f_ptt then
        f_ptt:close()
        hl.exec_cmd(scripts_dir .. "/nitra_voice.sh ptt_stop")
        return
    end

    local f_live = io.open("/tmp/nitra_live_active", "r")
    if f_live then
        f_live:close()
        hl.exec_cmd(scripts_dir .. "/nitra_voice.sh stop_live")
        return
    end

    hud_send("submap_enter", "nitra_voice", "{S}:Sonara Voice")
    hl.dispatch(hl.dsp.submap("nitra_voice"))
end, { locked = true })

hl.define_submap("nitra_voice", function()
    hl.bind("T", function()
        hud_send("submap_pick", "nitra_voice", "T:Live Audio...")
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd(scripts_dir .. "/nitra_voice.sh start_live")
    end)

    hl.bind("XF86Presentation", function()
        hud_send("submap_pick", "nitra_voice", "{S}:Listening...")
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd(scripts_dir .. "/nitra_voice.sh ptt_start")
    end, { locked = true })

    hl.bind("escape", function()
        hud_send("submap_exit", "nitra_voice", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("catchall", function()
        hud_send("submap_exit", "nitra_voice", "")
        hl.dispatch(hl.dsp.submap("reset"))
    end)
end)

hl.bind("ALT + E", hud_key("ALT + E", "Раскладка EN", function() hl.exec_cmd("hyprctl switchxkblayout all 0") end))
hl.bind("ALT + U", hud_key("ALT + U", "Раскладка UA", function() hl.exec_cmd("hyprctl switchxkblayout all 1") end))
hl.bind("ALT + R", hud_key("ALT + R", "Раскладка RU", function() hl.exec_cmd("hyprctl switchxkblayout all 2") end))

hl.bind(mainMod .. " + S", function()
    hud_send("submap_enter", "sys_power", "SUPER + S:Питание системы")
end)


