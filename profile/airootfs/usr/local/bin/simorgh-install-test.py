#!/usr/bin/env python3
"""CI automated Calamares install test (live ISO only).

Triggered ONLY by the kernel cmdline flag simorgh.installtest=1 (set by
tests/test-install.sh via direct kernel boot; never in the GRUB menu) and
only when a disk with serial SIMORGH-TEST-DISK is attached. It preseeds
the installer (erase-disk choice, test user), launches the real Calamares
GUI on the live Plasma session, and drives it through the AT-SPI
accessibility tree: Next through welcome/locale/keyboard/partition,
fills the password on the users page, Install on summary, waits for the
exec phase, clicks Done. Then it verifies the installed disk (btrfs
subvolumes, fstab, grub entries, created user, live bits gone) and
powers off. Markers go to stdout, which the evidence service forwards
to the serial console via /dev/kmsg.

This is GUI automation of the real installer, not an unattended mode:
Calamares has no answer-file mechanism, so the pages a human would see
are exactly the pages driven here.
"""
import glob
import os
import re
import subprocess
import sys
import time

PASSWORD = "simorgh1"
DEADLINE = time.time() + 50 * 60


def log(msg):
    for line in str(msg).splitlines() or [""]:
        print(f"SIMORGH_INSTALL {line}", flush=True)
        time.sleep(0.03)  # avoid printk ratelimit dropping lines


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def guard():
    cmdline = open("/proc/cmdline").read()
    if "simorgh.installtest=1" not in cmdline:
        log("SKIP no installtest flag")
        return False
    ids = " ".join(os.listdir("/dev/disk/by-id")) if os.path.isdir("/dev/disk/by-id") else ""
    if "SIMORGH-TEST" not in ids:
        log(f"FAIL test disk serial not found: {ids}")
        return False
    log(f"guard ok, disks: {run(['lsblk', '-dno', 'NAME,SIZE,MODEL,SERIAL']).stdout.strip()}")
    return True


def preseed():
    p = "/etc/calamares/modules/partition.conf"
    s = open(p).read().replace("initialPartitioningChoice: none",
                                "initialPartitioningChoice: erase")
    open(p, "w").write(s)
    u = "/etc/calamares/modules/users.conf"
    s = open(u).read()
    if "presets:" not in s:
        s += ("\npresets:\n"
              "    fullName:\n        value: \"Test User\"\n        editable: true\n"
              "    loginName:\n        value: \"tester\"\n        editable: true\n")
        open(u, "w").write(s)
    log("preseeded erase-disk + test user")


def session_env():
    runtime = "/run/user/1000"
    wayland = sorted(glob.glob(runtime + "/wayland-*"))
    wayland = [w for w in wayland if not w.endswith(".lock")]
    env = dict(os.environ)
    env.update({
        "XDG_RUNTIME_DIR": runtime,
        "WAYLAND_DISPLAY": os.path.basename(wayland[0]) if wayland else "wayland-0",
        "DBUS_SESSION_BUS_ADDRESS": f"unix:path={runtime}/bus",
        "QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "1",
    })
    return env


def wait_desktop():
    for _ in range(90):
        if run(["pgrep", "-u", "simorgh", "-x", "plasmashell"]).returncode == 0:
            log("desktop ready")
            return True
        time.sleep(5)
    log("FAIL desktop never came up")
    return False


# ---- AT-SPI helpers -------------------------------------------------------

def walk(obj, depth=0, out=None):
    if out is None:
        out = []
    try:
        name = obj.name or ""
        role = obj.getRoleName()
        state = obj.getState()
        import pyatspi
        showing = state.contains(pyatspi.STATE_SHOWING)
        enabled = state.contains(pyatspi.STATE_ENABLED)
        out.append((obj, name, role, showing, enabled))
        for i in range(obj.childCount):
            child = obj.getChildAtIndex(i)
            if child:
                walk(child, depth + 1, out)
    except Exception:
        pass
    return out


def find_app():
    import pyatspi
    desktop = pyatspi.Registry.getDesktop(0)
    for i in range(desktop.childCount):
        app = desktop.getChildAtIndex(i)
        if app and "calamares" in (app.name or "").lower():
            return app
    return None


def buttons(items):
    return [(o, n) for (o, n, r, sh, en) in items
            if sh and en and r in ("push button", "button") and n.strip()]


