#!/usr/bin/env bash
# Fast unit tests: no root, no QEMU, no network. Run locally
# with ./tests/run-unit-tests.sh; CI runs the same in the fast
# job before the heavy ISO/QEMU jobs.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1
for t in tests/unit/test-*.sh; do
  echo "=== $t"
  bash "$t"
done
echo "ALL UNIT TESTS PASSED"
