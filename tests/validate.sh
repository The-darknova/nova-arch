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
    airootfs/usr/local/bin/novaarch-shell
    airootfs/usr/local/bin/novaarch-plugin
    airootfs/usr/local/bin/novaarch-bar
    airootfs/usr/local/bin/novaarch-osd
    airootfs/usr/local/bin/novaarch-wallpaper
    airootfs/usr/local/bin/novaarch-trigger
    airootfs/usr/local/bin/novaarch-omarchy-shim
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
for tool in novaarch-role novaarch-snapshot novaarch-security novaarch-update novaarch-shell novaarch-plugin novaarch-bar novaarch-osd novaarch-wallpaper novaarch-trigger novaarch-omarchy-shim; do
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
assert_eq "mirrorlist prioritizes Fastly CDN" "Server = https://fastly.mirror.pkgbuild.com/\$repo/os/\$arch" "$(grep -E '^Server = ' airootfs/etc/pacman.d/mirrorlist | head -n 1)"
assert_true "etc-pacman.d-gnupg.mount mounts tmpfs at /etc/pacman.d/gnupg" grep -qF 'Where=/etc/pacman.d/gnupg' airootfs/etc/systemd/system/etc-pacman.d-gnupg.mount
assert_true "etc-pacman.d-gnupg.mount uses tmpfs" grep -qF 'Type=tmpfs' airootfs/etc/systemd/system/etc-pacman.d-gnupg.mount
assert_true "pacman-init.service runs pacman-key --init" grep -qF '/usr/bin/pacman-key --init' airootfs/etc/systemd/system/pacman-init.service
assert_true "pacman-init.service populates archlinux keyring" grep -qF '/usr/bin/pacman-key --populate archlinux' airootfs/etc/systemd/system/pacman-init.service
assert_eq "pacman-init.service symlink target" "/etc/systemd/system/pacman-init.service" "$(readlink airootfs/etc/systemd/system/multi-user.target.wants/pacman-init.service)"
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
assert_false "install.sh does not unconditionally install linux-firmware metapackage" grep -qE 'base "\$kernel" linux-firmware\b' airootfs/root/install.sh
assert_true "install.sh uses cryptsetup open --type luks2 --key-file=-" grep -qF 'cryptsetup open --type luks2 --key-file=-' airootfs/root/install.sh
# shellcheck disable=SC2016
assert_false "install.sh does not pass trailing - to cryptsetup open" grep -qF 'cryptsetup open "$part_root" cryptroot -' airootfs/root/install.sh
assert_true "install.sh calls ensure_pacman_keyring" grep -qE '^\s*ensure_pacman_keyring$' airootfs/root/install.sh
assert_true "install.sh waits for /dev/mapper/cryptroot" grep -qF 'wait_for_block_device /dev/mapper/cryptroot' airootfs/root/install.sh
assert_true "install.sh scopes mkinitcpio sed to /^HOOKS=/" grep -qF "sed -i '/^HOOKS=/s/" airootfs/root/install.sh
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
assert_eq "partition_paths /dev/nbd0" $'/dev/nbd0p1\n/dev/nbd0p2' "$(partition_paths /dev/nbd0)"
assert_eq "partition_paths /dev/sda bios" $'/dev/sda1\n/dev/sda2\n/dev/sda3' "$(partition_paths /dev/sda bios)"
assert_eq "partition_paths /dev/nvme0n1 bios" $'/dev/nvme0n1p1\n/dev/nvme0n1p2\n/dev/nvme0n1p3' "$(partition_paths /dev/nvme0n1 bios)"

assert_eq "gpu AMD" $'mesa vulkan-radeon\nno' "$(detect_gpu_packages linux 'VGA compatible controller: AMD Radeon RX')"
assert_eq "gpu Intel" $'mesa vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Intel Iris Xe')"
assert_eq "gpu NVIDIA" $'linux-zen-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux-zen '3D controller: NVIDIA GeForce RTX')"
assert_eq "gpu Intel+NVIDIA" $'mesa vulkan-intel intel-media-driver linux-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux $'Intel UHD\nNVIDIA RTX')"
assert_eq "gpu AMD+Intel dedupes mesa" $'mesa vulkan-radeon vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux $'AMD Radeon\nIntel UHD')"
assert_eq "gpu generic VM" $'\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Red Hat Virtio GPU')"

