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
      "$EV"/monitor.sock "$EV"/disk.raw "$EV"/vmlinuz "$EV"/initrd.img \
      "$EV"/serial-rollback-*.log "$EV"/rollback-transcript-*.log \
      "$EV"/snapshot-num.txt "$EV"/stage-d-ready "$EV"/stage-d-done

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
deadline=$((SECONDS + TIMEOUT)); ok=0; shot_exec=0; shot_cal=0; shot_sidebar=0
while [ $SECONDS -lt $deadline ]; do
  if grep -aq 'SIMORGH_INSTALL_DONE' "$EV/serial-install.log" 2>/dev/null; then ok=1; break; fi
  if grep -aq 'SIMORGH_INSTALL_FAIL' "$EV/serial-install.log" 2>/dev/null; then break; fi
  if grep -aq 'SIMORGH_INSTALLTEST_RC' "$EV/serial-install.log" 2>/dev/null; then
    echo "guest install-test driver died"; break
  fi
  if [ $shot_cal -eq 0 ] && [ $SECONDS -gt 100 ]; then
    screenshot calamares; shot_cal=1
  fi
  # Sidebar evidence: grab the installer as soon as its first page
  # is up, while the full step list is on screen (Phase 6 fix for
  # the black/unreadable sidebar reported 2026-12-23).
  if [ $shot_sidebar -eq 0 ] && grep -aq 'page buttons' "$EV/serial-install.log" 2>/dev/null; then
    sleep 3; screenshot calamares-sidebar; shot_sidebar=1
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

# Phases 2-5 (Phase 4 rollback test): boot the installed disk alone
# (ISO detached) four times, driving it over the serial console with
# tests/serial-drive.py -- the same path a user takes:
#   A normal boot: snapshot stack checks, markers, snapper snapshot,
#     snap-pac via a real local pacman transaction, break marker,
#     grub-reboot into the snapshot entry.
#   B snapshot boot (GRUB entry): marker reverted in snapshot;
#     simorgh-rollback, reboot.
#   C rolled-back boot: marker reverted, home intact; break and roll
#     back again from a normal boot, reboot.
#   D rolled back again: SDDM active, desktop screenshot, power off.
boot_installed() { # $1 stage letter, $2 screenshot basename or ""
  local stage="$1" shot="${2:-}"
  rm -f "$EV/monitor.sock" "$EV/serial.sock"
  qemu-system-x86_64 \
    -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
    "${GPU[@]}" \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$EV/OVMF_VARS.fd" \
    -drive file="$EV/disk.raw",format=raw,if=none,id=hd \
    -device virtio-blk-pci,drive=hd,serial=SIMORGH-TEST-DISK \
    -usb -device usb-kbd \
    -display none -no-reboot \
    -chardev socket,id=ser0,path="$EV/serial.sock",server=on,wait=off,logfile="$EV/serial-rollback-$stage.log" \
    -serial chardev:ser0 \
    -monitor unix:"$EV/monitor.sock",server,nowait &
  QPID=$!
  trap 'kill $QPID 2>/dev/null || true' EXIT
  python3 tests/serial-drive.py "$EV/serial.sock" "$stage" \
    "$EV/rollback-transcript-$stage.log" "$EV/snapshot-num.txt" &
  DPID=$!
  local deadline=$((SECONDS + 1200)) shot_done=0 navigated=0
  while kill -0 $DPID 2>/dev/null; do
    if [ $SECONDS -gt $deadline ]; then
      echo "ROLLBACK TEST FAILED (stage $stage driver timeout)"
      kill $DPID $QPID 2>/dev/null || true
      tail -40 "$EV/rollback-transcript-$stage.log" || true
      exit 1
    fi
    # GRUB may wait at the menu (recordfail); press enter until the
    # serial login prompt appears.
    if ! grep -aq 'login:' "$EV/serial-rollback-$stage.log" 2>/dev/null; then
      if [ "$stage" = "B" ] && [ $navigated -eq 0 ]; then
        # grub-reboot opened the "Simorgh snapshots" submenu with the
        # header entry highlighted. Entries: header, snap-pac post,
        # snap-pac pre, ci pre-break, initial install. Navigate like a
        # user: down to ci pre-break, enter, down past header+fallback
        # to the linux kernel entry, enter.
        sleep 7; screenshot grub-menu
        sendkey down; sleep 1; sendkey down; sleep 1; sendkey down; sleep 1
        sendkey ret; sleep 3; screenshot grub-snapshot-menu
        sendkey down; sleep 1; sendkey down; sleep 1; sendkey ret
        navigated=1
      elif [ "$stage" != "B" ]; then
        sendkey ret
      fi
    elif [ -n "$shot" ] && [ $shot_done -eq 0 ]; then
      sleep 20; screenshot "$shot"; shot_done=1
    fi
    if [ "$stage" = "D" ] && [ $shot_done -eq 0 ] && [ -f "$EV/stage-d-ready" ]; then
      screenshot rolledback-login
      sendkey s i m o r g h 1 ret
      sleep 45
      screenshot rolledback-desktop
      # Welcome autostarts on first login of the installed system;
      # give it a moment and capture it as Phase 6 evidence.
      sleep 10
      screenshot welcome
      touch "$EV/stage-d-done"
      shot_done=1
    fi
    kill -0 $QPID 2>/dev/null || break
    sleep 10
  done
  wait $DPID; local drc=$?
  if [ $drc -ne 0 ]; then
    echo "ROLLBACK TEST FAILED (stage $stage rc=$drc)"
    tail -60 "$EV/rollback-transcript-$stage.log" || true
    kill $QPID 2>/dev/null || true
    exit 1
  fi
  echo "ROLLBACK STAGE $stage PASSED"
  # Guest reboots (stages A-C) or powers off (D); -no-reboot makes
  # QEMU exit either way, preserving grubenv next_entry for stage B.
  for _ in $(seq 1 36); do kill -0 $QPID 2>/dev/null || break; sleep 5; done
  kill $QPID 2>/dev/null || true
  wait $QPID 2>/dev/null || true
  trap - EXIT
}

echo "=== phase 2: installed boot, snapshot stack + break (stage A)"
boot_installed A installed-login
echo "=== phase 3: snapshot boot + rollback (stage B)"
boot_installed B snapshot-login
echo "=== phase 4: rolled-back boot + rollback from normal boot (stage C)"
boot_installed C ""
echo "=== phase 5: rolled back again (stage D)"
boot_installed D ""
echo "INSTALL + ROLLBACK TEST PASSED"
