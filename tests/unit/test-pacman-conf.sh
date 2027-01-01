#!/usr/bin/env bash
# Unit tests for the simorgh-core install scriptlet: pacman.conf
# server order, stale slimming cleanup, multilib, os-release,
# old /usr/local/bin duplicate cleanup. Runs against a fake root
# (SIMORGH_ROOT) with stubbed systemctl/pacman-key; no root needed.
set -euo pipefail
cd "$(dirname "$0")/../.." || exit 1
ROOT="$PWD"
VERSION="$(cat VERSION)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { # check <description> <condition...>
  local desc="$1"; shift
  if "$@"; then echo "ok   $desc"; else echo "FAIL $desc"; fail=1; fi
}

mkdir -p "$TMP/bin"
for cmd in systemctl pacman-key; do
  printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/$cmd"
  chmod +x "$TMP/bin/$cmd"
done

make_root() { # make_root <dir> ; pacman.conf comes from stdin
  local dir="$1"
  mkdir -p "$dir/etc/pacman.d" "$dir/usr/share/simorgh" \
    "$dir/usr/bin" "$dir/usr/local/bin"
  printf '%s\n' "$VERSION" > "$dir/usr/share/simorgh/VERSION"
  # Stale pre-0.4.2 duplicates that must be cleaned up.
  touch "$dir/usr/local/bin/simorgh-update" \
        "$dir/usr/local/bin/simorgh-doctor" \
        "$dir/usr/local/bin/my-own-tool"
  cat > "$dir/etc/pacman.conf"
}

run_scriptlet() { # run_scriptlet <root>
  PATH="$TMP/bin:$PATH" SIMORGH_ROOT="$1" bash -c \
    'source "$1"; post_upgrade' _ \
    "$ROOT/packages/simorgh-core/simorgh-core.install"
}

server_order() { # server_order <pacman.conf> -> simorgh servers in order
  awk '/^\[simorgh\]/{on=1;next} /^\[/{on=0} on && /^Server/{print $3}' "$1"
}

# --- fresh install: no [simorgh] section yet -------------------
make_root "$TMP/fresh" <<'EOF'
[options]
HoldPkg = pacman glibc
Architecture = auto

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

#[multilib]
#Include = /etc/pacman.d/mirrorlist
EOF
run_scriptlet "$TMP/fresh"
run_scriptlet "$TMP/fresh"   # idempotent: second run changes nothing

conf="$TMP/fresh/etc/pacman.conf"
check "fresh: one [simorgh] section" \
  test "$(grep -c '^\[simorgh\]' "$conf")" -eq 1
check "fresh: [simorgh] before [core]" bash -c \
  '[ "$(grep -n "^\[simorgh\]" "$1" | cut -d: -f1)" -lt "$(grep -n "^\[core\]" "$1" | cut -d: -f1)" ]' _ "$conf"
expected='https://updates.simorghlinux.ir/$arch
https://simorgh.hesabist-app.ir/$arch
https://simorgh-8xe.pages.dev/$arch
https://mmdos32.github.io/simorgh/$arch'
check "fresh: server order" \
  test "$(server_order "$conf")" = "$expected"
check "fresh: no slimming include" bash -c \
  '! grep -q "simorgh-hardware" "$1"' _ "$conf"
check "fresh: no slimming ignore file" \
  test ! -e "$TMP/fresh/etc/pacman.d/simorgh-hardware.conf"
check "fresh: multilib enabled" grep -qx '\[multilib\]' "$conf"
check "fresh: os-release version" \
  grep -qx "VERSION_ID=$VERSION" "$TMP/fresh/etc/os-release"
check "fresh: os-release pretty name" \
  grep -qx "PRETTY_NAME=\"Simorgh $VERSION\"" "$TMP/fresh/etc/os-release"
check "fresh: old duplicates removed" bash -c \
  '[ ! -e "$1/usr/local/bin/simorgh-update" ] && [ ! -e "$1/usr/local/bin/simorgh-doctor" ]' _ "$TMP/fresh"
check "fresh: unrelated /usr/local/bin kept" \
  test -e "$TMP/fresh/usr/local/bin/my-own-tool"

# --- old install: [simorgh] with only the GitHub Pages mirror --
make_root "$TMP/old" <<'EOF'
[options]
Architecture = auto

[simorgh]
SigLevel = Required
Server = https://mmdos32.github.io/simorgh/$arch

[core]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist
EOF
run_scriptlet "$TMP/old"
run_scriptlet "$TMP/old"
conf="$TMP/old/etc/pacman.conf"
check "old: server order migrated" \
  test "$(server_order "$conf")" = "$expected"
check "old: one [simorgh] section" \
  test "$(grep -c '^\[simorgh\]' "$conf")" -eq 1
check "old: multilib kept once" \
  test "$(grep -c '^\[multilib\]' "$conf")" -eq 1

# --- older install: previous custom domain first ---------------
make_root "$TMP/older" <<'EOF'
[options]
Architecture = auto

[simorgh]
SigLevel = Required
Server = https://simorgh.hesabist-app.ir/$arch
Server = https://simorgh-8xe.pages.dev/$arch
Server = https://mmdos32.github.io/simorgh/$arch

[core]
Include = /etc/pacman.d/mirrorlist
EOF
run_scriptlet "$TMP/older"
check "older: updates domain prepended" \
  test "$(server_order "$TMP/older/etc/pacman.conf")" = "$expected"
check "older: multilib appended when absent" \
  grep -qx '\[multilib\]' "$TMP/older/etc/pacman.conf"

# --- broken slimming install (0.4.1-0.4.2.1): stale include ---
make_root "$TMP/slimmed" <<'EOF'
[options]
Include = /etc/pacman.d/simorgh-hardware.conf
Architecture = auto

[simorgh]
SigLevel = Required
Server = https://updates.simorghlinux.ir/$arch

[core]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist
EOF
printf 'IgnorePkg = amd-ucode linux-firmware-nvidia\n' \
  > "$TMP/slimmed/etc/pacman.d/simorgh-hardware.conf"
run_scriptlet "$TMP/slimmed"
run_scriptlet "$TMP/slimmed"
check "slimmed: include removed" bash -c \
  '! grep -q "simorgh-hardware" "$1"' _ "$TMP/slimmed/etc/pacman.conf"
check "slimmed: ignore file removed" \
  test ! -e "$TMP/slimmed/etc/pacman.d/simorgh-hardware.conf"

[ "$fail" -eq 0 ] && echo "test-pacman-conf PASSED" \
  || { echo "test-pacman-conf FAILED"; exit 1; }
