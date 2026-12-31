#!/usr/bin/env bash
# VERSION in the repo root is the single source for the Simorgh
# system version. simorgh-core's pkgver, the installed os-release
# (what fastfetch shows), the live ISO os-release and the ISO file
# name all derive from it; this check fails CI when any of them
# drifts. simorgh-welcome and simorgh-keyring version
# independently and are not checked against VERSION.
# Usage: scripts/check-version.sh [repo-root]
set -euo pipefail
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT" || exit 1

fail=0
bad() { echo "DRIFT: $*"; fail=1; }

version="$(cat VERSION)"
case "$version" in
  [0-9]*.[0-9]*.[0-9]*.[0-9]*|[0-9]*.[0-9]*.[0-9]*) ;;
  *) bad "VERSION '$version' is not X.Y.Z[.W]" ;;
esac
echo "system version: $version"

# simorgh-core pkgver derives from VERSION.
pkgver="$(startdir="$ROOT/packages/simorgh-core" bash -c \
  'source "$1" >/dev/null 2>&1; printf %s "$pkgver"' _ \
  "$ROOT/packages/simorgh-core/PKGBUILD")"
[ "$pkgver" = "$version" ] \
  || bad "simorgh-core pkgver '$pkgver' != VERSION '$version'"
grep -q 'VERSION' packages/simorgh-core/PKGBUILD \
  || bad "simorgh-core PKGBUILD does not read VERSION"
grep -q 'usr/share/simorgh/VERSION' packages/simorgh-core/PKGBUILD \
  || bad "simorgh-core does not ship usr/share/simorgh/VERSION"

# Install scriptlet: os-release version comes from the shipped
# VERSION file; its damaged-package fallback must match too.
grep -q 'usr/share/simorgh/VERSION' packages/simorgh-core/simorgh-core.install \
  || bad "simorgh-core.install does not read shipped VERSION"
fallback="$(grep -oE 'echo [0-9]+(\.[0-9]+)+' \
  packages/simorgh-core/simorgh-core.install | head -1 | awk '{print $2}')"
[ "$fallback" = "$version" ] \
  || bad "simorgh-core.install fallback '$fallback' != VERSION '$version'"

# Live ISO os-release (fastfetch on the live system).
for line in "PRETTY_NAME=\"Simorgh $version\"" \
            "VERSION=\"$version\"" \
            "VERSION_ID=$version"; do
  grep -qxF "$line" profile/airootfs/etc/os-release \
    || bad "profile os-release missing: $line"
done

# Fastfetch shows the os module, which reads os-release.
grep -q '"os"' packages/simorgh-core/files/etc/fastfetch/config.jsonc \
  || bad "fastfetch config has no os module"

# ISO file name derives from VERSION (profiledef.sh).
iso_version="$(bash -c \
  'declare -A file_permissions; source "$1" >/dev/null 2>&1; printf %s "$iso_version"' _ \
  "$ROOT/profile/profiledef.sh")"
case "$iso_version" in
  "$version"-*) ;;
  *) bad "iso_version '$iso_version' does not start with VERSION '$version'" ;;
esac
grep -q 'VERSION' profile/profiledef.sh \
  || bad "profiledef.sh does not read VERSION"
grep -q 'cat VERSION' build.sh \
  || bad "build.sh does not read VERSION"

# Core tools live in /usr/bin, not /usr/local/bin.
for tool in simorgh-update simorgh-rollback simorgh-apply-branding \
            simorgh-check-updates simorgh-hardware; do
  [ -f "packages/simorgh-core/files/usr/bin/$tool" ] \
    || bad "core tool missing from usr/bin: $tool"
  [ ! -e "packages/simorgh-core/files/usr/local/bin/$tool" ] \
    || bad "core tool still in usr/local/bin: $tool"
done

# simorgh-doctor is a Rust binary built from tools/simorgh-doctor,
# installed to /usr/bin by the PKGBUILD (not a shipped script).
[ -f tools/simorgh-doctor/src/main.rs ] \
  || bad "Rust simorgh-doctor source missing"
grep -q 'usr/bin/simorgh-doctor' packages/simorgh-core/PKGBUILD \
  || bad "PKGBUILD does not install simorgh-doctor to usr/bin"
[ ! -e packages/simorgh-core/files/usr/bin/simorgh-doctor ] \
  || bad "bash simorgh-doctor still shipped in files/usr/bin"

if [ "$fail" -ne 0 ]; then
  echo "VERSION CHECK FAILED"
  exit 1
fi
echo "VERSION CHECK PASSED (system $version)"
