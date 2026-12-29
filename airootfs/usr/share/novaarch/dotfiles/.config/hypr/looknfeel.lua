-- Look, feel, layout, and animations (Omarchy-aligned, low GPU overhead)
-- Default Zero Day palette; overridden at runtime by novaarch-theme
local active_border_color = {
    colors = { "rgba(8f0924ee)", "rgba(9e6bffee)", "rgba(2b5ce6ee)", "rgba(26e084ee)" },
    angle  = 45,
}
local inactive_border_color = "rgba(4a0a1aaa)"

hl.config({
    general = {
        gaps_in              = 5,
        gaps_out             = 10,
        border_size          = 2,
        resize_on_border     = true,
        extend_border_grab_area = 8,
        hover_icon_on_border = true,
        allow_tearing        = false,
        layout               = "scrolling",
        col = {
            active_border   = active_border_color,
            inactive_border = inactive_border_color,
        },
    },

    group = {
        col = {
            border_active   = active_border_color,
            border_inactive = inactive_border_color,
        },
    },

    scrolling = {
        column_width = 0.49,
    },

    dwindle = {
        preserve_split = true,
        force_split    = 2,
    },

    master = {
        new_status = "master",
    },

    decoration = {
        rounding = 8,
        shadow = { enabled = false },
        blur   = { enabled = false },
    },

    animations = {
        enabled = true,
    },

    misc = {
        force_default_wallpaper    = 0,
        disable_hyprland_logo      = true,
        disable_splash_rendering   = true,
        focus_on_activate          = true,
        on_focus_under_fullscreen  = 1,
        vrr                        = 0,
        allow_session_lock_restore = true,
    },

    cursor = {
        hide_on_key_press         = true,
        warp_on_change_workspace  = 1,
    },

    binds = {
        hide_special_on_workspace_change = true,
    },
})

-- Snappy Omarchy-like curves and animations (workspaces instant)
hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("linear",       { type = "bezier", points = { { 0, 0 }, { 1, 1 } } })
hl.curve("almostLinear", { type = "bezier", points = { { 0.5, 0.5 }, { 0.75, 1.0 } } })
hl.curve("quick",        { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })

hl.animation({ leaf = "global",        enabled = true,  speed = 8,    bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 4.31, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 3.03, bezier = "easeOutQuint" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 3.28, bezier = "easeOutQuint", style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.19, bezier = "linear",       style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 1.38, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.17, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 2.42, bezier = "quick" })
hl.animation({ leaf = "fadeSwitch",    enabled = false })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.05, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 3.2,  bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 1.2,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 1.43, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 1.11, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces",    enabled = false })
hl.animation({ leaf = "monitorAdded",  enabled = false })
