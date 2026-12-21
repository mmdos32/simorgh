#!/usr/bin/env bash
set -euo pipefail
locale-gen
useradd -m -G wheel -s /bin/bash simorgh || true
passwd -d simorgh
passwd -d root
systemctl enable NetworkManager.service
