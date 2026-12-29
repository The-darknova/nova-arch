# shellcheck shell=bash
# Shared role profile definitions for Nova Arch.
# Sourced by /root/install.sh, /usr/local/bin/novaarch-role, and tests/validate.sh.

# shellcheck disable=SC2034
NOVAARCH_ROLES=(base-tech sysadmin secops devops swe ai-ml virt-lab hardening)

role_exists() {
    local target="$1"
    local r
    for r in "${NOVAARCH_ROLES[@]}"; do
        if [[ "$r" == "$target" ]]; then
            return 0
        fi
    done
    return 1
}

role_description() {
    case "$1" in
        base-tech) printf '%s\n' "Modern CLI, shell, WireGuard/Tailscale, TPM2 & Secure Boot tools" ;;
        sysadmin)  printf '%s\n' "Networking, packet capture, VPNs, Ansible, serial & disk diagnostics" ;;
        secops)    printf '%s\n' "Pentest, AppSec, forensics, YubiKey, auditd & sandboxing tools" ;;
        devops)    printf '%s\n' "Docker, rootless Podman, Kubernetes, OpenTofu, Packer & cloud CLIs" ;;
        swe)       printf '%s\n' "C/C++/Rust/Go/Python/JS toolchains, Neovim/Helix, debuggers & mise" ;;
        ai-ml)     printf '%s\n' "Local LLM & ML stack with auto NVIDIA CUDA / AMD ROCm GPU support" ;;
        virt-lab)  printf '%s\n' "QEMU/KVM, libvirt, virt-manager & OVMF for isolated lab VMs" ;;
        hardening) printf '%s\n' "Kernel/sysctl network hardening & AppArmor LSM enforcement" ;;
        *) return 1 ;;
    esac
}

role_default_state() {
    case "$1" in
        base-tech|hardening) printf 'on\n' ;;
        *) printf 'off\n' ;;
    esac
}

detect_gpu_vendors() {
    local gpu_info="$1"
    local -a vendors=()
    if grep -qiE '\bnvidia\b' <<<"$gpu_info"; then
        vendors+=(nvidia)
    fi
    if grep -qiE '\b(amd|ati|radeon)\b' <<<"$gpu_info"; then
        vendors+=(amd)
    fi
    if grep -qiE '\bintel\b' <<<"$gpu_info"; then
        vendors+=(intel)
    fi
    printf '%s\n' "${vendors[*]}"
}

role_packages() {
    local role="$1"
    local gpu_vendors="${2:-}"
    local -a pkgs=()

    case "$role" in
        base-tech)
            pkgs=(
                tmux ripgrep fd bat eza jq yq btop openssh rsync tree
                man-db tealdeer zoxide starship direnv age sops
                wireguard-tools tailscale sbctl tpm2-tss
                atuin 7zip fastfetch glow plocate whois just sshpass
                qrencode yt-dlp
            )
            ;;
        sysadmin)
            pkgs=(
                nmap tcpdump wireshark-cli wireshark-qt mtr bind iperf3
                socat openbsd-netcat ethtool iproute2 nftables openvpn
                ansible sshuttle mosh picocom lsof strace sysstat
                smartmontools nvme-cli
                remmina freerdp openconnect networkmanager-openvpn
                networkmanager-openconnect
            )
            ;;
        secops)
            pkgs=(
                nmap masscan wireshark-cli wireshark-qt mitmproxy gobuster
                sqlmap nikto john hashcat gnupg yubikey-manager pcsclite
                trivy gitleaks firejail bubblewrap audit lynis rkhunter
            )
            ;;
        devops)
            pkgs=(
                docker docker-compose docker-buildx podman distrobox
                kubectl helm k9s kubectx kind opentofu terragrunt packer
                aws-cli-v2 github-cli act xh lazydocker incus
            )
            ;;
        swe)
            pkgs=(
                base-devel clang lld cmake ninja gdb lldb valgrind perf
                neovim helix git-delta lazygit github-cli mise uv rustup
                go bun postgresql-libs sqlite valkey
                tree-sitter-cli android-tools
            )
            ;;
        ai-ml)
            pkgs=(python uv git-lfs nvtop duckdb ollama)
            if [[ " $gpu_vendors " == *" nvidia "* ]]; then
                pkgs+=(cuda cudnn nvidia-container-toolkit ollama-cuda)
            fi
            if [[ " $gpu_vendors " == *" amd "* ]]; then
                pkgs+=(rocm-hip-sdk rocm-opencl-sdk ollama-rocm)
            fi
            ;;
        virt-lab)
            pkgs=(qemu-full libvirt virt-manager dnsmasq edk2-ovmf swtpm virtiofsd)
            ;;
        hardening)
            pkgs=(apparmor)
            ;;
        *)
            return 1
            ;;
    esac

    printf '%s\n' "${pkgs[@]}"
}

