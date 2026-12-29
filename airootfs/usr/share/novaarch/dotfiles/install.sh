#!/usr/bin/env bash
set -euo pipefail

# Installs my-arch-dotfiles as conflict-free SHA-256 managed copies.
# - Unmodified files update silently when upstream changes.
# - User-edited files are NEVER overwritten; upstream versions are saved as <file>.novaarch-new.
# - User-owned override files (local.lua, local.conf, local.css, protected-windows.local.conf)
#   are seeded once and never touched again (even with --force).

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_ROOT="${XDG_STATE_HOME:-$HOME/.local/state}/novaarch"
STATE_DIR="${STATE_ROOT}/current"
MANIFEST="${STATE_ROOT}/dotfiles-manifest.sha256"
FORCE=0

for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        -h|--help)
            printf 'Usage: %s [--force]\n' "$(basename "$0")"
            exit 0
            ;;
        *)
            printf 'Error: unknown option "%s"\n' "$arg" >&2
            exit 1
            ;;
    esac
done

mkdir -p "$CONFIG_HOME" "$STATE_DIR"

manifest_get_hash() {
    local manifest="$1"
    local dst="$2"
    [[ -f "$manifest" ]] || return 0
    awk -F'\t' -v p="$dst" '$1 == p { print $2; exit }' "$manifest"
}

manifest_set_hash() {
    local manifest="$1"
    local dst="$2"
    local hash="$3"
    local dir tmp
    dir="$(dirname "$manifest")"
    mkdir -p "$dir"
    tmp=$(mktemp "${dir}/.manifest.XXXXXX")
    if [[ -f "$manifest" ]]; then
        awk -F'\t' -v p="$dst" '$1 != p { print }' "$manifest" >"$tmp"
    fi
    printf '%s\t%s\n' "$dst" "$hash" >>"$tmp"
    mv "$tmp" "$manifest"
}

sync_managed_file() {
    local src="$1"
    local dst="$2"
    local mode="$3"
    local manifest="$4"
    local force="${5:-0}"
    local legacy_symlink_root="${6:-}"

    local src_hash recorded_hash dst_hash new_hash
    src_hash=$(sha256sum "$src" | awk '{print $1}')
    recorded_hash=$(manifest_get_hash "$manifest" "$dst")

    if [[ -L "$dst" && -n "$legacy_symlink_root" ]]; then
        local link_target root_real
        link_target=$(readlink -f "$dst" 2>/dev/null || true)
        root_real=$(readlink -f "$legacy_symlink_root" 2>/dev/null || true)
        if [[ -n "$link_target" && -n "$root_real" && "$link_target" == "$root_real/"* ]]; then
            rm -f "$dst"
        fi
    fi

    if [[ ! -e "$dst" || "$force" -eq 1 ]]; then
        mkdir -p "$(dirname "$dst")"
        install -m "$mode" "$src" "$dst"
        rm -f "${dst}.novaarch-new"
        manifest_set_hash "$manifest" "$dst" "$src_hash"
        return 0
    fi

    dst_hash=$(sha256sum "$dst" | awk '{print $1}')
    if [[ "$dst_hash" == "$src_hash" ]]; then
        rm -f "${dst}.novaarch-new"
        manifest_set_hash "$manifest" "$dst" "$src_hash"
        return 0
    fi

    if [[ -n "$recorded_hash" && "$dst_hash" == "$recorded_hash" ]]; then
        install -m "$mode" "$src" "$dst"
        rm -f "${dst}.novaarch-new"
        manifest_set_hash "$manifest" "$dst" "$src_hash"
        printf 'Updated %s\n' "$dst"
        return 0
    fi

    if [[ -z "$recorded_hash" ]]; then
        manifest_set_hash "$manifest" "$dst" "USER_EDITED"
    fi
    if [[ "$recorded_hash" != "$src_hash" ]]; then
        new_hash=""
        if [[ -f "${dst}.novaarch-new" ]]; then
            new_hash=$(sha256sum "${dst}.novaarch-new" | awk '{print $1}')
        fi
        if [[ "$new_hash" != "$src_hash" ]]; then
            install -m "$mode" "$src" "${dst}.novaarch-new"
            printf 'Preserved user-edited %s (upstream saved as %s.novaarch-new)\n' "$dst" "$dst"
        fi
    fi
}

seed_local_override() {
    local dst="$1"
    local content="$2"
    if [[ ! -e "$dst" ]]; then
        mkdir -p "$(dirname "$dst")"
        printf '%s\n' "$content" >"$dst"
    fi
}

# Migrate legacy directory symlinks pointing into $DOTFILES_DIR to real directories
dotfiles_real=$(readlink -f "$DOTFILES_DIR")
for item in "$DOTFILES_DIR/.config/"*; do
    [[ -e "$item" ]] || continue
    name="$(basename "$item")"
    target="$CONFIG_HOME/$name"
    if [[ -L "$target" ]]; then
        link_target=$(readlink -f "$target" 2>/dev/null || true)
        if [[ -n "$link_target" && "$link_target" == "$dotfiles_real/"* ]]; then
            rm -f "$target"
        fi
    fi
    if [[ -d "$item" ]]; then
        mkdir -p "$target"
        while IFS= read -r -d '' src_file; do
            rel="${src_file#"$item"/}"
            sync_managed_file "$src_file" "$target/$rel" 0644 "$MANIFEST" "$FORCE" "$DOTFILES_DIR"
        done < <(find "$item" -type f -print0)
    else
        sync_managed_file "$item" "$target" 0644 "$MANIFEST" "$FORCE" "$DOTFILES_DIR"
    fi
done

# Runtime theme symlinks for waybar and wofi
ln -sfn "$STATE_DIR/waybar-theme.css" "$CONFIG_HOME/waybar/theme.css"
ln -sfn "$STATE_DIR/wofi-theme.css" "$CONFIG_HOME/wofi/theme.css"

# Seed user-owned override files once (never overwritten by updates or --force)
seed_local_override "$CONFIG_HOME/hypr/local.lua" \
    "-- User-owned Hyprland overrides (loaded last, never overwritten by updates)."
seed_local_override "$CONFIG_HOME/ghostty/local.conf" \
    "# User-owned Ghostty overrides (loaded last, never overwritten by updates)."
seed_local_override "$CONFIG_HOME/kitty/local.conf" \
    "# User-owned Kitty overrides (loaded last, never overwritten by updates)."
seed_local_override "$CONFIG_HOME/waybar/local.css" \
    "/* User-owned Waybar CSS overrides (loaded last, never overwritten by updates). */"
seed_local_override "$CONFIG_HOME/wofi/local.css" \
    "/* User-owned Wofi CSS overrides (loaded last, never overwritten by updates). */"
seed_local_override "$CONFIG_HOME/novaarch/protected-windows.local.conf" \
    "# User-owned protected window patterns (never overwritten by updates)."

if [[ -d "$DOTFILES_DIR/bin" ]]; then
    mkdir -p "$HOME/.local/bin"
    for script in "$DOTFILES_DIR/bin/"*; do
        [[ -f "$script" ]] || continue
        name="$(basename "$script")"
        sync_managed_file "$script" "$HOME/.local/bin/$name" 0755 "$MANIFEST" "$FORCE" "$DOTFILES_DIR"
    done
fi

# Initialize default theme state files (zero-day) without requiring a live Wayland session.
if [[ -x "$HOME/.local/bin/novaarch-theme" ]]; then
    "$HOME/.local/bin/novaarch-theme" --init
fi

if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f >/dev/null 2>&1 || true
fi

echo "Dotfiles synced successfully."
