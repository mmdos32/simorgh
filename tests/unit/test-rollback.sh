#!/usr/bin/env bash
# Unit tests for simorgh-rollback argument handling and the
# subvolume swap, against a plain directory tree
# (SIMORGH_ROLLBACK_TOP) with a stubbed btrfs. No root needed.
set -euo pipefail
cd "$(dirname "$0")/../.." || exit 1
RB="$PWD/packages/simorgh-core/files/usr/bin/simorgh-rollback"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
check() {
  local desc="$1"; shift
  if "$@"; then echo "ok   $desc"; else echo "FAIL $desc"; fail=1; fi
}

# Argument validation happens before any root/mount work.
check "no argument: usage, exit 2" bash -c \
  '"$1" 2>/dev/null; [ $? -eq 2 ]' _ "$RB"
check "non-numeric: usage, exit 2" bash -c \
  '"$1" abc --yes 2>/dev/null; [ $? -eq 2 ]' _ "$RB"
check "path traversal: usage, exit 2" bash -c \
  '"$1" ../1 --yes 2>/dev/null; [ $? -eq 2 ]' _ "$RB"

# Stub btrfs: "subvolume snapshot <src> <dst>" copies the tree.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/btrfs" <<'EOF'
#!/bin/sh
if [ "$1 $2" = "subvolume snapshot" ]; then
  cp -a "$3" "$4"
  exit 0
fi
echo "stub btrfs: unexpected $*" >&2
exit 1
EOF
chmod +x "$TMP/bin/btrfs"

# Fake btrfs top level: current @ plus snapshot 3.
TOP="$TMP/top"
mkdir -p "$TOP/@" "$TOP/@snapshots/3/snapshot/etc" "$TOP/@home"
echo broken > "$TOP/@/marker"
echo good > "$TOP/@snapshots/3/snapshot/marker"
echo home-data > "$TOP/@home/file"

out="$(PATH="$TMP/bin:$PATH" SIMORGH_ROLLBACK_TOP="$TOP" \
  "$RB" 3 --yes)"
check "rollback: new @ is the snapshot" \
  grep -qx good "$TOP/@/marker"
check "rollback: snapshot content copied" \
  test -d "$TOP/@/etc"
pre="$(ls -d "$TOP"/@pre-rollback-* 2>/dev/null | head -1)"
check "rollback: old root kept aside" \
  grep -qx broken "$pre/marker"
check "rollback: home untouched" \
  grep -qx home-data "$TOP/@home/file"
check "rollback: reports snapshot number" \
  grep -q 'rolled back to snapshot 3' <<<"$out"

# Missing snapshot: clean error, current root untouched.
mkdir -p "$TOP/@snapshots/4"
if PATH="$TMP/bin:$PATH" SIMORGH_ROLLBACK_TOP="$TOP" \
     "$RB" 99 --yes >"$TMP/missing.log" 2>&1; then
  echo "FAIL missing snapshot: exited 0"; fail=1
else
  echo "ok   missing snapshot: nonzero exit"
fi
check "missing snapshot: error names the snapshot" \
  grep -q 'snapshot 99 not found' "$TMP/missing.log"
check "missing snapshot: root untouched" grep -qx good "$TOP/@/marker"

# Declining the prompt aborts without changes.
if printf 'n\n' | PATH="$TMP/bin:$PATH" SIMORGH_ROLLBACK_TOP="$TOP" \
     "$RB" 3 >"$TMP/decline.log" 2>&1; then
  echo "FAIL decline: exited 0"; fail=1
else
  echo "ok   decline: nonzero exit"
fi
check "decline: root untouched" grep -qx good "$TOP/@/marker"

[ "$fail" -eq 0 ] && echo "test-rollback PASSED" \
  || { echo "test-rollback FAILED"; exit 1; }
