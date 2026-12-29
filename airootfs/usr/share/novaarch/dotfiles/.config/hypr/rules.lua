-- Window rules (upstream Hyprland 0.57 Lua API)
hl.window_rule({
    name   = "novaarch-pkg-float",
    match  = { class = "^(com\\.novaarch\\.pkg|novaarch-pkg)$" },
    float  = true,
    center = true,
    size   = "900 600",
})

hl.window_rule({
    name   = "zenity-float",
    match  = { class = "^zenity$" },
    float  = true,
    center = true,
})

hl.window_rule({
    name   = "nwg-displays-float",
    match  = { class = "^nwg-displays$" },
    float  = true,
    center = true,
})

-- Route chat and music apps to dedicated scratchpads
hl.window_rule({
    name      = "discord-special",
    match     = { class = "^([dD]iscord.*|[vV]esktop.*|[wW]eb[cC]ord.*|[aA]rm[cC]ord.*|[lL]egcord.*|dev\\.vencord\\.Vesktop|com\\.discordapp\\.Discord)$" },
    workspace = "special:discord",
})

hl.window_rule({
    name      = "spotify-special",
    match     = { class = "^([sS]potify.*|com\\.spotify\\.Client)$" },
    workspace = "special:spotify",
})

-- Subtle opacity for terminals
hl.window_rule({
    name    = "terminal-opacity",
    match   = { class = "^(com\\.mitchellh\\.ghostty|kitty|Alacritty|foot)$" },
    opacity = "0.94 0.90",
})

-- Keep screen awake for fullscreen windows and focused media players
hl.window_rule({
    name         = "idle-inhibit-fullscreen",
    match        = { class = ".*" },
    idle_inhibit = "fullscreen",
})

hl.window_rule({
    name         = "idle-inhibit-media",
    match        = { class = "^([mM]pv|[vV][lL][cC]|totem|celluloid|io\\.github\\.celluloid_player\\.Celluloid)$" },
    idle_inhibit = "focus",
})

-- Ignore maximize requests from apps
hl.window_rule({
    name           = "suppress-maximize-events",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

-- Fix dragging issues with empty XWayland helper windows
hl.window_rule({
    name     = "fix-xwayland-drags",
    match    = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})
