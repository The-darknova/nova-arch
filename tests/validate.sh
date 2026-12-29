#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PASS=0
FAIL=0

ok() {
    printf 'PASS: %s\n' "$1"
    PASS=$((PASS + 1))
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL=$((FAIL + 1))
}

assert_true() {
    local desc="$1"
    shift
    if "$@"; then
        ok "$desc"
    else
        fail "$desc"
    fi
}

assert_false() {
    local desc="$1"
    shift
    if ! "$@"; then
        ok "$desc"
    else
        fail "$desc"
    fi
}

assert_eq() {
    local desc="$1"
    local expected="$2"
    local actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        ok "$desc"
    else
        fail "$desc (expected='$expected', actual='$actual')"
    fi
}

SCRIPTS=(
    profiledef.sh
    airootfs/root/install.sh
    airootfs/etc/novaarch/roles.sh
    airootfs/usr/local/bin/novaarch-role
    airootfs/usr/local/bin/novaarch-snapshot
    airootfs/usr/local/bin/novaarch-security
    airootfs/usr/local/bin/novaarch-update
    airootfs/usr/local/bin/novaarch-hyprland-session
    tests/validate.sh
)

echo "=== 1. Bash syntax checks ==="
for f in "${SCRIPTS[@]}"; do
    assert_true "bash -n $f" bash -n "$f"
done

echo "=== 2. ShellCheck ==="
if command -v shellcheck >/dev/null 2>&1; then
    for f in "${SCRIPTS[@]}"; do
        if [[ "$f" == "profiledef.sh" ]]; then
            assert_true "shellcheck $f" shellcheck -x -P SCRIPTDIR -s bash -e SC2034 "$f"
        else
            assert_true "shellcheck $f" shellcheck -x -P SCRIPTDIR -s bash "$f"
        fi
    done
elif [[ "${REQUIRE_SHELLCHECK:-0}" == "1" ]]; then
    fail "shellcheck is required (REQUIRE_SHELLCHECK=1) but not installed"
else
    echo "SKIP: shellcheck not installed locally"
fi

echo "=== 3. packages.x86_64 checks ==="
mapfile -t pkg_lines < <(grep -Ev '^\s*(#|$)' packages.x86_64)
dupes=$(printf '%s\n' "${pkg_lines[@]}" | sort | uniq -d)
assert_eq "no duplicate packages in packages.x86_64" "" "$dupes"

for req in gptfdisk parted gum arch-install-scripts networkmanager curl cryptsetup btrfs-progs mkinitcpio-archiso syslinux \
    wireless-regdb usbutils dmidecode exfatprogs ntfs-3g 7zip pv \
    tmux openssh testdisk ddrescue nvme-cli smartmontools wireguard-tools nmap; do
    assert_true "packages.x86_64 includes $req" grep -qx "$req" packages.x86_64
done

echo "=== 4. Live ISO overlay checks ==="
assert_true "airootfs/root/install.sh is executable" test -x airootfs/root/install.sh
for tool in novaarch-role novaarch-snapshot novaarch-security novaarch-update; do
    assert_true "airootfs/usr/local/bin/$tool is executable" test -x "airootfs/usr/local/bin/$tool"
    assert_true "profiledef.sh sets 0:0:755 for $tool" grep -qF "[\"/usr/local/bin/${tool}\"]=\"0:0:755\"" profiledef.sh
