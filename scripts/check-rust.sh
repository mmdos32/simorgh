#!/usr/bin/env bash
# Rust checks for tools/simorgh-doctor: format, clippy, unit tests.
# Runs in the fast CI job before the heavy ISO/QEMU jobs.
set -euo pipefail
cd "$(dirname "$0")/../tools/simorgh-doctor" || exit 1
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked
