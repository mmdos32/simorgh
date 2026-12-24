#!/usr/bin/env bash
# Runs INSIDE the target chroot during Calamares exec
# (shellprocess@snapper), after the packages module so snap-pac hooks
# cannot fire on the installer's own package-removal transaction
# (no Snapper config exists yet at that point, so they no-op).
#
# Sets up the Phase 4 snapshot stack on the installed system:
#   - Snapper "root" config on @, snapshots stored in the existing
#     @snapshots subvolume mounted at /.snapshots
#   - snap-pac pre/post snapshots around pacman transactions
#   - grub-btrfs snapshot submenu + grub-btrfsd daemon
#   - timeline snapshots with modest retention (see below)
#   - an "initial install" snapshot, and a regenerated grub.cfg so
#     the snapshots submenu exists from the first boot
# Layouts without the fixed subvolume set (manual partitioning) are
# skipped with a log line instead of failing the install.
set -uo pipefail
echo "simorgh-snapper-setup: configuring snapshots"

skip() {
  echo "simorgh-snapper-setup: skipping ($1)"
  rm -f /usr/local/bin/simorgh-snapper-setup.sh
  exit 0
}

[ "$(stat -f -c %T /)" = "btrfs" ] || skip "root is not btrfs"
btrfs subvolume list / 2>/dev/null | grep -q 'path @snapshots$' \
  || skip "no @snapshots subvolume"
grep -qE '[[:space:]]/\.snapshots[[:space:]]' /etc/fstab \
  || skip "no /.snapshots fstab entry"

set -e
# Snapper create-config wants to create /.snapshots itself and fails
# when @snapshots is already mounted there (the archinstall lesson).
# Unmount it, let Snapper create its nested subvolume, delete that,
# then remount @snapshots on the recreated mountpoint via fstab.
umount /.snapshots || true
rm -rf /.snapshots
snapper --no-dbus -c root create-config /
btrfs subvolume delete /.snapshots
mkdir -p /.snapshots
mount /.snapshots
# 755 (not snapper's 750): Simorgh Welcome lists snapshots as the
# normal user; with 750 it sees an empty list (pre-release test).
chmod 755 /.snapshots

# Retention: timeline snapshots are cheap (copy-on-write) and protect
# against bad config edits that no pacman transaction brackets, but
# hourly-forever would still accumulate. Keep a short hourly tail,
# a week of daily, and a few weekly/monthly. snap-pac pre/post pairs
# use the number algorithm: keep the last 10, important ones longer.
snapper --no-dbus -c root set-config \
  TIMELINE_CREATE=yes TIMELINE_CLEANUP=yes NUMBER_CLEANUP=yes \
  TIMELINE_LIMIT_HOURLY=5 TIMELINE_LIMIT_DAILY=7 \
  TIMELINE_LIMIT_WEEKLY=3 TIMELINE_LIMIT_MONTHLY=2 \
  TIMELINE_LIMIT_YEARLY=0 \
  NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=5 \
  EMPTY_PRE_POST_CLEANUP=yes \
  ALLOW_GROUPS=wheel SYNC_ACL=yes

# GRUB snapshot submenu naming + description-first entry titles, so
# entries are recognisable ("initial install", "pacman -Syu", ...).
# Note: /boot is a separate ext4 partition (GRUB cannot read
# zstd-compressed btrfs), so snapshot entries boot the CURRENT
# kernel/initramfs from /boot with the snapshot as root; kernels are
# not rolled back. linux-lts remains the fallback if modules mismatch.
GB=/etc/default/grub-btrfs/config
if [ -f "$GB" ]; then
  sed -i -E 's|^#?GRUB_BTRFS_SUBMENUNAME=.*|GRUB_BTRFS_SUBMENUNAME="Simorgh snapshots"|' "$GB"
  sed -i -E 's|^#?GRUB_BTRFS_TITLE_FORMAT=.*|GRUB_BTRFS_TITLE_FORMAT=("description" "date")|' "$GB"
fi

systemctl enable snapper-timeline.timer snapper-cleanup.timer \
  grub-btrfsd.service
# Clear GRUB recordfail after a successful boot if the unit is shipped,
# so the menu does not wait forever after the first boot.
systemctl enable grub-boot-success.timer 2>/dev/null || true
systemctl enable grub-boot-success.service 2>/dev/null || true

snapper --no-dbus -c root create --description "initial install"

# Regenerate grub.cfg now that a snapshot exists: this creates the
# snapshots submenu and /boot/grub/grub-btrfs.cfg for the first boot.
# Later snapshots are picked up by grub-btrfsd (inotify on /.snapshots).
grub-mkconfig -o /boot/grub/grub.cfg

snapper --no-dbus -c root list || true
echo "simorgh-snapper-setup: done"
rm -f /usr/local/bin/simorgh-snapper-setup.sh
