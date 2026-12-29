-- Keyboard, mouse, touchpad, and gesture configuration
hl.config({
    input = {
        kb_layout    = "us,fr",
        kb_options   = "grp:alt_space_toggle",
        follow_mouse = 1,
        sensitivity  = 0,
        touchpad = {
            natural_scroll = true,
        },
    },
})

-- 3-finger horizontal swipe switches workspaces
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.config({
    gestures = {
        workspace_swipe_distance           = 80,
        workspace_swipe_cancel_ratio       = 0.20,
        workspace_swipe_min_speed_to_force = 10,
        workspace_swipe_create_new         = true,
        workspace_swipe_forever            = true,
    },
})
