#!/usr/bin/env python3
"""Drive an installed Simorgh system over serial for scenario tests.

Usage: serial-scenario.py <serial.sock> <scenario> <transcript>
       <evidence-dir> [welcome-drive.py path]
Stages: for most scenarios a single boot verification; welcome runs
W1 (GUI e2e + rollback) then W2 (verify after reboot) — the harness
boots the disk twice and passes scenario welcome-w1 / welcome-w2.
Login tester/simorgh1 (LUKS passphrase is typed by the harness via
sendkey before the login prompt appears).
"""
import base64
import os
import re
import socket
import sys
import time

SOCK = sys.argv[1]
SCENARIO = sys.argv[2]
TRANSCRIPT = sys.argv[3]
EV = sys.argv[4]
WELCOME_DRIVE = sys.argv[5] if len(sys.argv) > 5 else ""
PASSWORD = "simorgh1"
DEADLINE = time.time() + 1500


def log(msg):
    print(f"SIMORGH_SCENARIO_{SCENARIO} {msg}", flush=True)


class Serial:
    def __init__(self):
        self.buf = ""
        self.sock = None
        self.counter = 0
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
        end = time.time() + 900
        pw_patterns = [r"Password:", r"گذرواژه", r"رمز عبور"]
        while time.time() < end:
            try:
                self.wait([r"login:"] + pw_patterns, timeout=20)
                break
            except RuntimeError:
                self.send("")
        else:
            raise RuntimeError("no serial login prompt")
        if not any(re.search(p, self.buf[-2000:]) for p in pw_patterns):
            self.send("tester")
            self.wait(pw_patterns, timeout=60)
        self.send(PASSWORD)
        time.sleep(3)
        self.run("stty cols 250 rows 50", check=False)
        self.run("id", expect=r"tester")
        self.run("sudo -v", password=True)

    def run(self, cmd, expect=None, timeout=300, check=True, password=False):
        self.counter += 1
        marker = f"SCDONE{self.counter}END"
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
        body = re.sub(r"\x1b\][^\x07\x1b]*(\x07|\x1b\\)", "", body)
        body = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", body)
        body = body.replace("\r", "")
        body = "\n".join(l for l in body.splitlines()
                          if f"echo {marker}" not in l)
        if expect is not None and not re.search(expect, body, re.M):
            raise RuntimeError(f"expected {expect!r} from {cmd!r} "
                               f"(rc={rc}), got:\n{body}")
        if check and rc != 0:
            raise RuntimeError(f"rc={rc} from {cmd!r}:\n{body}")
        if check:
            log(f"ok (rc={rc}): {cmd}")
        return body


def generic(s):
    s.run("cat /etc/os-release | grep -E '^(ID|PRETTY_NAME)='",
          expect=r"simorgh")
    s.run("findmnt -no FSTYPE,SOURCE,OPTIONS /")
    s.run("systemctl is-active sddm.service", expect=r"active")
    s.run("lsblk -f /dev/vda")


def scenario_checks(s):
    if SCENARIO == "alongside":
        s.run("lsblk -nlo NAME,LABEL /dev/vda", expect=r"OTHEROS")
        s.run("sudo mkdir -p /mnt/other && "
              "sudo mount -o ro /dev/disk/by-label/OTHEROS /mnt/other && "
              "cat /mnt/other/simorgh-other-marker.txt",
              expect=r"other-os-data", password=True)
        out = s.run("sudo grep -iE 'menuentry|submenu' /boot/grub/grub.cfg",
                    password=True)
        log("grub entries:\n" + out)
        if "OtherOS" not in out:
            log("SOFT-MISSING grub other-os entry (os-prober)")
    elif SCENARIO == "replace":
        s.run("lsblk -nlo NAME,LABEL /dev/vda", expect=r"DATA")
        out = s.run("lsblk -nlo LABEL /dev/vda")
        if "OTHEROS" in out:
            raise RuntimeError("OTHEROS partition still present")
        s.run("sudo mkdir -p /mnt/data && "
              "sudo mount -o ro /dev/disk/by-label/DATA /mnt/data && "
              "cat /mnt/data/simorgh-data-marker.txt",
              expect=r"data-partition", password=True)
    elif SCENARIO == "manual":
        s.run("findmnt -no FSTYPE,SOURCE /home", expect=r"ext4")
        s.run("cat /home/simorgh-home-marker.txt", expect=r"home-data")
        s.run("snapper -c root list", expect=r"initial install")
    elif SCENARIO == "manual-ext4":
        s.run("findmnt -no FSTYPE /", expect=r"ext4")
        s.run("test ! -e /etc/snapper/configs/root && echo snapper-skipped",
              expect=r"snapper-skipped")
    elif SCENARIO == "luks":
        s.run("findmnt -no SOURCE /", expect=r"/dev/mapper/")
        s.run("lsblk -f /dev/vda", expect=r"crypto_LUKS")
        s.run("snapper -c root list", expect=r"initial install")
    elif SCENARIO in ("swap-file", "swap-partition"):
        s.run("swapon --show --noheadings", expect=r"\S+")
        s.run("cat /proc/swaps", expect=r"partition|file")
    elif SCENARIO == "locale-fa":
        s.run("cat /etc/locale.conf", expect=r"fa_IR")
        s.run("locale | head -3")
        s.run("cat /etc/vconsole.conf; cat ~/.config/kxkbrc")
        s.run("fc-list | grep -i -m1 vazir", expect=r"(?i)vazir")


