#!/usr/bin/env bash
# Check that every installer dependency is present in the built
# airootfs before the ISO is uploaded. A missing rsync once killed
# the install at unpackfs; never again.
# Usage: ./scripts/verify-deps.sh [work_dir]
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
WORK_DIR="${1:-work}"
ROOT="$WORK_DIR/x86_64/airootfs"
[ -d "$ROOT" ] || { echo "airootfs not found at $ROOT" >&2; exit 1; }

PKGS="calamares ckbcomp kpmcore solid kcoreaddons kconfig ki18n
kiconthemes kio polkit-qt6 polkit qt6-declarative qt6-svg qt6-wayland
yaml-cpp libpwquality boost-libs python python-yaml python-jsonschema
hwinfo rsync squashfs-tools grub efibootmgr os-prober cryptsetup lvm2
parted gptfdisk btrfs-progs dosfstools e2fsprogs xfsprogs ntfs-3g
exfatprogs f2fs-tools paru vazirmatn-fonts ydotool python-atspi
snapper snap-pac grub-btrfs inotify-tools
simorgh-welcome kirigami qqc2-desktop-style"
fail=0
for pkg in $PKGS; do
  if pacman --root "$ROOT" -Q "$pkg" >/dev/null 2>&1; then
    echo "ok   $pkg $(pacman --root "$ROOT" -Q "$pkg" | awk '{print $2}')"
  else
    echo "MISS $pkg"; fail=1
  fi
done
for bin in usr/bin/calamares usr/bin/rsync usr/bin/unsquashfs \
           usr/bin/grub-install usr/bin/efibootmgr usr/bin/cryptsetup \
           usr/local/bin/simorgh-installer \
           usr/local/bin/simorgh-install-cleanup.sh \
           usr/local/bin/simorgh-snapper-setup.sh \
           usr/bin/simorgh-rollback \
           usr/bin/simorgh-update \
           usr/bin/simorgh-doctor \
           usr/bin/simorgh-hardware \
           usr/bin/simorgh-check-updates \
           usr/bin/simorgh-apply-branding \
           usr/bin/snapper \
           usr/bin/simorgh-welcome \
           usr/share/applications/org.simorgh.welcome.desktop \
           etc/skel/.config/autostart/simorgh-welcome.desktop \
           etc/calamares/branding/simorgh/stylesheet.qss \
           etc/calamares/modules/shellprocess-snapper.conf \
           etc/calamares/settings.conf \
           etc/calamares/modules/partition.conf \
           etc/calamares/modules/mount.conf \
           etc/calamares/modules/unpackfs.conf; do
  if [ -e "$ROOT/$bin" ]; then echo "ok   /$bin"; else echo "MISS /$bin"; fail=1; fi
done
[ "$fail" -eq 0 ] && echo "DEPENDENCY CHECK PASSED" || { echo "DEPENDENCY CHECK FAILED"; exit 1; }