# Hardware-aware microcode, firmware, and SOF tests
vm_pci=$'00:00.0 Host bridge: Intel Corporation 82G33/G31/P35/P31 Express DRAM Controller\n00:01.0 VGA compatible controller: Red Hat, Inc. Virtio 1.0 GPU\n00:02.0 Ethernet controller: Intel Corporation 82540EM Gigabit Ethernet Controller (e1000)\n00:1f.0 ISA bridge: Intel Corporation 82801IB (ICH9) LPC Interface Controller'
assert_eq "ucode in VM is empty" "" "$(detect_ucode_package 'vendor_id : GenuineIntel' 'kvm')"
assert_eq "ucode bare-metal Intel" "intel-ucode" "$(detect_ucode_package 'vendor_id : GenuineIntel' 'none')"
assert_eq "ucode bare-metal AMD" "amd-ucode" "$(detect_ucode_package 'vendor_id : AuthenticAMD' 'none')"
assert_eq "firmware in QEMU/KVM VM is empty" "" "$(detect_firmware_packages "$vm_pci" "" "vendor_id : AuthenticAMD" "virtio_gpu" "kvm")"
assert_false "needs_sof_firmware false in VM" needs_sof_firmware "$vm_pci" "snd_hda_intel" "kvm"

amd_desktop_fw=$(detect_firmware_packages $'03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi 31\n05:00.0 Ethernet controller: Realtek Semiconductor Co., Ltd. RTL8125' "" "vendor_id : AuthenticAMD" "amdgpu r8169" "none")
assert_eq "firmware AMD desktop" "linux-firmware-amd linux-firmware-amdgpu linux-firmware-realtek" "$amd_desktop_fw"

amd_mtk_fw=$(detect_firmware_packages $'03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1\n04:00.0 Network controller: MEDIATEK Corp. MT7922' "" "vendor_id : AuthenticAMD" "amdgpu mt7921e" "none")
assert_eq "firmware AMD + MediaTek laptop" "linux-firmware-amd linux-firmware-amdgpu linux-firmware-mediatek" "$amd_mtk_fw"

amd_intel_wifi_fw=$(detect_firmware_packages $'03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi 21\n04:00.0 Network controller: Intel Corporation Wi-Fi 6 AX210' "" "vendor_id : AuthenticAMD" "amdgpu iwlwifi" "none")
assert_eq "firmware AMD + Intel Wi-Fi" "linux-firmware-amd linux-firmware-amdgpu linux-firmware-intel" "$amd_intel_wifi_fw"

intel_laptop_pci=$'00:02.0 VGA compatible controller: Intel Corporation Iris Plus Graphics\n00:14.3 Network controller: Intel Corporation Wi-Fi 6 AX201\n00:1f.3 Multimedia audio controller: Intel Corporation Smart Sound Technology'
assert_eq "firmware Intel laptop" "linux-firmware-intel" "$(detect_firmware_packages "$intel_laptop_pci" "" "vendor_id : GenuineIntel" "i915" "none")"
assert_true "needs_sof_firmware true on Intel SST laptop" needs_sof_firmware "$intel_laptop_pci" "snd_sof_pci_intel_tgl" "none"

hybrid_fw=$(detect_firmware_packages $'00:02.0 VGA compatible controller: Intel Corporation UHD Graphics\n01:00.0 3D controller: NVIDIA Corporation AD107M' "" "vendor_id : GenuineIntel" "i915" "none")
assert_eq "firmware Intel + NVIDIA hybrid" "linux-firmware-intel linux-firmware-nvidia" "$hybrid_fw"

