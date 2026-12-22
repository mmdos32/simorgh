#!/usr/bin/env bash
# Build paru from the AUR as a non-root user into localrepo/ (build-time only
# repo; installed systems never see it). Run on Arch / in the CI container.
# Env: SNAPSHOT=YYYY/MM/DD pins the Arch snapshot mirror for build deps.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p localrepo
if ls localrepo/paru-*.pkg.tar.zst >/dev/null 2>&1; then
  echo "paru already built, reusing localrepo cache"
else
  if [ -n "${SNAPSHOT:-}" ]; then
    printf 'Server = https://archive.archlinux.org/repos/%s/$repo/os/$arch\n' "$SNAPSHOT" > /etc/pacman.d/mirrorlist
  fi
  pacman -Sy --noconfirm --needed base-devel git sudo
  id builder >/dev/null 2>&1 || useradd -m builder
  echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
  chmod 440 /etc/sudoers.d/builder
  rm -rf /tmp/paru-build
  su builder -c '
    set -euo pipefail
    git clone --depth 1 https://aur.archlinux.org/paru.git /tmp/paru-build
    cd /tmp/paru-build
    makepkg --noconfirm -s
  '
  cp /tmp/paru-build/paru-*.pkg.tar.zst localrepo/
fi
cd localrepo
repo-add simorgh-local.db.tar.gz paru-*.pkg.tar.zst
ls -lh
