#!/usr/bin/env bash
# UEFI boot test: boot the ISO in QEMU+OVMF, wait for the Plasma desktop
# (SIMORGH_DESKTOP_READY marker on the serial console, emitted by
# simorgh-boot-test.service inside the live system), and save logs
# (serial.log + screen.png) to test-output/boot/.
# Usage: ./test.sh out/simorgh-*.iso [timeout_seconds]
set -uo pipefail
cd "$(dirname "$0")" || exit 1
ISO="${1:?usage: test.sh <iso> [timeout]}"
TIMEOUT="${2:-900}"
mkdir -p test-output/boot
OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
         /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [ -f "$p" ] && OVMF_CODE="$p" && break
done
[ -n "$OVMF_CODE" ] || { echo "OVMF firmware not found (install edk2-ovmf)" >&2; exit 1; }
OVMF_VARS_SRC="${OVMF_CODE/CODE/VARS}"
cp "$OVMF_VARS_SRC" test-output/boot/OVMF_VARS.fd
rm -f test-output/boot/serial.log test-output/boot/screen.ppm test-output/boot/screen.png test-output/boot/monitor.sock
ACCEL=(-cpu qemu64)
if [ -w /dev/kvm ]; then ACCEL=(-enable-kvm -cpu host); echo "using KVM"; else echo "no KVM, TCG emulation"; fi
GPU=(-vga std)
if grep -q 'virtio-vga' <<<"$(qemu-system-x86_64 -device help 2>/dev/null)"; then GPU=(-device virtio-vga); fi
echo "gpu: ${GPU[*]}"
qemu-system-x86_64 \
  -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
  "${GPU[@]}" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file=test-output/boot/OVMF_VARS.fd \
  -cdrom "$ISO" -boot d \
  -display none -serial file:test-output/boot/serial.log \
  -monitor unix:test-output/boot/monitor.sock,server,nowait &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT
shot() { # $1 = basename (test-output/boot/)
  python3 - "$1" <<'PYEOF' || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("test-output/boot/monitor.sock")
s.recv(4096)
s.sendall(f"screendump test-output/boot/{sys.argv[1]}.ppm\n".encode())
time.sleep(2)
PYEOF
  [ -f "test-output/boot/$1.ppm" ] && python3 scripts/ppm2png.py "test-output/boot/$1.ppm" "test-output/boot/$1.png" || true
}
# GRUB theme screenshot: menu shows for 5s after firmware; grab it early.
( sleep 8; shot grub-live; sleep 14; shot splash-live ) &
echo "qemu pid $QPID, waiting up to ${TIMEOUT}s for Plasma desktop..."
deadline=$((SECONDS + TIMEOUT)); ok=0
while [ $SECONDS -lt $deadline ]; do
  if grep -aq 'SIMORGH_DESKTOP_READY' test-output/boot/serial.log 2>/dev/null; then ok=1; break; fi
  if grep -aq 'SIMORGH_DESKTOP_TIMEOUT' test-output/boot/serial.log 2>/dev/null; then break; fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
# Give the desktop a moment to finish rendering before the screenshot.
[ $ok -eq 1 ] && sleep 15
python3 - <<'PY' || true
import socket
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("test-output/boot/monitor.sock")
s.recv(4096)
s.sendall(b"screendump test-output/boot/screen.ppm\n")
import time; time.sleep(2)
PY
[ -f test-output/boot/screen.ppm ] && python3 scripts/ppm2png.py test-output/boot/screen.ppm test-output/boot/screen.png || true
grep -aE 'SIMORGH_|plasmashell|paru |Vazir|fa_IR' test-output/boot/serial.log || true
tail -30 test-output/boot/serial.log || true
if [ $ok -eq 1 ]; then echo "BOOT TEST PASSED (desktop ready)"; exit 0; else echo "BOOT TEST FAILED"; exit 1; fi
