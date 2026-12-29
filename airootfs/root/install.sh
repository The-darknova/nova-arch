#!/usr/bin/env bash
set -euo pipefail

# Guided Omarchy-style gum TUI & declarative installer for Nova Arch
# Interactive:  /root/install.sh
# Unattended:   /root/install.sh --config <profile.env> [--yes]

LOG_FILE="/var/log/novaarch-install.log"
CLEANUP_ACTIVE=0

INSTALL_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROLES_LIB=""
for _roles_candidate in \
    "${INSTALL_SCRIPT_DIR}/../etc/novaarch/roles.sh" \
    "/etc/novaarch/roles.sh"; do
    if [[ -f "$_roles_candidate" ]]; then
        ROLES_LIB="$_roles_candidate"
        break
    fi
done
if [[ -n "$ROLES_LIB" ]]; then
    # shellcheck source=../etc/novaarch/roles.sh
    source "$ROLES_LIB"
fi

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

validate_ssh_pubkey() {
    local key="$1"
    if [[ -z "$key" ]]; then
        return 0
    fi
    if [[ "$key" =~ ^github:[a-zA-Z0-9-]+$ ]]; then
        return 0
    fi
    [[ "$key" =~ ^(ssh-(ed25519|rsa)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com)\ [A-Za-z0-9+/=]+([[:space:]].*)?$ ]]
}

detect_boot_mode() {
    local efi_dir="${1:-/sys/firmware/efi/efivars}"
    if [[ -d "$efi_dir" ]]; then
        printf 'uefi\n'
    else
        printf 'bios\n'
    fi
}

partition_paths() {
    local disk="$1"
    local boot_mode="${2:-uefi}"
    local sep=""
    if [[ "$disk" =~ [0-9]$ ]]; then
        sep="p"
    fi
    if [[ "$boot_mode" == "bios" ]]; then
        printf '%s\n%s\n%s\n' "${disk}${sep}1" "${disk}${sep}2" "${disk}${sep}3"
    else
        printf '%s\n%s\n' "${disk}${sep}1" "${disk}${sep}2"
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

    if grep -qiE '\bintel\b' <<<"$gpu_info"; then
        if [[ "$has_mesa" == "no" ]]; then
            pkgs+=(mesa)
            has_mesa="yes"
        fi
        pkgs+=(vulkan-intel intel-media-driver)
    fi

    if grep -qiE '\bnvidia\b' <<<"$gpu_info"; then
        has_nvidia="yes"
        pkgs+=("${kernel}-headers" nvidia-open-dkms nvidia-utils egl-wayland libva-nvidia-driver)
    fi

    printf '%s\n%s\n' "${pkgs[*]}" "$has_nvidia"
}

detect_ucode_package() {
    local cpu_info="${1:-}"
    local virt_type="${2:-none}"
    if [[ -n "$virt_type" && "$virt_type" != "none" ]]; then
        printf '\n'
        return 0
    fi
    if grep -q "GenuineIntel" <<<"$cpu_info"; then
        printf 'intel-ucode\n'
    elif grep -q "AuthenticAMD" <<<"$cpu_info"; then
        printf 'amd-ucode\n'
    else
        printf '\n'
    fi
}

detect_firmware_packages() {
    local pci_info="${1:-}"
    local usb_info="${2:-}"
    local cpu_info="${3:-}"
    local loaded_modules="${4:-}"
    local virt_type="${5:-none}"
    local is_vm=0
    if [[ -n "$virt_type" && "$virt_type" != "none" ]]; then
        is_vm=1
    fi

    local gpu_lines hw_all
    gpu_lines=$(grep -iE 'vga|3d|display' <<<"$pci_info" || true)
    hw_all="${pci_info}"$'\n'"${usb_info}"

    local -a fw=()

    if grep -qiE '\bnvidia\b' <<<"$pci_info" || grep -qE '^(nouveau|nvidia(_drm|_modeset|_uvm)?)$' <<<"$loaded_modules"; then
        fw+=(linux-firmware-nvidia)
    fi

    if grep -qiE '\b(amd|ati|radeon)\b' <<<"$gpu_lines" || grep -qE '^amdgpu$' <<<"$loaded_modules"; then
        fw+=(linux-firmware-amdgpu)
    fi

    if grep -qE '^radeon$' <<<"$loaded_modules"; then
        fw+=(linux-firmware-radeon)
    fi

    if { (( is_vm == 0 )) && grep -q 'AuthenticAMD' <<<"$cpu_info"; } \
        || grep -qiE '\b(amd|advanced micro devices)\b' <<<"$pci_info" \
        || grep -qE '^(ccp|amd_pmc|amdxdna|snd_acp)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-amd)
    fi

    local intel_pci
    intel_pci=$(grep -iE '\bintel\b' <<<"$pci_info" || true)
    if grep -qiE '\bintel\b' <<<"$gpu_lines" \
        || grep -qiE 'network controller' <<<"$intel_pci" \
        || grep -qiE 'quickassist|omni-path|e8[0-9]{2}|8255[0-9]|pro/100\b' <<<"$intel_pci" \
        || { (( is_vm == 0 )) && grep -qiE 'smart sound|cavs|multimedia audio|processing accelerators|ipu|npu' <<<"$intel_pci"; } \
        || grep -qiE '(8087:|intel corp)' <<<"$usb_info" \
        || grep -qE '^(i915|xe|iwlwifi|btintel|ice|e100|snd_sof_pci_intel|intel_ipu|intel_vpu|qat_)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-intel)
    fi

    if grep -qiE '\b(atheros|qualcomm)\b' <<<"$hw_all" || grep -qE '^(ath[0-9]|ath1[0-2]k|qca|carl9170|wil6210)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-atheros)
    fi

    if grep -qiE '\b(broadcom|cypress)\b' <<<"$hw_all" || grep -qE '^(brcm|bnx2|tg3|btbcm)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-broadcom)
    fi

    if grep -qiE '\bcirrus\b' <<<"$pci_info" || grep -qE '^(snd_hda_codec_cs|cs35l|cs42l|snd_soc_cs)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-cirrus)
    fi

    if grep -qiE '\b(mediatek|ralink)\b' <<<"$hw_all" || grep -qE '^(mt76|mt79|rt2[0-9]{3}|btmtk)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-mediatek)
    fi

    if grep -qiE '\brealtek\b' <<<"$hw_all" || grep -qE '^(r8169|rtw88|rtw89|rtl8|btrtl)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-realtek)
    fi

    if grep -qiE 'texas instruments' <<<"$hw_all" || grep -qE '^(tas27|wl18|wl12)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-ti)
    fi

    if grep -qiE '\bmarvell\b' <<<"$hw_all" || grep -qE '^(mwifiex|mwl8k|btmrvl)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-marvell)
    fi

    if grep -qiE '\b(chelsio|myricom|adaptec|matrox|3com|moxa|atmel)\b|renesas.*usb' <<<"$hw_all" \
        || grep -qE '^(cxgb|myri10ge|xhci_pci_renesas|cx23|slicoss)' <<<"$loaded_modules"; then
        fw+=(linux-firmware-other)
    fi

    if [[ ${#fw[@]} -eq 0 ]]; then
        printf '\n'
        return 0
    fi

    local -a unique_fw=()
    mapfile -t unique_fw < <(printf '%s\n' "${fw[@]}" | sort -u)
    printf '%s\n' "${unique_fw[*]}"
}

needs_sof_firmware() {
    local pci_info="${1:-}"
    local loaded_modules="${2:-}"
    local virt_type="${3:-none}"
    if [[ -n "$virt_type" && "$virt_type" != "none" ]]; then
        return 1
    fi
    if grep -qE '^snd_sof' <<<"$loaded_modules" \
        || grep -qiE 'smart sound|cavs|multimedia audio|audio coprocessor|acp' <<<"$pci_info"; then
        return 0
    fi
    return 1
}

load_config_file() {
    local cfg_file="$1"
    if [[ ! -f "$cfg_file" ]]; then
        printf 'Error: config file not found: %s\n' "$cfg_file" >&2
        return 1
    fi

    local line key val
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Strip leading/trailing whitespace
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue

        if [[ "$line" != *=* ]]; then
            printf 'Error: malformed config line: %s\n' "$line" >&2
            return 1
        fi

        key="${line%%=*}"
        val="${line#*=}"
        key="${key%"${key##*[![:space:]]}"}"
        val="${val#"${val%%[![:space:]]*}"}"

        # Strip matching surrounding quotes without evaluating shell expressions
        if [[ ${#val} -ge 2 ]]; then
            if [[ "$val" == \"*\" ]] || [[ "$val" == \'*\' ]]; then
                val="${val:1:${#val}-2}"
            fi
        fi

        case "$key" in
            DISK)          CFG_DISK="$val" ;;
            KERNEL)        CFG_KERNEL="$val" ;;
            FS)            CFG_FS="$val" ;;
            SNAP_LIMIT)    CFG_SNAP_LIMIT="$val" ;;
            DE)            CFG_DE="$val" ;;
            ROLES)         CFG_ROLES="$val" ;;
            HOSTNAME)      CFG_HOSTNAME="$val" ;;
            USERNAME)      CFG_USERNAME="$val" ;;
            USER_PASS)     CFG_USER_PASS="$val" ;;
            TIMEZONE)      CFG_TIMEZONE="$val" ;;
            KEYMAP)        CFG_KEYMAP="$val" ;;
            DOTFILES_REPO) CFG_DOTFILES_REPO="$val" ;;
            USE_LUKS)      CFG_USE_LUKS="$val" ;;
            LUKS_PASS)     CFG_LUKS_PASS="$val" ;;
            INSTALL_YAY)   CFG_INSTALL_YAY="$val" ;;
            INSTALL_FLEA)  CFG_INSTALL_FLEA="$val" ;;
            SSH_PUBKEY)    CFG_SSH_PUBKEY="$val" ;;
            *)
                printf 'Error: unknown config key: %s\n' "$key" >&2
                return 1
                ;;
        esac
    done <"$cfg_file"
}

