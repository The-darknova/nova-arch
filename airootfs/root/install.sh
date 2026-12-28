#!/usr/bin/env bash
set -euo pipefail

# Minimal Anarchy-style TUI installer for Nova Arch
# Run inside the live ISO as root: /root/install.sh

TITLE="Nova Arch Installer"
LOG_FILE="/var/log/novaarch-install.log"
CLEANUP_ACTIVE=0

# --- Pure helper functions (sourceable for unit tests) ---

validate_hostname() {
    local name="$1"
    [[ "$name" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]
}

validate_username() {
    local name="$1"
    if [[ ! "$name" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
        return 1
    fi
    case "$name" in
        root|greeter|nobody) return 1 ;;
    esac
    return 0
}

validate_timezone() {
    local tz="$1"
    [[ -n "$tz" && "$tz" != *".."* && -f "/usr/share/zoneinfo/$tz" ]]
}

validate_keymap() {
    local km="$1"
    [[ -n "$km" && "$km" != *".."* && "$km" =~ ^[a-zA-Z0-9_./-]+$ ]]
}

validate_dotfiles_url() {
    local url="$1"
    if [[ -z "$url" ]]; then
        return 0
    fi
    [[ "$url" =~ ^(https?://|git@)[^[:space:]\'\"]+$ ]]
}

partition_paths() {
    local disk="$1"
    if [[ "$disk" =~ (nvme|mmcblk|loop) ]]; then
        printf '%s\n%s\n' "${disk}p1" "${disk}p2"
    else
        printf '%s\n%s\n' "${disk}1" "${disk}2"
    fi
}

detect_gpu_packages() {
    local kernel="$1"
    local gpu_info="$2"
    local -a pkgs=()
    local has_mesa="no"
    local has_nvidia="no"

    if grep -qiE '\b(amd|ati|radeon)\b' <<<"$gpu_info"; then
        if [[ "$has_mesa" == "no" ]]; then
            pkgs+=(mesa)
            has_mesa="yes"
        fi
        pkgs+=(vulkan-radeon)
    fi

    if grep -qi 'intel' <<<"$gpu_info"; then
        if [[ "$has_mesa" == "no" ]]; then
            pkgs+=(mesa)
            has_mesa="yes"
        fi
        pkgs+=(vulkan-intel intel-media-driver)
    fi

    if grep -qi 'nvidia' <<<"$gpu_info"; then
        has_nvidia="yes"
        pkgs+=("${kernel}-headers" nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver)
    fi

    printf '%s\n%s\n' "${pkgs[*]}" "$has_nvidia"
}

# --- Runtime helpers ---

log() {
    printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$LOG_FILE"
}

die() {
    if command -v dialog >/dev/null 2>&1; then
        dialog --title "Error" --msgbox "$1" 10 60
    else
        printf 'Error: %s\n' "$1" >&2
    fi
    exit 1
}

cleanup() {
    if [[ "$CLEANUP_ACTIVE" -eq 1 ]]; then
        if mountpoint -q /mnt 2>/dev/null; then
            umount -R /mnt 2>/dev/null || true
        fi
        if [[ -e /dev/mapper/cryptroot ]]; then
            cryptsetup close cryptroot 2>/dev/null || true
        fi
    fi
}

prompt_validated() {
    local prompt="$1"
    local default="$2"
    local validator="$3"
    local errmsg="$4"
    local value

    while true; do
        value=$(dialog --stdout --title "$TITLE" --inputbox "$prompt" 8 65 "$default") || exit 0
        if "$validator" "$value"; then
            printf '%s' "$value"
            return 0
        fi
        dialog --title "Invalid Input" --msgbox "$errmsg" 8 60
    done
}

prompt_password_confirmed() {
    local label="$1"
    local p1 p2

    while true; do
        p1=$(dialog --stdout --title "$TITLE" --passwordbox "Enter $label:" 8 55) || exit 0
        if [[ -z "$p1" ]]; then
            dialog --title "Invalid Input" --msgbox "$label cannot be empty." 8 50
            continue
        fi
        p2=$(dialog --stdout --title "$TITLE" --passwordbox "Confirm $label:" 8 55) || exit 0
        if [[ "$p1" == "$p2" ]]; then
            printf '%s' "$p1"
            return 0
        fi
        dialog --title "Mismatch" --msgbox "Entries did not match. Please try again." 8 50
    done
}

preflight_checks() {
    if [[ "$EUID" -ne 0 ]]; then
        die "Please run this installer as root."
    fi

    local -a required_cmds=(dialog sgdisk pacstrap genfstab arch-chroot curl blkid lsblk partprobe udevadm)
    local cmd
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            die "Required command not found: $cmd"
        fi
    done

    if [[ ! -d /sys/firmware/efi/efivars ]]; then
        die "UEFI mode not detected. This installer targets UEFI systems."
    fi

    timedatectl set-ntp true 2>/dev/null || true

    if ! curl -fsS --max-time 10 https://archlinux.org >/dev/null 2>&1; then
        die "No internet connection detected.\n\nConnect using 'nmtui' or:\n  nmcli device wifi connect \"<SSID>\" --ask\n\nThen run /root/install.sh again."
    fi
}

main() {
    : >"$LOG_FILE"
    trap cleanup EXIT

    preflight_checks

    # 1. Select target disk
    local -a disks=()
    local line dev size model
    while IFS= read -r line; do
        dev=$(awk '{print $1}' <<<"$line")
        size=$(awk '{print $2}' <<<"$line")
        model=$(cut -d' ' -f3- <<<"$line")
        disks+=("/dev/$dev" "$size ${model:-Disk}")
    done < <(lsblk -dno NAME,SIZE,MODEL | grep -Ev '^(loop|sr|rom|ram)')

    [[ ${#disks[@]} -gt 0 ]] || die "No suitable disks found."

    local disk kernel fs snap_limit de hostname username user_pass timezone keymap dotfiles_repo
    local use_luks luks_pass install_yay install_flea

    disk=$(dialog --stdout --title "$TITLE" --menu "Select target disk (WILL BE WIPED):" 15 65 6 "${disks[@]}") || exit 0

    # 2. Kernel choice
    kernel=$(dialog --stdout --title "$TITLE" --menu "Select kernel:" 12 52 4 \
        "linux"     "Standard Arch kernel" \
        "linux-lts" "Long-Term Support (stable)" \
        "linux-zen" "Desktop-tuned low-latency kernel") || exit 0

    # 3. Filesystem choice
    fs=$(dialog --stdout --title "$TITLE" --menu "Select root filesystem:" 12 52 3 \
        "ext4"  "Simple, fast, reliable" \
        "btrfs" "Subvolumes, snapshots & zstd compression") || exit 0

    snap_limit="5"
    if [[ "$fs" == "btrfs" ]]; then
        snap_limit=$(dialog --stdout --title "$TITLE" --menu "Select snapshot retention limit (old snapshots kept):" 13 60 4 \
            "5"         "Default (keep 5 old snapshots)" \
            "3"         "Minimal (keep 3 old snapshots)" \
            "7"         "Weekly-style (keep 7 old snapshots)" \
            "unlimited" "Keep all snapshots (watch disk space)") || exit 0
    fi

    # 4. Desktop / WM preset
    de=$(dialog --stdout --title "$TITLE" --menu "Select environment preset:" 11 60 2 \
        "hyprland" "Minimal Hyprland (greetd + tuigreet login)" \
        "none"     "Minimal TTY only") || exit 0

    # 5. Hostname, user, password, locale, keymap, dotfiles & options
    hostname=$(prompt_validated \
        "Enter hostname:" \
        "novaarch" \
        validate_hostname \
        "Use 1-63 alphanumeric chars or hyphens (no leading/trailing hyphen).")

    username=$(prompt_validated \
        "Enter username:" \
        "user" \
        validate_username \
        "Use lowercase letters, digits, '_' or '-' (not root/greeter/nobody).")

    user_pass=$(prompt_password_confirmed "password for $username (also used for root)")

    timezone=$(prompt_validated \
        "Enter timezone (e.g. UTC, Africa/Lome, America/New_York):" \
        "UTC" \
        validate_timezone \
        "Timezone not found in /usr/share/zoneinfo/.")

    keymap=$(prompt_validated \
        "Enter console/keyboard layout (e.g. us, fr, de):" \
        "us" \
        validate_keymap \
        "Enter a valid keymap name (letters, digits, '_', '-', '.', '/').")

    dotfiles_repo=$(prompt_validated \
        "Git dotfiles repo URL (optional, blank to skip):" \
        "https://github.com/The-darknova/my-arch-dotfiles.git" \
        validate_dotfiles_url \
        "Enter a valid https://, http://, or git@ URL, or leave blank.")

    if dialog --title "$TITLE" --yesno "Enable full-disk LUKS2 encryption on the root partition?" 8 60; then
        use_luks="yes"
        luks_pass=$(prompt_password_confirmed "LUKS2 encryption passphrase")
    else
        use_luks="no"
        luks_pass=""
    fi

    if dialog --title "$TITLE" --yesno "Bootstrap 'yay-bin' AUR helper on install?" 8 55; then
        install_yay="yes"
    else
        install_yay="no"
    fi

    install_flea="no"
    if [[ "$de" == "hyprland" ]]; then
        if dialog --title "$TITLE" --yesno "Install Flea file manager from GitHub (optional)?" 8 55; then
            install_flea="yes"
        fi
    fi

    # 6. Final confirmation
    dialog --title "Confirm Wipe" --yesno \
"Ready to install Nova Arch:

Disk:       $disk (ALL DATA WILL BE ERASED)
Kernel:     $kernel
Filesystem: $fs
Encryption: $use_luks
Desktop:    $de
Hostname:   $hostname
User:       $username (root password matches user)
Timezone:   $timezone
Keymap:     $keymap
AUR (yay):  $install_yay
Flea FM:    $install_flea
Dotfiles:   ${dotfiles_repo:-none}

Proceed?" 21 62 || exit 0

    log "Starting Nova Arch install on $disk (kernel=$kernel, fs=$fs, luks=$use_luks, de=$de)"

    # Auto-detect CPU microcode
    local ucode_pkg=""
    if grep -q "GenuineIntel" /proc/cpuinfo; then
        ucode_pkg="intel-ucode"
    elif grep -q "AuthenticAMD" /proc/cpuinfo; then
        ucode_pkg="amd-ucode"
    fi

    # Auto-detect GPU packages
    local gpu_info gpu_result gpu_pkgs_str has_nvidia
    local -a gpu_pkgs=()
    gpu_info=$(lspci | grep -iE 'vga|3d' || true)
    gpu_result=$(detect_gpu_packages "$kernel" "$gpu_info")
    gpu_pkgs_str=$(sed -n '1p' <<<"$gpu_result")
    has_nvidia=$(sed -n '2p' <<<"$gpu_result")
    if [[ -n "$gpu_pkgs_str" ]]; then
        read -r -a gpu_pkgs <<<"$gpu_pkgs_str"
    fi

    local part_efi part_root root_dev
    mapfile -t parts < <(partition_paths "$disk")
    part_efi="${parts[0]}"
    part_root="${parts[1]}"

    echo "[1/7] Partitioning $disk..."
    log "Partitioning $disk"
    CLEANUP_ACTIVE=1
    sgdisk -Z "$disk"
    sgdisk -n 1:0:+1G -t 1:ef00 -c 1:EFI "$disk"
    sgdisk -n 2:0:0   -t 2:8300 -c 2:ROOT "$disk"
    partprobe "$disk"
    udevadm settle

    mkfs.fat -F32 -n EFI "$part_efi"

    root_dev="$part_root"
    if [[ "$use_luks" == "yes" ]]; then
        echo "Encrypting $part_root with LUKS2..."
        log "Formatting LUKS2 on $part_root"
        printf '%s' "$luks_pass" | cryptsetup luksFormat --type luks2 -q "$part_root" -
        printf '%s' "$luks_pass" | cryptsetup open "$part_root" cryptroot -
        unset luks_pass
        root_dev="/dev/mapper/cryptroot"
    fi

    local btrfs_opts="noatime,compress=zstd,space_cache=v2"
    if [[ "$fs" == "btrfs" ]]; then
        mkfs.btrfs -f -L NOVAARCH "$root_dev"
        mount "$root_dev" /mnt
        btrfs subvolume create /mnt/@
        btrfs subvolume create /mnt/@home
        btrfs subvolume create /mnt/@snapshots
        btrfs subvolume create /mnt/@var_log
        btrfs subvolume create /mnt/@var_cache
        umount /mnt

        mount -o "${btrfs_opts},subvol=@" "$root_dev" /mnt
        mkdir -p /mnt/{boot,home,var/log,var/cache}
        mount -o "${btrfs_opts},subvol=@home" "$root_dev" /mnt/home
        mount -o "${btrfs_opts},subvol=@var_log" "$root_dev" /mnt/var/log
        mount -o "${btrfs_opts},subvol=@var_cache" "$root_dev" /mnt/var/cache
    else
        mkfs.ext4 -F -L NOVAARCH "$root_dev"
        mount "$root_dev" /mnt
        mkdir -p /mnt/boot
    fi
    mount -o fmask=0077,dmask=0077 "$part_efi" /mnt/boot

    echo "[2/7] Installing base packages..."
    log "Running pacstrap"
    local -a pkgs=(
        base "$kernel" linux-firmware
        zram-generator networkmanager wpa_supplicant ca-certificates
        ufw pacman-contrib zsh sudo nano git curl efibootmgr dosfstools
    )
    [[ -n "$ucode_pkg" ]] && pkgs+=("$ucode_pkg")
    [[ ${#gpu_pkgs[@]} -gt 0 ]] && pkgs+=("${gpu_pkgs[@]}")
    [[ "$use_luks" == "yes" ]] && pkgs+=(cryptsetup)
    if [[ "$fs" == "btrfs" ]]; then
        pkgs+=(btrfs-progs snapper snap-pac)
    else
        pkgs+=(e2fsprogs)
    fi
    if [[ "$de" == "hyprland" ]]; then
        pkgs+=(
            hyprland kitty wofi waybar
            xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
            hyprpolkitagent qt5-wayland qt6-wayland
            noto-fonts ttf-jetbrains-mono-nerd
            greetd greetd-tuigreet fprintd
            wl-clipboard mako hyprlock hypridle
            pipewire wireplumber pipewire-pulse pipewire-alsa
            sof-firmware alsa-utils v4l-utils
            grim slurp wf-recorder fzf
            network-manager-applet nwg-displays kanshi
        )
    fi
    pacstrap -K /mnt "${pkgs[@]}"

    echo "[3/7] Generating fstab..."
    log "Configuring snapper subvolume (if btrfs) and generating fstab"
    if [[ "$fs" == "btrfs" ]]; then
        arch-chroot /mnt snapper --no-dbus -c root create-config /
        btrfs subvolume delete /mnt/.snapshots
        mkdir -p /mnt/.snapshots
        mount -o "${btrfs_opts},subvol=@snapshots" "$root_dev" /mnt/.snapshots
        chmod 750 /mnt/.snapshots
    fi
    genfstab -U /mnt >>/mnt/etc/fstab

    echo "[4/7] Configuring system..."
    log "Configuring target system"
    if [[ -d /etc/novaarch ]]; then
        cp -a /etc/novaarch /mnt/etc/novaarch
    fi

    arch-chroot /mnt env \
        HOSTNAME="$hostname" \
        USERNAME="$username" \
        TIMEZONE="$timezone" \
        KEYMAP="$keymap" \
        KERNEL="$kernel" \
        FS="$fs" \
        SNAP_LIMIT="$snap_limit" \
        USE_LUKS="$use_luks" \
        HAS_NVIDIA="$has_nvidia" \
        PART_ROOT="$part_root" \
        /bin/bash -euo pipefail <<'CHROOT_EOF'
printf '%s\n' "$HOSTNAME" >/etc/hostname
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
printf 'LANG=en_US.UTF-8\n' >/etc/locale.conf
printf 'KEYMAP=%s\n' "$KEYMAP" >/etc/vconsole.conf

# Enable readable, faster pacman defaults
sed -i 's/^#Color/Color/' /etc/pacman.conf
sed -i 's/^#ParallelDownloads = .*/ParallelDownloads = 5/' /etc/pacman.conf

useradd -m -G wheel -s /bin/zsh "$USERNAME"
printf '%%wheel ALL=(ALL:ALL) ALL\n' >/etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel

systemctl enable NetworkManager paccache.timer ufw systemd-boot-update.service

# Configure UFW safely for first boot (enabling UFW directly fails inside chroot)
sed -i 's/^DEFAULT_INPUT_POLICY=.*/DEFAULT_INPUT_POLICY="DROP"/' /etc/default/ufw
sed -i 's/^DEFAULT_OUTPUT_POLICY=.*/DEFAULT_OUTPUT_POLICY="ACCEPT"/' /etc/default/ufw
sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf

cat >/etc/systemd/zram-generator.conf <<'ZRAM'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
ZRAM

if [[ "$HAS_NVIDIA" == "yes" ]]; then
    mkdir -p /etc/mkinitcpio.conf.d
    cat >/etc/mkinitcpio.conf.d/nvidia.conf <<'NVMOD'
MODULES+=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)
NVMOD
    cat >>/etc/environment <<'NVENV'
LIBVA_DRIVER_NAME=nvidia
__GLX_VENDOR_LIBRARY_NAME=nvidia
NVD_BACKEND=direct
NVENV
fi

ROOT_UUID=$(blkid -s UUID -o value "$PART_ROOT")
if [[ "$USE_LUKS" == "yes" ]]; then
    if grep -Eq '^HOOKS=.*\bsystemd\b' /etc/mkinitcpio.conf; then
        grep -Eq '^HOOKS=.*\bsd-encrypt\b' /etc/mkinitcpio.conf || \
            sed -i 's/\bfilesystems\b/sd-encrypt filesystems/' /etc/mkinitcpio.conf
        BOOT_OPTS="rd.luks.name=${ROOT_UUID}=cryptroot root=/dev/mapper/cryptroot rw"
    else
        grep -Eq '^HOOKS=.*\bencrypt\b' /etc/mkinitcpio.conf || \
            sed -i 's/\bfilesystems\b/encrypt filesystems/' /etc/mkinitcpio.conf
        BOOT_OPTS="cryptdevice=UUID=${ROOT_UUID}:cryptroot root=/dev/mapper/cryptroot rw"
    fi
else
    BOOT_OPTS="root=UUID=${ROOT_UUID} rw"
fi

if [[ "$FS" == "btrfs" ]]; then
    BOOT_OPTS+=" rootflags=subvol=@"
fi
if [[ "$HAS_NVIDIA" == "yes" ]]; then
    BOOT_OPTS+=" nvidia_drm.modeset=1 nvidia_drm.fbdev=1"
fi

mkinitcpio -P
bootctl install

cat >/boot/loader/loader.conf <<'LOADER'
default novaarch.conf
timeout 3
console-mode max
editor no
LOADER

cat >/boot/loader/entries/novaarch.conf <<ENTRY
title   Nova Arch
linux   /vmlinuz-${KERNEL}
initrd  /initramfs-${KERNEL}.img
options ${BOOT_OPTS}
ENTRY

cat >/boot/loader/entries/novaarch-fallback.conf <<ENTRY
title   Nova Arch (fallback)
linux   /vmlinuz-${KERNEL}
initrd  /initramfs-${KERNEL}-fallback.img
options ${BOOT_OPTS}
ENTRY

if [[ "$FS" == "btrfs" ]]; then
    if [[ "$SNAP_LIMIT" == "unlimited" ]]; then
        sed -i 's/^NUMBER_CLEANUP=.*/NUMBER_CLEANUP="no"/' /etc/snapper/configs/root
    else
        sed -i 's/^NUMBER_CLEANUP=.*/NUMBER_CLEANUP="yes"/' /etc/snapper/configs/root
        sed -i "s/^NUMBER_LIMIT=.*/NUMBER_LIMIT=\"$SNAP_LIMIT\"/" /etc/snapper/configs/root
        sed -i "s/^NUMBER_LIMIT_IMPORTANT=.*/NUMBER_LIMIT_IMPORTANT=\"$SNAP_LIMIT\"/" /etc/snapper/configs/root
    fi
    systemctl enable snapper-timeline.timer snapper-cleanup.timer
fi
CHROOT_EOF

    # Set passwords outside the heredoc via stdin pipe (never in argv or files)
    printf '%s:%s\n' "$username" "$user_pass" | arch-chroot /mnt chpasswd
    printf 'root:%s\n' "$user_pass" | arch-chroot /mnt chpasswd
    unset user_pass

    echo "[5/7] Applying dotfiles repo (if provided)..."
    if [[ -n "$dotfiles_repo" ]]; then
        log "Cloning dotfiles from $dotfiles_repo"
        if ! arch-chroot /mnt runuser -u "$username" -- env DOTFILES_REPO="$dotfiles_repo" bash -euo pipefail -c '
            git clone --depth=1 "$DOTFILES_REPO" ~/.dotfiles
            if [[ -x ~/.dotfiles/install.sh ]]; then
                ~/.dotfiles/install.sh
            elif [[ -d ~/.dotfiles/.config ]]; then
                mkdir -p ~/.config
                cp -rn ~/.dotfiles/.config/* ~/.config/
            fi
        '; then
            echo "Warning: dotfiles setup failed; you can retry from ~/.dotfiles after reboot." >&2
            log "Warning: dotfiles setup failed"
        fi
    fi

    echo "[6/7] Configuring login manager and desktop extras..."
    if [[ "$de" == "hyprland" ]]; then
        log "Configuring greetd + tuigreet"
        mkdir -p /mnt/etc/greetd
        cat >/mnt/etc/greetd/config.toml <<'GREETD'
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

        if [[ "$install_flea" == "yes" ]]; then
            echo "Installing Flea file manager..."
            log "Installing Flea file manager"
            if ! arch-chroot /mnt runuser -u "$username" -- bash -euo pipefail -c \
                'curl -fsSL https://raw.githubusercontent.com/thisisgm/flea/main/packaging/install.sh | bash'; then
                echo "Warning: Flea install failed; you can install it after reboot." >&2
                log "Warning: Flea install failed"
            fi
        fi
    fi

    echo "[7/7] Bootstrapping AUR helper (if selected)..."
    if [[ "$install_yay" == "yes" ]]; then
        log "Bootstrapping yay-bin"
        if ! {
            arch-chroot /mnt pacman -S --needed --noconfirm base-devel git
            arch-chroot /mnt runuser -u "$username" -- bash -euo pipefail -c \
                'rm -rf /tmp/yay-bin && git clone --depth=1 https://aur.archlinux.org/yay-bin.git /tmp/yay-bin && cd /tmp/yay-bin && makepkg --noconfirm'
            arch-chroot /mnt bash -euo pipefail -c \
                'pacman -U --noconfirm /tmp/yay-bin/yay-bin-*.pkg.tar.* && rm -rf /tmp/yay-bin'
        }; then
            echo "Warning: yay-bin bootstrap failed; you can install it after reboot." >&2
            log "Warning: yay-bin bootstrap failed"
        fi
    fi

    umount -R /mnt
    if [[ "$use_luks" == "yes" && -e /dev/mapper/cryptroot ]]; then
        cryptsetup close cryptroot
    fi
    CLEANUP_ACTIVE=0
    log "Installation completed successfully"

    if [[ "$de" == "hyprland" ]]; then
        dialog --title "$TITLE" --msgbox "Installation complete!\n\nReboot into Nova Arch. Run 'fprintd-enroll' to register your fingerprint." 9 58
    else
        dialog --title "$TITLE" --msgbox "Installation complete!\n\nReboot into Nova Arch." 8 50
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