assert_true "firmware legacy radeon module" grep -qw linux-firmware-radeon <<<"$(detect_firmware_packages "" "" "" "radeon" "none")"
assert_true "firmware atheros" grep -qw linux-firmware-atheros <<<"$(detect_firmware_packages "Network controller: Qualcomm Atheros QCA6174" "" "" "" "none")"
assert_true "firmware broadcom" grep -qw linux-firmware-broadcom <<<"$(detect_firmware_packages "Network controller: Broadcom Inc. BCM4360" "" "" "" "none")"
assert_true "firmware cirrus" grep -qw linux-firmware-cirrus <<<"$(detect_firmware_packages "Audio device: Cirrus Logic CS35L41" "" "" "" "none")"
assert_true "firmware ti" grep -qw linux-firmware-ti <<<"$(detect_firmware_packages "Audio device: Texas Instruments TAS2781" "" "" "" "none")"
assert_true "firmware marvell" grep -qw linux-firmware-marvell <<<"$(detect_firmware_packages "Network controller: Marvell Technology Group" "" "" "" "none")"
assert_true "firmware other" grep -qw linux-firmware-other <<<"$(detect_firmware_packages "Ethernet controller: Chelsio Communications" "" "" "" "none")"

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
assert_true "novaarch-hyprland-session exports OMARCHY_PATH" grep -q 'export OMARCHY_PATH=' airootfs/usr/local/bin/novaarch-hyprland-session
assert_true "bundled dotfiles install.sh is executable" test -x airootfs/usr/share/novaarch/dotfiles/install.sh
assert_true "profiledef.sh sets 0:0:755 for bundled dotfiles install.sh" grep -qF '["/usr/share/novaarch/dotfiles/install.sh"]="0:0:755"' profiledef.sh
assert_true "install.sh copies bundled dotfiles to /mnt" grep -qF 'cp -a /usr/share/novaarch/dotfiles /mnt/usr/share/novaarch/dotfiles' airootfs/root/install.sh
assert_true "install.sh copies bundled themes to /mnt" grep -qF 'cp -a /usr/share/novaarch/themes /mnt/usr/share/novaarch/themes' airootfs/root/install.sh
assert_true "install.sh copies bundled wallpapers to /mnt" grep -qF 'cp -a /usr/share/novaarch/wallpapers /mnt/usr/share/novaarch/wallpapers' airootfs/root/install.sh
assert_true "novaarch-update syncs bundled dotfiles" grep -qF '/usr/share/novaarch/dotfiles/' airootfs/usr/local/bin/novaarch-update
assert_true "greetd launches novaarch-hyprland-session" grep -q '/usr/local/bin/novaarch-hyprland-session' airootfs/root/install.sh

echo "=== 8b. Omarchy widget compatibility checks ==="
COMPAT_DIR="airootfs/usr/share/novaarch/omarchy-compat"
assert_true "omarchy-compat shell.qml exists" test -f "$COMPAT_DIR/shell/shell.qml"
assert_false "omarchy-compat shell.qml strips OmarchyLoadPatch" grep -q 'OmarchyLoadPatch' "$COMPAT_DIR/shell/shell.qml"
for cf in \
    shell/Commons/Color.qml \
    shell/Commons/Style.qml \
    shell/Ui/BarWidget.qml \
    shell/Ui/PopupCard.qml \
    shell/Ui/KeyboardPanel.qml \
    shell/services/PluginRegistry.qml \
    shell/plugins/bar/Bar.qml \
    shell/plugins/notifications/Service.qml \
    shell/plugins/menu/Menu.qml \
    shell/plugins/clipboard/Clipboard.qml \
    shell/plugins/emojis/Emojis.qml \
    shell/plugins/image-picker/ImagePicker.qml \
    shell/plugins/background/Background.qml \
    shell/plugins/dashboard/manifest.json \
    shell/plugins/dashboard/BarWidget.qml \
    shell/plugins/dashboard/Dashboard.qml \
    shell/plugins/lock/Service.qml \
    shell/plugins/polkit/PolkitAgent.qml \
    shell/plugins/dock/Dock.qml \
    shell/plugins/plugin-manager/manifest.json \
    shell/plugins/plugin-manager/PluginManager.qml \
    shell/plugins/reminders/ReminderFlow.qml \
    default/pam/omarchy-lock-password \
    default/pam/omarchy-lock-fingerprint \
    default/i18n/en/shell.json \
    default/i18n/en/menu.json \
    default/omarchy/omarchy-menu.jsonc \
    config/omarchy/shell.json \
    default/theme/colors.toml \
    default/theme/shell.toml \
    LICENSE.MIT; do
    assert_true "omarchy-compat includes $cf" test -f "$COMPAT_DIR/$cf"
