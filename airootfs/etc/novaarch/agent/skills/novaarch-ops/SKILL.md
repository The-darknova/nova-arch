---
name: novaarch-ops
description: Manage Nova Arch (minimal Arch Linux + Hyprland) systems, including packages, dotfiles, themes, monitors, networking, and systemd health checks.
---

# Nova Arch Operations Skill

Use these commands to inspect and manage a Nova Arch system safely.

## Health & Logs
```bash
systemctl --failed
systemctl --user --failed
journalctl -p 3 -xb --no-pager -n 50
free -h && df -h /
```

## Updates & Dotfiles
```bash
novaarch-update
git -C ~/.dotfiles status
```

## Packages (Official Repos + AUR)
```bash
pacman -Ss <query>
sudo pacman -S --needed <pkg>
yay -S --needed <aur-pkg>
```

## Hyprland & Monitors
```bash
hyprctl monitors
hyprctl reload
pkill -SIGUSR2 waybar
```
Edit `~/.dotfiles/.config/kanshi/config` for automatic location-based monitor profiles, or launch `nwg-displays` for interactive layout changes.

## Themes
```bash
novaarch-theme cyan-dark
novaarch-theme gruvbox
novaarch-theme tokyo-night
```

## Networking (including WPA-Enterprise)
```bash
nmcli device status
nmcli dev wifi list
nmcli con up "<connection-name>"
```

## Roles, Snapshots & Security
```bash
novaarch-role list
pkexec novaarch-role install devops ai-ml
novaarch-snapshot list
pkexec novaarch-snapshot create "pre-change"
novaarch-security status
```
