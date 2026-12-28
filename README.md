# Nova Arch (Minimal)

A lean, Anarchy-style custom Arch Linux ISO built with `archiso`.

## Structure
- `profiledef.sh` — ISO name, labels, compression, and file permissions
- `packages.x86_64` — Minimal package list for the live ISO
- `airootfs/` — Overlay copied directly onto the live root filesystem
  - `etc/hostname`, `etc/os-release` — Custom branding
  - `root/install.sh` — Modular `dialog`-based TUI installer

## Build (on an Arch machine or container)
```bash
sudo pacman -S archiso
sudo mkarchiso -v -w /tmp/archiso-tmp -o ./out .
```

## Test in QEMU
```bash
qemu-system-x86_64 -enable-kvm -m 2G -bios /usr/share/edk2/x64/OVMF.fd -cdrom ./out/novaarch-*.iso
```
