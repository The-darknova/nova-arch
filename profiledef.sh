#!/usr/bin/env bash
# shellcheck disable=SC2034

iso_name="novaarch"
iso_label="NOVAARCH_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="Nova Arch"
iso_application="Nova Arch Live/Install ISO"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux' 'uefi.systemd-boot')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/root/install.sh"]="0:0:755"
  ["/usr/local/bin/novaarch-role"]="0:0:755"
  ["/usr/local/bin/novaarch-snapshot"]="0:0:755"
  ["/usr/local/bin/novaarch-security"]="0:0:755"
  ["/usr/local/bin/novaarch-update"]="0:0:755"
  ["/usr/local/bin/novaarch-hyprland-session"]="0:0:755"
  ["/usr/local/bin/novaarch-shell"]="0:0:755"
  ["/usr/local/bin/novaarch-plugin"]="0:0:755"
  ["/usr/local/bin/novaarch-bar"]="0:0:755"
  ["/usr/local/bin/novaarch-osd"]="0:0:755"
  ["/usr/local/bin/novaarch-wallpaper"]="0:0:755"
  ["/usr/local/bin/novaarch-trigger"]="0:0:755"
  ["/usr/local/bin/novaarch-omarchy-shim"]="0:0:755"
  ["/usr/share/novaarch/dotfiles/install.sh"]="0:0:755"
)
