#!/usr/bin/env bash
# Unit tests for scripts/check-version.sh: passes on the real
# tree, fails when a derived version drifts from VERSION.
set -euo pipefail
cd "$(dirname "$0")/../.." || exit 1
ROOT="$PWD"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

if ./scripts/check-version.sh >"$TMP/real.log" 2>&1; then
  echo "ok   real tree passes"
else
  echo "FAIL real tree:"; cat "$TMP/real.log"; fail=1
fi

# Minimal copy of everything check-version.sh reads.
mkdir -p "$TMP/tree/packages/simorgh-core" \
  "$TMP/tree/packages/simorgh-core/files/etc/fastfetch" \
  "$TMP/tree/packages/simorgh-core/files/usr/bin" \
  "$TMP/tree/profile/airootfs/etc" \
  "$TMP/tree/tools/simorgh-doctor/src"
cp VERSION build.sh "$TMP/tree/"
cp packages/simorgh-core/PKGBUILD packages/simorgh-core/simorgh-core.install \
  "$TMP/tree/packages/simorgh-core/"
cp packages/simorgh-core/files/etc/fastfetch/config.jsonc \
  "$TMP/tree/packages/simorgh-core/files/etc/fastfetch/"
cp profile/profiledef.sh "$TMP/tree/profile/"
cp profile/airootfs/etc/os-release "$TMP/tree/profile/airootfs/etc/"
cp tools/simorgh-doctor/src/main.rs "$TMP/tree/tools/simorgh-doctor/src/"
for tool in simorgh-update simorgh-rollback simorgh-apply-branding \
            simorgh-check-updates simorgh-hardware; do
  touch "$TMP/tree/packages/simorgh-core/files/usr/bin/$tool"
done

if ./scripts/check-version.sh "$TMP/tree" >"$TMP/copy.log" 2>&1; then
  echo "ok   copied tree passes"
else
  echo "FAIL copied tree:"; cat "$TMP/copy.log"; fail=1
fi

# Drift 1: bump VERSION only -> os-release/fallback drift fails.
echo "9.9.9" > "$TMP/tree/VERSION"
if ./scripts/check-version.sh "$TMP/tree" >"$TMP/drift1.log" 2>&1; then
  echo "FAIL drift: VERSION-only bump passed"; fail=1
else
  echo "ok   drift: VERSION-only bump fails"
fi
grep -q DRIFT "$TMP/drift1.log" \
  && echo "ok   drift: reported as DRIFT" \
  || { echo "FAIL drift: no DRIFT line"; fail=1; }
cp VERSION "$TMP/tree/VERSION"

# Drift 2: stale live os-release.
sed -i 's/^VERSION_ID=.*/VERSION_ID=0.0.1/' \
  "$TMP/tree/profile/airootfs/etc/os-release"
if ./scripts/check-version.sh "$TMP/tree" >"$TMP/drift2.log" 2>&1; then
  echo "FAIL drift: stale os-release passed"; fail=1
else
  echo "ok   drift: stale os-release fails"
fi
cp profile/airootfs/etc/os-release "$TMP/tree/profile/airootfs/etc/"
cp tools/simorgh-doctor/src/main.rs "$TMP/tree/tools/simorgh-doctor/src/"

# Drift 3: core tool back in /usr/local/bin.
mkdir -p "$TMP/tree/packages/simorgh-core/files/usr/local/bin"
touch "$TMP/tree/packages/simorgh-core/files/usr/local/bin/simorgh-update"
if ./scripts/check-version.sh "$TMP/tree" >"$TMP/drift3.log" 2>&1; then
  echo "FAIL drift: usr/local/bin tool passed"; fail=1
else
  echo "ok   drift: usr/local/bin tool fails"
fi

[ "$fail" -eq 0 ] && echo "test-version PASSED" \
  || { echo "test-version FAILED"; exit 1; }
