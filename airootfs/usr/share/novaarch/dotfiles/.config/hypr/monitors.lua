-- Monitor configuration
-- Default scale matches Omarchy laptop setup; override per-output as needed
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = 1.25,
})

-- Optional: pin workspaces 1-5 to laptop and 6-10 to an external monitor.
-- Check exact monitor names with: hyprctl monitors
-- for ws = 1, 5 do
--     hl.workspace_rule({ workspace = tostring(ws), monitor = "eDP-1", default = (ws == 1) })
-- end
-- for ws = 6, 10 do
--     hl.workspace_rule({ workspace = tostring(ws), monitor = "DP-1", default = (ws == 6) })
-- end
