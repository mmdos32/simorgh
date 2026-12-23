#!/usr/bin/env bash
# Build AUR packages (paru, vazirmatn-fonts, ckbcomp, calamares) as a
# non-root user into localrepo/ (build-time only repo; installed systems
# never see it). All four are AUR-only on Arch. Also builds the
# in-repo simorgh-welcome package (Phase 6, welcome/) the same way;
# it is rebuilt every run so source changes are never masked by the
# localrepo cache.
# Run on Arch / in the CI container.
# Env: SNAPSHOT=YYYY/MM/DD pins the Arch snapshot mirror for build deps.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
mkdir -p localrepo
AUR_PKGS=(paru vazirmatn-fonts ckbcomp calamares)
missing=()
for pkg in "${AUR_PKGS[@]}"; do
  ls localrepo/${pkg}-[0-9]*.pkg.tar.zst >/dev/null 2>&1 || missing+=("$pkg")
done
if [ -n "${SNAPSHOT:-}" ]; then
  printf 'Server = https://archive.archlinux.org/repos/%s/$repo/os/$arch\n' "$SNAPSHOT" > /etc/pacman.d/mirrorlist
fi
sed -i 's/^#DisableDownloadTimeout/DisableDownloadTimeout/' /etc/pacman.conf
# Explicit Calamares build deps: the AUR PKGBUILD depends list is
# incomplete (no kconfig/ki18n/solid/polkit-qt6/python-yaml), so install
# the full set up front instead of trusting makepkg --syncdeps alone.
# cmake/qt6-base are for simorgh-welcome.
pacman -Sy --noconfirm --needed base-devel git sudo cmake \
  kconfig kcoreaddons ki18n kiconthemes kio solid kpmcore polkit-qt6 \
  boost qt6-base qt6-declarative qt6-svg qt6-tools qt6-translations \
  extra-cmake-modules ninja libglvnd yaml-cpp libpwquality \
  python-yaml python-jsonschema hwinfo squashfs-tools
id builder >/dev/null 2>&1 || useradd -m builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder
if [ ${#missing[@]} -eq 0 ]; then
  echo "AUR packages already built, reusing localrepo cache"
else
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
echo "=== building simorgh-welcome from welcome/"
rm -f localrepo/simorgh-welcome-*.pkg.tar.zst
rm -rf /tmp/simorgh-welcome-build
cp -a welcome /tmp/simorgh-welcome-build
chown -R builder:builder /tmp/simorgh-welcome-build
su builder -c "
  set -euo pipefail
  cd /tmp/simorgh-welcome-build
  makepkg --noconfirm -f --nodeps
"
for f in /tmp/simorgh-welcome-build/*.pkg.tar.zst; do
  case "$f" in *-debug-*) ;; *) cp "$f" localrepo/ ;; esac
done
cd localrepo
repo-add simorgh-local.db.tar.gz ./*.pkg.tar.zst
ls -lh