done
assert_true "autologin.conf exists with --autologin root" grep -q -- '--autologin root' airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf
assert_true ".bash_profile auto-launches /root/install.sh on tty1" grep -q '/root/install.sh' airootfs/root/.bash_profile
assert_eq "NetworkManager symlink target" "/usr/lib/systemd/system/NetworkManager.service" "$(readlink airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service)"
assert_eq "systemd-timesyncd symlink target" "/usr/lib/systemd/system/systemd-timesyncd.service" "$(readlink airootfs/etc/systemd/system/sysinit.target.wants/systemd-timesyncd.service)"
assert_true "profiledef.sh uses bios.syslinux bootmode" grep -qF "bios.syslinux" profiledef.sh
assert_true "profiledef.sh uses uefi.systemd-boot bootmode" grep -qF "uefi.systemd-boot" profiledef.sh
assert_true "syslinux/syslinux.cfg exists" test -f syslinux/syslinux.cfg
assert_true "syslinux/syslinux-linux.cfg uses archisosearchuuid=%ARCHISO_UUID%" grep -q 'archisosearchuuid=%ARCHISO_UUID%' syslinux/syslinux-linux.cfg
assert_true "efiboot entry uses archisosearchuuid=%ARCHISO_UUID%" grep -q 'archisosearchuuid=%ARCHISO_UUID%' efiboot/loader/entries/01-novaarch-x86_64-linux.conf
assert_false "linux.preset does not set ALL_config" grep -qE '^\s*ALL_config=' airootfs/etc/mkinitcpio.d/linux.preset
assert_false "linux.preset does not set archiso_config" grep -qE '^\s*archiso_config=' airootfs/etc/mkinitcpio.d/linux.preset
assert_true "archiso.conf defines archiso hook" grep -qE '^HOOKS=.*\barchiso\b' airootfs/etc/mkinitcpio.conf.d/archiso.conf
assert_true "mirrorlist has active HTTPS server" grep -qE '^Server = https://' airootfs/etc/pacman.d/mirrorlist
assert_true "novaarch icon.txt exists and is non-empty" test -s airootfs/etc/novaarch/icon.txt
assert_true "novaarch logo.txt exists and is non-empty" test -s airootfs/etc/novaarch/logo.txt

echo "=== 5. Static regression checks ==="
assert_false "no obsolete nvidia-dkms" grep -qE '\bnvidia-dkms\b' airootfs/root/install.sh
assert_false "no obsolete libva-mesa-driver" grep -qE '\blibva-mesa-driver\b' airootfs/root/install.sh
assert_false "no ufw --force enable inside chroot" grep -q 'ufw --force enable' airootfs/root/install.sh
assert_false "no makepkg -si inside non-interactive bootstrap" grep -q 'makepkg -si' airootfs/root/install.sh
assert_true "install.sh uses gum TUI" grep -qE '\bgum\b' airootfs/root/install.sh
assert_false "install.sh no longer depends on dialog" grep -qE '\bdialog\b' airootfs/root/install.sh
assert_true "uses nvidia-open-dkms" grep -qE '\bnvidia-open-dkms\b' airootfs/root/install.sh
assert_true "uses sd-encrypt" grep -qE '\bsd-encrypt\b' airootfs/root/install.sh
assert_true "uses rd.luks.name=" grep -q 'rd\.luks\.name=' airootfs/root/install.sh
assert_true "uses rootflags=subvol=@" grep -q 'rootflags=subvol=@' airootfs/root/install.sh
assert_true "uses single-quoted CHROOT_EOF" grep -q "<<'CHROOT_EOF'" airootfs/root/install.sh
assert_true "sets AppArmor LSM boot param" grep -q 'lsm=landlock,lockdown,yama,integrity,apparmor,bpf' airootfs/root/install.sh
assert_true "hardening sysctl uses VPN-safe rp_filter = 2" grep -q 'net.ipv4.conf.all.rp_filter = 2' airootfs/etc/novaarch/roles.sh
assert_true "hardening sysctl uses debugger-safe ptrace_scope = 1" grep -q 'kernel.yama.ptrace_scope = 1' airootfs/etc/novaarch/roles.sh
assert_true "install.sh supports BIOS grub-install" grep -qF 'grub-install --target=i386-pc' airootfs/root/install.sh
assert_true "install.sh creates GPT BIOS boot partition (ef02)" grep -qF -- '-t 1:ef02' airootfs/root/install.sh
assert_true "install.sh installs zen-browser-bin" grep -qF 'zen-browser-bin' airootfs/root/install.sh
assert_true "install.sh sets zen.desktop default" grep -qF 'zen.desktop' airootfs/root/install.sh
assert_true "install.sh sets BROWSER=" grep -qF 'BROWSER=' airootfs/root/install.sh
assert_true "install.sh includes gnome-keyring" grep -qE '\bgnome-keyring\b' airootfs/root/install.sh
assert_true "install.sh includes kernel-modules-hook" grep -qE '\bkernel-modules-hook\b' airootfs/root/install.sh
assert_true "install.sh includes tlp" grep -qE '\btlp\b' airootfs/root/install.sh
assert_true "install.sh includes noto-fonts-emoji" grep -qE '\bnoto-fonts-emoji\b' airootfs/root/install.sh
assert_true "install.sh includes hyprsunset" grep -qE '\bhyprsunset\b' airootfs/root/install.sh
assert_true "install.sh strips pinned subvolid= from fstab" grep -qF 'subvolid=[0-9]+,' airootfs/root/install.sh
assert_true "install.sh symlinks resolv.conf to systemd-resolved stub" grep -qF '../run/systemd/resolve/stub-resolv.conf' airootfs/root/install.sh
assert_true "install.sh has bootctl --no-variables fallback" grep -qF 'bootctl --no-variables install' airootfs/root/install.sh
assert_false "install.sh does not overwrite PAM header with 1i" grep -qF '1i auth sufficient pam_fprintd.so' airootfs/root/install.sh
assert_true "install.sh excludes debug AUR packages" grep -qF '*-debug-*' airootfs/root/install.sh
# shellcheck disable=SC2016
assert_false "novaarch-security avoids set -e short-circuit in sbctl loop" grep -qF '[[ -f "$efi" ]] && sbctl' airootfs/usr/local/bin/novaarch-security

