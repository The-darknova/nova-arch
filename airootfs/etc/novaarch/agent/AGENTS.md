# Nova Arch - Agent System Guidelines

You are managing **Nova Arch**, a minimal vanilla Arch Linux + Hyprland 0.57+ system configured from `The-darknova/my-arch-dotfiles` (cloned at `~/.dotfiles`). This file is persisted at `/etc/novaarch/agent/AGENTS.md` on installed systems.

## System Map
- **Storage (when Btrfs is selected):** subvolumes `@` (`/`), `@home` (`/home`), `@snapshots` (`/.snapshots`), `@var_log` (`/var/log`), `@var_cache` (`/var/cache`) with `noatime,compress=zstd,space_cache=v2`
- **Hyprland configs (Lua):** `~/.config/hypr/` (`hyprland.lua`, `monitors.lua`, `input.lua`, `looknfeel.lua`, `rules.lua`, `keybinds.lua`, `autostart.lua`, `hypridle.conf`, `hyprlock.conf`)
- **Monitor profiles:** `~/.config/kanshi/config` (automatic switching for undocked/work/home)
- **Bar, launcher, notifications:** `~/.config/waybar/`, `~/.config/wofi/`, `~/.config/mako/`
- **Terminals & prompt:** `~/.config/ghostty/config` (primary), `~/.config/kitty/kitty.conf` (fallback), `~/.config/fontconfig/fonts.conf`, `~/.config/starship.toml`
- **Protected windows list:** `~/.config/novaarch/protected-windows.conf`
- **Theme state (runtime generated):** `~/.local/state/novaarch/current/`
- **File manager:** Flea (`flea` GUI, `flea --tui` TUI, `flea --default` XDG picker)
- **Login:** `greetd` + `tuigreet` launching `/usr/local/bin/novaarch-hyprland-session` with `fprintd` PAM fingerprint auth
- **Networking:** `NetworkManager` (`nmcli`, `nm-applet`, `wpa_supplicant` for WPA-Enterprise)
- **System CLIs (`/usr/local/bin/`):**
  - `novaarch-role` - List, show, install, and sync tech role profiles (`/etc/novaarch/profiles.conf`)
  - `novaarch-snapshot` - List, create, and atomically roll back Btrfs Snapper snapshots
  - `novaarch-security` - Security posture dashboard plus TPM2, Secure Boot (`sbctl`), and USBGuard helpers
  - `novaarch-hyprland-session` - Session wrapper ensuring `~/.local/bin` and XDG env vars are exported before `start-hyprland`
- **Helper scripts (`~/.local/bin/`):**
  - `novaarch-update` - Updates system packages (`pacman -Syu`) and pulls/re-links `~/.dotfiles`
  - `novaarch-pkg` - Floating `fzf` package searcher/installer (`pacman` / `yay` / `paru`)
  - `novaarch-theme` - Live theme switcher (`zero-day`, `tokyo-night`, `gruvbox`, `cyan-dark`)
  - `novaarch-smart-close-window` - Confirmation prompt before closing protected windows
  - `novaarch-special-toggle` - Scratchpad launcher/toggler (`discord`, `spotify`)
  - `novaarch-display-switch` - Display mode switcher (`extend`, `external`, `laptop`, `mirror`, `fix`)
  - `novaarch-clipboard` - `cliphist` + `wofi` clipboard picker
  - `novaarch-jump-workspace` - `wofi` workspace jumper
  - `novaarch-volume` - PipeWire `wpctl` volume helper (150% ceiling)
  - `novaarch-power-menu` - `wofi` power menu
  - `novaarch-welcome` - First-run keybind cheat sheet & setup prompt

## Safety Rules
1. Always inspect current state before editing configs (`hyprctl monitors`, `systemctl --failed`, `git -C ~/.dotfiles status`).
2. Keep edits minimal and reversible: prefer editing modular files in `~/.dotfiles/.config/` and committing cleanly.
3. Never delete user data, modify disk partitions, or disable `greetd` / `NetworkManager` without explicit user confirmation.
4. Reload services cleanly after edits instead of forcing reboots (`hyprctl reload`, `pkill -SIGUSR2 waybar`, `makoctl reload`).
5. Prefer official Arch repos (`pacman`) over AUR (`yay`), and never pre-install unrequested heavy bundles.
