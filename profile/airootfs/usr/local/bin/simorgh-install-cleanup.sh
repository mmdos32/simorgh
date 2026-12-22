#!/usr/bin/env bash
# Runs INSIDE the target chroot during Calamares exec (shellprocess@cleanup),
# after unpackfs and before users/displaymanager/initcpiocfg.
# Removes every live-only bit so the installed system is a clean Simorgh:
# live user + autologin + passwordless sudo, evidence service, installer
# icon/launcher/config, archiso initramfs preset. Keeps paru, fonts,
# keyboard config (skel kxkbrc) and the minimal apps.
set -euo pipefail
echo "simorgh-install-cleanup: stripping live-only bits"

# SDDM autologin + live sudoers (displaymanager writes its own autologin
# config later only if the user asked for it)
rm -f /etc/sddm.conf.d/autologin.conf
rm -f /etc/sudoers.d/simorgh

# Evidence + install-test tooling
rm -f /etc/systemd/system/simorgh-evidence.service
rm -f /etc/systemd/system/graphical.target.wants/simorgh-evidence.service
rm -f /usr/local/bin/simorgh-evidence.sh
rm -f /usr/local/bin/simorgh-install-test.py

# Installer launcher, icons, config (calamares package itself is removed
# by the packages module at the end of exec)
rm -f /usr/local/bin/simorgh-installer
rm -f /usr/share/applications/simorgh-installer.desktop
rm -f /etc/skel/Desktop/install-simorgh.desktop
rm -rf /etc/calamares

# Live user (manual edit: userdel refuses while the live session runs;
# this is the target's passwd, the created user comes later and may even
# reuse the name "simorgh")
for f in /etc/passwd /etc/shadow /etc/group /etc/gshadow; do
  [ -f "$f" ] && sed -i '/^simorgh:/d' "$f"
done
rm -rf /home/simorgh

# Initramfs: replace the archiso preset/drop-in with standard
# default+fallback presets for both kernels. initcpiocfg runs after this
# and adds encrypt/lvm hooks when LUKS was chosen; mkinitcpio -P follows.
rm -f /etc/mkinitcpio.conf.d/archiso.conf
cat > /etc/mkinitcpio.conf <<'EOF'
MODULES=()
BINARIES=()
FILES=()
HOOKS=(base udev autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck)
COMPRESSION="zstd"
EOF
for k in linux linux-lts; do
  cat > "/etc/mkinitcpio.d/${k}.preset" <<EOF
ALL_kver="/boot/vmlinuz-${k}"
PRESETS=('default' 'fallback')
default_image="/boot/initramfs-${k}.img"
fallback_image="/boot/initramfs-${k}-fallback.img"
fallback_options="-S autodetect"
EOF
done

# Pacman keyring for the installed system (rolling updates from Arch repos)
pacman-key --init
pacman-key --populate archlinux

# Services (already enabled in the live image; make it explicit + default)
systemctl enable NetworkManager.service sddm.service bluetooth.service \
  power-profiles-daemon.service
systemctl set-default graphical.target

# This script is live-only too
rm -f /usr/local/bin/simorgh-install-cleanup.sh
echo "simorgh-install-cleanup: done"