done

assert_true "omarchy-menu.jsonc parses as valid JSONC" bash -c "sed '/^[[:space:]]*\/\//d' '$COMPAT_DIR/default/omarchy/omarchy-menu.jsonc' | jq -e . >/dev/null"

for pkg in quickshell qt6-svg qt6-multimedia qt6-5compat socat inotify-tools cava python libpulse wtype matugen awww tesseract tesseract-data-eng zbar qrencode speedtest-cli; do
    assert_true "install.sh hyprland preset includes $pkg" grep -qE "\b${pkg}\b" airootfs/root/install.sh
done

plugin_tmp=$(mktemp -d)
export OMARCHY_PATH="$ROOT_DIR/$COMPAT_DIR"
cat_out=$(HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" ./airootfs/usr/local/bin/novaarch-plugin catalog)
assert_true "novaarch-plugin catalog discovers omarchy.clock" jq -e 'any(.[]; .id == "omarchy.clock")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.bar" jq -e 'any(.[]; .id == "omarchy.bar")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.notifications" jq -e 'any(.[]; .id == "omarchy.notifications")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.menu" jq -e 'any(.[]; .id == "omarchy.menu")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.clipboard" jq -e 'any(.[]; .id == "omarchy.clipboard")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.emojis" jq -e 'any(.[]; .id == "omarchy.emojis")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.osd" jq -e 'any(.[]; .id == "omarchy.osd")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.image-picker" jq -e 'any(.[]; .id == "omarchy.image-picker")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.background" jq -e 'any(.[]; .id == "omarchy.background")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers novaarch.dashboard" jq -e 'any(.[]; .id == "novaarch.dashboard")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin validate accepts novaarch.dashboard" ./airootfs/usr/local/bin/novaarch-plugin validate "$COMPAT_DIR/shell/plugins/dashboard"
assert_true "novaarch-plugin catalog discovers omarchy.lock" jq -e 'any(.[]; .id == "omarchy.lock")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.polkit" jq -e 'any(.[]; .id == "omarchy.polkit")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.dock" jq -e 'any(.[]; .id == "omarchy.dock")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers novaarch.plugins" jq -e 'any(.[]; .id == "novaarch.plugins")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin catalog discovers omarchy.reminders" jq -e 'any(.[]; .id == "omarchy.reminders")' >/dev/null <<<"$cat_out"
assert_true "novaarch-plugin validate accepts novaarch.plugins" ./airootfs/usr/local/bin/novaarch-plugin validate "$COMPAT_DIR/shell/plugins/plugin-manager"
assert_true "install.sh installs omarchy-lock-password PAM" grep -qF 'omarchy-lock-password' airootfs/root/install.sh
assert_true "install.sh installs omarchy-lock-fingerprint PAM" grep -qF 'omarchy-lock-fingerprint' airootfs/root/install.sh

mkdir -p "$plugin_tmp/src/test.widget"
cat >"$plugin_tmp/src/test.widget/manifest.json" <<'MANIFEST'
{
  "schemaVersion": 1,
  "id": "test.widget",
  "name": "Test Widget",
  "version": "1.0.0",
  "kinds": ["bar-widget"],
  "entryPoints": { "barWidget": "BarWidget.qml" },
  "barWidget": { "defaultSection": "right" }
}
MANIFEST
printf 'import QtQuick\nItem {}\n' >"$plugin_tmp/src/test.widget/BarWidget.qml"

assert_true "novaarch-plugin validate accepts valid widget" ./airootfs/usr/local/bin/novaarch-plugin validate "$plugin_tmp/src/test.widget"
assert_true "novaarch-plugin add installs and enables widget" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-plugin add "$plugin_tmp/src/test.widget" --enable --section right --yes >/dev/null
list_out=$(HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" ./airootfs/usr/local/bin/novaarch-plugin list --json)
assert_true "novaarch-plugin list shows test.widget enabled" jq -e 'any(.[]; .id == "test.widget" and .enabled == true)' >/dev/null <<<"$list_out"

assert_true "novaarch-bar move moves widget to left" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-bar move test.widget --section left >/dev/null
assert_true "novaarch-bar set sets widget option" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-bar set test.widget label hello >/dev/null
assert_eq "novaarch-bar get reads widget option" "hello" "$(HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" ./airootfs/usr/local/bin/novaarch-bar get test.widget label)"
assert_true "novaarch-bar position sets bottom" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-bar position bottom >/dev/null
assert_eq "novaarch-bar position reads bottom" "bottom" "$(HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" ./airootfs/usr/local/bin/novaarch-bar position)"
assert_true "novaarch-bar background sets glassy" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-bar background glassy >/dev/null
assert_eq "novaarch-bar background reads glassy" "glassy" "$(HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" ./airootfs/usr/local/bin/novaarch-bar background)"

