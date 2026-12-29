-- Keybindings (Omarchy-aligned muscle memory, pure upstream hl.* API)
local mainMod  = "SUPER"
local terminal = "ghostty"
local menu     = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"apps\\\"}\" && exit 0; fi; exec wofi --show drun'"
local sysmenu  = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.menu \"{\\\"menu\\\":\\\"root\\\"}\" && exit 0; fi; exec wofi --show drun'"
local clipmenu = "sh -c 'if command -v novaarch-shell >/dev/null 2>&1; then novaarch-shell ipc shell toggle omarchy.clipboard && exit 0; fi; exec novaarch-clipboard'"
local emojimenu = "novaarch-shell ipc shell toggle omarchy.emojis"
local dndtoggle = "sh -c 's=$(novaarch-shell ipc notifications toggleDnd 2>/dev/null || echo off); if command -v novaarch-osd >/dev/null 2>&1; then novaarch-osd text 󰂛 \"DND: $s\"; fi'"
local browser  = "sh -c 'for b in \"${BROWSER:-}\" zen-browser chromium google-chrome-stable brave firefox; do [ -n \"$b\" ] && command -v \"$b\" >/dev/null 2>&1 && exec \"$b\"; done; exec xdg-open https://'"

-- Core apps and menus
hl.bind(mainMod .. " + RETURN",         hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + SPACE",          hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + ALT + SPACE",    hl.dsp.exec_cmd(sysmenu))
hl.bind(mainMod .. " + SHIFT + RETURN", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + SHIFT + B",      hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + E",              hl.dsp.exec_cmd("flea"))
hl.bind(mainMod .. " + SHIFT + F",      hl.dsp.exec_cmd("flea"))
hl.bind(mainMod .. " + SHIFT + E",      hl.dsp.exec_cmd(terminal .. " -e flea --tui"))
hl.bind(mainMod .. " + SHIFT + T",      hl.dsp.exec_cmd(terminal .. " -e btop"))
hl.bind(mainMod .. " + SHIFT + P",      hl.dsp.exec_cmd(terminal .. " --class=com.novaarch.pkg -e novaarch-pkg"))
hl.bind(mainMod .. " + P",              hl.dsp.exec_cmd("novaarch-display-switch"))
hl.bind(mainMod .. " + SHIFT + M",      hl.dsp.exec_cmd("nwg-displays"))
hl.bind(mainMod .. " + CTRL + T",       hl.dsp.exec_cmd("novaarch-theme"))
hl.bind(mainMod .. " + CTRL + L",       hl.dsp.exec_cmd("omarchy-system-lock"))
hl.bind(mainMod .. " + ESCAPE",         hl.dsp.exec_cmd("novaarch-power-menu"))
hl.bind(mainMod .. " + V",              hl.dsp.exec_cmd(clipmenu))
hl.bind(mainMod .. " + code:60",        hl.dsp.exec_cmd(emojimenu))
hl.bind(mainMod .. " + SHIFT + N",      hl.dsp.exec_cmd(dndtoggle))
hl.bind(mainMod .. " + SHIFT + D",      hl.dsp.exec_cmd("novaarch-shell ipc shell toggle novaarch.dashboard"))
hl.bind(mainMod .. " + SHIFT + G",      hl.dsp.exec_cmd("novaarch-shell ipc shell toggle novaarch.plugins"))
hl.bind(mainMod .. " + SHIFT + X",      hl.dsp.exec_cmd("novaarch-shell ipc shell toggle omarchy.menu '{\"menu\":\"trigger\"}'"))
hl.bind(mainMod .. " + ALT + O",        hl.dsp.exec_cmd("novaarch-trigger capture text"))
hl.bind(mainMod .. " + ALT + Q",        hl.dsp.exec_cmd("novaarch-trigger capture qr"))
hl.bind(mainMod .. " + CTRL + W",       hl.dsp.exec_cmd("novaarch-wallpaper pick"))
hl.bind(mainMod .. " + CTRL + SHIFT + W", hl.dsp.exec_cmd("novaarch-wallpaper random"))
hl.bind(mainMod .. " + U",              hl.dsp.exec_cmd("novaarch-jump-workspace"))

