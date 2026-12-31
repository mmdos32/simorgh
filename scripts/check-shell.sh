#!/usr/bin/env bash
# ShellCheck every shell script in the repo. Run locally or in
# the fast CI job; needs shellcheck installed.
# Severity: warning and up. Documented exclusions:
#   SC2034 unused variable - PKGBUILD/profiledef variables are
#     consumed by makepkg/mkarchiso, not by the file itself.
#   SC2154 referenced but not assigned - makepkg provides
#     $startdir/$pkgdir; mkarchiso provides the profiledef arrays.
#   SC1091 not following sourced files - PKGBUILDs are sourced
#     by makepkg, tests source the .install scriptlet by path.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
command -v shellcheck >/dev/null || {
  echo "shellcheck not found; install it to run this check" >&2
  exit 1
}

scripts=(
  build.sh
  test.sh
  scripts/*.sh
  tests/*.sh
  tests/unit/*.sh
  packages/simorgh-core/files/usr/bin/simorgh-*
  profile/airootfs/usr/local/bin/simorgh-installer
  profile/airootfs/usr/local/bin/*.sh
  profile/airootfs/root/customize_airootfs.sh
)
# Bash fragments sourced by makepkg/mkarchiso/pacman.
fragments=(
  packages/simorgh-core/PKGBUILD
  packages/simorgh-welcome/PKGBUILD
  packages/simorgh-keyring/PKGBUILD
  packages/simorgh-core/simorgh-core.install
  packages/simorgh-keyring/simorgh-keyring.install
  profile/profiledef.sh
)

shellcheck --severity=warning --exclude=SC2034,SC2154,SC1091 \
  "${scripts[@]}"
shellcheck --severity=warning --shell=bash \
  --exclude=SC2034,SC2154,SC1091 "${fragments[@]}"
echo "SHELLCHECK PASSED (${#scripts[@]} scripts, ${#fragments[@]} fragments)"
