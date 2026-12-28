# Nova Arch (Minimal)

A lean, Anarchy-style custom Arch Linux ISO built with `archiso` and targeting UEFI systems with `systemd-boot`.

## Features
- UEFI live ISO with `systemd-boot`, root autologin on `tty1`, `NetworkManager`, and `systemd-timesyncd`
- Interactive `dialog` TUI installer (`/root/install.sh`) with input validation, password confirmation, and cleanup trap
- Optional LUKS2 full-disk encryption (auto-selects `sd-encrypt` + `rd.luks.name` on `systemd` initramfs)
- `ext4` or `btrfs` subvolume layout (`@`, `@home`, `@snapshots`, `@var_log`, `@var_cache`) with `zstd` compression and Snapper
- Kernel choice: `linux`, `linux-lts`, or `linux-zen`
- Auto-detected CPU microcode and GPU drivers (AMD, Intel, and NVIDIA via `nvidia-open-dkms` with early KMS)
- Environment presets: minimal Hyprland (`greetd` + `tuigreet` + `fprintd`, fonts, polkit, portals, optional Flea) or minimal TTY
- Security and tuning: `ufw` preconfigured for first boot, `zram-generator`, `paccache.timer`, optional `yay-bin` bootstrap

## Structure
- `profiledef.sh` - ISO name, labels, compression, and file permissions
- `packages.x86_64` - Minimal package list for the live ISO
- `pacman.conf` - Pacman configuration used by `mkarchiso`
- `efiboot/` - `systemd-boot` config and live ISO entry (`archisosearchuuid`)
- `airootfs/` - Overlay copied directly onto the live root filesystem
  - `etc/hostname`, `etc/os-release`, `etc/motd` - Custom branding and welcome banner
  - `etc/systemd/system/` - `tty1` autologin, `NetworkManager`, and `systemd-timesyncd` enablement
  - `etc/novaarch/agent/` - Bundled agent system map and ops skill (persisted to `/etc/novaarch/` on install)
  - `root/install.sh` - Modular `dialog`-based TUI installer
- `tests/validate.sh` - Syntax, ShellCheck, package, overlay, and unit tests
- `.github/workflows/build-iso.yml` - CI lint, package verification, and ISO build pipeline

## Validate
```bash
./tests/validate.sh
```

## Build (on an Arch machine or container)
```bash
sudo pacman -S archiso
sudo mkarchiso -v -w /tmp/archiso-tmp -o ./out .
```

## Test in QEMU
Live boot:
```bash
qemu-system-x86_64 -enable-kvm -m 2G -bios /usr/share/edk2/x64/OVMF.fd -cdrom ./out/novaarch-*.iso
```

Test full installation onto a virtual disk:
```bash
qemu-img create -f qcow2 /tmp/novaarch-test.qcow2 20G
qemu-system-x86_64 -enable-kvm -m 4G -bios /usr/share/edk2/x64/OVMF.fd \
  -drive file=/tmp/novaarch-test.qcow2,format=qcow2 \
  -cdrom ./out/novaarch-*.iso -boot d
```