assert_true "novaarch-plugin disable disables widget" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-plugin disable test.widget >/dev/null
assert_true "novaarch-plugin remove removes widget" env HOME="$plugin_tmp" XDG_CONFIG_HOME="$plugin_tmp/.config" \
    ./airootfs/usr/local/bin/novaarch-plugin remove test.widget --yes >/dev/null

mkdir -p "$plugin_tmp/src/bad.id"
printf '{"schemaVersion":1,"id":"omarchy.fake","name":"Bad","version":"1.0","kinds":["bar-widget"],"entryPoints":{"barWidget":"W.qml"}}\n' >"$plugin_tmp/src/bad.id/manifest.json"
printf 'Item {}\n' >"$plugin_tmp/src/bad.id/W.qml"
assert_false "novaarch-plugin validate rejects reserved omarchy.* id" ./airootfs/usr/local/bin/novaarch-plugin validate "$plugin_tmp/src/bad.id"

mkdir -p "$plugin_tmp/bin"
./airootfs/usr/local/bin/novaarch-omarchy-shim --install-links "$plugin_tmp/bin"
assert_true "shim installs omarchy-shell symlink" test -L "$plugin_tmp/bin/omarchy-shell"
assert_true "shim installs omarchy-bar symlink" test -L "$plugin_tmp/bin/omarchy-bar"
assert_true "shim installs omarchy-plugin-add symlink" test -L "$plugin_tmp/bin/omarchy-plugin-add"
assert_true "shim installs omarchy-notification-send symlink" test -L "$plugin_tmp/bin/omarchy-notification-send"
assert_true "shim installs omarchy-menu symlink" test -L "$plugin_tmp/bin/omarchy-menu"
assert_true "shim installs omarchy-clipboard-open symlink" test -L "$plugin_tmp/bin/omarchy-clipboard-open"
assert_true "shim installs omarchy-menu-emoji-insert symlink" test -L "$plugin_tmp/bin/omarchy-menu-emoji-insert"
assert_true "shim installs omarchy-osd symlink" test -L "$plugin_tmp/bin/omarchy-osd"
assert_true "shim installs omarchy-theme-bg-set symlink" test -L "$plugin_tmp/bin/omarchy-theme-bg-set"
assert_true "shim installs omarchy-system-sleep-lock symlink" test -L "$plugin_tmp/bin/omarchy-system-sleep-lock"
assert_true "shim installs omarchy-toggle-idle symlink" test -L "$plugin_tmp/bin/omarchy-toggle-idle"
assert_true "shim installs omarchy-capture-text symlink" test -L "$plugin_tmp/bin/omarchy-capture-text"
assert_true "shim installs omarchy-capture-qr symlink" test -L "$plugin_tmp/bin/omarchy-capture-qr"
assert_true "shim installs omarchy-reminder symlink" test -L "$plugin_tmp/bin/omarchy-reminder"
assert_true "shim installs omarchy-menu-share symlink" test -L "$plugin_tmp/bin/omarchy-menu-share"

