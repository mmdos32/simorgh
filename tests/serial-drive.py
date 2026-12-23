#!/usr/bin/env python3
"""Drive the installed system over the QEMU serial console (CI).

Stages (tests/test-install.sh boots the installed disk between them):
  A  normal boot: verify snapshot stack, write markers, create a
     Snapper snapshot, prove snap-pac with a real local pacman
     transaction, break the marker, grub-reboot into the snapshot.
  B  snapshot boot (GRUB entry, read-only root + overlay): marker is
     the snapshot state; run simorgh-rollback, reboot.
  C  rolled-back normal boot: marker reverted, broken file gone,
     /home marker intact; break again and roll back from a normal
     boot this time, reboot.
  D  rolled back again: marker reverted, SDDM active, power off.

This is the exact path a user would take: GRUB snapshots submenu ->
log in -> sudo simorgh-rollback <n> -> reboot. Login is tester /
simorgh1 (created by the install test). Transcript goes to a file
for evidence; markers SIMORGH_RB_* go to stdout for the CI log.
"""
import os
import re
import shlex
import socket
import sys
import time

SOCK = sys.argv[1]
STAGE = sys.argv[2]
TRANSCRIPT = sys.argv[3]
NUMFILE = sys.argv[4]
PASSWORD = "simorgh1"
DEADLINE = time.time() + 900


def log(msg):
    print(f"SIMORGH_RB_{STAGE} {msg}", flush=True)