resolve_roles_packages() {
    local gpu_vendors="$1"
    shift
    local -a all_pkgs=()
    local role pkg
    for role in "$@"; do
        [[ -z "$role" ]] && continue
        while IFS= read -r pkg; do
            [[ -n "$pkg" ]] && all_pkgs+=("$pkg")
        done < <(role_packages "$role" "$gpu_vendors")
    done
    if [[ ${#all_pkgs[@]} -gt 0 ]]; then
        printf '%s\n' "${all_pkgs[@]}" | sort -u
    fi
}

validate_roles() {
    local raw="$1"
    if [[ -z "$raw" ]]; then
        return 0
    fi
    if [[ ! "$raw" =~ ^[a-z0-9,\ -]+$ ]]; then
        return 1
    fi
    local normalized="${raw//,/ }"
    local token
    for token in $normalized; do
        if ! role_exists "$token"; then
            return 1
        fi
    done
    return 0
}

add_user_to_group_if_exists() {
    local username="$1"
    local group="$2"
    if [[ -n "$username" ]] && getent group "$group" >/dev/null 2>&1 && id "$username" >/dev/null 2>&1; then
        usermod -aG "$group" "$username"
    fi
}

apply_role_config() {
    local role="$1"
    local username="${2:-}"
    local gpu_vendors="${3:-}"

    case "$role" in
        base-tech)
            mkdir -p /etc/ssh/sshd_config.d
            cat >/etc/ssh/sshd_config.d/10-novaarch.conf <<'SSHD'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
MaxAuthTries 3
SSHD
            mkdir -p /etc/NetworkManager/conf.d
            cat >/etc/NetworkManager/conf.d/10-dns-systemd-resolved.conf <<'NMDNS'
[main]
dns=systemd-resolved
NMDNS
            systemctl enable systemd-resolved.service 2>/dev/null || true
            systemctl enable tailscaled.service 2>/dev/null || true
            ;;
        sysadmin)
            add_user_to_group_if_exists "$username" wireshark
            add_user_to_group_if_exists "$username" uucp
            systemctl enable sysstat.service 2>/dev/null || true
            ;;
        secops)
            add_user_to_group_if_exists "$username" wireshark
            systemctl enable pcscd.socket 2>/dev/null || true
            systemctl enable auditd.service 2>/dev/null || true
            ;;
        devops)
            add_user_to_group_if_exists "$username" docker
            add_user_to_group_if_exists "$username" incus-admin
            systemctl enable docker.service 2>/dev/null || true
            systemctl enable incus.socket 2>/dev/null || true
            if [[ -n "$username" ]]; then
                touch /etc/subuid /etc/subgid
                grep -q "^${username}:" /etc/subuid || printf '%s:100000:65536\n' "$username" >>/etc/subuid
                grep -q "^${username}:" /etc/subgid || printf '%s:100000:65536\n' "$username" >>/etc/subgid
            fi
            ;;
        swe)
            # User-space toolchains; no root daemon changes required.
            ;;
        ai-ml)
            systemctl enable ollama.service 2>/dev/null || true
            if [[ " $gpu_vendors " == *" nvidia "* ]] && command -v nvidia-ctk >/dev/null 2>&1; then
                if command -v docker >/dev/null 2>&1; then
                    nvidia-ctk runtime configure --runtime=docker >/dev/null 2>&1 || true
                fi
                mkdir -p /etc/cdi
                if [[ -e /dev/nvidia0 ]]; then
                    nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml >/dev/null 2>&1 || true
                fi
            fi
            if [[ " $gpu_vendors " == *" amd "* ]]; then
                add_user_to_group_if_exists "$username" render
                add_user_to_group_if_exists "$username" video
            fi
            ;;
        virt-lab)
            add_user_to_group_if_exists "$username" libvirt
            add_user_to_group_if_exists "$username" kvm
            systemctl enable libvirtd.service 2>/dev/null || true
            ;;
        hardening)
            mkdir -p /etc/sysctl.d
            cat >/etc/sysctl.d/99-novaarch-hardening.conf <<'SYSCTL'
# Nova Arch kernel and network hardening (VPN, container, and debugger safe)
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.kexec_load_disabled = 1
kernel.yama.ptrace_scope = 1
kernel.unprivileged_bpf_disabled = 1
net.core.bpf_jit_harden = 2

net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 2
net.ipv4.conf.default.rp_filter = 2
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.tcp_rfc1337 = 1

fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.protected_fifos = 2
fs.protected_regular = 2
SYSCTL
            systemctl enable apparmor.service 2>/dev/null || true
            ;;
        *)
            return 1
            ;;
    esac
}