def click(obj, label):
    log(f"click {label!r}")
    try:
        obj.queryAction().doAction(0)
        return True
    except Exception as e:
        log(f"click failed {label!r}: {e}")
        return False


def signature(items):
    return tuple(sorted((r, n) for (o, n, r, sh, en) in items if sh and n.strip()))


def set_passwords(items):
    fields = [o for (o, n, r, sh, en) in items
              if sh and en and r == "password text"]
    if not fields:
        return False
    done = True
    for f in fields:
        try:
            cur = f.queryText().getText(0, -1)
        except Exception:
            cur = ""
        if cur:
            continue
        ok = False
        try:
            f.queryEditableText().setTextContents(PASSWORD)
            ok = bool(f.queryText().getText(0, -1))
        except Exception as e:
            log(f"setTextContents failed: {e}")
        if not ok:
            # Fallback: focus + synthetic typing via ydotool/uinput.
            try:
                f.queryComponent().grabFocus()
                time.sleep(0.5)
                env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
                subprocess.run(["ydotool", "type", "--key-delay", "60", PASSWORD],
                               env=env, timeout=30)
                ok = bool(f.queryText().getText(0, -1))
            except Exception as e:
                log(f"ydotool typing failed: {e}")
        log(f"password field set: {ok}")
        done = done and ok
    return done


def drive(pid):
    last_sig = None
    last_dump = 0
    exec_seen = False
    start = time.time()
    while time.time() < DEADLINE:
        if not os.path.exists(f"/proc/{pid}"):
            log("calamares process exited")
            return exec_seen
        app = find_app()
        if app is None:
            if time.time() - last_dump > 30:
                import pyatspi
                desk = pyatspi.Registry.getDesktop(0)
                names = []
                for i in range(desk.childCount):
                    a = desk.getChildAtIndex(i)
                    names.append(a.name if a else None)
                log(f"waiting for calamares a11y app, desktop apps={names}")
                last_dump = time.time()
            if not exec_seen and time.time() - start > 600:
                log("FAIL calamares never appeared in a11y tree")
                return False
            time.sleep(3)
            continue
        items = walk(app)
        sig = signature(items)
        btns = buttons(items)
        names = [n.strip() for (_, n) in btns]
        if sig != last_sig:
            labels = sorted({n.strip() for (o, n, r, sh, en) in items
                             if sh and n.strip() and r in ("label", "heading", "push button", "button")})
            log(f"page buttons={names} labels={labels[:12]}")
            last_sig = sig
        elif time.time() - last_dump > 120:
            log(f"waiting, buttons={names}")
            last_dump = time.time()

        # Error dialog?
        texts = " ".join(n for (o, n, r, sh, en) in items if sh)
        if re.search(r"Installation Failed|failed to|Error", texts) and \
                any(n in ("OK", "Close") for n in names):
            log("FAIL installer error dialog")
            for (o, n, r, sh, en) in items:
                if sh and n.strip():
                    log(f"  {r}: {n.strip()[:200]}")
            return False

        # Finished page
        for (o, n) in btns:
            if n.strip() == "Done":
                click(o, "Done")
                time.sleep(5)
                return True
        # Summary / confirm dialog
        clicked = False
        for want in ("install now", "install"):
            for (o, n) in btns:
                if n.strip().lower() == want:
                    exec_seen = True
                    log("SIMORGH_INSTALL_EXEC starting")
                    click(o, want)
                    clicked = True
                    break
            if clicked:
                break
        if clicked:
            time.sleep(5)
            continue
        # Users page passwords
        pw = [1 for (o, n, r, sh, en) in items if sh and r == "password text"]
        if pw:
            set_passwords(items)
            time.sleep(2)
            items = walk(app)
            btns = buttons(items)
        # Partition page: explicitly click the Erase radio (preseeding
        # initialPartitioningChoice alone left Calamares on ext4 despite
        # the btrfs default -- the fs choice seems tied to user action).
        if not getattr(drive, "erase_clicked", False) and \
                any("Select storage device" in n for (o, n, r, sh, en) in items):
            log("partition page tree: " + str(
                [(rr, nn.strip()[:60], ee) for (oo, nn, rr, ss, ee) in items
                 if ss][:60]))
            for (o, n, r, sh, en) in items:
                if sh and en and n.strip().startswith("Erase disk"):
                    click(o, f"Erase disk ({r})")
                    break
            drive.erase_clicked = True
            time.sleep(3)
            items = walk(app)
            btns = buttons(items)
        # Next
        for (o, n) in btns:
            if n.strip() in ("Next", "Next >"):
                click(o, "Next")
                time.sleep(4)
                break
        else:
            time.sleep(5)
    log("FAIL drive timeout")
    return False