# --- Runtime helpers ---

usage() {
    cat <<'EOF'
Usage: install.sh [options]

Options:
  --config <file>   Run unattended declarative install from KEY=VALUE config file
  --yes             Skip final wipe confirmation prompt (with --config)
  -h, --help        Show this help message
EOF
}

log() {
    printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$LOG_FILE"
}

# --- Adaptive Zero-Day TUI Palette & Centered Layout ---

ui_init_colors() {
    if [[ "${TERM:-linux}" == "linux" ]]; then
        C_ACCENT="5"
        C_CYAN="6"
        C_TEXT="7"
        C_MUTED="8"
        C_GREEN="2"
        C_RED="1"
        C_YELLOW="3"
        C_SEL_BG="5"
        C_SEL_FG="0"
        C_BORDER_SUB="normal"
    else
        C_ACCENT="#9e6bff"
        C_CYAN="#26d4eb"
        C_TEXT="#e2e6f5"
        C_MUTED="#5e5f80"
        C_GREEN="#26e084"
        C_RED="#eb3b5a"
        C_YELLOW="#e0b85c"
        C_SEL_BG="#9e6bff"
        C_SEL_FG="#08080f"
        C_BORDER_SUB="rounded"
    fi
}

ui_calc_layout() {
    UI_COLS=$(tput cols 2>/dev/null || echo 80)
    UI_LINES=$(tput lines 2>/dev/null || echo 24)
    [[ "$UI_COLS" =~ ^[0-9]+$ ]] || UI_COLS=80
    [[ "$UI_LINES" =~ ^[0-9]+$ ]] || UI_LINES=24

    if (( UI_COLS >= 70 )); then
        UI_BOX_W=66
    elif (( UI_COLS >= 44 )); then
        UI_BOX_W=$(( UI_COLS - 4 ))
    else
        UI_BOX_W=40
    fi

    UI_PAD_L=$(( (UI_COLS - UI_BOX_W) / 2 ))
    if (( UI_PAD_L < 0 )); then
        UI_PAD_L=0
    fi
    UI_INNER_PAD=$(( UI_PAD_L + 2 ))
}

ui_vpad() {
    local content_h="${1:-18}"
    local pad=$(( (UI_LINES - content_h) / 2 ))
    if (( pad < 1 )); then
        pad=1
    fi
    if (( pad > 8 )); then
        pad=8
    fi
    local i
    for (( i = 0; i < pad; i++ )); do
        printf '\n'
    done
}

ui_load_brand_assets() {
    local icon_path="" logo_path="" candidate
    for candidate in "${INSTALL_SCRIPT_DIR}/../etc/novaarch" "/etc/novaarch"; do
        if [[ -f "${candidate}/icon.txt" && -f "${candidate}/logo.txt" ]]; then
            icon_path="${candidate}/icon.txt"
            logo_path="${candidate}/logo.txt"
            break
        fi
    done

    if [[ -n "$icon_path" ]]; then
        UI_ICON=$(cat "$icon_path")
        UI_LOGO=$(cat "$logo_path")
    else
        UI_ICON=$'      /\\\n     /  \\\n  /\\/ /\\ \\/\\\n <   <  >   >\n  \\/\\/ \\/ /\\/\n     \\  /\n      \\/'
        UI_LOGO=$'NOVA ARCH\nMinimal Tech Powerhouse'
    fi
}

ui_render_splash_card() {
    ui_init_colors
    ui_calc_layout
    ui_load_brand_assets
    local left right header
    left=$(gum style --foreground "$C_CYAN" --bold "$UI_ICON")
    right=$(gum style --foreground "$C_ACCENT" --bold "$UI_LOGO")
    header=$(gum join --horizontal --align center "$left" "   " "$right")
    gum style --border double --border-foreground "$C_ACCENT" \
        --padding "1 3" --align center --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
        "$header"
}

ui_intro_splash() {
    ui_init_colors
    ui_calc_layout
    clear 2>/dev/null || true
    ui_vpad 14
    ui_render_splash_card
    printf '\n'
    gum style --foreground "$C_MUTED" --align center --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
        "Minimal Tech Powerhouse  |  Arch Linux + Hyprland"
    read -r -t 0.7 -n 1 -s _ || true
}

ui_status_bar() {
    local boot_mode="$1"
    local gpu_vendors="${2:-generic}"
    local net_state="Offline"
    local net_color="$C_YELLOW"
    if curl -fsS --max-time 2 https://archlinux.org >/dev/null 2>&1; then
        net_state="Online"
        net_color="$C_GREEN"
    fi
    local status_text
    status_text="Boot: ${boot_mode^^}   |   GPU: ${gpu_vendors:-generic}   |   Network: ${net_state}"
    gum style --foreground "$net_color" --align center --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
        "$status_text"
}

ui_progress_bar() {
    local step="$1"
    local total="$2"
    local label="$3"
    local width=18
    local filled=$(( step * width / total ))
    local empty=$(( width - filled ))
    local bar="" i
    for (( i = 0; i < filled; i++ )); do bar+="="; done
    for (( i = 0; i < empty; i++ )); do bar+="-"; done
    gum style --border "$C_BORDER_SUB" --border-foreground "$C_ACCENT" \
        --foreground "$C_TEXT" --bold --align center \
        --width "$UI_BOX_W" --margin "0 $UI_PAD_L" --padding "0 1" \
        "Step ${step}/${total}  [${bar}]  ${label}"
}

ui_screen() {
    local boot_mode="$1"
    local gpu_vendors="${2:-generic}"
    local step="${3:-}"
    local total="${4:-}"
    local label="${5:-}"

    ui_init_colors
    ui_calc_layout
    clear 2>/dev/null || true

    if [[ -z "$step" ]]; then
        ui_vpad 22
        ui_render_splash_card
        ui_status_bar "$boot_mode" "$gpu_vendors"
        printf '\n'
    else
        ui_vpad 18
        gum style --border double --border-foreground "$C_ACCENT" \
            --foreground "$C_CYAN" --bold --align center \
            --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
            "<>  NOVA ARCH INSTALLER  <>"
        ui_status_bar "$boot_mode" "$gpu_vendors"
        ui_progress_bar "$step" "$total" "$label"
        printf '\n'
    fi
}

ui_phase() {
    local step="$1"
    local total="$2"
    local label="$3"
    if [[ "${NON_INTERACTIVE:-0}" -eq 0 ]] && command -v gum >/dev/null 2>&1; then
        ui_init_colors
        ui_calc_layout
        printf '\n'
        gum style --border "$C_BORDER_SUB" --border-foreground "$C_CYAN" \
            --foreground "$C_CYAN" --bold --padding "0 2" \
            --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
            "[${step}/${total}]  ${label}"
    else
        printf '[%s/%s] %s\n' "$step" "$total" "$label"
    fi
}

