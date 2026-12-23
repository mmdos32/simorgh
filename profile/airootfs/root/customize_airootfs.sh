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
systemctl enable simorgh-evidence.service
systemctl mask plymouth-quit-wait.service || true
systemctl set-default graphical.target
