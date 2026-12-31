#!/usr/bin/env bash
# shellcheck disable=SC2034
iso_name="simorgh"
iso_label="SIMORGH_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="Simorgh <https://github.com/mmdos32/simorgh>"
iso_application="Simorgh Live"
# ISO file name carries the system version (repo-root VERSION,
# the single source) plus the build date:
# simorgh-<version>-<YYYY.MM.DD>-x86_64.iso
_simorgh_version="$(cat "$(dirname "${BASH_SOURCE[0]}")/../VERSION" 2>/dev/null || echo 0.4.2.1)"
iso_version="${_simorgh_version}-$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="simorgh"
buildmodes=('iso')
bootmodes=('uefi.grub')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers.d/simorgh"]="0:0:440"
  ["/root"]="0:0:750"
  ["/root/customize_airootfs.sh"]="0:0:755"
  ["/usr/local/bin/simorgh-boot-test.sh"]="0:0:755"
  ["/usr/local/bin/simorgh-installer"]="0:0:755"
  ["/usr/local/bin/simorgh-install-cleanup.sh"]="0:0:755"
  ["/usr/local/bin/simorgh-install-test.py"]="0:0:755"
  ["/usr/local/bin/simorgh-snapper-setup.sh"]="0:0:755"
  ["/usr/bin/simorgh-rollback"]="0:0:755"
  ["/usr/bin/simorgh-apply-branding"]="0:0:755"
  ["/etc/skel/Desktop/install-simorgh.desktop"]="0:0:755"
)
