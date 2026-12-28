# Nova Arch - Agent System Guidelines

You are managing **Nova Arch**, a minimal Arch Linux + Hyprland system configured from `The-darknova/my-arch-dotfiles` (cloned at `~/.dotfiles`). This file is persisted at `/etc/novaarch/agent/AGENTS.md` on installed systems.

## System Map
- **Storage (when Btrfs is selected):** subvolumes `@` (`/`), `@home` (`/home`), `@snapshots` (`/.snapshots`), `@var_log` (`/var/log`), `@var_cache` (`/var/cache`) with `noatime,compress=zstd,space_cache=v2`
- **Hyprland configs:** `~/.config/hypr/` (`hyprland.conf`, `monitors.conf`, `autostart.conf`, `keybinds.conf`)
- **Monitor profiles:** `~/.config/kanshi/config` (automatic switching for undocked/work/home)
- **Bar & terminal:** `~/.config/waybar/`, `~/.config/kitty/kitty.conf`
- **File manager:** Flea (`flea` GUI, `flea --tui` TUI, `flea --default` XDG picker)
- **Login:** `greetd` + `tuigreet` with `fprintd` PAM fingerprint auth
- **Networking:** `NetworkManager` (`nmcli`, `nm-applet`, `wpa_supplicant` for WPA-Enterprise)
- **Helper scripts (`~/.local/bin/`):**
  - `novaarch-update` — Updates system packages (`pacman -Syu`) and pulls/re-links `~/.dotfiles`
  - `novaarch-pkg` — Floating `fzf` package searcher/installer (`pacman` / `yay`)
  - `novaarch-theme` — Live theme switcher (`cyan-dark`, `gruvbox`, `tokyo-night`)
  - `novaarch-welcome` — First-run keybind cheat sheet & setup prompt

## Safety Rules
1. Always inspect current state before editing configs (`hyprctl monitors`, `systemctl --failed`, `git -C ~/.dotfiles status`).
2. Keep edits minimal and reversible—prefer editing modular files in `~/.dotfiles/.config/` and committing cleanly.
3. Never delete user data, modify disk partitions, or disable `greetd` / `NetworkManager` without explicit user confirmation.
4. Reload services cleanly after edits instead of forcing reboots (`hyprctl reload`, `pkill -SIGUSR2 waybar`, `systemctl --user restart ...`).
5. Prefer official Arch repos (`pacman`) over AUR (`yay`), and never pre-install unrequested heavy bundles.