class Serial:
    def __init__(self):
        self.buf = ""
        self.sock = None
        while time.time() < DEADLINE:
            try:
                s = socket.socket(socket.AF_UNIX)
                s.settimeout(5)
                s.connect(SOCK)
                self.sock = s
                break
            except OSError:
                time.sleep(2)
        if not self.sock:
            raise RuntimeError("serial socket never appeared")
        self.out = open(TRANSCRIPT, "a")

    def read_more(self, timeout=5):
        self.sock.settimeout(timeout)
        try:
            data = self.sock.recv(65536)
        except (socket.timeout, TimeoutError):
            return ""
        if not data:
            return ""
        text = data.decode("utf-8", "replace")
        self.buf += text
        self.out.write(text)
        self.out.flush()
        return text

    def wait(self, patterns, timeout=300):
        """Wait until any pattern (regex) appears in new output."""
        start = len(self.buf)
        end = time.time() + timeout
        while time.time() < end:
            chunk = self.buf[start:]
            for pat in patterns:
                if re.search(pat, chunk):
                    return pat, chunk
            if not self.read_more(5):
                time.sleep(0.5)
        raise RuntimeError(f"timeout waiting for {patterns}; tail: "
                           f"{self.buf[-2000:]!r}")

    def send(self, line):
        self.out.write(f"\n>>> {line}\n")
        self.out.flush()
        self.sock.sendall((line + "\n").encode())

    def login(self):
        # Nudge getty until it shows a login prompt (GRUB menu eats
        # newlines harmlessly by booting the default entry).
        end = time.time() + 600
        while time.time() < end:
            try:
                self.wait([r"login:", r"Password:"], timeout=20)
                break
            except RuntimeError:
                self.send("")
        else:
            raise RuntimeError("no serial login prompt")
        if "Password:" not in self.buf[-2000:]:
            self.send("tester")
            self.wait([r"Password:"], timeout=60)
        self.send(PASSWORD)
        self.wait([r"\[tester@[^]]+\]\$", r"login incorrect"], timeout=60)
        if "login incorrect" in self.buf[-2000:]:
            raise RuntimeError("serial login failed")
        # Wide tty: findmnt/snapper lines must not wrap at 80 cols.
        self.run("stty cols 250 rows 50", check=False)
        self.run("sudo -v", password=True)

    def run(self, cmd, expect=None, timeout=300, check=True, password=False):
        # Unique end marker per command: the shell prompt itself is
        # useless as a marker (it appears in the command echo, and
        # sudo prompts interleave). The marker line also carries rc.
        self.counter = getattr(self, "counter", 0) + 1
        marker = f"RBDONE{self.counter}END"
        log(f"run: {cmd}")
        start = len(self.buf)
        self.send(f"{cmd}; echo {marker}:$?")
        sent_pw = False
        end = time.time() + timeout
        while time.time() < end:
            chunk = self.buf[start:]
            if re.search(marker + r":\d", chunk):
                break
            if password and not sent_pw and \
                    re.search(r"\[sudo\] password", chunk):
                self.send(PASSWORD)
                sent_pw = True
            if not self.read_more(5):
                time.sleep(0.5)
        else:
            raise RuntimeError(f"timeout running {cmd!r}; tail: "
                               f"{self.buf[-2000:]!r}")
        chunk = self.buf[start:]
        m = re.search(marker + r":(\d+)", chunk)
        rc = int(m.group(1)) if m else -1
        body = chunk[:m.start()] if m else chunk
        # Strip ANSI escapes: grep colourises matches on the tty,
        # which would split the very strings we assert on.
        body = re.sub(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", "", body)
        body = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", body)
        body = body.replace("\r", "")
        # Drop echoed command lines so expects cannot match the echo.
        body = "\n".join(l for l in body.splitlines()
                          if f"echo {marker}" not in l)
        if expect is not None and not re.search(expect, body, re.M):
            raise RuntimeError(f"expected {expect!r} from {cmd!r} "
                               f"(rc={rc}), got:\n{body}")
        if check:
            log(f"ok (rc={rc}): {cmd}")
        return body


def stage_a(s):
    s.run("id", expect=r"tester")
    s.run("findmnt -no FSTYPE,OPTIONS /", expect=r"btrfs.*subvol=/@")
    s.run("snapper -c root list", expect=r"initial install")
    s.run("ls /usr/share/libalpm/hooks/ | grep -i snap", expect=r"snap")
    s.run("systemctl is-enabled snapper-timeline.timer "
          "snapper-cleanup.timer grub-btrfsd.service",
          expect=r"enabled")
    s.run("systemctl is-active grub-btrfsd.service sddm.service",
          expect=r"active")
    s.run("grep -E 'TIMELINE_CREATE|TIMELINE_LIMIT_HOURLY|NUMBER_LIMIT=' "
          "/etc/snapper/configs/root", expect=r'TIMELINE_CREATE="yes"')
    s.run("sudo grep -c menuentry /boot/grub/grub-btrfs.cfg",
          expect=r"^[1-9]", password=True)
    s.run("sudo grep -i 'Simorgh snapshots' /boot/grub/grub.cfg",
          expect=r"Simorgh snapshots", password=True)
    s.run("sudo lsinitcpio /boot/initramfs-linux.img | grep -i overlay",
          expect=r"overlay", timeout=120, password=True)
    # Markers: root marker must roll back, home marker must survive.
    s.run("echo good | sudo tee /etc/simorgh-rollback-marker",
          expect=r"good", password=True)
    s.run("echo home-good > ~/simorgh-home-marker")
    out = s.run("sudo snapper -c root create --description 'ci pre-break' "
                "--print-number", expect=r"^\d+$", password=True)
    num = re.search(r"^(\d+)$", out, re.M).group(1)
    open(NUMFILE, "w").write(num)
    log(f"snapshot number {num}")
    # Prove snap-pac with a real (offline, local) pacman transaction.
    s.run("mkdir -p /tmp/rbpkg && printf '%s\\n' "
          "'pkgname=simorgh-ci-dummy' 'pkgver=1.0' 'pkgrel=1' "
          "'arch=(any)' "
          "'package() { install -Dm644 /dev/null "
          "\"$pkgdir/usr/share/simorgh-ci-dummy/marker\"; }' "
          "> /tmp/rbpkg/PKGBUILD && cd /tmp/rbpkg && "
          "makepkg --noconfirm --nodeps >/tmp/makepkg.log 2>&1; "
          "echo makepkg-rc=$?; tail -3 /tmp/makepkg.log",
          expect=r"makepkg-rc=0", timeout=300)
    s.run("cd ~ && sudo pacman -U --noconfirm "
          "/tmp/rbpkg/simorgh-ci-dummy-1.0-1-any.pkg.tar.zst",
          password=True, timeout=300)
    s.run("snapper -c root list", expect=r"pre.*pacman|pacman.*pre")
    s.run("snapper -c root list", expect=r"post")
    # grub-btrfsd must add the new snapshot to the GRUB menu by itself.
    for _ in range(12):
        out = s.run("sudo grep -c 'ci pre-break' /boot/grub/grub-btrfs.cfg || true",
                    check=False)
        if re.search(r"^[1-9]", out, re.M):
            break
        time.sleep(5)
    else:
        raise RuntimeError("grub-btrfsd never added ci snapshot to menu")
    log("grub-btrfsd updated menu")
    # Break the system, then boot the snapshot via its GRUB entry.
    s.run("echo broken | sudo tee /etc/simorgh-rollback-marker",
          expect=r"broken", password=True)
    s.run("echo broken | sudo tee /etc/simorgh-broken-only",
          expect=r"broken", password=True)
    # grub-btrfs menu structure: "Simorgh snapshots" submenu, inside it
    # one submenu per snapshot (description | date), inside that one
    # menuentry per kernel/initramfs combination. Boot the snapshot
    # entry via grub-reboot with a numeric index path ("2>3>2"):
    # title paths do not descend past the first submenu here (the
    # space-padded snapshot titles never match -- seen in CI), while
    # numeric paths are plain GRUB default-entry syntax.
    entries = s.run("sudo grep -E 'submenu|menuentry' /boot/grub/grub-btrfs.cfg",
                    password=True)
    outer_idx = -1
    ci_idx = None
    inner_idx = -1
    entry_idx = None
    in_ci = False
    for line in entries.splitlines():
        m = re.search(r"(submenu|menuentry)\s+'([^']+)'", line)
        if not m:
            continue
        kind, name = m.group(1), m.group(2)
        if not line.startswith(" "):
            # Top level of grub-btrfs.cfg: header entry + one submenu
            # per snapshot.
            outer_idx += 1
            in_ci = kind == "submenu" and "ci pre-break" in name
            if in_ci:
                ci_idx = outer_idx
                inner_idx = -1
        elif in_ci:
            inner_idx += 1
            if entry_idx is None and kind == "menuentry" and \
                    "vmlinuz-linux & initramfs-linux.img" in name:
                entry_idx = inner_idx
    if ci_idx is None or entry_idx is None:
        raise RuntimeError(
            f"snapshot entry not found (ci={ci_idx} entry={entry_idx})"
            f" in:\n{entries}")
    top = s.run("sudo grep -E '^(menuentry|submenu)' /boot/grub/grub.cfg",
                password=True)
    snap_idx = None
    top_lines = [l for l in top.splitlines()
                 if l.startswith(("menuentry", "submenu"))]
    for i, line in enumerate(top_lines):
        if "Simorgh snapshots" in line:
            snap_idx = i
            break
    if snap_idx is None:
        raise RuntimeError(f"snapshots submenu not in grub.cfg:\n{top}")
    path = f"{snap_idx}>{ci_idx}>{entry_idx}"
    log(f"grub-reboot into snapshot entry {path}")
    s.run(f"sudo grub-reboot '{path}'", password=True)
    s.run("sudo grub-editenv list", expect=r"next_entry")
    log("rebooting into snapshot")
    s.send("sudo reboot")


def stage_b(s):
    num = open(NUMFILE).read().strip()
    s.run("findmnt -no FSTYPE,OPTIONS /",
          expect=rf"@snapshots/{num}/snapshot|overlay")
    s.run("cat /etc/simorgh-rollback-marker", expect=r"^good$")
    s.run("snapper -c root list", expect=r"ci pre-break")
    s.run(f"sudo simorgh-rollback {num} --yes",
          expect=r"rolled back to snapshot", password=True, timeout=300)
    log("rollback done from snapshot boot, rebooting")
    s.send("sudo reboot")


def stage_c(s):
    num = open(NUMFILE).read().strip()
    s.run("findmnt -no FSTYPE,OPTIONS /", expect=r"btrfs.*subvol=/@")
    s.run("cat /etc/simorgh-rollback-marker", expect=r"^good$")
    s.run("test ! -e /etc/simorgh-broken-only && echo broken-file-gone",
          expect=r"broken-file-gone")
    s.run("cat ~/simorgh-home-marker", expect=r"home-good")
    s.run("snapper -c root list", expect=r"ci pre-break")
    s.run("systemctl is-active sddm.service", expect=r"active")
    # Roll back again, this time from a normal boot.
    s.run("echo broken2 | sudo tee /etc/simorgh-rollback-marker",
          expect=r"broken2", password=True)
    s.run(f"sudo simorgh-rollback {num} --yes",
          expect=r"rolled back to snapshot", password=True, timeout=300)
    log("rollback done from normal boot, rebooting")
    s.send("sudo reboot")


def stage_d(s):
    s.run("cat /etc/simorgh-rollback-marker", expect=r"^good$")
    s.run("cat ~/simorgh-home-marker", expect=r"home-good")
    s.run("systemctl is-active sddm.service", expect=r"active")
    s.run("snapper -c root list", expect=r"initial install")
    # Let the harness screenshot the graphical desktop login first.
    ready = os.path.join(os.path.dirname(NUMFILE), "stage-d-ready")
    done = os.path.join(os.path.dirname(NUMFILE), "stage-d-done")
    open(ready, "w").write("ready")
    end = time.time() + 300
    while not os.path.exists(done) and time.time() < end:
        time.sleep(2)
    log("powering off")
    s.send("sudo poweroff")


def main():
    s = Serial()
    s.login()
    log("logged in")
    {"A": stage_a, "B": stage_b, "C": stage_c, "D": stage_d}[STAGE](s)
    log("stage done")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        log(f"FAIL {e}")
        sys.exit(1)
