#!/usr/bin/env bash
set -euo pipefail

# Minimal Anarchy-style TUI installer for Nova Arch
# Run inside the live ISO as root: /root/install.sh

TITLE="Nova Arch Installer"

die() {
    dialog --title "Error" --msgbox "$1" 8 50
    exit 1
}

command -v dialog >/dev/null 2>&1 || { echo "dialog is required."; exit 1; }

# 1. Confirm UEFI
if [[ ! -d /sys/firmware/efi/efivars ]]; then
    die "UEFI mode not detected. This starter installer targets UEFI systems."
fi

# 2. Select target disk
DISKS=()
while IFS= read -r line; do
    dev=$(awk '{print $1}' <<<"$line")
    size=$(awk '{print $2}' <<<"$line")
    model=$(cut -d' ' -f3- <<<"$line")
    DISKS+=("/dev/$dev" "$size ${model:-Disk}")
done < <(lsblk -dno NAME,SIZE,MODEL | grep -Ev '^(loop|sr|rom|ram)')

[[ ${#DISKS[@]} -gt 0 ]] || die "No suitable disks found."

DISK=$(dialog --stdout --title "$TITLE" --menu "Select target disk (WILL BE WIPED):" 15 65 6 "${DISKS[@]}") || exit 0

# 3. Kernel choice
KERNEL=$(dialog --stdout --title "$TITLE" --menu "Select kernel:" 12 50 4 \
    "linux"     "Standard Arch kernel" \
    "linux-lts" "Long-Term Support (stable)" \
    "linux-zen" "Desktop-tuned low-latency kernel") || exit 0

# 4. Filesystem choice
FS=$(dialog --stdout --title "$TITLE" --menu "Select root filesystem:" 12 50 3 \
    "ext4"  "Simple, fast, reliable" \
    "btrfs" "Snapshots & compression") || exit 0

SNAP_LIMIT="5"
if [[ "$FS" == "btrfs" ]]; then
    SNAP_LIMIT=$(dialog --stdout --title "$TITLE" --menu "Select snapshot retention limit (old snapshots kept):" 13 60 4 \
        "5"         "Default (keep 5 old snapshots)" \
        "3"         "Minimal (keep 3 old snapshots)" \
        "7"         "Weekly-style (keep 7 old snapshots)" \
        "unlimited" "Keep all snapshots (watch disk space)") || exit 0
fi

# 5. Desktop / WM preset
DE=$(dialog --stdout --title "$TITLE" --menu "Select environment preset:" 11 60 2 \
    "hyprland" "Minimal Hyprland (greetd + tuigreet login)" \
    "none"     "Minimal TTY only") || exit 0

# 6. Hostname, username, locale/keymap, dotfiles & optional yay
HOSTNAME=$(dialog --stdout --title "$TITLE" --inputbox "Enter hostname:" 8 45 "novaarch") || exit 0
USERNAME=$(dialog --stdout --title "$TITLE" --inputbox "Enter username:" 8 45 "user") || exit 0
USER_PASS=$(dialog --stdout --title "$TITLE" --passwordbox "Enter password for $USERNAME:" 8 45) || exit 0
TIMEZONE=$(dialog --stdout --title "$TITLE" --inputbox "Enter timezone (e.g. UTC, Africa/Lome, America/New_York):" 8 60 "UTC") || exit 0
KEYMAP=$(dialog --stdout --title "$TITLE" --inputbox "Enter console/keyboard layout (e.g. us, fr, de):" 8 55 "us") || exit 0
DOTFILES_REPO=$(dialog --stdout --title "$TITLE" --inputbox "GitHub dotfiles repo URL (optional, blank to skip):" 8 65 "https://github.com/The-darknova/my-arch-dotfiles.git") || exit 0
if dialog --title "$TITLE" --yesno "Enable full-disk LUKS encryption on the root partition?" 8 60; then
    USE_LUKS="yes"
    LUKS_PASS=$(dialog --stdout --title "$TITLE" --passwordbox "Enter LUKS encryption passphrase:" 8 50) || exit 0
else
    USE_LUKS="no"
    LUKS_PASS=""
fi
if dialog --title "$TITLE" --yesno "Bootstrap 'yay' AUR helper on install? (enables AUR in novaarch-pkg)" 8 60; then
    INSTALL_YAY="yes"
else
    INSTALL_YAY="no"
fi

# 7. Final confirmation
dialog --title "Confirm Wipe" --yesno \
"Ready to install Nova Arch:\n
Disk:       $DISK (ALL DATA WILL BE ERASED)
Kernel:     $KERNEL
Filesystem: $FS
Encryption: $USE_LUKS
Desktop:    $DE
Hostname:   $HOSTNAME
User:       $USERNAME
Timezone:   $TIMEZONE
Keymap:     $KEYMAP
AUR (yay):  $INSTALL_YAY
Dotfiles:   ${DOTFILES_REPO:-none}\n
Proceed?" 20 60 || exit 0

# Map desktop packages
DE_PKGS=""
if [[ "$DE" == "hyprland" ]]; then
    DE_PKGS="hyprland kitty wofi waybar xdg-desktop-portal-hyprland greetd greetd-tuigreet fprintd wl-clipboard mako hyprlock hypridle pipewire wireplumber pipewire-pulse pipewire-alsa sof-firmware alsa-utils v4l-utils grim slurp wf-recorder fzf network-manager-applet nwg-displays kanshi"
fi

# Auto-detect CPU microcode
UCODE_PKG=""
if grep -q "GenuineIntel" /proc/cpuinfo; then
    UCODE_PKG="intel-ucode"
elif grep -q "AuthenticAMD" /proc/cpuinfo; then
    UCODE_PKG="amd-ucode"
fi

# Auto-detect GPU drivers
GPU_INFO=$(lspci | grep -iE 'vga|3d' || true)
GPU_PKGS=""
NVIDIA_BOOT_OPTS=""
HAS_NVIDIA="no"

if echo "$GPU_INFO" | grep -qi "amd\|ati"; then
    GPU_PKGS+=" mesa vulkan-radeon libva-mesa-driver"
fi
if echo "$GPU_INFO" | grep -qi "intel"; then
    GPU_PKGS+=" mesa vulkan-intel intel-media-driver"
fi
if echo "$GPU_INFO" | grep -qi "nvidia"; then
    HAS_NVIDIA="yes"
    GPU_PKGS+=" ${KERNEL}-headers nvidia-dkms nvidia-utils egl-wayland libva-nvidia-driver"
    NVIDIA_BOOT_OPTS=" nvidia_drm.modeset=1 nvidia_drm.fbdev=1"
fi

echo "[1/6] Partitioning $DISK..."
sgdisk -Z "$DISK"
sgdisk -n 1:0:+512M -t 1:ef00 -c 1:EFI "$DISK"
sgdisk -n 2:0:0     -t 2:8300 -c 2:ROOT "$DISK"

PART_EFI="${DISK}1"
PART_ROOT="${DISK}2"
if [[ "$DISK" =~ nvme|mmcblk ]]; then
    PART_EFI="${DISK}p1"
    PART_ROOT="${DISK}p2"
fi

mkfs.fat -F32 "$PART_EFI"
ROOT_DEV="$PART_ROOT"
CRYPT_PKG=""
if [[ "$USE_LUKS" == "yes" ]]; then
    echo "Encrypting $PART_ROOT with LUKS..."
    printf '%s' "$LUKS_PASS" | cryptsetup luksFormat --type luks2 -q "$PART_ROOT" -
    printf '%s' "$LUKS_PASS" | cryptsetup open "$PART_ROOT" cryptroot -
    ROOT_DEV="/dev/mapper/cryptroot"
    CRYPT_PKG="cryptsetup"
fi

SNAP_PKGS=""
if [[ "$FS" == "btrfs" ]]; then
    mkfs.btrfs -f "$ROOT_DEV"
    SNAP_PKGS="snapper snap-pac"
else
    mkfs.ext4 -F "$ROOT_DEV"
fi

mount "$ROOT_DEV" /mnt
mkdir -p /mnt/boot
mount "$PART_EFI" /mnt/boot

echo "[2/6] Installing base packages..."
# shellcheck disable=SC2086
pacstrap -K /mnt base "$KERNEL" linux-firmware $UCODE_PKG $GPU_PKGS $CRYPT_PKG $SNAP_PKGS zram-generator networkmanager wpa_supplicant ca-certificates ufw pacman-contrib zsh sudo nano git efibootmgr $DE_PKGS

echo "[3/5] Generating fstab..."
genfstab -U /mnt >> /mnt/etc/fstab

echo "[4/5] Configuring system..."
arch-chroot /mnt /bin/bash -euo pipefail <<EOF
echo "$HOSTNAME" > /etc/hostname
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc
echo "en_US.UTF-8 UTF-8" > /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "KEYMAP=$KEYMAP" > /etc/vconsole.conf

useradd -m -G wheel -s /bin/zsh "$USERNAME"
echo "$USERNAME:$USER_PASS" | chpasswd
echo "root:$USER_PASS" | chpasswd
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

systemctl enable NetworkManager paccache.timer ufw
ufw default deny incoming
ufw default allow outgoing
ufw --force enable
cat > /etc/systemd/zram-generator.conf <<ZRAM
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
ZRAM

if [[ "$USE_LUKS" == "yes" ]]; then
    sed -i 's/block filesystems/block encrypt filesystems/' /etc/mkinitcpio.conf
    mkinitcpio -P
fi

bootctl install

ROOT_UUID=\$(blkid -s UUID -o value "$PART_ROOT")
if [[ "$USE_LUKS" == "yes" ]]; then
    BOOT_OPTS="cryptdevice=UUID=\$ROOT_UUID:cryptroot root=/dev/mapper/cryptroot rw${NVIDIA_BOOT_OPTS}"
else
    BOOT_OPTS="root=UUID=\$ROOT_UUID rw${NVIDIA_BOOT_OPTS}"
fi

cat > /boot/loader/entries/novaarch.conf <<ENTRY
title   Nova Arch
linux   /vmlinuz-$KERNEL
initrd  /initramfs-$KERNEL.img
options \$BOOT_OPTS
ENTRY

if [[ "$HAS_NVIDIA" == "yes" ]]; then
    cat >> /etc/environment <<NVENV
LIBVA_DRIVER_NAME=nvidia
__GLX_VENDOR_LIBRARY_NAME=nvidia
NVD_BACKEND=direct
NVENV
fi

if [[ "$FS" == "btrfs" ]]; then
    snapper --no-dbus -c root create-config /
    if [[ "$SNAP_LIMIT" == "unlimited" ]]; then
        sed -i 's/^NUMBER_CLEANUP=.*/NUMBER_CLEANUP="no"/' /etc/snapper/configs/root
    else
        sed -i 's/^NUMBER_CLEANUP=.*/NUMBER_CLEANUP="yes"/' /etc/snapper/configs/root
        sed -i "s/^NUMBER_LIMIT=.*/NUMBER_LIMIT=\"$SNAP_LIMIT\"/" /etc/snapper/configs/root
        sed -i "s/^NUMBER_LIMIT_IMPORTANT=.*/NUMBER_LIMIT_IMPORTANT=\"$SNAP_LIMIT\"/" /etc/snapper/configs/root
    fi
    systemctl enable snapper-timeline.timer snapper-cleanup.timer
fi
EOF

echo "[5/6] Applying dotfiles repo (if provided)..."
if [[ -n "$DOTFILES_REPO" && "$DOTFILES_REPO" != *"YOUR_USER"* ]]; then
    arch-chroot /mnt su - "$USERNAME" -c "
        git clone --depth=1 '$DOTFILES_REPO' ~/.dotfiles
        if [[ -x ~/.dotfiles/install.sh ]]; then
            ~/.dotfiles/install.sh
        elif [[ -d ~/.dotfiles/.config ]]; then
            mkdir -p ~/.config
            cp -rn ~/.dotfiles/.config/* ~/.config/
        fi
    "
fi

echo "[6/6] Configuring greetd + tuigreet login (with fingerprint support)..."
if [[ "$DE" == "hyprland" ]]; then
    mkdir -p /mnt/etc/greetd
    cat > /mnt/etc/greetd/config.toml <<GREETD
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --cmd Hyprland"
user = "greeter"
GREETD

    if [[ -f /mnt/etc/pam.d/greetd ]]; then
        grep -q "pam_fprintd.so" /mnt/etc/pam.d/greetd || \
            sed -i '1i auth sufficient pam_fprintd.so' /mnt/etc/pam.d/greetd
    fi

    arch-chroot /mnt systemctl enable greetd

    echo "Installing Flea file manager..."
    arch-chroot /mnt su - "$USERNAME" -c '
        curl -fsSL https://raw.githubusercontent.com/thisisgm/flea/main/packaging/install.sh | bash
    '
fi

if [[ "$INSTALL_YAY" == "yes" ]]; then
    echo "Bootstrapping yay-bin (AUR helper)..."
    arch-chroot /mnt pacman -S --needed --noconfirm base-devel git
    arch-chroot /mnt su - "$USERNAME" -c '
        git clone --depth=1 https://aur.archlinux.org/yay-bin.git /tmp/yay-bin
        cd /tmp/yay-bin && makepkg -si --noconfirm
        rm -rf /tmp/yay-bin
    '
fi

umount -R /mnt
dialog --title "$TITLE" --msgbox "Installation complete! Reboot and run 'fprintd-enroll' to register your fingerprint." 8 55
