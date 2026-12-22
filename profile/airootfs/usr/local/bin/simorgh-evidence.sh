#!/usr/bin/env bash
# Live-ISO boot evidence: wait for the Plasma desktop, then report markers to
# the serial console so CI can verify the desktop actually came up.
# Harmless on real hardware (writes only to ttyS0 if present).
exec >/dev/ttyS0 2>&1 || exit 0
for _ in $(seq 1 120); do
  if pgrep -u simorgh -x plasmashell >/dev/null && pgrep -u simorgh -x kwin_wayland >/dev/null; then
    sleep 5
    echo "SIMORGH_DESKTOP_READY"
    plasmashell --version 2>/dev/null || true
    paru --version 2>/dev/null | head -1 || true
    fc-list 2>/dev/null | grep -i -m1 vazir || true
    locale -a 2>/dev/null | grep -i -m1 '^fa_IR' || true
    systemctl is-active sddm NetworkManager pipewire 2>/dev/null || true
    exit 0
  fi
  sleep 5
done
echo "SIMORGH_DESKTOP_TIMEOUT"
pgrep -a -u simorgh || true
