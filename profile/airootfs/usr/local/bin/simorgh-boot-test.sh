#!/usr/bin/env bash
# Live-ISO boot test logs: wait for the Plasma desktop, then report markers to
# the serial console so CI can verify the desktop actually came up.
# Harmless on real hardware (writes only to ttyS0 if present).
# serial-getty owns ttyS0 and its termios (flow control) blocks plain writes
# to the tty, so report through the kernel console instead: /dev/kmsg lines
# are printed by printk to every console, including ttyS0 in CI.
exec > >(while IFS= read -r line; do printf '<3>%s\n' "$line" > /dev/kmsg 2>/dev/null || true; done) 2>&1
echo "SIMORGH_BOOT_TEST_START $(date +%T)"
ls -l /dev/dri/ 2>&1 || true
ls /usr/share/wayland-sessions/ 2>&1 || true
for i in $(seq 1 90); do
  if pgrep -u simorgh -x plasmashell >/dev/null && pgrep -u simorgh -x kwin_wayland >/dev/null; then
    sleep 5
    echo "SIMORGH_DESKTOP_READY"
    plasmashell --version 2>/dev/null || true
    paru --version 2>/dev/null | head -1 || true
    fc-list 2>/dev/null | grep -i -m1 vazir || true
    locale -a 2>/dev/null | grep -i -m1 '^fa_IR' || true
    systemctl is-active sddm NetworkManager pipewire 2>/dev/null || true
    calamares --version 2>/dev/null | head -1 || true
    # CI automated install test: only with the explicit kernel flag
    # (set by tests/test-install.sh via direct kernel boot, never in the
    # GRUB menu) and a SIMORGH-TEST-DISK virtual disk attached.
    if grep -q 'simorgh.installtest=' /proc/cmdline; then
      echo "SIMORGH_INSTALLTEST_START"
      python3 /usr/local/bin/simorgh-install-test.py || echo "SIMORGH_INSTALLTEST_RC $?"
    fi
    exit 0
  fi
  if [ $((i % 6)) -eq 0 ]; then
    echo "SIMORGH_BOOT_TEST_WAIT $((i * 5))s"
    pgrep -a -u simorgh 2>/dev/null | head -20 || true
    loginctl list-sessions --no-legend 2>/dev/null || true
    df -h /run/archiso/cowspace / 2>/dev/null | tail -3 || true
  fi
  if [ "$i" -eq 12 ]; then
    echo "SIMORGH_BOOT_TEST_DIAG60"
    ps aux 2>/dev/null | grep -E 'sddm|plasma|kwin|startplasma' | grep -v grep || true
    journalctl -u sddm --no-pager 2>&1 | tail -80 || true
    journalctl _UID=1000 --no-pager 2>&1 | tail -80 || true
  fi
  sleep 5
done
echo "SIMORGH_DESKTOP_TIMEOUT"
pgrep -a -u simorgh || true
ls -l /dev/dri/ 2>&1 || true
loginctl list-sessions 2>&1 || true
systemctl status sddm --no-pager 2>&1 | tail -20 || true
journalctl -u sddm --no-pager 2>&1 | tail -60 || true
journalctl _UID=1000 --no-pager 2>&1 | tail -60 || true
