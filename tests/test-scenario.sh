#!/usr/bin/env bash
# Pre-release scenario install test (CI), one scenario per run:
#   1. Prepare a virtual disk (tests/make-disk.py: pre-partitioned for
#      alongside/replace/manual/manual-ext4, blank otherwise).
#   2. Boot the ISO in QEMU+OVMF (direct kernel boot with
#      simorgh.installtest=<scenario>); the live system drives the
#      real Calamares GUI via AT-SPI and verifies the result.
#   3. Boot the installed disk alone and verify over the serial
#      console (tests/serial-scenario.py). Welcome runs two boots
#      (GUI e2e + rollback, then verify). LUKS passphrase is typed
#      via sendkey when the unlock prompt appears.
# Evidence lands in evidence-prerelease-<scenario>/.
# Virtual disks only, never physical.
# Usage: ./tests/test-scenario.sh out/simorgh-*.iso <scenario> [timeout]
set -uo pipefail
cd "$(dirname "$0")/.."
ISO="${1:?usage: test-scenario.sh <iso> <scenario> [timeout]}"
SCENARIO="${2:?usage: test-scenario.sh <iso> <scenario> [timeout]}"
TIMEOUT="${3:-2700}"
EV="evidence-prerelease-$SCENARIO"
mkdir -p "$EV"
rm -f "$EV"/serial-*.log "$EV"/*.ppm "$EV"/*.png "$EV"/monitor.sock \
      "$EV"/serial.sock "$EV"/disk.raw "$EV"/vmlinuz "$EV"/initrd.img \
      "$EV"/welcome-ready "$EV"/welcome-done "$EV"/transcript-*.log

OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
         /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [ -f "$p" ] && OVMF_CODE="$p" && break
done
[ -n "$OVMF_CODE" ] || { echo "OVMF firmware not found" >&2; exit 1; }
cp "${OVMF_CODE/CODE/VARS}" "$EV/OVMF_VARS.fd"

ACCEL=(-cpu qemu64)
if [ -w /dev/kvm ]; then ACCEL=(-enable-kvm -cpu host); echo "using KVM"; else echo "no KVM, TCG"; fi
GPU=(-vga std)
if qemu-system-x86_64 -device help 2>/dev/null | grep -q 'virtio-vga'; then GPU=(-device virtio-vga); fi

bsdtar -xOf "$ISO" simorgh/boot/x86_64/vmlinuz-linux > "$EV/vmlinuz"
cat <(bsdtar -xOf "$ISO" simorgh/boot/intel-ucode.img) \
    <(bsdtar -xOf "$ISO" simorgh/boot/x86_64/initramfs-linux.img) > "$EV/initrd.img"
LABEL=$(blkid -o value -s LABEL "$ISO")
echo "iso label: $LABEL scenario: $SCENARIO"

python3 tests/make-disk.py "$SCENARIO" "$EV/disk.raw" || exit 1

screenshot() {
  python3 - "$EV" "$1" <<'PY' || true
import socket, sys, time
ev, name = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect(f"{ev}/monitor.sock")
s.recv(4096)
s.sendall(f"screendump {ev}/{name}.ppm\n".encode())
time.sleep(2)
PY
  [ -f "$EV/$1.ppm" ] && python3 scripts/ppm2png.py "$EV/$1.ppm" "$EV/$1.png" || true
}
sendkey() {
  python3 - "$EV" "$@" <<'PY' || true
import socket, sys, time
ev, keys = sys.argv[1], sys.argv[2:]
s = socket.socket(socket.AF_UNIX)
s.settimeout(10); s.connect(f"{ev}/monitor.sock")
s.recv(4096)
for k in keys:
    s.sendall(f"sendkey {k}\n".encode()); time.sleep(0.25)
time.sleep(1)
PY
}

echo "=== phase 1: install scenario $SCENARIO (timeout ${TIMEOUT}s)"
qemu-system-x86_64 \
  -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
  "${GPU[@]}" \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$EV/OVMF_VARS.fd" \
  -kernel "$EV/vmlinuz" -initrd "$EV/initrd.img" \
  -append "archisobasedir=simorgh archisolabel=$LABEL cow_spacesize=2G systemd.firstboot=no console=tty0 console=ttyS0,115200 simorgh.installtest=$SCENARIO" \
  -cdrom "$ISO" \
  -drive file="$EV/disk.raw",format=raw,if=none,id=hd \
  -device virtio-blk-pci,drive=hd,serial=SIMORGH-TEST-DISK \
  -nic user,model=virtio-net-pci \
  -display none -serial file:"$EV/serial-install.log" \
  -monitor unix:"$EV/monitor.sock",server,nowait &
QPID=$!
deadline=$((SECONDS + TIMEOUT)); ok=0; shot_sidebar=0; shot_part=0; shot_exec=0
clicks_done=0; types_done=0
host_inject() {
  python3 - "$EV" "$clicks_done" "$types_done" <<'PYEOF'
import re, socket, sys, time
ev, clicks_done, types_done = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
try:
    txt = open(f"{ev}/serial-install.log", errors="replace").read()
except OSError:
    txt = ""
clicks = re.findall(r"SIMORGH_INSTALL CLICK (\d+) (\d+) (\d)", txt)
types = re.findall(r"SIMORGH_INSTALL TYPE (\S+)", txt)
def mon(cmds):
    s = socket.socket(socket.AF_UNIX); s.settimeout(10)
    s.connect(f"{ev}/monitor.sock"); s.recv(4096)
    for c in cmds:
        s.sendall((c + "\n").encode()); time.sleep(0.35)
    s.close()
keymap = {"-": "minus", "_": "shift-minus"}
for x, y, dbl in clicks[clicks_done:]:
    # PS/2 relative pointer: slam to top-left, then step to target.
    cmds = ["mouse_move -2000 -2000"]
    rx, ry = int(x), int(y)
    while rx > 0 or ry > 0:
        dx, dy = min(rx, 200), min(ry, 200)
        cmds.append(f"mouse_move {dx} {dy}")
        rx -= dx; ry -= dy
    cmds += ["mouse_button 1", "mouse_button 0"]
    if dbl == "1":
        cmds += ["mouse_button 1", "mouse_button 0"]
    mon(cmds); print(f"host click {x},{y} double={dbl}", flush=True)
for value in types[types_done:]:
    keys = []
    for ch in value:
        if ch.isupper():
            keys.append("shift-" + ch.lower())
        else:
            keys.append(keymap.get(ch, ch))
    mon([f"sendkey {k}" for k in keys])
    print(f"host typed {len(value)} chars", flush=True)
print(f"INJECTED {len(clicks)} {len(types)}")
PYEOF
}
while [ $SECONDS -lt $deadline ]; do
  if grep -aq 'SIMORGH_INSTALL_DONE' "$EV/serial-install.log" 2>/dev/null; then ok=1; break; fi
  if grep -aq 'SIMORGH_INSTALL_FAIL' "$EV/serial-install.log" 2>/dev/null; then break; fi
  if grep -aq 'SIMORGH_INSTALLTEST_RC' "$EV/serial-install.log" 2>/dev/null; then
    echo "guest install-test driver died"; break
  fi
  if [ $shot_sidebar -eq 0 ] && grep -aq 'page buttons' "$EV/serial-install.log" 2>/dev/null; then
    sleep 3; screenshot calamares-sidebar; shot_sidebar=1
  fi
  if [ $shot_part -eq 0 ] && grep -aq 'tree dump partition' "$EV/serial-install.log" 2>/dev/null; then
    sleep 2; screenshot partition-page; shot_part=1
  fi
  if [ $shot_exec -eq 0 ] && grep -aq 'SIMORGH_INSTALL_EXEC' "$EV/serial-install.log" 2>/dev/null; then
    sleep 20; screenshot install-progress; shot_exec=1
  fi
  inj=$(host_inject); echo "$inj" | grep -v '^INJECTED' || true
  inj=$(echo "$inj" | tail -1)
  clicks_done=$(echo "$inj" | cut -d' ' -f2)
  types_done=$(echo "$inj" | cut -d' ' -f3)
  kill -0 $QPID 2>/dev/null || break
  sleep 2
done
screenshot install-final
grep -aE 'SIMORGH_INSTALL|verify |page buttons|tree dump' "$EV/serial-install.log" | tail -80 || true
for _ in $(seq 1 12); do kill -0 $QPID 2>/dev/null || break; sleep 5; done
kill $QPID 2>/dev/null || true; wait $QPID 2>/dev/null || true
if [ $ok -ne 1 ]; then
  echo "SCENARIO $SCENARIO INSTALL FAILED"
  tail -80 "$EV/serial-install.log" || true
  exit 1
fi
echo "SCENARIO $SCENARIO INSTALL PASSED"

boot_installed() { # $1 stage label for serial-scenario, $2 screenshot
  local stage="$1" shot="${2:-}"
  rm -f "$EV/monitor.sock" "$EV/serial.sock"
  qemu-system-x86_64 \
    -machine q35 "${ACCEL[@]}" -m 6144 -smp 4 \
    "${GPU[@]}" \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$EV/OVMF_VARS.fd" \
    -drive file="$EV/disk.raw",format=raw,if=none,id=hd \
    -device virtio-blk-pci,drive=hd,serial=SIMORGH-TEST-DISK \
    -nic user,model=virtio-net-pci \
      -display none -no-reboot \
    -chardev socket,id=ser0,path="$EV/serial.sock",server=on,wait=off,logfile="$EV/serial-boot-$stage.log" \
    -serial chardev:ser0 \
    -monitor unix:"$EV/monitor.sock",server,nowait &
  QPID=$!
  trap 'kill $QPID 2>/dev/null || true' EXIT
  python3 tests/serial-scenario.py "$EV/serial.sock" "$stage" \
    "$EV/transcript-$stage.log" "$EV" tests/welcome-drive.py &
  DPID=$!
  local deadline=$((SECONDS + 1800)) shot_done=0 luks_typed=0 welcomed=0
  while kill -0 $DPID 2>/dev/null; do
    if [ $SECONDS -gt $deadline ]; then
      echo "SCENARIO $stage FAILED (driver timeout)"
      screenshot "timeout-$stage"
      kill $DPID $QPID 2>/dev/null || true
      tail -60 "$EV/transcript-$stage.log" || true
      exit 1
    fi
    if [ "$SCENARIO" = "luks" ] && [ $luks_typed -eq 0 ]; then
      if grep -aqiE 'passphrase|Enter.*password.*disk|unlock' \
           "$EV/serial-boot-$stage.log" 2>/dev/null; then
        sleep 3; screenshot luks-prompt
        # simorgh-luks-1 + Enter, typed like a user at the console.
        sendkey s i m o r g h minus l u k s minus 1 ret
        luks_typed=1
        echo "typed LUKS passphrase via sendkey"
      fi
    elif ! grep -aq 'login:' "$EV/serial-boot-$stage.log" 2>/dev/null; then
      # GRUB menu may wait (recordfail); Enter boots the default.
      sendkey ret
    elif [ -n "$shot" ] && [ $shot_done -eq 0 ]; then
      sleep 20; screenshot "$shot"; shot_done=1
    fi
    if [ "$stage" = "welcome-w1" ] && [ $welcomed -eq 0 ] \
         && [ -f "$EV/welcome-ready" ]; then
      sleep 15; screenshot welcome-login
      sendkey s i m o r g h 1 ret
      sleep 45; screenshot welcome-desktop
      touch "$EV/welcome-done"
      welcomed=1
    fi
    kill -0 $QPID 2>/dev/null || break
    sleep 10
  done
  wait $DPID; local drc=$?
  if [ $drc -ne 0 ]; then
    echo "SCENARIO $stage FAILED (rc=$drc)"
    screenshot "failed-$stage"
    tail -80 "$EV/transcript-$stage.log" || true
    kill $QPID 2>/dev/null || true
    exit 1
  fi
  echo "SCENARIO $stage BOOT VERIFY PASSED"
  for _ in $(seq 1 36); do kill -0 $QPID 2>/dev/null || break; sleep 5; done
  kill $QPID 2>/dev/null || true
  wait $QPID 2>/dev/null || true
  trap - EXIT
}

if [ "$SCENARIO" = "welcome" ]; then
  boot_installed welcome-w1 ""
  boot_installed welcome-w2 installed-desktop
else
  boot_installed "$SCENARIO" installed-login
fi
echo "SCENARIO $SCENARIO TEST PASSED"