die() {
    if [[ "${NON_INTERACTIVE:-0}" -eq 0 ]] && command -v gum >/dev/null 2>&1; then
        ui_init_colors
        ui_calc_layout
        printf '\n' >&2
        gum style --border double --border-foreground "$C_RED" --foreground "$C_RED" \
            --padding "0 2" --width "$UI_BOX_W" --margin "0 $UI_PAD_L" --align center \
            "Error: $1" >&2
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

wait_for_block_device() {
    local dev="$1"
    local timeout_secs="${2:-15}"
    local max_iters=$(( timeout_secs * 4 ))
    local i
    for (( i = 0; i < max_iters; i++ )); do
        if [[ -b "$dev" ]]; then
            return 0
        fi
        if (( i % 4 == 0 )); then
            udevadm settle --timeout=2 2>/dev/null || true
        fi
        sleep 0.25
    done
    return 1
}

ensure_pacman_keyring() {
    if command -v systemctl >/dev/null 2>&1; then
        local waited=0
        while [[ "$(systemctl is-active pacman-init.service 2>/dev/null || true)" == "activating" ]]; do
            if (( waited >= 90 )); then
                break
            fi
            sleep 1
            waited=$(( waited + 1 ))
        done
    fi

    mkdir -p /etc/pacman.d/gnupg
    if ! ( : > /etc/pacman.d/gnupg/.write_test ) 2>/dev/null; then
        mount -t tmpfs -o mode=0755,noswap tmpfs /etc/pacman.d/gnupg
    else
        rm -f /etc/pacman.d/gnupg/.write_test
    fi

    if [[ ! -f /etc/pacman.d/gnupg/pubring.gpg || ! -f /etc/pacman.d/gnupg/trustdb.gpg ]]; then
        log "Initializing live ISO pacman keyring"
        pacman-key --init
        pacman-key --populate archlinux
    fi

    pacman -Sy --noconfirm archlinux-keyring >/dev/null 2>&1 || true

    if ! pacman-key --list-keys >/dev/null 2>&1; then
        die "Pacman keyring is not initialized; run 'pacman-key --init && pacman-key --populate archlinux'."
    fi
}

ui_input_validated() {
    local prompt="$1"
    local default="$2"
    local validator="$3"
    local errmsg="$4"
    local value

    while true; do
        value=$(gum input \
            --header "$prompt" \
            --value "$default" \
            --width "$((UI_BOX_W - 6))" \
            --padding "0 $UI_INNER_PAD" \
            --header.foreground "$C_ACCENT" \
            --prompt.foreground "$C_CYAN" \
            --cursor.foreground "$C_CYAN" \
            --prompt "> ") || return 1
        if "$validator" "$value"; then
            printf '%s' "$value"
            return 0
        fi
        gum style --foreground "$C_RED" --padding "0 $UI_INNER_PAD" "$errmsg"
    done
}

ui_password_confirmed() {
    local label="$1"
    local p1 p2

    while true; do
        p1=$(gum input --password \
            --header "Enter $label:" \
            --width "$((UI_BOX_W - 6))" \
            --padding "0 $UI_INNER_PAD" \
            --header.foreground "$C_ACCENT" \
            --prompt.foreground "$C_CYAN" \
            --cursor.foreground "$C_CYAN" \
            --prompt "> ") || return 1
        if [[ -z "$p1" ]]; then
            gum style --foreground "$C_RED" --padding "0 $UI_INNER_PAD" "$label cannot be empty."
            continue
        fi
        p2=$(gum input --password \
            --header "Confirm $label:" \
            --width "$((UI_BOX_W - 6))" \
            --padding "0 $UI_INNER_PAD" \
            --header.foreground "$C_ACCENT" \
            --prompt.foreground "$C_CYAN" \
            --cursor.foreground "$C_CYAN" \
            --prompt "> ") || return 1
        if [[ "$p1" == "$p2" ]]; then
            printf '%s' "$p1"
            return 0
        fi
        gum style --foreground "$C_RED" --padding "0 $UI_INNER_PAD" "Entries did not match. Please try again."
    done
}

ensure_online_interactive() {
    while ! curl -fsS --max-time 5 https://archlinux.org >/dev/null 2>&1; do
        if gum confirm --default=true \
            --padding "0 $UI_INNER_PAD" \
            --prompt.foreground "$C_TEXT" \
            --selected.background "$C_SEL_BG" \
            --selected.foreground "$C_SEL_FG" \
            --affirmative="Open Wi-Fi / Network (nmtui)" \
            --negative="Cancel" \
            "No internet connection detected. Open network setup?"; then
            nmtui || true
        else
            return 1
        fi
    done
    return 0
}

detect_default_timezone() {
    local tz
    tz=$(curl -fsS --max-time 3 https://ipapi.co/timezone 2>/dev/null || true)
    if [[ -n "$tz" ]] && validate_timezone "$tz"; then
        printf '%s' "$tz"
    else
        printf 'UTC'
    fi
}

choose_keymap() {
    local choice
    choice=$(gum choose \
        --header "Select keyboard layout:" \
        --cursor "> " \
        --padding "0 $UI_INNER_PAD" \
        --header.foreground "$C_ACCENT" \
        --cursor.foreground "$C_CYAN" \
        "us" "fr" "de" "uk" "es" "ca" "Other...") || return 1
    if [[ "$choice" == "Other..." ]]; then
        choice=$(ui_input_validated \
            "Enter console/keyboard layout (e.g. us, fr, de-latin1):" \
            "us" \
            validate_keymap \
            "Enter a valid keymap name.") || return 1
    fi
    loadkeys "$choice" 2>/dev/null || true
    printf '%s' "$choice"
}

choose_timezone() {
    local detected
    detected=$(detect_default_timezone)
    if gum confirm --default=true \
        --padding "0 $UI_INNER_PAD" \
        --prompt.foreground "$C_TEXT" \
        --selected.background "$C_SEL_BG" \
        --selected.foreground "$C_SEL_FG" \
        "Use detected timezone: ${detected}?"; then
        printf '%s' "$detected"
        return 0
    fi
    local -a zones=()
    mapfile -t zones < <({ printf 'UTC\n'; find /usr/share/zoneinfo -type f ! -path '*/right/*' ! -path '*/posix/*' -printf '%P\n' 2>/dev/null | grep -E '/'; } | sort -u)
    if [[ ${#zones[@]} -gt 0 ]]; then
        local picked
        picked=$(printf '%s\n' "${zones[@]}" | gum filter \
            --header "Select timezone:" \
            --placeholder "Search (e.g. Africa/Lome, UTC)..." \
            --width "$((UI_BOX_W - 6))" \
            --height 10 \
            --padding "0 $UI_INNER_PAD" \
            --header.foreground "$C_ACCENT" \
            --match.foreground "$C_CYAN") || return 1
        if [[ -n "$picked" ]] && validate_timezone "$picked"; then
            printf '%s' "$picked"
            return 0
        fi
    fi
    ui_input_validated \
        "Enter timezone (e.g. UTC, Africa/Lome, America/New_York):" \
        "$detected" \
        validate_timezone \
        "Timezone not found in /usr/share/zoneinfo/."
}

choose_roles() {
    local -a options=()
    local -a defaults=()
    local r desc label selected_csv
    for r in "${NOVAARCH_ROLES[@]}"; do
        desc=$(role_description "$r")
        # Avoid commas in option labels because gum splits --selected on commas.
        label=$(printf '%-10s - %s' "$r" "${desc//,/ /}")
        options+=("$label")
        if [[ "$(role_default_state "$r")" == "on" ]]; then
            defaults+=("$label")
        fi
    done
    local IFS=,
    selected_csv="${defaults[*]}"
    unset IFS

    local raw
    raw=$(gum choose --no-limit --height 10 \
        --header "Select role profiles (Space to toggle, Enter to continue):" \
        --cursor "> " \
        --cursor-prefix "[ ] " \
        --selected-prefix "[x] " \
        --unselected-prefix "[ ] " \
        --padding "0 $UI_INNER_PAD" \
        --header.foreground "$C_ACCENT" \
        --cursor.foreground "$C_CYAN" \
        --selected.foreground "$C_CYAN" \
        --selected="$selected_csv" \
        "${options[@]}") || return 1

    if [[ -n "$raw" ]]; then
        awk '{print $1}' <<<"$raw"
    fi
}

preflight_checks() {
    if [[ "$EUID" -ne 0 ]]; then
        die "Please run this installer as root."
    fi

    local -a required_cmds=(sgdisk pacstrap genfstab arch-chroot curl blkid lsblk partprobe udevadm)
    if [[ "$NON_INTERACTIVE" -eq 0 ]]; then
        required_cmds+=(gum)
    fi
    local cmd
    for cmd in "${required_cmds[@]}"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            die "Required command not found: $cmd"
        fi
    done

    if [[ -z "$ROLES_LIB" ]]; then
        die "Role library roles.sh not found."
    fi

    timedatectl set-ntp true 2>/dev/null || true

    if [[ "$NON_INTERACTIVE" -eq 1 ]]; then
        if ! curl -fsS --max-time 10 https://archlinux.org >/dev/null 2>&1; then
            die "No internet connection detected."
        fi
    fi
}

main() {
    local config_file=""
    local assume_yes="no"
    NON_INTERACTIVE=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --config)
                shift
                config_file="${1:-}"
                NON_INTERACTIVE=1
                ;;
            --yes)
                assume_yes="yes"
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                printf 'Error: unknown option "%s"\n' "$1" >&2
                usage >&2
                exit 1
                ;;
        esac
        shift
    done

    : >"$LOG_FILE"
    trap cleanup EXIT

    preflight_checks

    local boot_mode
    boot_mode=$(detect_boot_mode)

    local disk kernel fs snap_limit de hostname username user_pass timezone keymap dotfiles_repo
    local use_luks luks_pass install_yay install_flea ssh_pubkey roles_raw
    local -a selected_roles=()

    if [[ -n "$config_file" ]]; then
        CFG_DISK=""
        CFG_KERNEL="linux"
        CFG_FS="btrfs"
        CFG_SNAP_LIMIT="5"
        CFG_DE="hyprland"
        CFG_ROLES="base-tech hardening"
        CFG_HOSTNAME="novaarch"
        CFG_USERNAME="user"
        CFG_USER_PASS=""
        CFG_TIMEZONE="UTC"
        CFG_KEYMAP="us"
        CFG_DOTFILES_REPO=""
        CFG_USE_LUKS="no"
        CFG_LUKS_PASS=""
        CFG_INSTALL_YAY="no"
        CFG_INSTALL_FLEA="no"
        CFG_SSH_PUBKEY=""

        load_config_file "$config_file" || die "Failed to load config file: $config_file"

        disk="$CFG_DISK"
        kernel="$CFG_KERNEL"
        fs="$CFG_FS"
        snap_limit="$CFG_SNAP_LIMIT"
        de="$CFG_DE"
        roles_raw="$CFG_ROLES"
        hostname="$CFG_HOSTNAME"
        username="$CFG_USERNAME"
        user_pass="$CFG_USER_PASS"
        timezone="$CFG_TIMEZONE"
        keymap="$CFG_KEYMAP"
        dotfiles_repo="$CFG_DOTFILES_REPO"
        use_luks="$CFG_USE_LUKS"
        luks_pass="$CFG_LUKS_PASS"
        install_yay="$CFG_INSTALL_YAY"
        install_flea="$CFG_INSTALL_FLEA"
        ssh_pubkey="$CFG_SSH_PUBKEY"

        [[ -b "$disk" ]] || die "Invalid DISK block device: $disk"
        [[ "$kernel" =~ ^(linux|linux-lts|linux-zen)$ ]] || die "Invalid KERNEL: $kernel"
        [[ "$fs" =~ ^(ext4|btrfs)$ ]] || die "Invalid FS: $fs"
        [[ "$de" =~ ^(hyprland|none)$ ]] || die "Invalid DE: $de"
        [[ "$use_luks" =~ ^(yes|no)$ ]] || die "Invalid USE_LUKS: $use_luks"
        [[ "$install_yay" =~ ^(yes|no)$ ]] || die "Invalid INSTALL_YAY: $install_yay"
        [[ "$install_flea" =~ ^(yes|no)$ ]] || die "Invalid INSTALL_FLEA: $install_flea"
        validate_hostname "$hostname" || die "Invalid HOSTNAME: $hostname"
        validate_username "$username" || die "Invalid USERNAME: $username"
        [[ -n "$user_pass" ]] || die "USER_PASS must not be empty."
        validate_timezone "$timezone" || die "Invalid TIMEZONE: $timezone"
        validate_keymap "$keymap" || die "Invalid KEYMAP: $keymap"
        validate_dotfiles_url "$dotfiles_repo" || die "Invalid DOTFILES_REPO: $dotfiles_repo"
        validate_ssh_pubkey "$ssh_pubkey" || die "Invalid SSH_PUBKEY format."
        validate_roles "$roles_raw" || die "Invalid ROLES: $roles_raw"
        if [[ "$use_luks" == "yes" && -z "$luks_pass" ]]; then
            die "LUKS_PASS must not be empty when USE_LUKS=yes."
        fi
        read -r -a selected_roles <<<"${roles_raw//,/ }"

        if [[ "$assume_yes" != "yes" ]]; then
            printf 'Unattended install will ERASE ALL DATA on %s.\n' "$disk"
            printf 'Host=%s User=%s BootMode=%s Kernel=%s FS=%s LUKS=%s DE=%s Roles=[%s]\n' \
                "$hostname" "$username" "$boot_mode" "$kernel" "$fs" "$use_luks" "$de" "${selected_roles[*]}"
            read -r -p "Proceed? [y/N] " reply
            [[ "$reply" =~ ^[Yy]$ ]] || exit 0
        fi
    else
        local gpu_preview
        gpu_preview=$(detect_gpu_vendors "$(lspci | grep -iE 'vga|3d' || true)")
        ui_intro_splash

        while true; do
            ui_screen "$boot_mode" "$gpu_preview"
            local action
            action=$(gum choose \
                --header "Choose an action:" \
                --cursor "> " \
                --padding "0 $UI_INNER_PAD" \
                --header.foreground "$C_ACCENT" \
                --cursor.foreground "$C_CYAN" \
                "Quick Install (Recommended) - 5-step Omarchy-style setup" \
                "Custom Install - Full control (kernel, filesystem, desktop, SSH)" \
                "Configure Network / Wi-Fi (nmtui)" \
                "Rescue / Live Shell" \
                "Reboot" \
                "Power Off") || exit 0

            case "$action" in
                "Configure Network / Wi-Fi (nmtui)")
                    nmtui || true
                    continue
                    ;;
                "Rescue / Live Shell")
                    clear 2>/dev/null || true
                    exit 0
                    ;;
                "Reboot")
                    reboot
                    exit 0
                    ;;
                "Power Off")
                    poweroff
                    exit 0
                    ;;
            esac

            local mode="quick"
            local total_steps=5
            if [[ "$action" == Custom* ]]; then
                mode="custom"
                total_steps=7
            fi

            ensure_online_interactive || continue

            # Step 1: Target disk
            local -a disk_options=()
            local line dev size model
            while IFS= read -r line; do
                dev=$(awk '{print $1}' <<<"$line")
                size=$(awk '{print $2}' <<<"$line")
                model=$(cut -d' ' -f3- <<<"$line")
                disk_options+=("/dev/${dev}  ${size}  ${model:-Disk}")
            done < <(lsblk -dno NAME,SIZE,MODEL | grep -Ev '^(loop|sr|rom|ram)')

            [[ ${#disk_options[@]} -gt 0 ]] || die "No suitable disks found."

            ui_screen "$boot_mode" "$gpu_preview" 1 "$total_steps" "Target Disk"
            local disk_choice
            disk_choice=$(gum choose \
                --header "Select target disk (WILL BE WIPED):" \
                --cursor "> " \
                --padding "0 $UI_INNER_PAD" \
                --header.foreground "$C_ACCENT" \
                --cursor.foreground "$C_CYAN" \
                "${disk_options[@]}") || continue
            disk=$(awk '{print $1}' <<<"$disk_choice")

            # Defaults for Quick Install
            kernel="linux"
            fs="btrfs"
            snap_limit="5"
            de="hyprland"
            ssh_pubkey=""
            dotfiles_repo=""
            install_yay="yes"
            install_flea="no"

            local step_idx=2
            if [[ "$mode" == "custom" ]]; then
                ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "System Options"
                local kernel_choice fs_choice de_choice
                kernel_choice=$(gum choose \
                    --header "Select kernel:" \
                    --cursor "> " \
                    --padding "0 $UI_INNER_PAD" \
                    --header.foreground "$C_ACCENT" \
                    --cursor.foreground "$C_CYAN" \
                    "linux      - Standard Arch kernel" \
                    "linux-lts  - Long-Term Support (stable)" \
                    "linux-zen  - Desktop-tuned low-latency kernel") || continue
                kernel=$(awk '{print $1}' <<<"$kernel_choice")

                fs_choice=$(gum choose \
                    --header "Select root filesystem:" \
                    --cursor "> " \
                    --padding "0 $UI_INNER_PAD" \
                    --header.foreground "$C_ACCENT" \
                    --cursor.foreground "$C_CYAN" \
                    "btrfs  - Subvolumes, snapshots & zstd compression" \
                    "ext4   - Simple, fast, reliable") || continue
                fs=$(awk '{print $1}' <<<"$fs_choice")

                if [[ "$fs" == "btrfs" ]]; then
                    local snap_choice
                    snap_choice=$(gum choose \
                        --header "Snapshot retention limit:" \
                        --cursor "> " \
                        --padding "0 $UI_INNER_PAD" \
                        --header.foreground "$C_ACCENT" \
                        --cursor.foreground "$C_CYAN" \
                        "5         - Default (keep 5 old snapshots)" \
                        "3         - Minimal (keep 3 old snapshots)" \
                        "7         - Weekly-style (keep 7 old snapshots)" \
                        "unlimited - Keep all snapshots") || continue
                    snap_limit=$(awk '{print $1}' <<<"$snap_choice")
                fi

                de_choice=$(gum choose \
                    --header "Select desktop environment:" \
                    --cursor "> " \
                    --padding "0 $UI_INNER_PAD" \
                    --header.foreground "$C_ACCENT" \
                    --cursor.foreground "$C_CYAN" \
                    "hyprland  - Minimal Hyprland (greetd + tuigreet)" \
                    "none      - Minimal TTY only") || continue
                de=$(awk '{print $1}' <<<"$de_choice")
                step_idx=$(( step_idx + 1 ))
            fi

            # Keyboard & Timezone
            ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "Keyboard & Timezone"
            keymap=$(choose_keymap) || continue
            timezone=$(choose_timezone) || continue
            step_idx=$(( step_idx + 1 ))

            # User account
            ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "User Account"
            username=$(ui_input_validated \
                "Username:" \
                "user" \
                validate_username \
                "Use lowercase letters, digits, '_' or '-' (not root/greeter/nobody).") || continue
            user_pass=$(ui_password_confirmed "password for $username (also used for root)") || continue
            hostname=$(ui_input_validated \
                "Hostname:" \
                "novaarch" \
                validate_hostname \
                "Use 1-63 alphanumeric chars or hyphens (no leading/trailing hyphen).") || continue
            step_idx=$(( step_idx + 1 ))

            # Encryption
            ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "Security"
            if gum confirm --default=false \
                --padding "0 $UI_INNER_PAD" \
                --prompt.foreground "$C_TEXT" \
                --selected.background "$C_SEL_BG" \
                --selected.foreground "$C_SEL_FG" \
                "Enable full-disk LUKS2 encryption on root partition?"; then
                use_luks="yes"
                luks_pass=$(ui_password_confirmed "LUKS2 encryption passphrase") || continue
            else
                use_luks="no"
                luks_pass=""
            fi
            step_idx=$(( step_idx + 1 ))

            # Tech role profiles
            ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "Role Profiles"
            local roles_out
            roles_out=$(choose_roles) || continue
            selected_roles=()
            if [[ -n "$roles_out" ]]; then
                mapfile -t selected_roles <<<"$roles_out"
            fi
            step_idx=$(( step_idx + 1 ))

            if [[ "$mode" == "custom" ]]; then
                ui_screen "$boot_mode" "$gpu_preview" "$step_idx" "$total_steps" "Extras"
                ssh_pubkey=$(ui_input_validated \
                    "SSH public key or github:<username> (optional, blank to skip):" \
                    "" \
                    validate_ssh_pubkey \
                    "Provide a valid SSH public key, github:<username>, or leave blank.") || continue
                dotfiles_repo=$(ui_input_validated \
                    "Custom Git dotfiles repo URL (optional, blank uses bundled Nova Arch dotfiles):" \
                    "" \
                    validate_dotfiles_url \
                    "Enter a valid https://, http://, or git@ URL, or leave blank.") || continue
                if gum confirm --default=true \
                    --padding "0 $UI_INNER_PAD" \
                    --prompt.foreground "$C_TEXT" \
                    --selected.background "$C_SEL_BG" \
                    --selected.foreground "$C_SEL_FG" \
                    "Bootstrap 'yay-bin' AUR helper on install?"; then
                    install_yay="yes"
                else
                    install_yay="no"
                fi
                if [[ "$de" == "hyprland" ]]; then
                    if gum confirm --default=false \
                        --padding "0 $UI_INNER_PAD" \
                        --prompt.foreground "$C_TEXT" \
                        --selected.background "$C_SEL_BG" \
                        --selected.foreground "$C_SEL_FG" \
                        "Install Flea file manager from GitHub?"; then
                        install_flea="yes"
                    fi
                fi
            fi

            local dotfiles_summary="none"
            if [[ -n "$dotfiles_repo" ]]; then
                dotfiles_summary="$dotfiles_repo"
            elif [[ "$de" == "hyprland" ]]; then
                dotfiles_summary="bundled (Nova Arch)"
            fi
            # Final centered confirmation summary card
            clear 2>/dev/null || true
            ui_vpad 20
            gum style --border double --border-foreground "$C_ACCENT" \
                --padding "1 3" --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
                "$(gum style --foreground "$C_CYAN" --bold "READY TO INSTALL NOVA ARCH")" \
                "" \
                "$(printf '%-12s %s' 'Disk:' "$disk")" \
                "$(printf '%-12s %s' 'Boot mode:' "${boot_mode^^}")" \
                "$(printf '%-12s %s' 'Kernel:' "$kernel")" \
                "$(printf '%-12s %s' 'Filesystem:' "$fs")" \
                "$(printf '%-12s %s' 'Encryption:' "$use_luks")" \
                "$(printf '%-12s %s' 'Desktop:' "$de")" \
                "$(printf '%-12s %s' 'Roles:' "${selected_roles[*]:-none}")" \
                "$(printf '%-12s %s' 'Hostname:' "$hostname")" \
                "$(printf '%-12s %s' 'User:' "$username")" \
                "$(printf '%-12s %s' 'Timezone:' "$timezone")" \
                "$(printf '%-12s %s' 'Keymap:' "$keymap")" \
                "$(printf '%-12s %s' 'AUR (yay):' "$install_yay")" \
                "$(printf '%-12s %s' 'Dotfiles:' "$dotfiles_summary")"
            printf '\n'
            gum style --foreground "$C_YELLOW" --bold --align center \
                --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
                "WARNING: ALL DATA ON ${disk} WILL BE ERASED"
            printf '\n'
            if gum confirm --default=false \
                --padding "0 $UI_INNER_PAD" \
                --prompt.foreground "$C_TEXT" \
                --selected.background "$C_SEL_BG" \
                --selected.foreground "$C_SEL_FG" \
                --affirmative="Erase & Install" \
                --negative="Back to Menu" \
                "Proceed with installation?"; then
                break
            fi
        done
    fi

    log "Starting Nova Arch install on $disk (kernel=$kernel, fs=$fs, luks=$use_luks, de=$de, roles=${selected_roles[*]:-none})"

    # Auto-detect CPU microcode and hardware-specific firmware
    local virt_type cpu_info pci_info usb_info loaded_modules ucode_pkg fw_pkgs_str
    local -a fw_pkgs=()
    virt_type=$(systemd-detect-virt 2>/dev/null || echo none)
    cpu_info=$(cat /proc/cpuinfo 2>/dev/null || true)
    pci_info=$(lspci 2>/dev/null || true)
    usb_info=$(lsusb 2>/dev/null || true)
    loaded_modules=$(awk '{print $1}' /proc/modules 2>/dev/null || true)
    ucode_pkg=$(detect_ucode_package "$cpu_info" "$virt_type")
    fw_pkgs_str=$(detect_firmware_packages "$pci_info" "$usb_info" "$cpu_info" "$loaded_modules" "$virt_type")
    if [[ -n "$fw_pkgs_str" ]]; then
        read -r -a fw_pkgs <<<"$fw_pkgs_str"
    fi

    # Auto-detect GPU vendors and driver packages
    local gpu_info gpu_vendors gpu_result gpu_pkgs_str has_nvidia
    local -a gpu_pkgs=()
    gpu_info=$(grep -iE 'vga|3d' <<<"$pci_info" || true)
    gpu_vendors=$(detect_gpu_vendors "$gpu_info")
    gpu_result=$(detect_gpu_packages "$kernel" "$gpu_info")
    gpu_pkgs_str=$(sed -n '1p' <<<"$gpu_result")
    has_nvidia=$(sed -n '2p' <<<"$gpu_result")
    if [[ -n "$gpu_pkgs_str" ]]; then
        read -r -a gpu_pkgs <<<"$gpu_pkgs_str"
    fi
    log "Detected hardware: virt=${virt_type}, ucode=${ucode_pkg:-none}, gpu=${gpu_vendors:-generic}, firmware=${fw_pkgs[*]:-none}"

    local part_boot part_root root_dev
    local -a parts=()
    mapfile -t parts < <(partition_paths "$disk" "$boot_mode")

    ui_phase 1 7 "Partitioning $disk ($boot_mode)..."
    log "Partitioning $disk (boot_mode=$boot_mode)"
    CLEANUP_ACTIVE=1
    umount -R /mnt 2>/dev/null || true
    local mp sw crypt_name
    while IFS= read -r mp; do
        [[ -n "$mp" ]] && umount -lf "$mp" 2>/dev/null || true
    done < <(lsblk -nrpo MOUNTPOINT "$disk" 2>/dev/null | sort -r)
    while IFS= read -r sw; do
        [[ -n "$sw" ]] && swapoff "$sw" 2>/dev/null || true
    done < <(lsblk -nrpo PATH,FSTYPE "$disk" 2>/dev/null | awk '$2 == "swap" {print $1}')
    while IFS= read -r crypt_name; do
        [[ -n "$crypt_name" ]] && cryptsetup close "$crypt_name" 2>/dev/null || true
    done < <(lsblk -nrpo NAME,TYPE "$disk" 2>/dev/null | awk '$2 == "crypt" {print $1}')
    if [[ -e /dev/mapper/cryptroot ]]; then
        cryptsetup close cryptroot 2>/dev/null || true
    fi
    wipefs -af "$disk" 2>/dev/null || true
    sgdisk -Z "$disk"
    if [[ "$boot_mode" == "bios" ]]; then
        part_boot="${parts[1]}"
        part_root="${parts[2]}"
        sgdisk -n 1:0:+2M -t 1:ef02 -c 1:BIOSBOOT "$disk"
        sgdisk -n 2:0:+1G -t 2:8300 -c 2:BOOT "$disk"
        sgdisk -n 3:0:0   -t 3:8300 -c 3:ROOT "$disk"
        partprobe "$disk" 2>/dev/null || partx -u "$disk" 2>/dev/null || blockdev --rereadpt "$disk" 2>/dev/null || true
        udevadm settle --timeout=15
        wait_for_block_device "$part_boot" 15 || die "Boot partition device not found: $part_boot"
        wait_for_block_device "$part_root" 15 || die "Root partition device not found: $part_root"
        wipefs -af "$part_boot" 2>/dev/null || true
        wipefs -af "$part_root" 2>/dev/null || true
        mkfs.ext4 -F -L BOOT "$part_boot"
    else
        part_boot="${parts[0]}"
        part_root="${parts[1]}"
        sgdisk -n 1:0:+1G -t 1:ef00 -c 1:EFI "$disk"
        sgdisk -n 2:0:0   -t 2:8300 -c 2:ROOT "$disk"
        partprobe "$disk" 2>/dev/null || partx -u "$disk" 2>/dev/null || blockdev --rereadpt "$disk" 2>/dev/null || true
        udevadm settle --timeout=15
        wait_for_block_device "$part_boot" 15 || die "Boot partition device not found: $part_boot"
        wait_for_block_device "$part_root" 15 || die "Root partition device not found: $part_root"
        wipefs -af "$part_boot" 2>/dev/null || true
        wipefs -af "$part_root" 2>/dev/null || true
        mkfs.fat -F32 -n EFI "$part_boot"
    fi

    root_dev="$part_root"
    if [[ "$use_luks" == "yes" ]]; then
        echo "Encrypting $part_root with LUKS2..."
        log "Formatting LUKS2 on $part_root"
        modprobe dm_mod 2>/dev/null || true
        modprobe dm_crypt 2>/dev/null || true
        printf '%s' "$luks_pass" | cryptsetup luksFormat --type luks2 --batch-mode --key-file=- "$part_root"
        udevadm settle --timeout=15
        printf '%s' "$luks_pass" | cryptsetup open --type luks2 --key-file=- "$part_root" cryptroot
        unset luks_pass
        udevadm settle --timeout=15
        dmsetup mknodes cryptroot 2>/dev/null || true
        wait_for_block_device /dev/mapper/cryptroot 15 || die "LUKS mapper device not found: /dev/mapper/cryptroot"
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
    if [[ "$boot_mode" == "uefi" ]]; then
        mount -o fmask=0077,dmask=0077 "$part_boot" /mnt/boot
    else
        mount "$part_boot" /mnt/boot
    fi

    ui_phase 2 7 "Installing base and role packages..."
    log "Running pacstrap"
    local -a pkgs=(
        base "$kernel" wireless-regdb kernel-modules-hook
        zram-generator networkmanager wpa_supplicant ca-certificates
        ufw pacman-contrib zsh sudo nano git curl
    )
    if [[ "$boot_mode" == "uefi" ]]; then
        pkgs+=(efibootmgr dosfstools)
    else
        pkgs+=(grub e2fsprogs)
    fi
    [[ -n "$ucode_pkg" ]] && pkgs+=("$ucode_pkg")
    [[ ${#fw_pkgs[@]} -gt 0 ]] && pkgs+=("${fw_pkgs[@]}")
    [[ ${#gpu_pkgs[@]} -gt 0 ]] && pkgs+=("${gpu_pkgs[@]}")
    [[ "$use_luks" == "yes" ]] && pkgs+=(cryptsetup)
    if [[ "$fs" == "btrfs" ]]; then
        pkgs+=(btrfs-progs snapper snap-pac)
    else
        pkgs+=(e2fsprogs)
    fi
    if [[ "$de" == "hyprland" ]]; then
        pkgs+=(
            hyprland ghostty kitty wofi waybar
            quickshell qt6-svg qt6-multimedia qt6-5compat socat inotify-tools cava python libpulse wtype matugen awww \
            tesseract tesseract-data-eng zbar qrencode speedtest-cli
            xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
            hyprpolkitagent qt5-wayland qt6-wayland
            noto-fonts ttf-jetbrains-mono-nerd ttf-bitstream-vera-mono-nerd
            greetd greetd-tuigreet fprintd
            wl-clipboard cliphist hyprpicker mako hyprlock hypridle
            pipewire wireplumber pipewire-pulse pipewire-alsa
            alsa-utils v4l-utils
            brightnessctl playerctl libnotify zenity jq btop starship
            pavucontrol bluez bluez-utils blueman xdg-utils
            grim slurp wf-recorder fzf
            network-manager-applet nwg-displays kanshi
            chromium gnome-keyring xdg-user-dirs gvfs gvfs-mtp gvfs-smb udiskie
            tlp fwupd noto-fonts-emoji noto-fonts-cjk gnome-themes-extra qt6-imageformats
            hyprsunset gst-plugin-pipewire pipewire-jack rtkit
            mpv loupe papers gnome-disk-utility yazi
            cups cups-filters avahi nss-mdns
            gtk3 libxt mailcap dbus-glib nss ffmpeg
        )
        if needs_sof_firmware "$pci_info" "$loaded_modules" "$virt_type"; then
            pkgs+=(sof-firmware)
        fi
    fi
    if [[ ${#selected_roles[@]} -gt 0 ]]; then
        local -a role_pkgs=()
        mapfile -t role_pkgs < <(resolve_roles_packages "$gpu_vendors" "${selected_roles[@]}")
        pkgs+=("${role_pkgs[@]}")
    fi

    # Ensure active pacman mirrors exist before pacstrap
    if ! grep -qE '^\s*Server\s*=' /etc/pacman.d/mirrorlist 2>/dev/null; then
        mkdir -p /etc/pacman.d
        cat >/etc/pacman.d/mirrorlist <<'MIRRORS'
Server = https://fastly.mirror.pkgbuild.com/$repo/os/$arch
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
Server = https://mirrors.kernel.org/archlinux/$repo/os/$arch
MIRRORS
    fi

    # Ensure live ISO pacman keyring is writable, initialized, and populated
    ensure_pacman_keyring

    # Deduplicate package list
    local -a unique_pkgs=()
    mapfile -t unique_pkgs < <(printf '%s\n' "${pkgs[@]}" | sort -u)
    pacstrap -K /mnt "${unique_pkgs[@]}"

    ui_phase 3 7 "Generating fstab..."
    log "Configuring snapper subvolume (if btrfs) and generating fstab"
    if [[ "$fs" == "btrfs" ]]; then
        arch-chroot /mnt snapper --no-dbus -c root create-config /
        btrfs subvolume delete /mnt/.snapshots
        mkdir -p /mnt/.snapshots
        mount -o "${btrfs_opts},subvol=@snapshots" "$root_dev" /mnt/.snapshots
        chmod 750 /mnt/.snapshots
    fi
    genfstab -U /mnt >>/mnt/etc/fstab
    # Remove pinned subvolid= so Btrfs @ rollbacks boot the restored subvolume.
    sed -i -E 's/subvolid=[0-9]+,//g' /mnt/etc/fstab

    ui_phase 4 7 "Configuring system and role profiles..."
    log "Configuring target system"
    if [[ -d /etc/novaarch ]]; then
        cp -a /etc/novaarch /mnt/etc/novaarch
    fi
    mkdir -p /mnt/usr/local/bin
    local tool
    for tool in novaarch-role novaarch-snapshot novaarch-security novaarch-update novaarch-hyprland-session \
        novaarch-shell novaarch-plugin novaarch-bar novaarch-osd novaarch-wallpaper novaarch-trigger novaarch-omarchy-shim; do
        if [[ -f "/usr/local/bin/${tool}" ]]; then
            install -m 755 "/usr/local/bin/${tool}" "/mnt/usr/local/bin/${tool}"
        fi
    done
    if [[ -x /mnt/usr/local/bin/novaarch-omarchy-shim ]]; then
        /mnt/usr/local/bin/novaarch-omarchy-shim --install-links /mnt/usr/local/bin
    fi
    if [[ -d /usr/share/novaarch/omarchy-compat ]]; then
        mkdir -p /mnt/usr/share/novaarch
        rm -rf /mnt/usr/share/novaarch/omarchy-compat
        cp -a /usr/share/novaarch/omarchy-compat /mnt/usr/share/novaarch/omarchy-compat
    fi
    if [[ -d /usr/share/novaarch/dotfiles ]]; then
        mkdir -p /mnt/usr/share/novaarch
        rm -rf /mnt/usr/share/novaarch/dotfiles
        cp -a /usr/share/novaarch/dotfiles /mnt/usr/share/novaarch/dotfiles
    fi
    if [[ -d /usr/share/novaarch/themes ]]; then
        mkdir -p /mnt/usr/share/novaarch
        rm -rf /mnt/usr/share/novaarch/themes
        cp -a /usr/share/novaarch/themes /mnt/usr/share/novaarch/themes
    fi
    if [[ -d /usr/share/novaarch/wallpapers ]]; then
        mkdir -p /mnt/usr/share/novaarch
        rm -rf /mnt/usr/share/novaarch/wallpapers
        cp -a /usr/share/novaarch/wallpapers /mnt/usr/share/novaarch/wallpapers
    fi

    mkdir -p /mnt/var/lib/novaarch
    : >/mnt/var/lib/novaarch/system-manifest.sha256
    if [[ -f /mnt/etc/novaarch/roles.sh ]]; then
        printf '/etc/novaarch/roles.sh\t%s\n' "$(sha256sum /mnt/etc/novaarch/roles.sh | awk '{print $1}')" \
            >>/mnt/var/lib/novaarch/system-manifest.sha256
    fi
    for tool in novaarch-role novaarch-snapshot novaarch-security novaarch-update novaarch-hyprland-session \
        novaarch-shell novaarch-plugin novaarch-bar novaarch-osd novaarch-wallpaper novaarch-trigger novaarch-omarchy-shim; do
        if [[ -f "/mnt/usr/local/bin/${tool}" ]]; then
            printf '/usr/local/bin/%s\t%s\n' "$tool" "$(sha256sum "/mnt/usr/local/bin/${tool}" | awk '{print $1}')" \
                >>/mnt/var/lib/novaarch/system-manifest.sha256
        fi
    done

    mkdir -p /mnt/etc/novaarch
    cat >/mnt/etc/novaarch/profiles.conf <<PROF
NOVAARCH_REPO="https://github.com/The-darknova/nova-arch.git"
NOVAARCH_BRANCH="main"
NOVAARCH_BOOT_MODE="${boot_mode}"
NOVAARCH_KERNEL="${kernel}"
NOVAARCH_FS="${fs}"
NOVAARCH_DE="${de}"
NOVAARCH_INSTALLED_ROLES=(${selected_roles[*]})
PROF

    arch-chroot /mnt env \
        BOOT_MODE="$boot_mode" \
        DISK="$disk" \
        HOSTNAME="$hostname" \
        USERNAME="$username" \
        TIMEZONE="$timezone" \
        KEYMAP="$keymap" \
        KERNEL="$kernel" \
        FS="$fs" \
        DE="$de" \
        SNAP_LIMIT="$snap_limit" \
        USE_LUKS="$use_luks" \
        HAS_NVIDIA="$has_nvidia" \
        GPU_VENDORS="$gpu_vendors" \
        ROLES="${selected_roles[*]}" \
        PART_ROOT="$part_root" \
        /bin/bash -euo pipefail <<'CHROOT_EOF'
printf '%s\n' "$HOSTNAME" >/etc/hostname
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc 2>/dev/null || true

sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
printf 'LANG=en_US.UTF-8\n' >/etc/locale.conf
printf 'KEYMAP=%s\n' "$KEYMAP" >/etc/vconsole.conf

sed -i 's/^#Color/Color/' /etc/pacman.conf
sed -i 's/^#ParallelDownloads = .*/ParallelDownloads = 5/' /etc/pacman.conf

useradd -m -G wheel -s /bin/zsh "$USERNAME"
printf '%%wheel ALL=(ALL:ALL) ALL\n' >/etc/sudoers.d/10-wheel
chmod 440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel

mkdir -p /etc/zsh
cat >/etc/zsh/zshenv <<'ZSHENV'
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
ZSHENV

systemctl enable NetworkManager paccache.timer ufw linux-modules-cleanup.service systemd-oomd.service
if [[ "$BOOT_MODE" == "uefi" ]]; then
    systemctl enable systemd-boot-update.service
fi
if [[ "$DE" == "hyprland" ]]; then
    systemctl enable bluetooth.service tlp.service avahi-daemon.service cups.socket 2>/dev/null || true
    if [[ -f /etc/nsswitch.conf ]] && ! grep -q 'mdns_minimal' /etc/nsswitch.conf; then
        sed -i 's/\bresolve\b/mdns_minimal [NOTFOUND=return] resolve/' /etc/nsswitch.conf
    fi
fi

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

if [[ "$USE_LUKS" == "yes" ]]; then
    ROOT_UUID=$(cryptsetup luksUUID "$PART_ROOT" 2>/dev/null || blkid -p -s UUID -o value "$PART_ROOT")
else
    ROOT_UUID=$(blkid -p -s UUID -o value "$PART_ROOT")
fi
if [[ -z "$ROOT_UUID" ]]; then
    printf 'Error: could not determine UUID for root partition %s\n' "$PART_ROOT" >&2
    exit 1
fi
KERNEL_EXTRA_OPTS=""
if [[ "$USE_LUKS" == "yes" ]]; then
    if grep -Eq '^HOOKS=.*\bsystemd\b' /etc/mkinitcpio.conf; then
        grep -Eq '^HOOKS=.*\bsd-encrypt\b' /etc/mkinitcpio.conf || \
            sed -i '/^HOOKS=/s/\bfilesystems\b/sd-encrypt filesystems/' /etc/mkinitcpio.conf
        KERNEL_EXTRA_OPTS="rd.luks.name=${ROOT_UUID}=cryptroot"
        BOOT_OPTS="${KERNEL_EXTRA_OPTS} root=/dev/mapper/cryptroot rw"
    else
        grep -Eq '^HOOKS=.*\bencrypt\b' /etc/mkinitcpio.conf || \
            sed -i '/^HOOKS=/s/\bfilesystems\b/encrypt filesystems/' /etc/mkinitcpio.conf
        KERNEL_EXTRA_OPTS="cryptdevice=UUID=${ROOT_UUID}:cryptroot"
        BOOT_OPTS="${KERNEL_EXTRA_OPTS} root=/dev/mapper/cryptroot rw"
    fi
else
    BOOT_OPTS="root=UUID=${ROOT_UUID} rw"
fi

if [[ "$FS" == "btrfs" ]]; then
    BOOT_OPTS+=" rootflags=subvol=@"
fi
if [[ "$HAS_NVIDIA" == "yes" ]]; then
    KERNEL_EXTRA_OPTS="${KERNEL_EXTRA_OPTS:+${KERNEL_EXTRA_OPTS} }nvidia_drm.modeset=1 nvidia_drm.fbdev=1"
    BOOT_OPTS+=" nvidia_drm.modeset=1 nvidia_drm.fbdev=1"
fi
if [[ " $ROLES " == *" hardening "* ]]; then
    KERNEL_EXTRA_OPTS="${KERNEL_EXTRA_OPTS:+${KERNEL_EXTRA_OPTS} }apparmor=1 security=apparmor lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
    BOOT_OPTS+=" apparmor=1 security=apparmor lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
fi

mkinitcpio -P

if [[ "$BOOT_MODE" == "uefi" ]]; then
    bootctl install || bootctl --no-variables install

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
else
    if grep -q '^GRUB_TIMEOUT=' /etc/default/grub; then
        sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' /etc/default/grub
    else
        printf 'GRUB_TIMEOUT=3\n' >>/etc/default/grub
    fi
    if grep -q '^GRUB_CMDLINE_LINUX=' /etc/default/grub; then
        sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${KERNEL_EXTRA_OPTS}\"|" /etc/default/grub
    else
        printf 'GRUB_CMDLINE_LINUX="%s"\n' "$KERNEL_EXTRA_OPTS" >>/etc/default/grub
    fi
    grub-install --target=i386-pc --recheck "$DISK"
    grub-mkconfig -o /boot/grub/grub.cfg
fi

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

if [[ -n "$ROLES" && -f /etc/novaarch/roles.sh ]]; then
    # shellcheck disable=SC1091
    source /etc/novaarch/roles.sh
    for role in $ROLES; do
        apply_role_config "$role" "$USERNAME" "$GPU_VENDORS"
    done
fi
CHROOT_EOF

    # Set passwords outside the heredoc via stdin pipe (never in argv or files)
    printf '%s:%s\n' "$username" "$user_pass" | arch-chroot /mnt chpasswd
    printf 'root:%s\n' "$user_pass" | arch-chroot /mnt chpasswd
    unset user_pass

    # Provision optional SSH public key
    if [[ -n "$ssh_pubkey" ]]; then
        log "Provisioning SSH authorized_keys for $username"
        local resolved_key="$ssh_pubkey"
        if [[ "$ssh_pubkey" == github:* ]]; then
            local gh_user="${ssh_pubkey#github:}"
            resolved_key=$(curl -fsSL --max-time 10 "https://github.com/${gh_user}.keys" || true)
        fi
        if [[ -n "$resolved_key" ]]; then
            mkdir -p "/mnt/home/${username}/.ssh"
            printf '%s\n' "$resolved_key" >"/mnt/home/${username}/.ssh/authorized_keys"
            chmod 700 "/mnt/home/${username}/.ssh"
            chmod 600 "/mnt/home/${username}/.ssh/authorized_keys"
            arch-chroot /mnt chown -R "${username}:${username}" "/home/${username}/.ssh"
        else
            echo "Warning: could not fetch SSH public key; configure ~/.ssh/authorized_keys after reboot." >&2
        fi
    fi

    ui_phase 5 7 "Applying desktop dotfiles..."
    if [[ "$de" == "hyprland" && -x /mnt/usr/share/novaarch/dotfiles/install.sh ]]; then
        log "Applying bundled Nova Arch dotfiles"
        if ! arch-chroot /mnt runuser -u "$username" -- env \
            HOME="/home/${username}" \
            USER="$username" \
            LOGNAME="$username" \
            XDG_CONFIG_HOME="/home/${username}/.config" \
            XDG_STATE_HOME="/home/${username}/.local/state" \
            /usr/share/novaarch/dotfiles/install.sh; then
            echo "Warning: bundled dotfiles setup failed; you can retry with /usr/share/novaarch/dotfiles/install.sh." >&2
            log "Warning: bundled dotfiles setup failed"
        fi
    fi

    if [[ -n "$dotfiles_repo" ]]; then
        log "Cloning custom dotfiles override from $dotfiles_repo"
        # shellcheck disable=SC2016
        if ! arch-chroot /mnt runuser -u "$username" -- env \
            HOME="/home/${username}" \
            USER="$username" \
            LOGNAME="$username" \
            XDG_CONFIG_HOME="/home/${username}/.config" \
            XDG_STATE_HOME="/home/${username}/.local/state" \
            DOTFILES_REPO="$dotfiles_repo" \
            bash -euo pipefail -c '
            cd "$HOME"
            git clone --depth=1 "$DOTFILES_REPO" "$HOME/.dotfiles"
            if [[ -x "$HOME/.dotfiles/install.sh" ]]; then
                "$HOME/.dotfiles/install.sh"
            elif [[ -d "$HOME/.dotfiles/.config" ]]; then
                mkdir -p "$HOME/.config"
                cp -rn "$HOME/.dotfiles/.config/"* "$HOME/.config/"
            fi
        '; then
            echo "Warning: dotfiles setup failed; you can retry from ~/.dotfiles after reboot." >&2
            log "Warning: dotfiles setup failed"
        fi
    fi

    # Write a clean starter .zshrc if dotfiles did not provide one
    if [[ ! -f "/mnt/home/${username}/.zshrc" ]]; then
        cat >"/mnt/home/${username}/.zshrc" <<'ZSHRC'
HISTFILE="$HOME/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS SHARE_HISTORY

autoload -Uz compinit && compinit

command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh)"
command -v direnv >/dev/null 2>&1 && eval "$(direnv hook zsh)"
ZSHRC
        arch-chroot /mnt chown "${username}:${username}" "/home/${username}/.zshrc"
    fi

    ui_phase 6 7 "Configuring login manager and desktop extras..."
    if [[ "$de" == "hyprland" ]]; then
        log "Configuring greetd + tuigreet"
        mkdir -p /mnt/etc/greetd
        cat >/mnt/etc/greetd/config.toml <<'GREETD'
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --cmd /usr/local/bin/novaarch-hyprland-session"
user = "greeter"
GREETD

        if [[ -f /mnt/etc/pam.d/greetd ]]; then
            grep -q "pam_fprintd.so" /mnt/etc/pam.d/greetd || \
                sed -i '/^auth[[:space:]]\+include[[:space:]]\+system-local-login/i auth       sufficient   pam_fprintd.so' /mnt/etc/pam.d/greetd
            grep -q "auth.*pam_gnome_keyring.so" /mnt/etc/pam.d/greetd || \
                sed -i '/^auth[[:space:]]\+include[[:space:]]\+system-local-login/a auth       optional     pam_gnome_keyring.so' /mnt/etc/pam.d/greetd
            grep -q "session.*pam_gnome_keyring.so" /mnt/etc/pam.d/greetd || \
                printf 'session    optional     pam_gnome_keyring.so auto_start\n' >>/mnt/etc/pam.d/greetd
        fi

        arch-chroot /mnt runuser -u "$username" -- env \
            HOME="/home/${username}" \
            xdg-user-dirs-update || true

        arch-chroot /mnt systemctl enable greetd

        echo "Installing Zen Browser (zen-browser-bin)..."
        log "Installing zen-browser-bin from AUR"
        if ! {
            arch-chroot /mnt pacman -S --needed --noconfirm base-devel git
            arch-chroot /mnt runuser -u "$username" -- env \
                HOME="/home/${username}" \
                USER="$username" \
                LOGNAME="$username" \
                XDG_CONFIG_HOME="/home/${username}/.config" \
                XDG_STATE_HOME="/home/${username}/.local/state" \
                bash -euo pipefail -c \
                'rm -rf /tmp/zen-browser-bin && git clone --depth=1 https://aur.archlinux.org/zen-browser-bin.git /tmp/zen-browser-bin && cd /tmp/zen-browser-bin && makepkg --noconfirm'
            arch-chroot /mnt bash -euo pipefail -c \
                'find /tmp/zen-browser-bin -maxdepth 1 -name "*.pkg.tar.*" ! -name "*-debug-*" -exec pacman -U --noconfirm {} + && rm -rf /tmp/zen-browser-bin'
        }; then
            echo "Warning: zen-browser-bin install failed; falling back to chromium as default browser." >&2
            log "Warning: zen-browser-bin install failed; falling back to chromium"
        fi

        local default_browser_bin="chromium"
        local default_browser_desktop="chromium.desktop"
        if [[ -x /mnt/usr/bin/zen-browser ]]; then
            default_browser_bin="zen-browser"
            default_browser_desktop="zen.desktop"
        fi

        if grep -q '^BROWSER=' /mnt/etc/environment 2>/dev/null; then
            sed -i "s|^BROWSER=.*|BROWSER=${default_browser_bin}|" /mnt/etc/environment
        else
            printf 'BROWSER=%s\n' "$default_browser_bin" >>/mnt/etc/environment
        fi
        if grep -q '^OMARCHY_PATH=' /mnt/etc/environment 2>/dev/null; then
            sed -i 's|^OMARCHY_PATH=.*|OMARCHY_PATH=/usr/share/novaarch/omarchy-compat|' /mnt/etc/environment
        else
            printf 'OMARCHY_PATH=/usr/share/novaarch/omarchy-compat\n' >>/mnt/etc/environment
        fi

        mkdir -p "/mnt/home/${username}/.config/omarchy/plugins" "/mnt/home/${username}/.local/state/omarchy/current/theme" "/mnt/home/${username}/Pictures/Wallpapers"
        if [[ ! -f "/mnt/home/${username}/.local/state/omarchy/current/theme/colors.toml" && -f /mnt/usr/share/novaarch/omarchy-compat/default/theme/colors.toml ]]; then
            cp /mnt/usr/share/novaarch/omarchy-compat/default/theme/colors.toml "/mnt/home/${username}/.local/state/omarchy/current/theme/colors.toml"
        fi
        if [[ ! -f "/mnt/home/${username}/.local/state/omarchy/current/theme/shell.toml" && -f /mnt/usr/share/novaarch/omarchy-compat/default/theme/shell.toml ]]; then
            cp /mnt/usr/share/novaarch/omarchy-compat/default/theme/shell.toml "/mnt/home/${username}/.local/state/omarchy/current/theme/shell.toml"
        fi
        if [[ ! -e "/mnt/home/${username}/.local/state/omarchy/current/background" && -f /mnt/usr/share/novaarch/wallpapers/01-zero-day.jpg ]]; then
            ln -sfn /usr/share/novaarch/wallpapers/01-zero-day.jpg "/mnt/home/${username}/.local/state/omarchy/current/background"
        fi
        arch-chroot /mnt chown -R "${username}:${username}" "/home/${username}/.local/state/omarchy"

        for pam_f in omarchy-lock-password omarchy-lock-fingerprint; do
            if [[ -f "/mnt/usr/share/novaarch/omarchy-compat/default/pam/${pam_f}" && ! -f "/mnt/etc/pam.d/${pam_f}" ]]; then
                install -m 644 "/mnt/usr/share/novaarch/omarchy-compat/default/pam/${pam_f}" "/mnt/etc/pam.d/${pam_f}"
            fi
        done

        mkdir -p "/mnt/home/${username}/.config"
        cat >"/mnt/home/${username}/.config/mimeapps.list" <<MIME
[Default Applications]
text/html=${default_browser_desktop}
x-scheme-handler/http=${default_browser_desktop}
x-scheme-handler/https=${default_browser_desktop}
x-scheme-handler/about=${default_browser_desktop}
x-scheme-handler/unknown=${default_browser_desktop}
application/xhtml+xml=${default_browser_desktop}
MIME
        arch-chroot /mnt chown -R "${username}:${username}" "/home/${username}/.config"

        if [[ "$install_flea" == "yes" ]]; then
            echo "Installing Flea file manager..."
            log "Installing Flea file manager"
            if ! arch-chroot /mnt runuser -u "$username" -- env \
                HOME="/home/${username}" \
                USER="$username" \
                LOGNAME="$username" \
                XDG_CONFIG_HOME="/home/${username}/.config" \
                XDG_STATE_HOME="/home/${username}/.local/state" \
                bash -euo pipefail -c \
                'curl -fsSL https://raw.githubusercontent.com/thisisgm/flea/main/packaging/install.sh | bash'; then
                echo "Warning: Flea install failed; you can install it after reboot." >&2
                log "Warning: Flea install failed"
            fi
        fi
    fi

    ui_phase 7 7 "Bootstrapping AUR helper (if selected)..."
    if [[ "$install_yay" == "yes" ]]; then
        log "Bootstrapping yay-bin"
        if ! {
            arch-chroot /mnt pacman -S --needed --noconfirm base-devel git
            arch-chroot /mnt runuser -u "$username" -- env \
                HOME="/home/${username}" \
                USER="$username" \
                LOGNAME="$username" \
                XDG_CONFIG_HOME="/home/${username}/.config" \
                XDG_STATE_HOME="/home/${username}/.local/state" \
                bash -euo pipefail -c \
                'rm -rf /tmp/yay-bin && git clone --depth=1 https://aur.archlinux.org/yay-bin.git /tmp/yay-bin && cd /tmp/yay-bin && makepkg --noconfirm'
            arch-chroot /mnt bash -euo pipefail -c \
                'find /tmp/yay-bin -maxdepth 1 -name "*.pkg.tar.*" ! -name "*-debug-*" -exec pacman -U --noconfirm {} + && rm -rf /tmp/yay-bin'
        }; then
            echo "Warning: yay-bin bootstrap failed; you can install it after reboot." >&2
            log "Warning: yay-bin bootstrap failed"
        fi
    fi

    # Point /etc/resolv.conf at systemd-resolved stub when base-tech enabled it.
    if [[ -f /mnt/etc/NetworkManager/conf.d/10-dns-systemd-resolved.conf ]]; then
        ln -sf ../run/systemd/resolve/stub-resolv.conf /mnt/etc/resolv.conf
    fi

    umount -R /mnt
    if [[ "$use_luks" == "yes" && -e /dev/mapper/cryptroot ]]; then
        cryptsetup close cryptroot
    fi
    CLEANUP_ACTIVE=0
    log "Installation completed successfully"

    local done_msg="Installation complete!\n\nPost-install tools:\n  novaarch-update\n  novaarch-role list\n  novaarch-snapshot list\n  novaarch-security status\n  novaarch-plugin list\n  novaarch-bar position"
    if [[ "$de" == "hyprland" ]]; then
        done_msg+="\n\nRun 'fprintd-enroll' to register your fingerprint."
    fi

    if [[ "$NON_INTERACTIVE" -eq 0 ]]; then
        ui_init_colors
        ui_calc_layout
        clear 2>/dev/null || true
        ui_vpad 18
        gum style --border double --border-foreground "$C_GREEN" \
            --padding "1 3" --align center --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
            "$(gum style --foreground "$C_GREEN" --bold "NOVA ARCH INSTALLED SUCCESSFULLY")" \
            "" \
            "$(gum style --foreground "$C_TEXT" "Post-install management commands:")" \
            "$(gum style --foreground "$C_CYAN" "novaarch-update   |   novaarch-role list")" \
            "$(gum style --foreground "$C_CYAN" "novaarch-snapshot |   novaarch-security")"
        if [[ "$de" == "hyprland" ]]; then
            printf '\n'
            gum style --foreground "$C_MUTED" --align center --width "$UI_BOX_W" --margin "0 $UI_PAD_L" \
                "Tip: run 'fprintd-enroll' after login to register your fingerprint."
        fi
        printf '\n'
        if gum confirm --default=true \
            --padding "0 $UI_INNER_PAD" \
            --prompt.foreground "$C_TEXT" \
            --selected.background "$C_SEL_BG" \
            --selected.foreground "$C_SEL_FG" \
            --affirmative="Reboot Now" \
            --negative="Drop to Shell" \
            "Reboot into Nova Arch now?"; then
            reboot
        fi
    else
        printf '%b\n' "$done_msg"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