echo "=== 6. Unit tests for roles.sh ==="
# shellcheck source=../airootfs/etc/novaarch/roles.sh
source airootfs/etc/novaarch/roles.sh

for r in "${NOVAARCH_ROLES[@]}"; do
    assert_true "role $r has description" test -n "$(role_description "$r")"
    state=$(role_default_state "$r")
    assert_true "role $r default state valid ($state)" test "$state" = "on" -o "$state" = "off"
    r_dupes=$(role_packages "$r" "" | sort | uniq -d)
    assert_eq "role $r has no duplicate packages" "" "$r_dupes"
done

ai_nvidia=$(role_packages ai-ml nvidia)
assert_true "ai-ml nvidia includes cuda" grep -qx cuda <<<"$ai_nvidia"
assert_true "ai-ml nvidia includes cudnn" grep -qx cudnn <<<"$ai_nvidia"
assert_true "ai-ml nvidia includes nvidia-container-toolkit" grep -qx nvidia-container-toolkit <<<"$ai_nvidia"
assert_true "ai-ml nvidia includes ollama-cuda" grep -qx ollama-cuda <<<"$ai_nvidia"
assert_false "ai-ml nvidia excludes rocm-hip-sdk" grep -qx rocm-hip-sdk <<<"$ai_nvidia"

ai_amd=$(role_packages ai-ml amd)
assert_true "ai-ml amd includes rocm-hip-sdk" grep -qx rocm-hip-sdk <<<"$ai_amd"
assert_true "ai-ml amd includes rocm-opencl-sdk" grep -qx rocm-opencl-sdk <<<"$ai_amd"
assert_true "ai-ml amd includes ollama-rocm" grep -qx ollama-rocm <<<"$ai_amd"
assert_false "ai-ml amd excludes cuda" grep -qx cuda <<<"$ai_amd"

ai_cpu=$(role_packages ai-ml "")
assert_true "ai-ml cpu includes ollama" grep -qx ollama <<<"$ai_cpu"
assert_false "ai-ml cpu excludes cuda" grep -qx cuda <<<"$ai_cpu"
assert_false "ai-ml cpu excludes rocm-hip-sdk" grep -qx rocm-hip-sdk <<<"$ai_cpu"

assert_true "validate_roles accepts space list" validate_roles "base-tech devops ai-ml"
assert_true "validate_roles accepts comma list" validate_roles "sysadmin,secops"
assert_true "validate_roles accepts empty" validate_roles ""
assert_false "validate_roles rejects unknown role" validate_roles "unknown-role"
assert_false "validate_roles rejects injection" validate_roles "devops;id"

assert_eq "detect_gpu_vendors generic VM" "" "$(detect_gpu_vendors 'VGA compatible controller: Red Hat Virtio GPU')"
assert_eq "detect_gpu_vendors AMD" "amd" "$(detect_gpu_vendors 'VGA compatible controller: AMD Radeon RX')"
assert_eq "detect_gpu_vendors Intel+NVIDIA" "nvidia intel" "$(detect_gpu_vendors $'Intel UHD\nNVIDIA RTX')"

