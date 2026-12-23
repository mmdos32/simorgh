#!/usr/bin/env bash
# UEFI boot test: boot the ISO in QEMU+OVMF, wait for the Plasma desktop
# (SIMORGH_DESKTOP_READY marker on the serial console, emitted by
# simorgh-evidence.service inside the live system), and save evidence
# (serial.log + screen.png) to evidence/.
# Usage: ./test.sh out/simorgh-*.iso [timeout_seconds]
set -uo pipefail
cd "$(dirname "$0")"
ISO="${1:?usage: test.sh <iso> [timeout]}"
TIMEOUT="${2:-900}"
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
ACCEL=(-cpu qemu64)
if [ -w /dev/kvm ]; then ACCEL=(-enable-kvm -cpu host); echo "using KVM"; else echo "no KVM, TCG emulation"; fi
GPU=(-vga std)
if qemu-system-x86_64 -device help 2>/dev/null | grep -q 'virtio-vga'; then GPU=(-device virtio-vga); fi
echo "gpu: ${GPU[*]}"
qemu-system-x86_64 \
  -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
  "${GPU[@]}" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file=evidence/OVMF_VARS.fd \
  -cdrom "$ISO" -boot d \
  -display none -serial file:evidence/serial.log \
  -monitor unix:evidence/monitor.sock,server,nowait &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT
shot() { # $1 = basename (evidence/)
  python3 - "$1" <<'PYEOF' || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("evidence/monitor.sock")
s.recv(4096)
s.sendall(f"screendump evidence/{sys.argv[1]}.ppm\n".encode())
time.sleep(2)
PYEOF
  [ -f "evidence/$1.ppm" ] && python3 scripts/ppm2png.py "evidence/$1.ppm" "evidence/$1.png" || true
}
# GRUB theme evidence: menu shows for 5s after firmware; grab it early.
( sleep 8; shot grub-live; sleep 14; shot splash-live ) &
echo "qemu pid $QPID, waiting up to ${TIMEOUT}s for Plasma desktop..."
deadline=$((SECONDS + TIMEOUT)); ok=0
while [ $SECONDS -lt $deadline ]; do
  if grep -aq 'SIMORGH_DESKTOP_READY' evidence/serial.log 2>/dev/null; then ok=1; break; fi
  if grep -aq 'SIMORGH_DESKTOP_TIMEOUT' evidence/serial.log 2>/dev/null; then break; fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
# Give the desktop a moment to finish rendering before the screenshot.
[ $ok -eq 1 ] && sleep 15
python3 - <<'PY' || true
import socket
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("evidence/monitor.sock")
s.recv(4096)
s.sendall(b"screendump evidence/screen.ppm\n")
import time; time.sleep(2)
PY
[ -f evidence/screen.ppm ] && python3 scripts/ppm2png.py evidence/screen.ppm evidence/screen.png || true
grep -aE 'SIMORGH_|plasmashell|paru |Vazir|fa_IR' evidence/serial.log || true
tail -30 evidence/serial.log || true
if [ $ok -eq 1 ]; then echo "BOOT TEST PASSED (desktop ready)"; exit 0; else echo "BOOT TEST FAILED"; exit 1; fi
