#!/usr/bin/env bash
# Build AUR packages (paru, vazirmatn-fonts, ckbcomp, calamares) as a
# non-root user into localrepo/ (build-time only repo; installed systems
# never see it). All four are AUR-only on Arch. Also builds the
# in-repo Simorgh packages (packages/: keyring, core, welcome)
# the same way; they are rebuilt every run so source changes are
# never masked by the localrepo cache.
# Run on Arch / in the CI container.
# Env: SNAPSHOT=YYYY/MM/DD pins the Arch snapshot mirror for build deps.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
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
pacman -Sy --noconfirm --needed base-devel git sudo cmake rust \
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
rm -f localrepo/simorgh-*.pkg.tar.zst
./scripts/build-packages.sh localrepo
cd localrepo
repo-add simorgh-local.db.tar.gz ./*.pkg.tar.zst
ls -lh