assert_true "base-tech includes atuin" grep -qx atuin < <(role_packages base-tech "")
assert_true "sysadmin includes remmina" grep -qx remmina < <(role_packages sysadmin "")
assert_true "devops includes lazydocker" grep -qx lazydocker < <(role_packages devops "")
assert_true "devops includes incus" grep -qx incus < <(role_packages devops "")
assert_true "virt-lab includes virtiofsd" grep -qx virtiofsd < <(role_packages virt-lab "")
assert_true "swe includes tree-sitter-cli" grep -qx tree-sitter-cli < <(role_packages swe "")

echo "=== 7. Unit tests for install.sh helpers ==="
# shellcheck source=../airootfs/root/install.sh
source airootfs/root/install.sh

assert_true "hostname novaarch valid" validate_hostname "novaarch"
assert_true "hostname my-box-1 valid" validate_hostname "my-box-1"
assert_true "hostname single char a valid" validate_hostname "a"
assert_false "hostname -bad invalid" validate_hostname "-bad"
assert_false "hostname bad- invalid" validate_hostname "bad-"
assert_false "hostname with space invalid" validate_hostname "bad host"
assert_false "hostname injection invalid" validate_hostname 'a;rm -rf /'
assert_false "hostname empty invalid" validate_hostname ""

assert_true "username danny valid" validate_username "danny"
assert_true "username _user1 valid" validate_username "_user1"
assert_true "username dev-box valid" validate_username "dev-box"
assert_false "username root rejected" validate_username "root"
assert_false "username greeter rejected" validate_username "greeter"
assert_false "username uppercase rejected" validate_username "BadUser"
assert_false "username leading digit rejected" validate_username "1user"
assert_false "username injection rejected" validate_username 'a;id'
assert_false "username empty rejected" validate_username ""

assert_true "keymap us valid" validate_keymap "us"
assert_true "keymap fr valid" validate_keymap "fr"
assert_true "keymap de-latin1 valid" validate_keymap "de-latin1"
assert_false "keymap traversal rejected" validate_keymap "../etc/passwd"
assert_false "keymap injection rejected" validate_keymap 'us;id'
assert_false "keymap empty rejected" validate_keymap ""

assert_true "dotfiles empty allowed" validate_dotfiles_url ""
assert_true "dotfiles https allowed" validate_dotfiles_url "https://github.com/u/r.git"
assert_true "dotfiles git@ allowed" validate_dotfiles_url "git@github.com:u/r.git"
assert_false "dotfiles single quote rejected" validate_dotfiles_url "https://evil.com/a'b"
assert_false "dotfiles javascript rejected" validate_dotfiles_url "javascript:alert(1)"
assert_false "dotfiles space rejected" validate_dotfiles_url "foo bar"

assert_true "ssh_pubkey empty allowed" validate_ssh_pubkey ""
assert_true "ssh_pubkey ed25519 allowed" validate_ssh_pubkey "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITest user@host"
assert_true "ssh_pubkey github:octocat allowed" validate_ssh_pubkey "github:octocat"
assert_false "ssh_pubkey bad github user rejected" validate_ssh_pubkey "github:bad/user"
# shellcheck disable=SC2016
assert_false "ssh_pubkey command sub rejected" validate_ssh_pubkey '$(id)'

assert_eq "detect_boot_mode existing dir -> uefi" "uefi" "$(detect_boot_mode /tmp)"
assert_eq "detect_boot_mode missing dir -> bios" "bios" "$(detect_boot_mode /nonexistent-efi-dir-$$)"
assert_eq "partition_paths /dev/sda" $'/dev/sda1\n/dev/sda2' "$(partition_paths /dev/sda)"
assert_eq "partition_paths /dev/nvme0n1" $'/dev/nvme0n1p1\n/dev/nvme0n1p2' "$(partition_paths /dev/nvme0n1)"
assert_eq "partition_paths /dev/mmcblk0" $'/dev/mmcblk0p1\n/dev/mmcblk0p2' "$(partition_paths /dev/mmcblk0)"
assert_eq "partition_paths /dev/loop0" $'/dev/loop0p1\n/dev/loop0p2' "$(partition_paths /dev/loop0)"
assert_eq "partition_paths /dev/sda bios" $'/dev/sda1\n/dev/sda2\n/dev/sda3' "$(partition_paths /dev/sda bios)"
assert_eq "partition_paths /dev/nvme0n1 bios" $'/dev/nvme0n1p1\n/dev/nvme0n1p2\n/dev/nvme0n1p3' "$(partition_paths /dev/nvme0n1 bios)"

