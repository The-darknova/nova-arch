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

echo "=== 1. Bash syntax checks ==="
for f in profiledef.sh airootfs/root/install.sh tests/validate.sh; do
    assert_true "bash -n $f" bash -n "$f"
done

echo "=== 2. ShellCheck ==="
if command -v shellcheck >/dev/null 2>&1; then
    assert_true "shellcheck profiledef.sh" shellcheck -s bash -e SC2034 profiledef.sh
    assert_true "shellcheck airootfs/root/install.sh" shellcheck -s bash airootfs/root/install.sh
    assert_true "shellcheck tests/validate.sh" shellcheck -s bash tests/validate.sh
elif [[ "${REQUIRE_SHELLCHECK:-0}" == "1" ]]; then
    fail "shellcheck is required (REQUIRE_SHELLCHECK=1) but not installed"
else
    echo "SKIP: shellcheck not installed locally"
fi

echo "=== 3. packages.x86_64 checks ==="
mapfile -t pkg_lines < <(grep -Ev '^\s*(#|$)' packages.x86_64)
dupes=$(printf '%s\n' "${pkg_lines[@]}" | sort | uniq -d)
assert_eq "no duplicate packages in packages.x86_64" "" "$dupes"

for req in gptfdisk dialog arch-install-scripts networkmanager curl cryptsetup btrfs-progs mkinitcpio-archiso; do
    assert_true "packages.x86_64 includes $req" grep -qx "$req" packages.x86_64
done

echo "=== 4. Live ISO overlay checks ==="
assert_true "airootfs/root/install.sh is executable" test -x airootfs/root/install.sh
assert_true "autologin.conf exists with --autologin root" grep -q -- '--autologin root' airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf
assert_eq "NetworkManager symlink target" "/usr/lib/systemd/system/NetworkManager.service" "$(readlink airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service)"
assert_eq "systemd-timesyncd symlink target" "/usr/lib/systemd/system/systemd-timesyncd.service" "$(readlink airootfs/etc/systemd/system/sysinit.target.wants/systemd-timesyncd.service)"
assert_true "efiboot entry uses archisosearchuuid=%ARCHISO_UUID%" grep -q 'archisosearchuuid=%ARCHISO_UUID%' efiboot/loader/entries/01-novaarch-x86_64-linux.conf

echo "=== 5. Static regression checks on install.sh ==="
assert_false "no obsolete nvidia-dkms" grep -qE '\bnvidia-dkms\b' airootfs/root/install.sh
assert_false "no obsolete libva-mesa-driver" grep -qE '\blibva-mesa-driver\b' airootfs/root/install.sh
assert_false "no ufw --force enable inside chroot" grep -q 'ufw --force enable' airootfs/root/install.sh
assert_false "no makepkg -si inside non-interactive bootstrap" grep -q 'makepkg -si' airootfs/root/install.sh
assert_true "uses nvidia-open-dkms" grep -qE '\bnvidia-open-dkms\b' airootfs/root/install.sh
assert_true "uses sd-encrypt" grep -qE '\bsd-encrypt\b' airootfs/root/install.sh
assert_true "uses rd.luks.name=" grep -q 'rd\.luks\.name=' airootfs/root/install.sh
assert_true "uses rootflags=subvol=@" grep -q 'rootflags=subvol=@' airootfs/root/install.sh
assert_true "uses single-quoted CHROOT_EOF" grep -q "<<'CHROOT_EOF'" airootfs/root/install.sh

echo "=== 6. Unit tests for install.sh helpers ==="
# shellcheck source=../airootfs/root/install.sh
source airootfs/root/install.sh

# validate_hostname
assert_true "hostname novaarch valid" validate_hostname "novaarch"
assert_true "hostname my-box-1 valid" validate_hostname "my-box-1"
assert_true "hostname single char a valid" validate_hostname "a"
assert_false "hostname -bad invalid" validate_hostname "-bad"
assert_false "hostname bad- invalid" validate_hostname "bad-"
assert_false "hostname with space invalid" validate_hostname "bad host"
assert_false "hostname injection invalid" validate_hostname 'a;rm -rf /'
assert_false "hostname empty invalid" validate_hostname ""

# validate_username
assert_true "username danny valid" validate_username "danny"
assert_true "username _user1 valid" validate_username "_user1"
assert_true "username dev-box valid" validate_username "dev-box"
assert_false "username root rejected" validate_username "root"
assert_false "username greeter rejected" validate_username "greeter"
assert_false "username uppercase rejected" validate_username "BadUser"
assert_false "username leading digit rejected" validate_username "1user"
assert_false "username injection rejected" validate_username 'a;id'
assert_false "username empty rejected" validate_username ""

# validate_keymap
assert_true "keymap us valid" validate_keymap "us"
assert_true "keymap fr valid" validate_keymap "fr"
assert_true "keymap de-latin1 valid" validate_keymap "de-latin1"
assert_false "keymap traversal rejected" validate_keymap "../etc/passwd"
assert_false "keymap injection rejected" validate_keymap 'us;id'
assert_false "keymap empty rejected" validate_keymap ""

# validate_dotfiles_url
assert_true "dotfiles empty allowed" validate_dotfiles_url ""
assert_true "dotfiles https allowed" validate_dotfiles_url "https://github.com/u/r.git"
assert_true "dotfiles git@ allowed" validate_dotfiles_url "git@github.com:u/r.git"
assert_false "dotfiles single quote rejected" validate_dotfiles_url "https://evil.com/a'b"
assert_false "dotfiles javascript rejected" validate_dotfiles_url "javascript:alert(1)"
assert_false "dotfiles space rejected" validate_dotfiles_url "foo bar"

# partition_paths
assert_eq "partition_paths /dev/sda" $'/dev/sda1\n/dev/sda2' "$(partition_paths /dev/sda)"
assert_eq "partition_paths /dev/nvme0n1" $'/dev/nvme0n1p1\n/dev/nvme0n1p2' "$(partition_paths /dev/nvme0n1)"
assert_eq "partition_paths /dev/mmcblk0" $'/dev/mmcblk0p1\n/dev/mmcblk0p2' "$(partition_paths /dev/mmcblk0)"
assert_eq "partition_paths /dev/loop0" $'/dev/loop0p1\n/dev/loop0p2' "$(partition_paths /dev/loop0)"

# detect_gpu_packages
assert_eq "gpu AMD" $'mesa vulkan-radeon\nno' "$(detect_gpu_packages linux 'VGA compatible controller: AMD Radeon RX')"
assert_eq "gpu Intel" $'mesa vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Intel Iris Xe')"
assert_eq "gpu NVIDIA" $'linux-zen-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux-zen '3D controller: NVIDIA GeForce RTX')"
assert_eq "gpu Intel+NVIDIA" $'mesa vulkan-intel intel-media-driver linux-headers nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver\nyes' "$(detect_gpu_packages linux $'Intel UHD\nNVIDIA RTX')"
assert_eq "gpu AMD+Intel dedupes mesa" $'mesa vulkan-radeon vulkan-intel intel-media-driver\nno' "$(detect_gpu_packages linux $'AMD Radeon\nIntel UHD')"
assert_eq "gpu generic VM" $'\nno' "$(detect_gpu_packages linux 'VGA compatible controller: Red Hat Virtio GPU')"

echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
