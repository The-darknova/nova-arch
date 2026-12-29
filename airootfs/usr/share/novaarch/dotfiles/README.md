# my-arch-dotfiles

Omarchy-inspired, standalone **Arch Linux + Hyprland 0.57+** dotfiles for **Nova Arch** (vanilla Arch, zero Omarchy runtime dependencies).

## Highlights
- **Hyprland 0.57+ native Lua config** (`hyprland.lua`, `monitors.lua`, `input.lua`, `looknfeel.lua`, `rules.lua`, `keybinds.lua`, `autostart.lua`) using upstream `hl.*` APIs.
- **Scrolling layout** (`column_width = 0.49`) by default, toggleable with `dwindle` via `SUPER + L`.
- **Ghostty** primary terminal (`BitstromWera Nerd Font`, block cursor, CSI-u `Shift+Enter`, infinite scrollback) with **Kitty** kept as fallback.
- **Input parity**: `us,fr` keyboard layout toggled with `ALT + Space`, natural touchpad scroll, 3-finger horizontal workspace swipe gestures.
- **Quickshell shell (Tiers 1-3)** launched by default via `novaarch-shell start` (with **Waybar** + `mako` + `hyprpolkitagent` + `hyprlock` fallback via `novaarch-shell use-waybar`): app launcher (`SUPER + SPACE`), system menu (`SUPER + ALT + SPACE`), visual clipboard (`SUPER + V`), emoji picker (`SUPER + .`), DND toggle (`SUPER + SHIFT + N`), Caelestia-style Dashboard (`SUPER + SHIFT + D`), wallpaper carousel with live `matugen` palette sync (`SUPER + CTRL + W` / `SUPER + CTRL + SHIFT + W`), Quickshell lock screen (`SUPER + CTRL + L`), Polkit agent, optional auto-hide dock (`novaarch-shell dock on`), visual Plugin & Widget Manager (`SUPER + SHIFT + G`), and floating OSDs.
- **Runtime theming** (`novaarch-theme`) supporting `zero-day` (default), `tokyo-night`, `gruvbox`, and `cyan-dark`. Generated files live in `~/.local/state/novaarch/current/` and `~/.local/state/omarchy/current/theme/` so the git tree stays clean and Quickshell widgets update live.

## Helper Scripts (`~/.local/bin/`)
- `novaarch-theme` - Live theme switcher (`zero-day`, `tokyo-night`, `gruvbox`, `cyan-dark`)
- `novaarch-smart-close-window` - Confirm before closing protected apps (terminals, editors, AI tools)
- `novaarch-special-toggle` - Toggle `discord` / `spotify` scratchpads, launching if needed
- `novaarch-display-switch` - Extend / External / Laptop / Mirror / Fix display switcher
- `novaarch-clipboard` - `cliphist` + `wofi` clipboard history picker
- `novaarch-jump-workspace` - Jump to workspace via `wofi`
- `novaarch-volume` - PipeWire `wpctl` volume helper (150% cap) with notifications
- `novaarch-power-menu` - Lock / Suspend / Logout / Reboot / Shutdown menu
- `novaarch-pkg` - Floating `fzf` package searcher/installer (`pacman` / `yay` / `paru`)
- `novaarch-update` - Updates system packages and pulls/re-links dotfiles
- `novaarch-welcome` - First-run keybind cheat sheet and setup prompt

## Recommended Vanilla Arch Packages
```bash
sudo pacman -S --needed \
  hyprland ghostty kitty waybar wofi mako hyprlock hypridle hyprpicker \
  kanshi cliphist wl-clipboard grim slurp wf-recorder brightnessctl \
  playerctl wireplumber jq zenity starship ttf-bitstream-vera-mono-nerd \
  nwg-displays btop fzf network-manager-applet
```

## Install & Conflict-Free Updates
```bash
git clone https://github.com/The-darknova/my-arch-dotfiles.git ~/.dotfiles
cd ~/.dotfiles && ./install.sh
```

`install.sh` installs configs and scripts as SHA-256 managed copies (tracked in `~/.local/state/novaarch/dotfiles-manifest.sha256`):
- Unmodified files update silently on `novaarch-update`.
- User-edited files are never overwritten; upstream changes are saved beside them as `<file>.novaarch-new`.
- Prefer putting personal tweaks in the user-owned override files seeded once by `install.sh`:
  - `~/.config/hypr/local.lua`
  - `~/.config/ghostty/local.conf`
  - `~/.config/kitty/local.conf`
  - `~/.config/waybar/local.css`
  - `~/.config/wofi/local.css`
  - `~/.config/novaarch/protected-windows.local.conf`