assert_eq "gpu AMD" $'mesa vulkan-radeon\nno' "$(detect_gpu_packages linux 'VGA compatible controller: AMD Radeon RX')"
assert_eq "gpu Intel" $'mesa vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Intel Iris Xe')"
assert_eq "gpu NVIDIA" $'linux-zen-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux-zen '3D controller: NVIDIA GeForce RTX')"
assert_eq "gpu Intel+NVIDIA" $'mesa vulkan-intel intel-media-driver linux-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux $'Intel UHD\nNVIDIA RTX')"
assert_eq "gpu AMD+Intel dedupes mesa" $'mesa vulkan-radeon vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux $'AMD Radeon\nIntel UHD')"
assert_eq "gpu generic VM" $'\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Red Hat Virtio GPU')"

# load_config_file tests
CFG_DISK="" CFG_HOSTNAME="" CFG_ROLES=""
assert_true "load_config_file parses example" load_config_file "examples/workstation.env.example"
assert_eq "example DISK parsed" "/dev/nvme0n1" "$CFG_DISK"
assert_eq "example HOSTNAME parsed" "nova-workstation" "$CFG_HOSTNAME"
assert_true "example ROLES valid" validate_roles "$CFG_ROLES"

tmp_bad_cfg=$(mktemp)
printf 'UNKNOWN_KEY=foo\n' >"$tmp_bad_cfg"
assert_false "load_config_file rejects unknown key" load_config_file "$tmp_bad_cfg"
rm -f "$tmp_bad_cfg"

tmp_inj_cfg=$(mktemp)
sentinel="/tmp/novaarch-inj-test-$$"
# shellcheck disable=SC2016
printf 'HOSTNAME=$(touch %s)\n' "$sentinel" >"$tmp_inj_cfg"
load_config_file "$tmp_inj_cfg" || true
assert_false "load_config_file does not execute command substitution" test -e "$sentinel"
rm -f "$tmp_inj_cfg" "$sentinel"

echo "=== 7b. Unit tests for novaarch-update manifest helpers ==="
# shellcheck source=../airootfs/usr/local/bin/novaarch-update
source airootfs/usr/local/bin/novaarch-update

upd_tmp=$(mktemp -d)
upd_manifest="$upd_tmp/manifest.sha256"
upd_src="$upd_tmp/src.sh"
upd_dst="$upd_tmp/dst.sh"

printf 'v1\n' >"$upd_src"
sync_managed_file "$upd_src" "$upd_dst" 0755 "$upd_manifest" 0 >/dev/null
assert_eq "initial sync installs file" "v1" "$(cat "$upd_dst")"
assert_true "initial sync records hash" test -n "$(manifest_get_hash "$upd_manifest" "$upd_dst")"

printf 'v2\n' >"$upd_src"
sync_managed_file "$upd_src" "$upd_dst" 0755 "$upd_manifest" 0 >/dev/null
assert_eq "unmodified file auto-updates" "v2" "$(cat "$upd_dst")"
assert_false "no .novaarch-new on clean update" test -e "${upd_dst}.novaarch-new"

printf 'user-edit\n' >"$upd_dst"
sync_managed_file "$upd_src" "$upd_dst" 0755 "$upd_manifest" 0 >/dev/null
assert_eq "user edit preserved when upstream unchanged" "user-edit" "$(cat "$upd_dst")"
assert_false "no .novaarch-new when upstream unchanged" test -e "${upd_dst}.novaarch-new"

printf 'v3\n' >"$upd_src"
sync_managed_file "$upd_src" "$upd_dst" 0755 "$upd_manifest" 0 >/dev/null
assert_eq "user edit preserved when upstream changes" "user-edit" "$(cat "$upd_dst")"
assert_eq "upstream saved as .novaarch-new" "v3" "$(cat "${upd_dst}.novaarch-new")"

sync_managed_file "$upd_src" "$upd_dst" 0755 "$upd_manifest" 1 >/dev/null
assert_eq "force overwrites user edit" "v3" "$(cat "$upd_dst")"
assert_false "force removes .novaarch-new" test -e "${upd_dst}.novaarch-new"
rm -rf "$upd_tmp"

