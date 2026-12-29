-- Keybindings (matched to Danny's Omarchy defaults + personal overrides, pure upstream hl.* API)
local mainMod  = "SUPER"
local terminal = "ghostty"
local rootmenu = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"root\\\"}\" && exit 0; fi; exec wofi --show drun'"
local appsmenu = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"apps\\\"}\" && exit 0; fi; exec wofi --show drun'"
local sysmenu  = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"system\\\"}\" && exit 0; fi; exec novaarch-power-menu'"
local clipmenu = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.clipboard && exit 0; fi; exec novaarch-clipboard'"
local thememenu = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"appearance.themes\\\"}\" && exit 0; fi; exec novaarch-theme'"
local emojimenu = "novaarch-shell ipc shell toggle omarchy.emojis"
local browser  = "sh -c 'for b in \"${BROWSER:-}\" zen-browser chromium google-chrome-stable brave firefox; do [ -n \"$b\" ] && command -v \"$b\" >/dev/null 2>&1 && exec \"$b\"; done; exec xdg-open https://'"

-- Universal clipboard helpers (keeps ALT + SPACE free for US/FR layout toggle)
local function send_shortcut_once(mods, key)
    return function()
        hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
        hl.timer(function()
            hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
        end, { timeout = 50, type = "oneshot" })
    end
end

local function active_window_is_terminal()
    local window = hl.get_active_window()
    if not window then return false end
    for _, tag in ipairs(window.tags or {}) do
        if tag:gsub("%*$", "") == "terminal" then return true end
    end
    return false
end

local function universal_copy()
    if active_window_is_terminal() then
        send_shortcut_once("CTRL SHIFT", "C")()
    else
        send_shortcut_once("CTRL", "C")()
    end
end

hl.bind(mainMod .. " + A", send_shortcut_once("CTRL", "A"))
hl.bind(mainMod .. " + C", universal_copy)
hl.bind(mainMod .. " + X", send_shortcut_once("CTRL", "X"))

-- Menus, launchers, theme & wallpaper (exact Omarchy + Danny overrides)
hl.bind(mainMod .. " + SPACE",              hl.dsp.exec_cmd(rootmenu))
hl.bind(mainMod .. " + ALT + SPACE",        hl.dsp.exec_cmd(appsmenu))
hl.bind(mainMod .. " + SHIFT + SPACE",      hl.dsp.exec_cmd("omarchy-toggle-bar"))
hl.bind(mainMod .. " + ESCAPE",             hl.dsp.exec_cmd(sysmenu))
hl.bind("XF86PowerOff",                     hl.dsp.exec_cmd(sysmenu))
hl.bind(mainMod .. " + V",                  hl.dsp.exec_cmd(clipmenu))
hl.bind(mainMod .. " + CTRL + V",           hl.dsp.exec_cmd(clipmenu))
hl.bind(mainMod .. " + CTRL + E",           hl.dsp.exec_cmd(emojimenu))
hl.bind(mainMod .. " + N",                  hl.dsp.exec_cmd("novaarch-shell ipc notifications showHistory"))
hl.bind(mainMod .. " + CTRL + T",           hl.dsp.exec_cmd(thememenu))
hl.bind(mainMod .. " + SHIFT + CTRL + SPACE", hl.dsp.exec_cmd(thememenu))
hl.bind(mainMod .. " + CTRL + W",           hl.dsp.exec_cmd("novaarch-wallpaper pick"))
hl.bind(mainMod .. " + CTRL + SPACE",       hl.dsp.exec_cmd("novaarch-wallpaper pick"))
hl.bind(mainMod .. " + CTRL + SHIFT + W",   hl.dsp.exec_cmd("novaarch-wallpaper random"))
hl.bind(mainMod .. " + CTRL + L",           hl.dsp.exec_cmd("omarchy-system-lock"))

-- Core applications & scratchpads (exact Omarchy + Danny overrides)
hl.bind(mainMod .. " + RETURN",             hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + ALT + RETURN",       hl.dsp.exec_cmd(terminal .. " -e tmux new -As main"))
hl.bind(mainMod .. " + SHIFT + RETURN",     hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + B",          hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + F",          hl.dsp.exec_cmd("sh -c 'command -v flea >/dev/null 2>&1 && exec flea || exec " .. terminal .. " -e yazi'"))
hl.bind(mainMod .. " + SHIFT + T",          hl.dsp.exec_cmd(terminal .. " -e btop"))
hl.bind(mainMod .. " + SHIFT + P",          hl.dsp.exec_cmd(terminal .. " --class=com.novaarch.pkg -e novaarch-pkg"))
hl.bind(mainMod .. " + SHIFT + CTRL + A",   hl.dsp.exec_cmd("sh -c 'command -v agy >/dev/null 2>&1 && exec " .. terminal .. " -e agy || exec " .. terminal .. "'"))
hl.bind(mainMod .. " + P",                  hl.dsp.exec_cmd("novaarch-display-switch"))
hl.bind(mainMod .. " + U",                  hl.dsp.exec_cmd("novaarch-jump-workspace"))
hl.bind(mainMod .. " + D",                  hl.dsp.exec_cmd("novaarch-special-toggle discord"))
hl.bind(mainMod .. " + M",                  hl.dsp.exec_cmd("novaarch-special-toggle spotify"))

-- Omarchy Triggers (matched to Omarchy + Danny's Capture override)
hl.bind(mainMod .. " + SHIFT + S",          hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.menu '{\"menu\":\"trigger.capture\"}'"))
hl.bind(mainMod .. " + CTRL + O",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.menu '{\"menu\":\"trigger.toggle\"}'"))
hl.bind(mainMod .. " + CTRL + H",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.menu '{\"menu\":\"trigger.hardware\"}'"))
hl.bind(mainMod .. " + CTRL + S",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.menu '{\"menu\":\"trigger.share\"}'"))
hl.bind(mainMod .. " + CTRL + I",           hl.dsp.exec_cmd("novaarch-trigger toggle idle"))
hl.bind(mainMod .. " + CTRL + Delete",      hl.dsp.exec_cmd("novaarch-trigger hardware laptop-display toggle"))
hl.bind(mainMod .. " + CTRL + ALT + Delete", hl.dsp.exec_cmd("novaarch-trigger hardware mirror-display"))
hl.bind(mainMod .. " + CTRL + R",           hl.dsp.exec_cmd("novaarch-trigger reminder -i"))
hl.bind(mainMod .. " + CTRL + ALT + R",     hl.dsp.exec_cmd("novaarch-trigger reminder show"))
hl.bind(mainMod .. " + SHIFT + CTRL + R",   hl.dsp.exec_cmd("novaarch-trigger reminder clear"))

-- Capture shortcuts (Print, OCR, QR, Color, Screenrecord)
hl.bind("PRINT",                            hl.dsp.exec_cmd("novaarch-trigger capture screenshot region"))
hl.bind(mainMod .. " + CTRL + ALT + C",     hl.dsp.exec_cmd("novaarch-trigger capture screenshot region"))
hl.bind("ALT + PRINT",                      hl.dsp.exec_cmd("sh -c 'novaarch-trigger capture screenrecord --status && novaarch-trigger capture screenrecord --stop-recording || novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"trigger.capture.screenrecord\\\"}\"'"))
hl.bind(mainMod .. " + SHIFT + CTRL + ALT + C", hl.dsp.exec_cmd("novaarch-trigger capture screenrecord"))
hl.bind(mainMod .. " + PRINT",              hl.dsp.exec_cmd("novaarch-trigger capture color"))
hl.bind(mainMod .. " + CTRL + PRINT",       hl.dsp.exec_cmd("novaarch-trigger capture text"))
hl.bind(mainMod .. " + ALT + Q",            hl.dsp.exec_cmd("novaarch-trigger capture qr"))

-- Notifications (xkbcommon lowercase 'comma')
hl.bind(mainMod .. " + comma",              hl.dsp.exec_cmd("novaarch-shell ipc notifications act"))
hl.bind(mainMod .. " + SHIFT + comma",      hl.dsp.exec_cmd("novaarch-shell ipc notifications dismissAll"))
hl.bind(mainMod .. " + ALT + comma",        hl.dsp.exec_cmd("novaarch-shell ipc notifications dismissOne"))
hl.bind(mainMod .. " + SHIFT + ALT + comma", hl.dsp.exec_cmd("novaarch-shell ipc notifications showHistory"))
hl.bind(mainMod .. " + CTRL + ALT + comma", hl.dsp.exec_cmd("novaarch-trigger toggle notifications"))

-- Quick Bar Panels & Nova Arch Overlays
hl.bind(mainMod .. " + CTRL + A",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.audio"))
hl.bind(mainMod .. " + CTRL + B",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.bluetooth"))
hl.bind(mainMod .. " + CTRL + D",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.monitor"))
hl.bind(mainMod .. " + CTRL + ALT + D",     hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.clock"))
hl.bind(mainMod .. " + CTRL + N",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.network"))
hl.bind(mainMod .. " + CTRL + P",           hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.power"))
hl.bind(mainMod .. " + SHIFT + CTRL + D",   hl.dsp.exec_cmd("novaarch-shell ipc shell toggle novaarch.dashboard"))
hl.bind(mainMod .. " + SHIFT + G",          hl.dsp.exec_cmd("novaarch-shell ipc shell toggle novaarch.plugins"))

-- Cursor zoom
hl.bind(mainMod .. " + CTRL + Z", function()
    local zoom = hl.get_config("cursor.zoom_factor") or 1
    hl.config({ cursor = { zoom_factor = zoom + 1 } })
end)
hl.bind(mainMod .. " + CTRL + ALT + Z", function()
    hl.config({ cursor = { zoom_factor = 1 } })
end)

-- Window & layout management
hl.bind(mainMod .. " + W",       hl.dsp.exec_cmd("novaarch-smart-close-window"))
hl.bind(mainMod .. " + Q",       hl.dsp.exec_cmd("novaarch-smart-close-window"))
hl.bind(mainMod .. " + T",       hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F",       hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind(mainMod .. " + J",       hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + L", function()
    local current = hl.get_config("general.layout")
    local next_layout = (current == "scrolling") and "dwindle" or "scrolling"
    hl.config({ general = { layout = next_layout } })
    hl.dispatch(hl.dsp.exec_cmd("sh -c 'if command -v novaarch-osd >/dev/null 2>&1; then novaarch-osd text keyboard \"Layout: " .. next_layout .. "\"; else notify-send -t 1500 Layout " .. next_layout .. "; fi'"))
end)

-- Focus, swap & cycling
hl.bind(mainMod .. " + LEFT",  hl.dsp.focus({ direction = "l" }))
hl.bind(mainMod .. " + RIGHT", hl.dsp.focus({ direction = "r" }))
hl.bind(mainMod .. " + UP",    hl.dsp.focus({ direction = "u" }))
hl.bind(mainMod .. " + DOWN",  hl.dsp.focus({ direction = "d" }))

hl.bind(mainMod .. " + SHIFT + LEFT",  hl.dsp.window.swap({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + RIGHT", hl.dsp.window.swap({ direction = "r" }))
hl.bind(mainMod .. " + SHIFT + UP",    hl.dsp.window.swap({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + DOWN",  hl.dsp.window.swap({ direction = "d" }))

hl.bind("ALT + TAB",               hl.dsp.window.cycle_next())
hl.bind("ALT + SHIFT + TAB",       hl.dsp.window.cycle_next({ next = false }))
hl.bind("CTRL + ALT + TAB",        hl.dsp.focus({ monitor = "+1" }))
hl.bind("CTRL + ALT + SHIFT + TAB", hl.dsp.focus({ monitor = "-1" }))

-- Move workspace / window across monitors
hl.bind(mainMod .. " + SHIFT + ALT + LEFT",  hl.dsp.workspace.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + ALT + RIGHT", hl.dsp.workspace.move({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + ALT + UP",    hl.dsp.workspace.move({ monitor = "u" }))
hl.bind(mainMod .. " + SHIFT + ALT + DOWN",  hl.dsp.workspace.move({ monitor = "d" }))

hl.bind(mainMod .. " + SHIFT + CTRL + LEFT",  hl.dsp.window.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + CTRL + RIGHT", hl.dsp.window.move({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + CTRL + UP",    hl.dsp.window.move({ monitor = "u" }))
hl.bind(mainMod .. " + SHIFT + CTRL + DOWN",  hl.dsp.window.move({ monitor = "d" }))

-- Window grouping
hl.bind(mainMod .. " + G",           hl.dsp.group.toggle())
hl.bind(mainMod .. " + ALT + G",     hl.dsp.window.move({ out_of_group = true }))
hl.bind(mainMod .. " + ALT + LEFT",  hl.dsp.window.move({ into_group = "l" }))
hl.bind(mainMod .. " + ALT + RIGHT", hl.dsp.window.move({ into_group = "r" }))
hl.bind(mainMod .. " + ALT + UP",    hl.dsp.window.move({ into_group = "u" }))
hl.bind(mainMod .. " + ALT + DOWN",  hl.dsp.window.move({ into_group = "d" }))
hl.bind(mainMod .. " + ALT + TAB",   hl.dsp.group.next())
hl.bind(mainMod .. " + ALT + SHIFT + TAB", hl.dsp.group.prev())
hl.bind(mainMod .. " + CTRL + LEFT",  hl.dsp.group.prev())
hl.bind(mainMod .. " + CTRL + RIGHT", hl.dsp.group.next())
for idx = 1, 5 do
    hl.bind(mainMod .. " + ALT + code:" .. tostring(idx + 9), hl.dsp.group.active({ index = idx }))
end

-- Smart horizontal resize + vertical resize (matches Danny's bindings.lua)
local function resize_window_width(delta_px, delta_rel)
    local win = hl.get_active_window()
    if not win then return end
    local ws = hl.get_active_workspace()
    if win.floating or (ws and ws.tiled_layout ~= "scrolling") then
        hl.dispatch(hl.dsp.window.resize({ x = delta_px, y = 0, relative = true }))
    else
        local sign = delta_rel >= 0 and "+" or ""
        hl.dispatch(hl.dsp.layout("colresize " .. sign .. tostring(delta_rel)))
    end
end

hl.bind(mainMod .. " + code:21",              function() resize_window_width(100, 0.05) end)
hl.bind(mainMod .. " + code:20",              function() resize_window_width(-100, -0.05) end)
hl.bind(mainMod .. " + ALT + code:21",        function() resize_window_width(25, 0.02) end)
hl.bind(mainMod .. " + ALT + code:20",        function() resize_window_width(-25, -0.02) end)
hl.bind(mainMod .. " + CTRL + code:21",       function() resize_window_width(300, 0.15) end)
hl.bind(mainMod .. " + CTRL + code:20",       function() resize_window_width(-300, -0.15) end)
hl.bind(mainMod .. " + SHIFT + code:20",      hl.dsp.window.resize({ x = 0, y = -100, relative = true }))
hl.bind(mainMod .. " + SHIFT + code:21",      hl.dsp.window.resize({ x = 0, y = 100, relative = true }))
hl.bind(mainMod .. " + SHIFT + ALT + code:20", hl.dsp.window.resize({ x = 0, y = -25, relative = true }))
hl.bind(mainMod .. " + SHIFT + ALT + code:21", hl.dsp.window.resize({ x = 0, y = 25, relative = true }))
hl.bind(mainMod .. " + SHIFT + CTRL + code:20", hl.dsp.window.resize({ x = 0, y = -300, relative = true }))
hl.bind(mainMod .. " + SHIFT + CTRL + code:21", hl.dsp.window.resize({ x = 0, y = 300, relative = true }))

-- Global workspaces 1-10 (layout-safe keycodes for US/FR)
for workspace = 1, 10 do
    local key = "code:" .. tostring(workspace + 9)
    hl.bind(mainMod .. " + " .. key,               hl.dsp.focus({ workspace = tostring(workspace) }))
    hl.bind(mainMod .. " + SHIFT + " .. key,       hl.dsp.window.move({ workspace = tostring(workspace) }))
    hl.bind(mainMod .. " + SHIFT + ALT + " .. key, hl.dsp.window.move({ workspace = tostring(workspace), follow = false }))
end

hl.bind(mainMod .. " + TAB",         hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mainMod .. " + SHIFT + TAB", hl.dsp.focus({ workspace = "m-1" }))
hl.bind(mainMod .. " + CTRL + TAB",  hl.dsp.focus({ workspace = "previous_per_monitor" }))

-- General scratchpad & Quake console
hl.bind(mainMod .. " + S",             hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + ALT + S",       hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
hl.bind(mainMod .. " + code:49",       hl.dsp.workspace.toggle_special("qconsole"))
hl.bind(mainMod .. " + SHIFT + code:49", hl.dsp.window.move({ workspace = "special:qconsole", follow = false }))

-- Mouse bindings
hl.bind(mainMod .. " + mouse:272",  hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273",  hl.dsp.window.resize(), { mouse = true })
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "m-1" }))

-- Audio, brightness, and media keys (150% volume ceiling + OSD pills)
hl.bind("XF86AudioRaiseVolume",       hl.dsp.exec_cmd("novaarch-volume raise"),       { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",       hl.dsp.exec_cmd("novaarch-volume lower"),       { locked = true, repeating = true })
hl.bind("ALT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("novaarch-volume +1"),          { locked = true, repeating = true })
hl.bind("ALT + XF86AudioLowerVolume", hl.dsp.exec_cmd("novaarch-volume -1"),          { locked = true, repeating = true })
hl.bind("XF86AudioMute",              hl.dsp.exec_cmd("novaarch-volume mute-toggle"), { locked = true })
hl.bind("XF86AudioMicMute",           hl.dsp.exec_cmd("novaarch-volume mic-mute"),    { locked = true })

hl.bind("XF86MonBrightnessUp",          hl.dsp.exec_cmd("sh -c 'brightnessctl -e4 -n2 set 5%+ && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",        hl.dsp.exec_cmd("sh -c 'brightnessctl -e4 -n2 set 5%- && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"), { locked = true, repeating = true })
hl.bind("ALT + XF86MonBrightnessUp",    hl.dsp.exec_cmd("sh -c 'brightnessctl -e4 -n2 set 1%+ && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"), { locked = true, repeating = true })
hl.bind("ALT + XF86MonBrightnessDown",  hl.dsp.exec_cmd("sh -c 'brightnessctl -e4 -n2 set 1%- && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86MonBrightnessUp",  hl.dsp.exec_cmd("sh -c 'brightnessctl set 100% && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"),        { locked = true })
hl.bind("SHIFT + XF86MonBrightnessDown",hl.dsp.exec_cmd("sh -c 'brightnessctl set 1% && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd brightness || true)'"),          { locked = true })

hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("sh -c 'playerctl next && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd media next || true)'"),       { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("sh -c 'playerctl previous && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd media previous || true)'"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("sh -c 'playerctl play-pause && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd media play || true)'"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("sh -c 'playerctl play-pause && (command -v novaarch-osd >/dev/null 2>&1 && novaarch-osd media pause || true)'"), { locked = true })
