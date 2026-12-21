#!/usr/bin/env bash
# UEFI boot test: boot the ISO in QEMU+OVMF, wait for a login prompt on the
# serial console, and save evidence (serial.log + screen.png) to evidence/.
# Usage: ./test.sh out/simorgh-*.iso [timeout_seconds]
set -uo pipefail
cd "$(dirname "$0")"
ISO="${1:?usage: test.sh <iso> [timeout]}"
TIMEOUT="${2:-420}"
mkdir -p evidence
OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
         /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [ -f "$p" ] && OVMF_CODE="$p" && break
done
[ -n "$OVMF_CODE" ] || { echo "OVMF firmware not found (install edk2-ovmf)" >&2; exit 1; }
OVMF_VARS_SRC="${OVMF_CODE/CODE/VARS}"
cp "$OVMF_VARS_SRC" evidence/OVMF_VARS.fd
rm -f evidence/serial.log evidence/screen.ppm evidence/screen.png evidence/monitor.sock
qemu-system-x86_64 \
  -machine q35 -cpu qemu64 -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file=evidence/OVMF_VARS.fd \
  -cdrom "$ISO" -boot d \
  -display none -serial file:evidence/serial.log \
  -monitor unix:evidence/monitor.sock,server,nowait &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT
echo "qemu pid $QPID, waiting up to ${TIMEOUT}s for login prompt..."
deadline=$((SECONDS + TIMEOUT)); ok=0
while [ $SECONDS -lt $deadline ]; do
  if grep -aqE 'simorgh login:|Welcome to Simorgh|Reached target.*Multi-User|login:' evidence/serial.log 2>/dev/null; then ok=1; break; fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
# Screendump as visual evidence either way.
python3 - <<'PY' || true
import socket
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("evidence/monitor.sock")
s.recv(4096)
s.sendall(b"screendump evidence/screen.ppm\n")
import time; time.sleep(2)
PY
[ -f evidence/screen.ppm ] && python3 scripts/ppm2png.py evidence/screen.ppm evidence/screen.png || true
tail -30 evidence/serial.log || true
if [ $ok -eq 1 ]; then echo "BOOT TEST PASSED"; exit 0; else echo "BOOT TEST FAILED"; exit 1; fi
