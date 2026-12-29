# Nova Arch (Minimal & Tech Powerhouse)

A lean, Anarchy-style custom Arch Linux live, rescue, and installer ISO built with `archiso` and supporting both UEFI (`systemd-boot`) and Legacy BIOS (`syslinux` live ISO + `grub` installed system).

## Features
- **UEFI & Legacy BIOS Live & Rescue ISO**: `systemd-boot` (UEFI) and `syslinux` (Legacy BIOS), root autologin on `tty1`, `NetworkManager`, `systemd-timesyncd`, plus recovery tools (`tmux`, `openssh`, `rsync`, `wireguard-tools`, `nmap`, `tcpdump`, `mtr`, `bind`, `nvme-cli`, `smartmontools`, `hdparm`, `testdisk`, `ddrescue`, `chntpw`, `lsof`, `jq`).
- **Guided Omarchy-Style Installer (`/root/install.sh`)**:
  - Auto-launches a clean `gum` TUI on `tty1` with **Quick Install** (5-step setup with sensible defaults), **Custom Install** (kernel, filesystem, desktop, SSH, dotfiles), built-in Wi-Fi/Network (`nmtui`), and **Rescue Shell**.
  - Unattended declarative mode: `/root/install.sh --config <profile.env> [--yes]` (see [examples/workstation.env.example](examples/workstation.env.example)).
- **Encryption & Rollback**: Optional LUKS2 full-disk encryption (`sd-encrypt` + `rd.luks.name`), `ext4` or `btrfs` subvolumes (`@`, `@home`, `@snapshots`, `@var_log`, `@var_cache`) with `zstd` compression and Snapper.
- **Kernel & GPU Detection**: `linux`, `linux-lts`, or `linux-zen`, auto CPU microcode, and GPU-aware drivers (`nvidia-open-dkms` with early KMS, AMD, Intel).
- **Desktop Preset**: Minimal Hyprland (`greetd` + `tuigreet` + `fprintd` + `gnome-keyring`, `zen-browser-bin` default with `chromium` fallback, `tlp`, `hyprsunset`, `avahi`/`cups`, `kernel-modules-hook`, fonts, polkit, portals, optional Flea) or minimal TTY.

## Selectable Role Profiles
| Role | Default | Description |
|---|---|---|
| `base-tech` | `on` | Modern CLI (`tmux`, `rg`, `fd`, `bat`, `eza`, `jq`, `yq`, `btop`, `zoxide`, `starship`, `direnv`, `age`, `sops`), WireGuard/Tailscale, TPM2 & Secure Boot tools |
| `hardening` | `on` | Kernel/sysctl network hardening (`rp_filter = 2`, `ptrace_scope = 1`) and AppArmor LSM enforcement |
| `sysadmin` | `off` | `nmap`, `tcpdump`, `wireshark`, `mtr`, `bind`, `iperf3`, `socat`, `nftables`, `openvpn`, `ansible`, `sshuttle`, `mosh`, `picocom`, `smartmontools`, `nvme-cli` |
| `secops` | `off` | `masscan`, `mitmproxy`, `gobuster`, `sqlmap`, `nikto`, `john`, `hashcat`, `gnupg`, `yubikey-manager`, `trivy`, `gitleaks`, `firejail`, `bubblewrap`, `audit`, `lynis`, `rkhunter` |
| `devops` | `off` | `docker`, rootless `podman`, `distrobox`, `kubectl`, `helm`, `k9s`, `kubectx`, `kind`, `opentofu`, `terragrunt`, `packer`, `aws-cli-v2`, `github-cli`, `act`, `xh` |
| `swe` | `off` | `base-devel`, `clang`, `lld`, `cmake`, `ninja`, `gdb`, `lldb`, `valgrind`, `perf`, `neovim`, `helix`, `git-delta`, `lazygit`, `mise`, `uv`, `rustup`, `go`, `bun`, `sqlite`, `valkey` |
| `ai-ml` | `off` | `python`, `uv`, `git-lfs`, `nvtop`, `duckdb`, `ollama` + auto NVIDIA (`cuda`, `cudnn`, `nvidia-container-toolkit`, `ollama-cuda`) or AMD (`rocm-hip-sdk`, `rocm-opencl-sdk`, `ollama-rocm`) |
| `virt-lab` | `off` | `qemu-full`, `libvirt`, `virt-manager`, `dnsmasq`, `edk2-ovmf`, `swtpm` |