echo "=== 8. Dotfiles integration checks ==="
assert_true "novaarch-hyprland-session is executable" test -x airootfs/usr/local/bin/novaarch-hyprland-session
assert_true "profiledef.sh sets 0:0:755 for novaarch-hyprland-session" grep -qF '["/usr/local/bin/novaarch-hyprland-session"]="0:0:755"' profiledef.sh
assert_true "greetd launches novaarch-hyprland-session" grep -q '/usr/local/bin/novaarch-hyprland-session' airootfs/root/install.sh

# shellcheck disable=SC2016
runuser_total=$(grep -c 'runuser -u "\$username"' airootfs/root/install.sh || true)
# shellcheck disable=SC2016
runuser_home=$(grep -c 'HOME="/home/\${username}"' airootfs/root/install.sh || true)
assert_eq "every runuser call explicitly sets HOME" "$runuser_total" "$runuser_home"

assert_true "install.sh writes /etc/zsh/zshenv with .local/bin" grep -q 'cat >/etc/zsh/zshenv' airootfs/root/install.sh

for pkg in ghostty ttf-bitstream-vera-mono-nerd cliphist hyprpicker brightnessctl playerctl libnotify zenity jq btop starship pavucontrol bluez bluez-utils blueman xdg-utils; do
    assert_true "install.sh hyprland preset includes $pkg" grep -qE "\b${pkg}\b" airootfs/root/install.sh
done

if [[ -f "../my-arch-dotfiles/install.sh" ]]; then
    assert_true "bash -n ../my-arch-dotfiles/install.sh" bash -n ../my-arch-dotfiles/install.sh
    for s in ../my-arch-dotfiles/bin/*; do
        [[ -f "$s" ]] || continue
        assert_true "bash -n $s" bash -n "$s"
    done

    dot_tmp=$(mktemp -d)
    mkdir -p "$dot_tmp/.config/ghostty"
    assert_true "my-arch-dotfiles/install.sh runs cleanly in simulated chroot" env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
        HOME="$dot_tmp" XDG_CONFIG_HOME="$dot_tmp/.config" XDG_STATE_HOME="$dot_tmp/.local/state" \
        ../my-arch-dotfiles/install.sh >/dev/null
    assert_true "dotfiles installed hypr/hyprland.lua" test -f "$dot_tmp/.config/hypr/hyprland.lua"
    assert_true "dotfiles installed hypr/local.lua" test -f "$dot_tmp/.config/hypr/local.lua"
    assert_true "dotfiles installed ghostty/config" test -f "$dot_tmp/.config/ghostty/config"
    assert_true "dotfiles installed ghostty/local.conf" test -f "$dot_tmp/.config/ghostty/local.conf"
    assert_true "waybar/theme.css resolves to state dir" test -f "$dot_tmp/.config/waybar/theme.css"
    assert_true "wofi/theme.css resolves to state dir" test -f "$dot_tmp/.config/wofi/theme.css"
    for sf in theme-name hypr-theme.lua waybar-theme.css wofi-theme.css ghostty-theme.conf kitty-theme.conf mako.conf hyprlock-colors.conf; do
        assert_true "dotfiles generated state/$sf" test -f "$dot_tmp/.local/state/novaarch/current/$sf"
    done
    bin_count=$(find "$dot_tmp/.local/bin" -maxdepth 1 -type f -executable | wc -l)
    assert_eq "dotfiles installed all 11 executable helper scripts as copies" "11" "$bin_count"
    printf '# user custom\n' >>"$dot_tmp/.config/ghostty/config"
    printf '# user local\n' >>"$dot_tmp/.config/hypr/local.lua"
    assert_true "my-arch-dotfiles/install.sh is idempotent on second run" env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
        HOME="$dot_tmp" XDG_CONFIG_HOME="$dot_tmp/.config" XDG_STATE_HOME="$dot_tmp/.local/state" \
        ../my-arch-dotfiles/install.sh >/dev/null
    assert_true "user edit in ghostty/config preserved" grep -q '# user custom' "$dot_tmp/.config/ghostty/config"
    assert_true "user edit in hypr/local.lua preserved" grep -q '# user local' "$dot_tmp/.config/hypr/local.lua"
    rm -rf "$dot_tmp"
else
    echo "SKIP: ../my-arch-dotfiles not present alongside repo"
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
