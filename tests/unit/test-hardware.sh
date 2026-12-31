#!/usr/bin/env bash
# Unit tests for simorgh-hardware detection: mocked cpuinfo and
# PCI vendor files, stubbed pacman. No root, no real hardware.
set -euo pipefail
cd "$(dirname "$0")/../.." || exit 1
HW="$PWD/packages/simorgh-core/files/usr/bin/simorgh-hardware"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { # check <description> <haystack> <needle> <want: yes|no>
  if [ "$4" = yes ]; then
    case "$2" in *"$3"*) echo "ok   $1" ;;
      *) echo "FAIL $1 (missing: $3)"; fail=1 ;; esac
  else
    case "$2" in *"$3"*) echo "FAIL $1 (unexpected: $3)"; fail=1 ;;
      *) echo "ok   $1" ;; esac
  fi
}

# Stub pacman: every package counts as installed, so the report
# lists the full irrelevant set.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/pacman" <<'EOF'
#!/bin/sh
[ "$1" = "-Q" ] && echo "$2 1.0-1" && exit 0
exit 1
EOF
chmod +x "$TMP/bin/pacman"

run_hw() { # run_hw <cpu-vendor> <pci-vendor...>
  local cpu="$1"; shift
  printf 'vendor_id\t: %s\nmodel name\t: Test CPU\n' "$cpu" > "$TMP/cpuinfo"
  rm -rf "$TMP/pci"; mkdir -p "$TMP/pci"
  local i=0 v
  for v in "$@"; do
    mkdir -p "$TMP/pci/dev$i"
    printf '%s\n' "$v" > "$TMP/pci/dev$i/vendor"
    i=$((i + 1))
  done
  PATH="$TMP/bin:$PATH" SIMORGH_CPUINFO="$TMP/cpuinfo" \
    SIMORGH_PCI_DIR="$TMP/pci" SIMORGH_VIRT=none \
    SIMORGH_IGNORE_CONF="$TMP/ignore.conf" \
    "$HW"
}

# Intel CPU + Intel GPU only: AMD/NVIDIA/server firmware is
# irrelevant, Intel microcode/firmware stays.
out="$(run_hw GenuineIntel 0x8086)"
check "intel: cpu reported" "$out" "cpu=GenuineIntel" yes
check "intel: amd-ucode irrelevant" "$out" " amd-ucode" yes
check "intel: intel-ucode kept" "$out" " intel-ucode" no
check "intel: nvidia fw irrelevant" "$out" " linux-firmware-nvidia" yes
check "intel: amdgpu fw irrelevant" "$out" " linux-firmware-amdgpu" yes
check "intel: intel fw kept" "$out" " linux-firmware-intel" no
check "intel: amd fw irrelevant" "$out" " linux-firmware-amd " yes
check "intel: qcom fw irrelevant" "$out" " linux-firmware-qcom" yes
check "intel: wifi vendors never listed" "$out" "linux-firmware-ath" no

# AMD CPU + NVIDIA GPU: mirror image.
out="$(run_hw AuthenticAMD 0x1022 0x10de)"
check "amd: intel-ucode irrelevant" "$out" " intel-ucode" yes
check "amd: amd-ucode kept" "$out" " amd-ucode" no
check "amd: nvidia fw kept" "$out" " linux-firmware-nvidia" no
check "amd: intel fw irrelevant" "$out" " linux-firmware-intel" yes
check "amd: amd fw kept" "$out" " linux-firmware-amd " no

# AMD APU (AMD GPU present): amdgpu/radeon firmware stays.
out="$(run_hw AuthenticAMD 0x1022 0x1002)"
check "apu: amdgpu fw kept" "$out" " linux-firmware-amdgpu" no
check "apu: radeon fw kept" "$out" " linux-firmware-radeon" no
check "apu: nvidia fw irrelevant" "$out" " linux-firmware-nvidia" yes

# Unknown CPU, no PCI devices: no microcode verdict, GPU and
# server firmware still irrelevant, Intel/AMD firmware too.
out="$(run_hw UnknownVendor)"
check "unknown: no microcode verdict" "$out" "-ucode" no
check "unknown: nvidia fw irrelevant" "$out" " linux-firmware-nvidia" yes
check "unknown: intel fw irrelevant" "$out" " linux-firmware-intel" yes

# --write-ignore writes the IgnorePkg line, idempotently.
printf 'vendor_id\t: GenuineIntel\n' > "$TMP/cpuinfo"
rm -rf "$TMP/pci"; mkdir -p "$TMP/pci/dev0"
printf '0x8086\n' > "$TMP/pci/dev0/vendor"
for _ in 1 2; do
  PATH="$TMP/bin:$PATH" SIMORGH_CPUINFO="$TMP/cpuinfo" \
    SIMORGH_PCI_DIR="$TMP/pci" SIMORGH_VIRT=none \
    SIMORGH_IGNORE_CONF="$TMP/ignore.conf" \
    "$HW" --write-ignore
done
ignore="$(cat "$TMP/ignore.conf")"
check "ignore: IgnorePkg line" "$ignore" "IgnorePkg = amd-ucode" yes
check "ignore: nvidia listed" "$ignore" "linux-firmware-nvidia" yes
check "ignore: intel-ucode not listed" "$ignore" "intel-ucode" no
lines="$(grep -c '^IgnorePkg' "$TMP/ignore.conf")"
[ "$lines" -eq 1 ] && echo "ok   ignore: single IgnorePkg line" \
  || { echo "FAIL ignore: $lines IgnorePkg lines"; fail=1; }

[ "$fail" -eq 0 ] && echo "test-hardware PASSED" \
  || { echo "test-hardware FAILED"; exit 1; }
