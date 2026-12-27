#!/usr/bin/env bash
set -euo pipefail
locale-gen
useradd -m -G wheel,video,audio,input -s /bin/bash simorgh || true
passwd -d simorgh
passwd -d root
systemctl enable NetworkManager.service
systemctl enable sddm.service
systemctl enable bluetooth.service
systemctl enable power-profiles-daemon.service
systemctl enable simorgh-boot-test.service
# Live ISO only: Plymouth hangs the live GRUB boot (quit never finishes,
# graphical.target never reached; CI 51304365726/51309623049/51319299348).
# Mask it in the live image; simorgh-install-cleanup unmasks it for the
# installed system, where the splash works (install-test success).
systemctl mask plymouth-quit-wait.service plymouth-start.service plymouth-quit.service || true
systemctl set-default graphical.target
