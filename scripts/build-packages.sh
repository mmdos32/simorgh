#!/usr/bin/env bash
# Build Simorgh's own pacman packages (simorgh-keyring, simorgh-core,
# simorgh-welcome) into the given directory. Run as root on Arch / in
# CI; makepkg itself runs as the unprivileged "builder" user.
# Usage: scripts/build-packages.sh <output-dir>
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
id builder >/dev/null 2>&1 || useradd -m builder
for pkg in simorgh-keyring simorgh-core simorgh-welcome; do
  echo "=== building $pkg"
  rm -rf "/tmp/build-$pkg"
  cp -a "$ROOT/packages/$pkg" "/tmp/build-$pkg"
  # simorgh-core reads the system version from VERSION (repo root).
  cp "$ROOT/VERSION" "/tmp/build-$pkg/VERSION"
  # simorgh-core builds simorgh-doctor from tools/simorgh-doctor.
  if [ "$pkg" = simorgh-core ]; then
    cp -a "$ROOT/tools/simorgh-doctor" "/tmp/build-$pkg/simorgh-doctor-src"
    rm -rf "/tmp/build-$pkg/simorgh-doctor-src/target"
  fi
  # simorgh-welcome builds from the welcome/ source tree.
  if [ "$pkg" = simorgh-welcome ]; then
    mkdir -p /tmp/build-simorgh-welcome-src
    cp -a "$ROOT/welcome" /tmp/build-simorgh-welcome-src/welcome
    sed -i 's#\$startdir/../../welcome#/tmp/build-simorgh-welcome-src/welcome#' \
      "/tmp/build-$pkg/PKGBUILD"
    chown -R builder:builder /tmp/build-simorgh-welcome-src
  fi
  chown -R builder:builder "/tmp/build-$pkg"
  su builder -c "cd /tmp/build-$pkg && makepkg --noconfirm -f --nodeps"
  for f in /tmp/build-$pkg/*.pkg.tar.zst; do
    case "$f" in *-debug-*) ;; *) cp "$f" "$OUT/" ;; esac
  done
done
ls -lh "$OUT"
