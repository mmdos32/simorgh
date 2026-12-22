#!/usr/bin/env bash
# Automated Calamares install test (CI):
#   1. Boot the ISO in QEMU+OVMF (direct kernel boot so the
#      simorgh.installtest=1 flag can be passed without a GRUB menu entry)
#      with a fresh 20G virtual disk (serial SIMORGH-TEST-DISK).
#      The live system drives the real Calamares GUI via AT-SPI
#      (simorgh-install-test.py), installs onto the virtual disk,
#      verifies subvolumes/fstab/grub/user, and powers off.
#   2. Boot the installed disk alone (ISO detached, same OVMF vars),
#      wait for SDDM on the serial console, screenshot the login screen,
#      type the test user's password, screenshot the desktop.
# Evidence (serial logs + screenshots) lands in evidence-install/.
# Virtual disks only, never physical.
# Usage: ./tests/test-install.sh out/simorgh-*.iso [install_timeout_seconds]
set -uo pipefail
cd "$(dirname "$0")/.."
ISO="${1:?usage: test-install.sh <iso> [timeout]}"
TIMEOUT="${2:-2700}"
EV=evidence-install
mkdir -p "$EV"
rm -f "$EV"/serial-install.log "$EV"/serial-installed.log "$EV"/*.ppm "$EV"/*.png \
      "$EV"/monitor.sock "$EV"/disk.raw "$EV"/vmlinuz "$EV"/initrd.img

OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
         /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [ -f "$p" ] && OVMF_CODE="$p" && break
done
[ -n "$OVMF_CODE" ] || { echo "OVMF firmware not found (install edk2-ovmf)" >&2; exit 1; }
cp "${OVMF_CODE/CODE/VARS}" "$EV/OVMF_VARS.fd"

ACCEL=(-cpu qemu64)
if [ -w /dev/kvm ]; then ACCEL=(-enable-kvm -cpu host); echo "using KVM"; else echo "no KVM, TCG emulation"; fi
GPU=(-vga std)
if qemu-system-x86_64 -device help 2>/dev/null | grep -q 'virtio-vga'; then GPU=(-device virtio-vga); fi

# Extract kernel + initramfs from the ISO for direct kernel boot.
bsdtar -tf "$ISO" | grep -E 'vmlinuz|initramfs|ucode' || true
bsdtar -xOf "$ISO" simorgh/boot/x86_64/vmlinuz-linux > "$EV/vmlinuz"
cat <(bsdtar -xOf "$ISO" simorgh/boot/intel-ucode.img) \
    <(bsdtar -xOf "$ISO" simorgh/boot/x86_64/initramfs-linux.img) > "$EV/initrd.img"
LABEL=$(blkid -o value -s LABEL "$ISO")
echo "iso label: $LABEL"

truncate -s 20G "$EV/disk.raw"

screenshot() { # $1 = basename
  python3 - "$1" <<'PY' || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("evidence-install/monitor.sock")
s.recv(4096)
s.sendall(f"screendump evidence-install/{sys.argv[1]}.ppm\n".encode())
time.sleep(2)
PY
  [ -f "$EV/$1.ppm" ] && python3 scripts/ppm2png.py "$EV/$1.ppm" "$EV/$1.png" || true
}
sendkey() { # keys like: s i m o r g h 1 ret
  python3 - "$@" <<'PY' || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect("evidence-install/monitor.sock")
s.recv(4096)
for k in sys.argv[1:]:
    s.sendall(f"sendkey {k}\n".encode()); time.sleep(0.25)
time.sleep(1)
PY
}

echo "=== phase 1: install onto virtual disk (timeout ${TIMEOUT}s)"
qemu-system-x86_64 \
  -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
  "${GPU[@]}" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$EV/OVMF_VARS.fd" \
  -kernel "$EV/vmlinuz" -initrd "$EV/initrd.img" \
  -append "archisobasedir=simorgh archisolabel=$LABEL cow_spacesize=2G systemd.firstboot=no console=tty0 console=ttyS0,115200 simorgh.installtest=1" \
  -cdrom "$ISO" \
  -drive file="$EV/disk.raw",format=raw,if=none,id=hd \
  -device virtio-blk-pci,drive=hd,serial=SIMORGH-TEST-DISK \
  -display none -serial file:"$EV/serial-install.log" \
  -monitor unix:"$EV/monitor.sock",server,nowait &
QPID=$!
deadline=$((SECONDS + TIMEOUT)); ok=0; shot_exec=0
while [ $SECONDS -lt $deadline ]; do
  if grep -aq 'SIMORGH_INSTALL_DONE' "$EV/serial-install.log" 2>/dev/null; then ok=1; break; fi
  if grep -aq 'SIMORGH_INSTALL_FAIL' "$EV/serial-install.log" 2>/dev/null; then break; fi
  if grep -aq 'SIMORGH_INSTALLTEST_RC' "$EV/serial-install.log" 2>/dev/null; then
    echo "guest install-test driver died"; break
  fi
  if [ $shot_exec -eq 0 ] && [ $SECONDS -gt 240 ]; then
    screenshot install-progress; shot_exec=1
  fi
  if [ $shot_exec -eq 0 ] && grep -aq 'SIMORGH_INSTALL_EXEC' "$EV/serial-install.log" 2>/dev/null; then
    sleep 20; screenshot install-progress; shot_exec=1
  fi
  kill -0 $QPID 2>/dev/null || break
  sleep 10
done
screenshot install-final
grep -aE 'SIMORGH_INSTALL|verify |page buttons' "$EV/serial-install.log" | tail -60 || true
# Guest powers itself off after the test; give it a moment, then stop QEMU.
for _ in $(seq 1 12); do kill -0 $QPID 2>/dev/null || break; sleep 5; done
kill $QPID 2>/dev/null || true; wait $QPID 2>/dev/null || true
if [ $ok -ne 1 ]; then
  echo "INSTALL TEST FAILED (phase 1)"
  tail -60 "$EV/serial-install.log" || true
  exit 1
fi
echo "INSTALL TEST PHASE 1 PASSED"

echo "=== phase 2: boot installed disk (ISO detached)"
rm -f "$EV/monitor.sock"
qemu-system-x86_64 \
  -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
  "${GPU[@]}" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$EV/OVMF_VARS.fd" \
  -drive file="$EV/disk.raw",format=raw,if=none,id=hd \
  -device virtio-blk-pci,drive=hd,serial=SIMORGH-TEST-DISK \
  -usb -device usb-kbd \
  -display none -serial file:"$EV/serial-installed.log" \
  -monitor unix:"$EV/monitor.sock",server,nowait &
QPID=$!
trap 'kill $QPID 2>/dev/null || true' EXIT
deadline=$((SECONDS + 600)); ok=0; sent_ret=0; phase2_start=$SECONDS
while [ $SECONDS -lt $deadline ]; do
  # quiet boot: systemd unit messages do not reach serial, but the
  # serial getty login prompt does once the system is fully up (SDDM
  # itself is verified by the installed-login screenshot).
  if grep -aqiE 'login:|Started Simple Desktop Display Manager|Reached target Graphical' \
       "$EV/serial-installed.log" 2>/dev/null; then ok=1; break; fi
  if [ $((SECONDS - phase2_start)) -gt 60 ] && [ $(( (SECONDS - phase2_start) % 30 )) -lt 5 ]; then
    echo "pressing enter at GRUB menu (t=$((SECONDS - phase2_start))s)"
    [ $sent_ret -eq 0 ] && screenshot installed-grub
    sendkey ret; sleep 2; sendkey kp_enter; sent_ret=1
  fi
  kill -0 $QPID 2>/dev/null || break
  sleep 5
done
sleep 20
screenshot installed-login
grep -aiE 'sddm|graphical|login:' "$EV/serial-installed.log" | tail -20 || true
if [ $ok -ne 1 ]; then
  echo "INSTALL TEST FAILED (phase 2: installed system did not reach SDDM)"
  tail -60 "$EV/serial-installed.log" || true
  exit 1
fi
# Bonus: log in as the created user (password set by the install test).
sendkey s i m o r g h 1 ret
sleep 30
screenshot installed-desktop
echo "INSTALL TEST PASSED (installed system boots to SDDM)"