## Post-Install Management CLIs
- `novaarch-update` - conflict-free updater for Arch/AUR packages (`yay`/`paru`/`pacman`), system `novaarch-*` tools, role profiles, bundled dotfiles (`/usr/share/novaarch/dotfiles`), and optional `~/.dotfiles` overrides (preserves user-edited files and saves upstream versions as `.novaarch-new`)
- `novaarch-role list | show <role> | install <roles...> | sync` - manage role profiles and `/etc/novaarch/profiles.conf`
- `novaarch-snapshot list | create <desc> | rollback <id> [--device <dev>] [--yes]` - manage Snapper snapshots and atomic Btrfs `@` rollbacks (works on live system or from rescue ISO)
- `novaarch-security status | enroll-tpm2 <dev> | setup-secureboot | init-usbguard` - inspect and configure LUKS2/TPM2, Secure Boot (`sbctl`), AppArmor, UFW, sysctl, and USBGuard
- `novaarch-shell start | stop | restart | status | dock <on|off> | use-quickshell | use-waybar` - manage the default Quickshell bar, optional auto-hide dock, or Waybar fallback
- `novaarch-plugin list | catalog | validate <dir> | add <url|dir> [--enable] | enable <id> | disable <id> | remove <id> | update` - install and manage Omarchy widget plugins under `~/.config/omarchy/plugins/`
- `novaarch-bar use <id> | reset | position | background | put | move | set | get` - configure `~/.config/omarchy/shell.json` bar layout and widget options
- `novaarch-osd volume | mic | brightness | media <action> | text <icon> <msg>` - trigger Quickshell floating OSD pills (`omarchy.osd`) with `notify-send` fallback
- `novaarch-wallpaper pick | random | set <image> | current` - wallpaper carousel (`image-picker`) + live `matugen` palette sync across Quickshell, Hyprland, and terminals
- `novaarch-trigger toggle | capture | reminder | share | hardware | test` - Omarchy-style triggers (`SUPER + SHIFT + X`): stay-awake/allow-sleep, DND, nightlight, screensaver, animations, OCR text (`SUPER + ALT + O`), QR scan (`SUPER + ALT + Q`), screenshots/screenrecord, reminders, share, display/touchpad toggles, and speed tests

## Structure
- `profiledef.sh` - ISO metadata, compression, and file permissions
- `packages.x86_64` - Live and rescue ISO package list
- `pacman.conf` - Pacman configuration used by `mkarchiso`
- `efiboot/` - `systemd-boot` config and live ISO entry (`archisosearchuuid`)
- `syslinux/` - `syslinux` config and Legacy BIOS live ISO entry (`archisosearchuuid`)
- `examples/workstation.env.example` - Declarative unattended install example
- `airootfs/` - Live root filesystem overlay (`roles.sh`, `install.sh`, `novaarch-*` CLIs, systemd units, `motd`, bundled agent docs)
- `tests/validate.sh` - Syntax, ShellCheck, package, overlay, role, and unit tests
- `.github/workflows/build-iso.yml` - CI lint, official Arch package verification, and ISO build pipeline

## Validate, Build & Test
```bash
./tests/validate.sh
sudo pacman -S archiso
sudo mkarchiso -v -w /tmp/archiso-tmp -o ./out .
```

Live boot in QEMU (UEFI):
```bash
qemu-system-x86_64 -enable-kvm -m 2G -bios /usr/share/edk2/x64/OVMF.4m.fd -cdrom ./out/novaarch-*.iso
```

Live boot in QEMU (Legacy BIOS):
```bash
qemu-system-x86_64 -enable-kvm -m 2G -cdrom ./out/novaarch-*.iso
```

Test full installation onto a virtual disk (UEFI):
```bash
qemu-img create -f qcow2 /tmp/novaarch-test.qcow2 20G
qemu-system-x86_64 -enable-kvm -m 4G -bios /usr/share/edk2/x64/OVMF.4m.fd \
  -drive file=/tmp/novaarch-test.qcow2,format=qcow2 \
  -cdrom ./out/novaarch-*.iso -boot d
```
