# Auto-launch Nova Arch interactive installer on tty1 (once per boot)
if [[ "$(tty 2>/dev/null)" == "/dev/tty1" && -z "${NOVAARCH_INSTALLER_RAN:-}" && -x /root/install.sh ]]; then
    export NOVAARCH_INSTALLER_RAN=1
    /root/install.sh || true
fi