def verify():
    ok = True
    def check(label, cond, detail=""):
        nonlocal ok
        log(f"verify {label}: {'ok' if cond else 'FAIL'} {detail}")
        ok = ok and cond
    lsblk = run(["lsblk", "-f", "/dev/vda"]).stdout
    log("lsblk:\n" + lsblk)
    check("esp vfat", "vfat" in lsblk)
    check("root btrfs", "btrfs" in lsblk)
    check("boot ext4", "ext4" in lsblk)
    parts = {}
    for line in run(["lsblk", "-nlo", "NAME,FSTYPE", "/dev/vda"]).stdout.splitlines():
        f = line.split()
        if len(f) == 2:
            parts.setdefault(f[1], "/dev/" + f[0])
    log(f"partitions by fstype: {parts}")
    os.makedirs("/mnt/verify", exist_ok=True)
    r = run(["mount", "-o", "ro,subvol=/", parts.get("btrfs", "/dev/vda3"),
             "/mnt/verify"])
    check("mount top-level", r.returncode == 0, r.stderr.strip())
    if r.returncode != 0:
        return False
    subs = run(["btrfs", "subvolume", "list", "/mnt/verify"]).stdout
    log("subvolumes:\n" + subs)
    for sv in ("@", "@home", "@var_log", "@snapshots"):
        check(f"subvol {sv}", re.search(rf"path {re.escape(sv)}$", subs, re.M) is not None)
    root = "/mnt/verify/@"
    def read(p):
        try:
            return open(root + p).read()
        except OSError:
            return ""
    passwd = read("/etc/passwd")
    check("user tester", re.search(r"^tester:", passwd, re.M) is not None)
    check("live user gone", re.search(r"^simorgh:", passwd, re.M) is None)
    fstab = read("/etc/fstab")
    log("fstab:\n" + fstab)
    check("fstab @ compress=zstd", "subvol=/@" in fstab and "compress=zstd" in fstab)
    check("fstab @home", "subvol=/@home" in fstab)
    check("fstab @snapshots", "subvol=/@snapshots" in fstab)
    os.makedirs("/mnt/verify-boot", exist_ok=True)
    run(["mount", "-o", "ro", parts.get("ext4", "/dev/vda2"), "/mnt/verify-boot"])
    try:
        grub = open("/mnt/verify-boot/grub/grub.cfg").read()
    except OSError:
        grub = read("/boot/grub/grub.cfg")
    log("grub.cfg timeout lines: " + repr(
        [l for l in grub.splitlines() if "timeout" in l or "recordfail" in l or "terminal" in l]))
    log("grub.cfg linux lines: " + repr(
        [l.strip() for l in grub.splitlines() if "linux" in l and "vmlinuz" in l][:4]))
    log("boot files: " + repr(sorted(os.listdir("/mnt/verify-boot")) if os.path.isdir("/mnt/verify-boot") else []))
    check("grub linux entry", "vmlinuz-linux" in grub)
    check("grub lts entry", "vmlinuz-linux-lts" in grub)
    check("no autologin", not os.path.exists(root + "/etc/sddm.conf.d/autologin.conf"))
    check("no evidence service", not os.path.exists(root + "/etc/systemd/system/simorgh-evidence.service"))
    check("no calamares config", not os.path.exists(root + "/etc/calamares"))
    check("no calamares binary", not os.path.exists(root + "/usr/bin/calamares"))
    check("paru kept", os.path.exists(root + "/usr/bin/paru"))
    check("tester home", os.path.isdir("/mnt/verify/@home/tester"))
    kxk = ""
    try:
        kxk = open("/mnt/verify/@home/tester/.config/kxkbrc").read()
    except OSError:
        pass
    check("keyboard us,ir alt+shift", "us,ir" in kxk and "alt_shift" in kxk)
    # Phase 4 snapshot stack
    snapcfg = read("/etc/snapper/configs/root")
    log("snapper config:\n" + snapcfg)
    check("snapper root config", 'SUBVOLUME="/"' in snapcfg)
    check("snapper timeline on", 'TIMELINE_CREATE="yes"' in snapcfg)
    check("snapper retention", 'TIMELINE_LIMIT_HOURLY="5"' in snapcfg
          and 'NUMBER_LIMIT="10"' in snapcfg)
    info = ""
    try:
        info = open("/mnt/verify/@snapshots/1/info.xml").read()
    except OSError:
        pass
    log("initial snapshot info.xml: " + info.replace("\n", " ")[:300])
    check("initial snapshot", "initial install" in info
          and os.path.exists("/mnt/verify/@snapshots/1/snapshot/etc/os-release"))
    for unit in ("timers.target.wants/snapper-timeline.timer",
                 "timers.target.wants/snapper-cleanup.timer",
                 "multi-user.target.wants/grub-btrfsd.service"):
        check(f"enabled {unit}", os.path.lexists(
            root + "/etc/systemd/system/" + unit))
    hooks = []
    try:
        hooks = os.listdir(root + "/usr/share/libalpm/hooks")
    except OSError:
        pass
    log("libalpm hooks: " + repr(sorted(hooks)))
    check("snap-pac hooks", any("snap" in h for h in hooks))
    check("simorgh-rollback kept", os.path.exists(root + "/usr/local/bin/simorgh-rollback"))
    check("snapper setup removed", not os.path.exists(
        root + "/usr/local/bin/simorgh-snapper-setup.sh"))
    check("overlayfs hook", "grub-btrfs-overlayfs" in read("/etc/mkinitcpio.conf"))
    # Phase 5 branding (Alborz Dawn + three-feather wing)
    check("os-release simorgh logo", "LOGO=simorgh-logo" in read("/etc/os-release"))
    check("wallpaper installed", os.path.exists(
        root + "/usr/share/wallpapers/SimorghAlborzDawn/contents/images/1920x1080.jpg"))
    check("logo svg installed", os.path.exists(root + "/usr/share/pixmaps/simorgh-logo.svg"))
    check("color scheme installed", "SimorghDawn" in read(
        "/usr/share/color-schemes/SimorghDawn.colors"))
    check("plymouth theme installed", os.path.exists(
        root + "/usr/share/plymouth/themes/simorgh/simorgh.plymouth")
        and "Theme=simorgh" in read("/etc/plymouth/plymouthd.conf"))
    check("plymouth hook", "plymouth" in read("/etc/mkinitcpio.conf"))
    check("grub theme on boot partition", os.path.exists(
        "/mnt/verify-boot/grub/themes/simorgh/theme.txt")
        and os.path.exists("/mnt/verify-boot/grub/themes/simorgh/background.png"))
    check("grub theme in cfg", "themes/simorgh/theme.txt" in grub)
    check("splash in grub cfg", "splash" in grub)
    check("sddm breeze theme", "Current=breeze" in read(
        "/etc/sddm.conf.d/20-simorgh-theme.conf"))
    try:
        gb = open("/mnt/verify-boot/grub/grub-btrfs.cfg").read()
    except OSError:
        gb = ""
    log("grub-btrfs.cfg menuentries: " + repr(
        [l.strip() for l in gb.splitlines()
         if "menuentry" in l or "submenu" in l][:8]))
    log("grub-btrfs.cfg linux lines: " + repr(
        [l.strip() for l in gb.splitlines() if "vmlinuz" in l][:4]))
    check("grub snapshot entry", "initial install" in gb and "vmlinuz-linux" in gb)
    check("grub snapshots submenu", "Simorgh snapshots" in grub)
    esp = run(["mount", "-o", "ro", "/dev/vda1", "/mnt/verify-esp"]) \
        if os.makedirs("/mnt/verify-esp", exist_ok=True) is None else None
    if esp and esp.returncode == 0:
        efi = []
        for dp, _, fn in os.walk("/mnt/verify-esp"):
            efi += [os.path.join(dp, f) for f in fn]
        log("esp files: " + ", ".join(sorted(efi)))
        check("grub efi binary", any("grub" in e.lower() and e.lower().endswith(".efi") for e in efi))
        run(["umount", "/mnt/verify-esp"])
    run(["umount", "/mnt/verify"])
    return ok