-- Window and layout management
hl.bind(mainMod .. " + W",       hl.dsp.exec_cmd("novaarch-smart-close-window"))
hl.bind(mainMod .. " + Q",       hl.dsp.exec_cmd("novaarch-smart-close-window"))
hl.bind(mainMod .. " + T",       hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F",       hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind(mainMod .. " + J",       hl.dsp.layout("togglesplit"))

-- Toggle default workspace layout between scrolling and dwindle
hl.bind(mainMod .. " + L", function()
    local current = hl.get_config("general.layout")
    local next_layout = (current == "scrolling") and "dwindle" or "scrolling"
    hl.config({ general = { layout = next_layout } })
    hl.dispatch(hl.dsp.exec_cmd("sh -c 'if command -v novaarch-osd >/dev/null 2>&1; then novaarch-osd text keyboard \"Layout: " .. next_layout .. "\"; else notify-send -t 1500 Layout " .. next_layout .. "; fi'"))
end)

-- Focus windows
hl.bind(mainMod .. " + LEFT",  hl.dsp.focus({ direction = "l" }))
hl.bind(mainMod .. " + RIGHT", hl.dsp.focus({ direction = "r" }))
hl.bind(mainMod .. " + UP",    hl.dsp.focus({ direction = "u" }))
hl.bind(mainMod .. " + DOWN",  hl.dsp.focus({ direction = "d" }))

-- Swap windows
hl.bind(mainMod .. " + SHIFT + LEFT",  hl.dsp.window.swap({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + RIGHT", hl.dsp.window.swap({ direction = "r" }))
hl.bind(mainMod .. " + SHIFT + UP",    hl.dsp.window.swap({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + DOWN",  hl.dsp.window.swap({ direction = "d" }))

-- Move workspace across monitors
hl.bind(mainMod .. " + SHIFT + ALT + LEFT",  hl.dsp.workspace.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + ALT + RIGHT", hl.dsp.workspace.move({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + ALT + UP",    hl.dsp.workspace.move({ monitor = "u" }))
hl.bind(mainMod .. " + SHIFT + ALT + DOWN",  hl.dsp.workspace.move({ monitor = "d" }))

-- Move window across monitors
hl.bind(mainMod .. " + SHIFT + CTRL + LEFT",  hl.dsp.window.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + CTRL + RIGHT", hl.dsp.window.move({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + CTRL + UP",    hl.dsp.window.move({ monitor = "u" }))
hl.bind(mainMod .. " + SHIFT + CTRL + DOWN",  hl.dsp.window.move({ monitor = "d" }))

-- Smart horizontal resize (works in scrolling columns and tiled/floating windows)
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

hl.bind(mainMod .. " + code:21",        function() resize_window_width(100, 0.05) end)
hl.bind(mainMod .. " + code:20",        function() resize_window_width(-100, -0.05) end)
hl.bind(mainMod .. " + ALT + code:21",  function() resize_window_width(25, 0.02) end)
hl.bind(mainMod .. " + ALT + code:20",  function() resize_window_width(-25, -0.02) end)
hl.bind(mainMod .. " + CTRL + code:21", function() resize_window_width(300, 0.15) end)
hl.bind(mainMod .. " + CTRL + code:20", function() resize_window_width(-300, -0.15) end)

-- Workspaces 1-10 using keycodes (layout-safe for US/FR)
for workspace = 1, 10 do
    local key = "code:" .. tostring(workspace + 9)
    hl.bind(mainMod .. " + " .. key,               hl.dsp.focus({ workspace = tostring(workspace) }))
    hl.bind(mainMod .. " + SHIFT + " .. key,       hl.dsp.window.move({ workspace = tostring(workspace) }))
    hl.bind(mainMod .. " + SHIFT + ALT + " .. key, hl.dsp.window.move({ workspace = tostring(workspace), follow = false }))
end

hl.bind(mainMod .. " + TAB",         hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mainMod .. " + SHIFT + TAB", hl.dsp.focus({ workspace = "m-1" }))

-- Special workspaces (scratchpads)
hl.bind(mainMod .. " + S",       hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + ALT + S", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
hl.bind(mainMod .. " + D",       hl.dsp.exec_cmd("novaarch-special-toggle discord"))
hl.bind(mainMod .. " + M",       hl.dsp.exec_cmd("novaarch-special-toggle spotify"))

-- Mouse bindings
hl.bind(mainMod .. " + mouse:272",  hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273",  hl.dsp.window.resize(), { mouse = true })
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Screenshots, screen recording, color picker
hl.bind("PRINT",
    hl.dsp.exec_cmd("sh -c 'mkdir -p ~/Pictures/Screenshots && f=~/Pictures/Screenshots/shot-$(date +%Y%m%d-%H%M%S).png && grim \"$f\" && wl-copy < \"$f\" && notify-send -t 2000 Screenshot \"Saved to $f\"'"))
hl.bind(mainMod .. " + SHIFT + S",
    hl.dsp.exec_cmd("sh -c 'mkdir -p ~/Pictures/Screenshots && f=~/Pictures/Screenshots/shot-$(date +%Y%m%d-%H%M%S).png && grim -g \"$(slurp)\" \"$f\" && wl-copy < \"$f\" && notify-send -t 2000 Screenshot \"Region copied and saved\"'"))
hl.bind(mainMod .. " + SHIFT + R",
    hl.dsp.exec_cmd("sh -c 'pkill -INT wf-recorder && notify-send -t 2000 Recording \"Stopped\" || (mkdir -p ~/Videos && f=~/Videos/rec-$(date +%Y%m%d-%H%M%S).mp4 && notify-send -t 2000 Recording \"Started\" && wf-recorder -f \"$f\")'"))
hl.bind(mainMod .. " + PRINT", hl.dsp.exec_cmd("pkill hyprpicker || hyprpicker -a"))

-- Audio, brightness, and media keys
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