mkdir -p "$plugin_tmp/run"
assert_true "novaarch-trigger toggle idle stay-awake" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle idle stay-awake >/dev/null
idle_on=$(HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" ./airootfs/usr/local/bin/novaarch-trigger toggle idle --status)
assert_true "novaarch-trigger toggle idle status enabled" jq -e '.enabled == true' >/dev/null <<<"$idle_on"
assert_true "novaarch-trigger toggle idle allow-idle" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle idle allow-idle >/dev/null
idle_off=$(HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" ./airootfs/usr/local/bin/novaarch-trigger toggle idle --status)
assert_true "novaarch-trigger toggle idle status disabled" jq -e '.enabled == false' >/dev/null <<<"$idle_off"
assert_true "novaarch-trigger toggle screensaver off" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle screensaver off >/dev/null
assert_true "novaarch-trigger toggle enabled screensaver-off" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle enabled screensaver-off
assert_true "novaarch-trigger toggle screensaver on" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle screensaver on >/dev/null
assert_false "novaarch-trigger toggle enabled screensaver-off after on" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" \
    ./airootfs/usr/local/bin/novaarch-trigger toggle enabled screensaver-off
nl_status=$(HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" XDG_RUNTIME_DIR="$plugin_tmp/run" ./airootfs/usr/local/bin/novaarch-trigger toggle nightlight --status)
assert_true "novaarch-trigger toggle nightlight status valid json" jq -e 'has("enabled")' >/dev/null <<<"$nl_status"

touch "$plugin_tmp/test-wall.png"
assert_true "novaarch-wallpaper set --no-theme succeeds" env HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" \
    ./airootfs/usr/local/bin/novaarch-wallpaper set "$plugin_tmp/test-wall.png" --no-theme >/dev/null
assert_eq "novaarch-wallpaper current returns set image" "$(readlink -f "$plugin_tmp/test-wall.png")" \
    "$(HOME="$plugin_tmp" XDG_STATE_HOME="$plugin_tmp/.local/state" ./airootfs/usr/local/bin/novaarch-wallpaper current)"
rm -rf "$plugin_tmp"
unset OMARCHY_PATH

# shellcheck disable=SC2016
runuser_total=$(grep -c 'runuser -u "\$username"' airootfs/root/install.sh || true)
# shellcheck disable=SC2016
runuser_home=$(grep -c 'HOME="/home/\${username}"' airootfs/root/install.sh || true)
assert_eq "every runuser call explicitly sets HOME" "$runuser_total" "$runuser_home"

assert_true "install.sh writes /etc/zsh/zshenv with .local/bin" grep -q 'cat >/etc/zsh/zshenv' airootfs/root/install.sh

for pkg in ghostty ttf-bitstream-vera-mono-nerd cliphist hyprpicker brightnessctl playerctl libnotify zenity jq btop starship pavucontrol bluez bluez-utils blueman xdg-utils; do
    assert_true "install.sh hyprland preset includes $pkg" grep -qE "\b${pkg}\b" airootfs/root/install.sh
done

DOTFILES_BUNDLED="airootfs/usr/share/novaarch/dotfiles"
assert_true "bash -n $DOTFILES_BUNDLED/install.sh" bash -n "$DOTFILES_BUNDLED/install.sh"
for s in "$DOTFILES_BUNDLED"/bin/*; do
    [[ -f "$s" ]] || continue
    assert_true "bash -n $s" bash -n "$s"
done

dot_tmp=$(mktemp -d)
mkdir -p "$dot_tmp/.config/ghostty"
assert_true "bundled dotfiles/install.sh runs cleanly in simulated chroot" env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
    HOME="$dot_tmp" XDG_CONFIG_HOME="$dot_tmp/.config" XDG_STATE_HOME="$dot_tmp/.local/state" \
    "$DOTFILES_BUNDLED/install.sh" >/dev/null
assert_true "dotfiles installed hypr/hyprland.lua" test -f "$dot_tmp/.config/hypr/hyprland.lua"
assert_true "dotfiles installed hypr/local.lua" test -f "$dot_tmp/.config/hypr/local.lua"
assert_true "dotfiles installed ghostty/config" test -f "$dot_tmp/.config/ghostty/config"
assert_true "dotfiles installed ghostty/local.conf" test -f "$dot_tmp/.config/ghostty/local.conf"
assert_true "waybar/theme.css resolves to state dir" test -f "$dot_tmp/.config/waybar/theme.css"
assert_true "wofi/theme.css resolves to state dir" test -f "$dot_tmp/.config/wofi/theme.css"
for sf in theme-name hypr-theme.lua waybar-theme.css wofi-theme.css ghostty-theme.conf kitty-theme.conf mako.conf hyprlock-colors.conf; do
    assert_true "dotfiles generated state/$sf" test -f "$dot_tmp/.local/state/novaarch/current/$sf"
done
assert_true "dotfiles generated omarchy colors.toml" test -f "$dot_tmp/.local/state/omarchy/current/theme/colors.toml"
assert_true "dotfiles generated omarchy shell.toml" test -f "$dot_tmp/.local/state/omarchy/current/theme/shell.toml"
assert_true "novaarch-theme supports --from-wallpaper" grep -qF -- '--from-wallpaper' "$DOTFILES_BUNDLED/bin/novaarch-theme"
assert_true "keybinds match Omarchy SUPER+SPACE root menu" grep -qF 'rootmenu' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Omarchy SUPER+ALT+SPACE apps" grep -qF 'ALT + SPACE' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Danny SUPER+SHIFT+S capture menu" grep -qF 'trigger.capture' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Omarchy SUPER+CTRL+O toggle menu" grep -qF 'trigger.toggle' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Omarchy SUPER+CTRL+I idle toggle" grep -qF 'novaarch-trigger toggle idle' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Omarchy SUPER+CTRL+R reminder" grep -qF 'novaarch-trigger reminder -i' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
assert_true "keybinds match Omarchy SUPER+CTRL+PRINT OCR" grep -qF 'novaarch-trigger capture text' "$DOTFILES_BUNDLED/.config/hypr/keybinds.lua"
# Starter themes & wallpapers checks (15 curated themes + paired wallpapers)
STARTER_THEMES=(
    01-zero-day 02-nova-fracture 03-nova-protocol 04-event-horizon 05-singularity
    06-deep-cosmos 07-tokyo-night 08-gruvbox 09-cyan-dark 10-catppuccin-mocha
    11-nord-frost 12-everforest 13-blood-moon 14-amber-terminal 15-monochrome-noir
)
theme_tmp=$(mktemp -d)
for entry in "${STARTER_THEMES[@]}"; do
    slug="${entry#??-}"
    assert_true "starter theme $slug.env exists" test -s "airootfs/usr/share/novaarch/themes/${slug}.env"
    assert_true "starter wallpaper $entry.jpg exists" test -s "airootfs/usr/share/novaarch/wallpapers/${entry}.jpg"
    assert_true "novaarch-theme applies $slug" env HOME="$theme_tmp" XDG_STATE_HOME="$theme_tmp/.local/state" \
        NOVAARCH_THEMES_DIR="$ROOT_DIR/airootfs/usr/share/novaarch/themes" \
        "$DOTFILES_BUNDLED/bin/novaarch-theme" --no-reload "$slug" >/dev/null
done
assert_true "starter theme generated colors.toml" test -s "$theme_tmp/.local/state/omarchy/current/theme/colors.toml"
assert_true "starter theme generated shell.toml" test -s "$theme_tmp/.local/state/omarchy/current/theme/shell.toml"
rm -rf "$theme_tmp"
bin_count=$(find "$dot_tmp/.local/bin" -maxdepth 1 -type f -executable | wc -l)
assert_eq "dotfiles installed all 11 executable helper scripts as copies" "11" "$bin_count"
printf '# user custom\n' >>"$dot_tmp/.config/ghostty/config"
printf '# user local\n' >>"$dot_tmp/.config/hypr/local.lua"
assert_true "bundled dotfiles/install.sh is idempotent on second run" env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE \
    HOME="$dot_tmp" XDG_CONFIG_HOME="$dot_tmp/.config" XDG_STATE_HOME="$dot_tmp/.local/state" \
    "$DOTFILES_BUNDLED/install.sh" >/dev/null
assert_true "user edit in ghostty/config preserved" grep -q '# user custom' "$dot_tmp/.config/ghostty/config"
assert_true "user edit in hypr/local.lua preserved" grep -q '# user local' "$dot_tmp/.config/hypr/local.lua"
rm -rf "$dot_tmp"

echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