def ydotool_type(s, text):
    if text:
        s.run(f"YDOTOOL_SOCKET=/tmp/.ydotool_socket ydotool type "
              f"--key-delay 60 '{text}'", timeout=60, check=False)
    s.run("YDOTOOL_SOCKET=/tmp/.ydotool_socket ydotool key 28:1 28:0",
          timeout=60, check=False)


def welcome_drive(s, args, timeout=180):
    env = ("DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
           "QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1")
    out = s.run(f"{env} python3 /tmp/welcome-drive.py {args}",
                timeout=timeout, check=False)
    if "FAIL" in out:
        raise RuntimeError(f"welcome-drive {args} failed:\n{out}")
    return out


def poll(s, cmd, expect, timeout=900, interval=15):
    end = time.time() + timeout
    while time.time() < end:
        out = s.run(cmd, check=False)
        if re.search(expect, out, re.M):
            return out
        time.sleep(interval)
    raise RuntimeError(f"poll timeout: {cmd} expect {expect}")


def welcome_w1(s):
    generic(s)
    # Graphical login is done by the harness (sendkey); wait for it.
    ready = os.path.join(EV, "welcome-ready")
    done = os.path.join(EV, "welcome-done")
    open(ready, "w").write("ready")
    end = time.time() + 600
    while not os.path.exists(done) and time.time() < end:
        time.sleep(2)
    s.run("pgrep -a -x simorgh-welcome && echo welcome-autostarted",
          expect=r"welcome-autostarted")
    # Test tooling in the guest (removed from installed system by
    # design): AT-SPI driver + ydotool for the Konsole sudo prompt.
    s.run("sudo pacman -Sy --noconfirm python-atspi ydotool",
          password=True, timeout=900)
    s.run("sudo bash -c 'nohup ydotoold --socket-path=/tmp/.ydotool_socket "
          ">/tmp/ydotoold.log 2>&1 & sleep 2; "
          "chmod 666 /tmp/.ydotool_socket; ls -l /tmp/.ydotool_socket'",
          password=True)
    src = base64.b64encode(open(WELCOME_DRIVE, "rb").read()).decode()
    # Chunked: one huge echo line exceeds the tty line discipline.
    s.run("rm -f /tmp/welcome-drive.b64", timeout=60)
    for i in range(0, len(src), 1000):
        s.run(f"printf %s '{src[i:i+1000]}' >> /tmp/welcome-drive.b64",
              timeout=60)
    s.run("base64 -d /tmp/welcome-drive.b64 > /tmp/welcome-drive.py && "
          "python3 -c \"import ast; ast.parse(open('/tmp/welcome-drive.py')"
          ".read()); print('drive-ok')\"", expect=r"drive-ok", timeout=120)
    # Relaunch Welcome with accessibility on (autostart instance has
    # no AT-SPI bridge); manual launch is a real user path.
    s.run("pkill -x simorgh-welcome; sleep 1; "
          "ls /run/user/1000/ | grep wayland", check=False)
    s.run("bash -c 'export XDG_RUNTIME_DIR=/run/user/1000 "
          "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
          "WAYLAND_DISPLAY=$(ls /run/user/1000 | grep -m1 \"^wayland-[0-9]*$\") "
          "QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1; "
          "nohup simorgh-welcome >/tmp/welcome.log 2>&1 & sleep 3; "
          "pgrep -a -x simorgh-welcome'", expect=r"simorgh-welcome")
    # NVIDIA: confirm-dialog command path only (no NVIDIA hardware).
    out = welcome_drive(s, "nvidia-confirm")
    if "nvidia packages in confirm dialog: True" not in out:
        raise RuntimeError("nvidia confirm dialog did not name packages")
    log("nvidia confirm path ok (cancelled, not installed)")
    # Optional install: Spectacle through Welcome -> Konsole -> sudo.
    s.run("bash -c 'export XDG_RUNTIME_DIR=/run/user/1000 "
          "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus "
          "WAYLAND_DISPLAY=$(ls /run/user/1000 | grep -m1 \"^wayland-[0-9]*$\"); "
          "konsole --version; nohup konsole -e bash -lc \"echo konsole-test; sleep 30\" "
          ">/tmp/konsole.log 2>&1 & sleep 4; pgrep -a konsole; "
          "cat /tmp/konsole.log; pkill -x konsole; echo diag2-done'",
          check=False)
    welcome_drive(s, "install-spectacle")
    time.sleep(6)
    s.run("pgrep -a konsole; pgrep -a pacman; "
          "cat ~/.cache/simorgh-welcome.log 2>/dev/null; echo diag-done",
          check=False)
    for attempt in range(6):
        ydotool_type(s, PASSWORD)
        time.sleep(20)
        out = s.run("pacman -Q spectacle 2>/dev/null || echo not-yet; "
                    "pgrep -a pacman || echo no-pacman", check=False)
        if "spectacle " in out or "pacman" in out.splitlines()[-1]:
            break
        log(f"welcome install attempt {attempt}: {out.strip()[-120:]}")
    poll(s, "pacman -Q spectacle 2>/dev/null || echo not-yet",
         r"^spectacle ", timeout=1200)
    log("spectacle installed via Welcome")
    ydotool_type(s, "")  # Press Enter to close Konsole
    time.sleep(3)
    # Snapshot create via Welcome.
    s.run("echo good | sudo tee /etc/simorgh-welcome-marker",
          expect=r"good", password=True)
    welcome_drive(s, "create-snapshot")
    time.sleep(6)
    ydotool_type(s, PASSWORD)
    out = poll(s, "snapper -c root list", r"manual", timeout=300)
    num = None
    for line in out.splitlines():
        if "manual" in line:
            m = re.match(r"\s*(\d+)\s*[│|]", line)
            if m:
                num = m.group(1)
    if not num:
        raise RuntimeError(f"manual snapshot number not parsed:\n{out}")
    log(f"manual snapshot #{num} created via Welcome")
    ydotool_type(s, "")
    time.sleep(3)
    # Break marker, roll back via Welcome, reboot.
    s.run("echo broken | sudo tee /etc/simorgh-welcome-marker",
          expect=r"broken", password=True)
    s.run("sudo -v", password=True, check=False)
    welcome_drive(s, f"rollback {num}")
    time.sleep(6)
    ydotool_type(s, PASSWORD)
    time.sleep(30)
    log("rollback via Welcome issued, rebooting")
    s.send("sudo reboot")


def welcome_w2(s):
    generic(s)
    s.run("cat /etc/simorgh-welcome-marker", expect=r"^good$")
    s.run("pacman -Q spectacle", expect=r"^spectacle ")
    s.run("snapper -c root list", expect=r"manual")
    log("powering off")
    s.send("sudo poweroff")


def main():
    s = Serial()
    s.login()
    log("logged in")
    if SCENARIO == "welcome-w1":
        welcome_w1(s)
    elif SCENARIO == "welcome-w2":
        welcome_w2(s)
    else:
        generic(s)
        scenario_checks(s)
        log("powering off")
        s.send("sudo poweroff")
    log("stage done")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        log(f"FAIL {e}")
        sys.exit(1)