def main():
    if not guard():
        return 1
    if not wait_desktop():
        return 1
    preseed()
    env = session_env()
    os.environ.update(env)
    run(["runuser", "-u", "simorgh", "--", "env",
         f"DBUS_SESSION_BUS_ADDRESS={env['DBUS_SESSION_BUS_ADDRESS']}",
         "gsettings", "set", "org.gnome.desktop.interface",
         "toolkit-accessibility", "true"])
    # ydotool daemon for the typing fallback
    subprocess.Popen(["ydotoold", "--socket-path=/tmp/.ydotool_socket"],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2)
    # Preflight through the exact launch route, so failures are visible.
    for label, cmd in [
        ("id", ["runuser", "-u", "simorgh", "--", "id"]),
        ("sudo", ["runuser", "-u", "simorgh", "--", "sudo", "-n", "id"]),
        ("version", ["runuser", "-u", "simorgh", "--", "sudo", "-n", "env",
                     "QT_QPA_PLATFORM=offscreen", "calamares", "--version"]),
        ("ls-etc", ["ls", "/etc/calamares", "/etc/calamares/modules"]),
        ("partition-conf", ["cat", "/etc/calamares/modules/partition.conf"]),
        ("btrfs", ["bash", "-c",
                   "which mkfs.btrfs; grep btrfs /proc/filesystems; "
                   "lsmod | grep btrfs; modprobe -n btrfs && echo modprobe-ok"]),
        ("kpmcore", ["bash", "-c",
                     "pacman -Q kpmcore btrfs-progs calamares; "
                     "ls -l /usr/bin/*btrfs* 2>&1; mkfs.btrfs --version; "
                     "btrfs --version; echo PATH=$PATH"]),
    ]:
        r = run(cmd, timeout=60)
        log(f"preflight {label} rc={r.returncode}: {(r.stdout + r.stderr).strip()}")
    # Calamares runs as root; dbus session bus auth is per-uid, so it can
    # never join simorgh's session/a11y bus. Give it a root-owned session
    # bus (at-spi bus auto-activates on it) and point the driver at the
    # same bus. Wayland still comes from simorgh's runtime dir.
    r = run(["dbus-daemon", "--session", "--fork",
             "--print-address=1", "--print-pid=1"])
    bus = r.stdout.strip().splitlines()[0] if r.stdout.strip() else ""
    log(f"root session bus: {bus} rc={r.returncode} {r.stderr.strip()}")
    logf = open("/tmp/calamares-test.log", "w")
    proc = subprocess.Popen(
        ["runuser", "-u", "simorgh", "--", "env",
         f"XDG_RUNTIME_DIR={env['XDG_RUNTIME_DIR']}",
         f"WAYLAND_DISPLAY={env['WAYLAND_DISPLAY']}",
         f"DBUS_SESSION_BUS_ADDRESS={bus}",
         "QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1",
         "sudo", "-E", "calamares", "-d"],
        stdout=logf, stderr=subprocess.STDOUT)
    log(f"calamares launched pid={proc.pid}")
    time.sleep(10)
    # Drive loop in a subprocess (libatspi can abort) on the same
    # root-owned bus as Calamares.
    driver = subprocess.Popen(
        ["env", f"DBUS_SESSION_BUS_ADDRESS={bus}",
         "python3", os.path.abspath(__file__), "--drive", str(proc.pid)])
    ok = driver.wait() == 0
    log(f"drive subprocess rc={driver.returncode} ok={ok}")
    try:
        proc.wait(timeout=60)
    except subprocess.TimeoutExpired:
        proc.kill()
    for lf in ("/tmp/calamares-test.log", "/root/.cache/calamares/session.log",
               "/home/simorgh/.cache/calamares/session.log"):
        tail = run(["tail", "-n", "600", lf]).stdout
        log(f"tail {lf}:\n" + (tail or "(empty/missing)"))
        if lf.endswith("session.log") and tail:
            head = run(["head", "-n", "250", lf]).stdout
            log(f"head {lf}:\n" + head)
    log("ldd missing: " + run(["bash", "-c",
        "ldd /usr/bin/calamares 2>/dev/null | grep 'not found' || echo none"]).stdout.strip())
    if not ok:
        log("SIMORGH_INSTALL_FAIL drive")
        return 1
    if not verify():
        log("SIMORGH_INSTALL_FAIL verify")
        return 1
    log("SIMORGH_INSTALL_DONE")
    return 0


if __name__ == "__main__" and len(sys.argv) > 2 and sys.argv[1] == "--drive":
    try:
        sys.exit(0 if drive(int(sys.argv[2])) else 1)
    except Exception:
        import traceback
        log("drive exception:\n" + traceback.format_exc())
        sys.exit(1)

if __name__ == "__main__":
    rc = main()
    log(f"powering off rc={rc}")
    subprocess.run(["systemctl", "poweroff"])
    sys.exit(rc)
