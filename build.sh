#!/usr/bin/env bash
# Build the Simorgh ISO. One command: ./build.sh
# Env: SNAPSHOT=YYYY/MM/DD (default: pinned in profile/pacman.conf)
#      OUT_DIR, WORK_DIR (defaults: out/, work/)
set -euo pipefail
cd "$(dirname "$0")" || exit 1
command -v mkarchiso >/dev/null || { echo "mkarchiso not found; install archiso (Arch) or run the CI workflow" >&2; exit 1; }
OUT_DIR="${OUT_DIR:-out}"; WORK_DIR="${WORK_DIR:-work}"
mkdir -p "$OUT_DIR"
if [ -n "${SNAPSHOT:-}" ]; then
  sed -i -E "s#archive.archlinux.org/repos/[0-9]{4}/[0-9]{2}/[0-9]{2}#archive.archlinux.org/repos/${SNAPSHOT}#g" profile/pacman.conf
  echo "pinned snapshot: $SNAPSHOT"
fi
grep -m1 'archive.archlinux.org' profile/pacman.conf || true
# System version has one source: VERSION in the repo root. Sync the
# live os-release (what fastfetch shows) from it before building.
SIMORGH_VERSION="$(cat VERSION)"
echo "system version: $SIMORGH_VERSION"
sed -i -E "s/^PRETTY_NAME=.*/PRETTY_NAME=\"Simorgh $SIMORGH_VERSION\"/; s/^VERSION=.*/VERSION=\"$SIMORGH_VERSION\"/; s/^VERSION_ID=.*/VERSION_ID=$SIMORGH_VERSION/" \
  profile/airootfs/etc/os-release
if ls localrepo/simorgh-local.db.tar.gz >/dev/null 2>&1 && ! grep -q 'simorgh-local' profile/pacman.conf; then
  printf '\n[simorgh-local]\nSigLevel = Optional TrustAll\nServer = file://%s/localrepo\n' "$PWD" >> profile/pacman.conf
  echo "local build repo enabled (paru)"
fi
mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" profile
iso=$(ls -t "$OUT_DIR"/*.iso | head -1)
sha256sum "$iso" | tee "$OUT_DIR/sha256sums.txt"
ls -lh "$iso"
