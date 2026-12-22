#!/usr/bin/env bash
# Build AUR packages (paru, vazirmatn-fonts) as a non-root user into
# localrepo/ (build-time only repo; installed systems never see it).
# vazirmatn-fonts is AUR-only on Arch, hence built here like paru.
# Run on Arch / in the CI container.
# Env: SNAPSHOT=YYYY/MM/DD pins the Arch snapshot mirror for build deps.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p localrepo
AUR_PKGS=(paru vazirmatn-fonts)
missing=()
for pkg in "${AUR_PKGS[@]}"; do
  ls localrepo/${pkg}-[0-9]*.pkg.tar.zst >/dev/null 2>&1 || missing+=("$pkg")
done
if [ ${#missing[@]} -eq 0 ]; then
  echo "AUR packages already built, reusing localrepo cache"
else
  if [ -n "${SNAPSHOT:-}" ]; then
    printf 'Server = https://archive.archlinux.org/repos/%s/$repo/os/$arch\n' "$SNAPSHOT" > /etc/pacman.d/mirrorlist
  fi
  sed -i 's/^#DisableDownloadTimeout/DisableDownloadTimeout/' /etc/pacman.conf
  pacman -Sy --noconfirm --needed base-devel git sudo
  id builder >/dev/null 2>&1 || useradd -m builder
  echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
  chmod 440 /etc/sudoers.d/builder
  for pkg in "${missing[@]}"; do
    echo "=== building $pkg from AUR"
    rm -rf "/tmp/aur-$pkg"
    su builder -c "
      set -euo pipefail
      git clone --depth 1 https://aur.archlinux.org/${pkg}.git /tmp/aur-${pkg}
      cd /tmp/aur-${pkg}
      makepkg --noconfirm -s || makepkg --noconfirm -s
    "
    for f in /tmp/aur-${pkg}/*.pkg.tar.zst; do
      case "$f" in *-debug-*) ;; *) cp "$f" localrepo/ ;; esac
    done
  done
fi
cd localrepo
repo-add simorgh-local.db.tar.gz ./*.pkg.tar.zst
ls -lh
