#!/usr/bin/env python3
"""CI automated Calamares install tests (live ISO only).

Triggered ONLY by the kernel cmdline flag simorgh.installtest=<scenario>
(set by tests/test-install.sh / tests/test-scenario.sh via direct kernel
boot; never in the GRUB menu) and only when a disk with serial
SIMORGH-TEST-DISK is attached. It preseeds the installer where the
existing erase test always did (test user; erase choice for erase-like
scenarios), launches the real Calamares GUI on the live Plasma session,
and drives it through the AT-SPI accessibility tree. Then it verifies
the installed disk and powers off. Markers go to stdout, which the
evidence service forwards to the serial console via /dev/kmsg.

Scenarios (pre-release test hardening, 2026-12-24):
  erase / 1       erase-disk regression (original Phase 3-6 test)
  welcome         erase-disk; Welcome e2e runs later on installed boot
  alongside       dual boot next to a pre-created "other OS" partition
  replace         replace a pre-created partition, keep a data partition
  manual          manual layout: ESP + ext4 /boot + btrfs / + ext4 /home
                  (pre-existing home marker must survive, no format)
  manual-ext4     manual layout with ext4 root (no @snapshots: Snapper
                  setup must skip cleanly, install must still succeed)
  luks            erase-disk with LUKS encryption + passphrase
  swap-file       erase-disk with swapfile choice
  swap-partition  erase-disk with swap partition choice
  locale-fa       fa_IR language + Persian keyboard in the installer

This is GUI automation of the real installer, not an unattended mode:
Calamares has no answer-file mechanism, so the pages a human would see
are exactly the pages driven here. Every page's buttons/labels are
dumped to the serial log so a failed run shows what the GUI offered.
"""
import glob
import os
import re
import subprocess
import sys
import time

PASSWORD = "simorgh1"
LUKS_PASSPHRASE = "simorgh-luks-1"
DEADLINE = time.time() + 25 * 60


def scenario():
    cmdline = open("/proc/cmdline").read()
    m = re.search(r"simorgh\.installtest=([a-z0-9-]+)", cmdline)
    if not m:
        return None
    return "erase" if m.group(1) == "1" else m.group(1)


SCENARIO = scenario() or "erase"
ERASE_LIKE = SCENARIO in ("erase", "welcome", "luks", "swap-file",
                          "swap-partition", "locale-fa")


def log(msg):
    for line in str(msg).splitlines() or [""]:
        print(f"SIMORGH_INSTALL {line}", flush=True)
        time.sleep(0.03)  # avoid printk ratelimit dropping lines


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def guard():
    if scenario() is None:
        log("SKIP no installtest flag")
        return False
    ids = " ".join(os.listdir("/dev/disk/by-id")) if os.path.isdir("/dev/disk/by-id") else ""
    if "SIMORGH-TEST" not in ids:
        log(f"FAIL test disk serial not found: {ids}")
        return False
    log(f"guard ok scenario={SCENARIO} disks: "
        f"{run(['lsblk', '-dno', 'NAME,SIZE,MODEL,SERIAL']).stdout.strip()}")
    log("initial lsblk:\n" + run(["lsblk", "-f", "/dev/vda"]).stdout)
    return True


def preseed():
    p = "/etc/calamares/modules/partition.conf"
    s = open(p).read()
    if ERASE_LIKE:
        s = s.replace("initialPartitioningChoice: none",
                      "initialPartitioningChoice: erase")
    if SCENARIO == "swap-file":
        s = s.replace("initialSwapChoice: none", "initialSwapChoice: file")
    if SCENARIO == "swap-partition":
        s = s.replace("initialSwapChoice: none", "initialSwapChoice: small")
    open(p, "w").write(s)
    if SCENARIO == "locale-fa":
        k = "/etc/calamares/modules/keyboard.conf"
        ks = open(k).read().replace("defaultLayout: us",
                                     "defaultLayout: ir")
        open(k, "w").write(ks)
    u = "/etc/calamares/modules/users.conf"
    s = open(u).read()
    if "presets:" not in s:
        s += ("\npresets:\n"
              "    fullName:\n        value: \"Test User\"\n        editable: true\n"
              "    loginName:\n        value: \"tester\"\n        editable: true\n")
        open(u, "w").write(s)
    log(f"preseeded scenario={SCENARIO} + test user")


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
        checked = state.contains(pyatspi.STATE_CHECKED)
        out.append((obj, name, role, showing, enabled, checked))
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
    return [(o, n) for (o, n, r, sh, en, ck) in items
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
    return tuple(sorted((r, n) for (o, n, r, sh, en, ck) in items
                        if sh and n.strip()))


def dump_tree(items, label):
    rows = []
    for (o, n, r, sh, en, ck) in items:
        if not (sh and n.strip()) or r == "list item":
            continue
        try:
            ext = o.queryComponent().getExtents(0)
            if ext.width <= 0 or ext.height <= 0:
                continue
            rows.append((r, n.strip()[:50], en, ck,
                         f"{ext.x},{ext.y},{ext.width}x{ext.height}"))
        except Exception:
            rows.append((r, n.strip()[:50], en, ck, "?"))
    for i in range(0, min(len(rows), 140), 5):
        log(f"tree dump {label}[{i}]: {rows[i:i+5]}")


def find_item(items, patterns, roles=None):
    """First showing+enabled item whose name matches any regex."""
    for pat in patterns:
        for (o, n, r, sh, en, ck) in items:
            if sh and en and (roles is None or r in roles) \
                    and re.search(pat, n.strip(), re.I):
                return o, n.strip(), r
    return None


def click_named(items, patterns, label, roles=None):
    hit = find_item(items, patterns, roles)
    if not hit:
        log(f"not found: {label} patterns={patterns}")
        return False
    return click(hit[0], f"{label}: {hit[1]!r} ({hit[2]})")


def ydotool_type(value):
    env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
    subprocess.run(["ydotool", "type", "--key-delay", "40", value],
                   env=env, timeout=30)


def set_text_field(obj, value, label):
    try:
        obj.queryEditableText().setTextContents(value)
        ok = bool(obj.queryText().getText(0, -1))
    except Exception as e:
        log(f"setTextContents {label} failed: {e}")
        ok = False
    if not ok:
        try:
            obj.queryComponent().grabFocus()
            time.sleep(0.5)
            env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
            subprocess.run(["ydotool", "type", "--key-delay", "40", value],
                           env=env, timeout=30)
            ok = bool(obj.queryText().getText(0, -1))
        except Exception as e:
            log(f"ydotool typing {label} failed: {e}")
    log(f"text field {label} set: {ok}")
    return ok


def set_passwords(items, value=PASSWORD):
    fields = [o for (o, n, r, sh, en, ck) in items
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
        done = set_text_field(f, value, "password") and done
    return done


def mouse_click(obj, label, double=False):
    """Real pointer click at the object's centre via ydotool."""
    try:
        import pyatspi
        ext = obj.queryComponent().getExtents(pyatspi.DESKTOP_COORDS)
        x, y = ext.x + ext.width // 2 + 128, ext.y + ext.height // 2 + 100
    except Exception as e:
        log(f"extents failed {label}: {e}")
        return False
    env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
    log(f"mouse click {label} at {x},{y} double={double}")
    subprocess.run(["ydotool", "mousemove", "--absolute", "-x", str(x),
                    "-y", str(y)], env=env, timeout=15)
    time.sleep(0.4)
    subprocess.run(["ydotool", "click", "0xC0"], env=env, timeout=15)
    if double:
        time.sleep(0.25)
        subprocess.run(["ydotool", "click", "0xC0"], env=env, timeout=15)
    time.sleep(1)
    return True


# ---- per-scenario GUI actions ---------------------------------------------
# State flags on the drive function: each action runs once, when its
# page is recognised. Page recognition uses label text (English, plus
# Persian for the locale-fa scenario after the language switch).

NEXT_LABELS = ("Next", "Next >", "بعدی")
DONE_LABELS = ("Done", "انجام شد", "پایان", "تمام")
INSTALL_LABELS = ("install now", "install", "نصب", "همین حالا نصب کن")


def page_text(items):
    return " ".join(n for (o, n, r, sh, en, ck) in items if sh)


def on_partition_page(items):
    t = page_text(items)
    return ("Select storage device" in t or "Erase disk" in t
            or "Manual partitioning" in t or "پاک کردن دیسک" in t)


def click_xy(x, y, label):
    x, y = x + 128, y + 100  # window-relative -> screen
    env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
    log(f"mouse click {label} at {x},{y}")
    subprocess.run(["ydotool", "mousemove", "--absolute", "-x", str(x),
                    "-y", str(y)], env=env, timeout=15)
    time.sleep(0.4)
    subprocess.run(["ydotool", "click", "0xC0"], env=env, timeout=15)
    time.sleep(1)
    return True


def select_partition_segment(items, dev="vda2"):
    """Click a partition segment/label in the Current: bar.

    Alongside/Replace keep Next disabled until a partition is
    selected in the custom bar widget. The legend label (vda2)
    is clickable; fall back to clicking the bar itself right of
    the Current: label.
    """
    hit = find_item(items, [rf"^{dev}$"])
    if hit:
        mouse_click(hit[0], f"partition legend {dev}")
        time.sleep(2)
    app = find_app()
    items2 = walk(app) if app else items
    dump_tree(items2, f"partition-after-select-{dev}")
    names = [n.strip() for (_, n) in buttons(items2)]
    if "Next" in names:
        return True
    cur = find_item(items2, [r"^Current:$"])
    if cur:
        try:
            ext = cur[0].queryComponent().getExtents(0)
            click_xy(ext.x + 255, ext.y + 17, f"partition bar {dev}")
            time.sleep(2)
        except Exception as e:
            log(f"bar click failed: {e}")
    app = find_app()
    items3 = walk(app) if app else items2
    dump_tree(items3, f"partition-after-barclick-{dev}")
    return "Next" in [n.strip() for (_, n) in buttons(items3)]


def act_locale_welcome(items):
    """Welcome page: pick Persian language (locale-fa scenario).

    The language selector is a combo box; its list items exist in
    the a11y tree while the popup is closed but have no usable
    extents, so open the combo first, then click the item.
    """
    dump_tree(items, "welcome-locale")
    combo = find_item(items, [r"American English"], roles=("combo box",))
    if combo:
        mouse_click(combo[0], "language combo open")
        time.sleep(2)
        app = find_app()
        items = walk(app) if app else items
        dump_tree(items, "welcome-locale-open")
    hit = find_item(items, [r"^فارسی$"], roles=("list item",))
    if hit:
        try:
            ext = hit[0].queryComponent().getExtents(0)
            log(f"language item extents: {ext.x},{ext.y} {ext.width}x{ext.height}")
        except Exception as e:
            log(f"language extents failed: {e}")
        # Selection interface on the parent list/combo.
        try:
            parent = hit[0].parent
            sel = parent.querySelection()
            for i in range(parent.childCount):
                if parent.getChildAtIndex(i).name.strip() == "فارسی":
                    log(f"selectChild({i}): {sel.selectChild(i)}")
                    break
        except Exception as e:
            log(f"language selectChild failed: {e}")
        time.sleep(2)
        mouse_click(hit[0], f"language {hit[1]!r}")
        time.sleep(3)
        app = find_app()
        texts = page_text(walk(app)) if app else ""
        log(f"after language click, persian ui: {'بعدی' in texts}")
        if "بعدی" not in texts:
            click(hit[0], f"language retry {hit[1]!r}")
            time.sleep(3)
        return True
    log("locale-fa: Persian language item not found on welcome page")
    return False


def act_locale_page(items):
    """Locale page: Change language to fa_IR via the dialog."""
    dump_tree(items, "locale-page")
    changes = [o for (o, n, r, sh, en, ck) in items
               if sh and en and n.strip().startswith("Change")]
    if not changes:
        log("locale-fa: no Change button on locale page")
        return False
    click(changes[0], "locale language Change")
    time.sleep(2)
    app = find_app()
    items2 = walk(app) if app else items
    dump_tree(items2, "locale-change-dialog")
    hit = find_item(items2, [r"fa_IR", r"Persian", r"فارسی"])
    if hit:
        mouse_click(hit[0], f"locale choice {hit[1]!r}")
        time.sleep(1)
        click(hit[0], f"locale choice atspi {hit[1]!r}")
        time.sleep(2)
    app = find_app()
    items3 = walk(app) if app else items2
    dump_tree(items3, "locale-change-after")
    for want in ("OK", "Apply", "Select"):
        if click_named(items3, [rf"^{want}$"], f"locale dialog {want}"):
            break
    time.sleep(2)
    return bool(hit)


def act_keyboard(items):
    """Keyboard page: search and pick the Persian layout."""
    dump_tree(items, "keyboard")
    # Type into the search box with real key events (AT-SPI set-text
    # does not trigger the filter).
    for (o, n, r, sh, en, ck) in items:
        if sh and en and r in ("text", "entry"):
            mouse_click(o, "keyboard search focus")
            time.sleep(1)
            ydotool_type("Persian")
            time.sleep(2)
            break
    app = find_app()
    items2 = walk(app) if app else items
    dump_tree(items2, "keyboard-after-search")
    # Layout list items only; the welcome language list also has a
    # فارسی item in the tree and must not be clicked here.
    hit = find_item(items2, [r"^Persian$"], roles=("list item",))
    if hit:
        mouse_click(hit[0], f"keyboard layout {hit[1]!r}")
        time.sleep(2)
        return True
    log("locale-fa: Persian keyboard layout not found")
    return False


def act_partition(items):
    """Partition page scenario action. Returns True when done."""
    dump_tree(items, f"partition-{SCENARIO}")
    if SCENARIO in ("alongside",):
        ok = click_named(items, [r"Install alongside", r"alongside"],
                         "alongside radio")
        time.sleep(3)
        app = find_app()
        items2 = walk(app) if app else items
        dump_tree(items2, "partition-alongside-after")
        return ok and select_partition_segment(items2, "vda2")
    if SCENARIO == "replace":
        ok = click_named(items, [r"Replace a partition", r"^Replace"],
                         "replace radio")
        time.sleep(3)
        app = find_app()
        items2 = walk(app) if app else items
        dump_tree(items2, "partition-replace-after")
        return ok and select_partition_segment(items2, "vda2")
    if SCENARIO in ("manual", "manual-ext4"):
        ok = click_named(items, [r"Manual partitioning", r"^Manual"],
                         "manual radio")
        time.sleep(3)
        return ok
    # Erase-like scenarios: explicitly click the Erase radio
    # (preseeding alone left Calamares on ext4 in Phase 3).
    click_named(items, [r"^Erase disk", r"پاک کردن دیسک"], "erase radio")
    time.sleep(3)
    if SCENARIO == "luks":
        app = find_app()
        items2 = walk(app) if app else items
        dump_tree(items2, "partition-luks-before-encrypt")
        ok = click_named(items2, [r"Encrypt"], "encrypt checkbox",
                         roles=("check box", "check menu item"))
        if not ok:
            ok = click_named(items2, [r"Encrypt"], "encrypt (any role)")
        time.sleep(2)
        app = find_app()
        items3 = walk(app) if app else items2
        dump_tree(items3, "partition-luks-after-encrypt")
        pw = [1 for (o, n, r, sh, en, ck) in items3
              if sh and r == "password text"]
        log(f"luks passphrase fields visible: {len(pw)}")
        if pw:
            fields = [o for (o, n, r, sh, en, ck) in items3
                      if sh and en and r == "password text"]
            for o in fields[:2]:
                mouse_click(o, "luks passphrase field")
                time.sleep(0.5)
                ydotool_type(LUKS_PASSPHRASE)
                time.sleep(1)
            app = find_app()
            items4 = walk(app) if app else items3
            log("luks next enabled: "
                f"{'Next' in [n.strip() for (_, n) in buttons(items4)]}")
        return ok and bool(pw)
    return True


# Manual partitioning assignments: partition device -> (mountpoint,
# format?, filesystem or None to keep). Disks are pre-created by
# tests/make-disk.py with fixed layout:
#   manual:      vda1 ESP 512M, vda2 boot ext4 1G, vda3 root btrfs 16G,
#                vda4 home ext4 8G (marker, keep)
#   manual-ext4: vda1 ESP 512M, vda2 boot ext4 1G, vda3 root ext4 16G
MANUAL_PLAN = {
    "manual": [
        ("/dev/vda1", "/boot/efi", True, "fat32"),
        ("/dev/vda2", "/boot", True, "ext4"),
        ("/dev/vda3", "/", True, "btrfs"),
        ("/dev/vda4", "/home", False, None),
    ],
    "manual-ext4": [
        ("/dev/vda1", "/boot/efi", True, "fat32"),
        ("/dev/vda2", "/boot", True, "ext4"),
        ("/dev/vda3", "/", True, "ext4"),
    ],
}


def act_manual():
    """Drive the manual partition editor for each planned partition."""
    all_ok = True
    for dev, mountpoint, fmt, fs in MANUAL_PLAN[SCENARIO]:
        ok = manual_assign(dev, mountpoint, fmt, fs)
        log(f"manual assign {dev} -> {mountpoint} format={fmt} fs={fs}: {ok}")
        all_ok = all_ok and ok
        time.sleep(2)
    app = find_app()
    if app:
        dump_tree(walk(app), "partition-manual-final")
    return all_ok


def manual_assign(dev, mountpoint, fmt, fs):
    app = find_app()
    if not app:
        return False
    items = walk(app)
    dump_tree(items, f"manual-before-{dev}")
    # Find the table row/cell naming this device and double-click it
    # (Calamares opens the partition edit dialog on double-click;
    # there is also an Edit button acting on the selected row).
    row = find_item(items, [re.escape(dev), re.escape(dev.replace("/dev/", ""))])
    if not row:
        log(f"manual: row for {dev} not found")
        return False
    # Select the row via AT-SPI selection, then Edit; double-click
    # via ydotool as fallback (pointer injection may not reach
    # the Wayland session).
    try:
        parent = row[0].parent
        sel = parent.querySelection()
        for i in range(parent.childCount):
            if parent.getChildAtIndex(i).name.strip() == dev:
                log(f"manual selectChild({i}): {sel.selectChild(i)}")
                break
    except Exception as e:
        log(f"manual selectChild failed: {e}")
    time.sleep(1)
    app = find_app()
    items = walk(app) if app else []
    if not click_named(items, [r"^Edit$"], "manual edit button"):
        mouse_click(row[0], f"manual row {dev}", double=True)
    time.sleep(2)
    app = find_app()
    items = walk(app) if app else []
    if not any(re.search(r"Mount Point|Format|File System", n)
               for (o, n, r, sh, en, ck) in items if sh):
        # Dialog did not open: select row, then Edit button.
        mouse_click(row[0], f"manual row select {dev}")
        time.sleep(1)
        app = find_app()
        items = walk(app) if app else []
        click_named(items, [r"^Edit$"], "manual edit button")
        time.sleep(2)
        app = find_app()
        items = walk(app) if app else []
    dump_tree(items, f"manual-dialog-{dev}")
    # Content: Keep vs Format radio buttons (not a checkbox).
    want = r"^Format$" if fmt else r"^Keep$"
    hit = find_item(items, [want], roles=("radio button",))
    if hit:
        click(hit[0], f"content radio -> {'Format' if fmt else 'Keep'}")
        time.sleep(1)
    elif not hit:
        for (o, n, r, sh, en, ck) in items:
            if sh and en and r == "check box" and re.search(r"Format", n, re.I):
                if ck != fmt:
                    click(o, f"format checkbox -> {fmt}")
                    time.sleep(1)
                break
    app = find_app()
    items = walk(app) if app else items
    # Filesystem combobox (only meaningful when formatting).
    if fmt and fs:
        combo = None
        for (o, n, r, sh, en, ck) in items:
            if sh and en and r == "combo box":
                combo = (o, n)
                break
        if combo:
            click(combo[0], f"fs combobox {combo[1]!r}")
            time.sleep(1)
            app = find_app()
            items2 = walk(app) if app else items
            dump_tree(items2, f"manual-fs-list-{dev}")
            hit = find_item(items2, [rf"^{fs}$", rf"{fs}"])
            if hit:
                click(hit[0], f"filesystem {hit[1]!r}")
                time.sleep(1)
            else:
                log(f"manual: filesystem {fs} not in list for {dev}")
        else:
            log(f"manual: no filesystem combobox for {dev}")
    # Mount point: editable combobox or text entry. Prefer a text
    # entry; otherwise open the mountpoint combobox and type/pick.
    app = find_app()
    items = walk(app) if app else items
    dump_tree(items, f"manual-dialog2-{dev}")
    done_mp = False
    for (o, n, r, sh, en, ck) in items:
        if sh and en and r in ("text", "entry"):
            done_mp = set_text_field(o, mountpoint, f"mountpoint {dev}")
            break
    if not done_mp:
        combos = [(o, n) for (o, n, r, sh, en, ck) in items
                  if sh and en and r == "combo box"]
        # Mount point combo is usually the last combobox in dialog.
        if combos:
            o, n = combos[-1]
            click(o, f"mountpoint combobox {n!r}")
            time.sleep(1)
            app = find_app()
            items2 = walk(app) if app else items
            dump_tree(items2, f"manual-mp-list-{dev}")
            hit = find_item(items2, [rf"^{re.escape(mountpoint)}$"])
            if hit:
                done_mp = click(hit[0], f"mountpoint {mountpoint}")
            else:
                # Editable combo: type the mount point.
                env = dict(os.environ, YDOTOOL_SOCKET="/tmp/.ydotool_socket")
                subprocess.run(["ydotool", "type", "--key-delay", "40",
                                mountpoint], env=env, timeout=30)
                done_mp = True
            time.sleep(1)
    # Confirm dialog (OK), handle possible format warning.
    app = find_app()
    items = walk(app) if app else items
    ok = click_named(items, [r"^OK$"], "manual dialog OK")
    time.sleep(2)
    app = find_app()
    items = walk(app) if app else []
    if any(n.strip() == "OK" for (o, n) in buttons(items)):
        dump_tree(items, f"manual-dialog-warn-{dev}")
        click_named(items, [r"^OK$"], "manual warning OK")
        time.sleep(2)
    return ok and done_mp


def drive(pid):
    last_sig = None
    last_dump = 0
    exec_seen = False
    start = time.time()
    done_actions = set()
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
            labels = sorted({n.strip() for (o, n, r, sh, en, ck) in items
                             if sh and n.strip() and r in ("label", "heading", "push button", "button")})
            log(f"page buttons={names} labels={labels[:12]}")
            last_sig = sig
        elif time.time() - last_dump > 120:
            log(f"waiting, buttons={names}")
            last_dump = time.time()

        texts = page_text(items)
        # Error dialog?
        if re.search(r"Installation Failed|failed to|Error|ناموفق|خطا", texts) and \
                any(n in ("OK", "Close", "بستن") for n in names):
            log("FAIL installer error dialog")
            dump_tree(items, "error-dialog")
            return False

        # Finished page
        for (o, n) in btns:
            if n.strip() in DONE_LABELS:
                click(o, "Done")
                time.sleep(5)
                return True
        # Summary / confirm dialog
        clicked = False
        for want in INSTALL_LABELS:
            for (o, n) in btns:
                if n.strip().lower() == want:
                    exec_seen = True
                    log("SIMORGH_INSTALL_EXEC starting")
                    dump_tree(items, "summary")
                    click(o, want)
                    clicked = True
                    break
            if clicked:
                break
        if clicked:
            time.sleep(5)
            continue

        # Scenario page actions (once each).
        if SCENARIO == "locale-fa" and "welcome-lang" not in done_actions \
                and "Welcome to the Calamares installer" in texts:
            if act_locale_welcome(items):
                done_actions.add("welcome-lang")
            else:
                done_actions.add("welcome-lang")  # do not loop forever
            time.sleep(2)
            continue
        if SCENARIO == "locale-fa" and "locale-page" not in done_actions \
                and "Region:" in texts:
            act_locale_page(items)
            done_actions.add("locale-page")
            time.sleep(2)
            continue
        if SCENARIO == "locale-fa" and "keyboard" not in done_actions \
                and re.search(r"Keyboard model:|مدل صفحه", texts):
            act_keyboard(items)
            done_actions.add("keyboard")
            time.sleep(2)
            continue
        if SCENARIO in ("manual", "manual-ext4") \
                and "manual-page" not in done_actions \
                and "New Partition Table" in texts:
            ok = act_manual()
            log(f"manual page action ok={ok}")
            done_actions.add("manual-page")
            time.sleep(2)
            continue
        if "partition" not in done_actions and on_partition_page(items):
            ok = act_partition(items)
            log(f"partition action ok={ok}")
            done_actions.add("partition")
            time.sleep(2)
            continue

        # Users page passwords (not on the partition page, where the
        # LUKS passphrase fields live and were already filled).
        pw = [1 for (o, n, r, sh, en, ck) in items
              if sh and r == "password text"]
        if pw and not on_partition_page(items):
            set_passwords(items)
            time.sleep(2)
            items = walk(app)
            btns = buttons(items)
        # Next
        for (o, n) in btns:
            if n.strip() in NEXT_LABELS:
                click(o, "Next")
                time.sleep(4)
                break
        else:
            time.sleep(5)
    log("FAIL drive timeout")
    return False


# ---- verification ----------------------------------------------------------

class Checker:
    def __init__(self):
        self.ok = True

    def check(self, label, cond, detail=""):
        log(f"verify {label}: {'ok' if cond else 'FAIL'} {detail}")
        self.ok = self.ok and bool(cond)

    def soft(self, label, cond, detail=""):
        log(f"verify-soft {label}: {'ok' if cond else 'MISSING'} {detail}")


def lsblk_parts():
    """[{name, fstype, label, size, mountpoint}] for /dev/vda partitions."""
    out = run(["lsblk", "-nlo", "NAME,FSTYPE,LABEL,SIZE", "/dev/vda"]).stdout
    parts = []
    for line in out.splitlines():
        f = line.split()
        if len(f) >= 2 and f[0] != "vda":
            parts.append({"name": "/dev/" + f[0], "fstype": f[1],
                          "label": f[2] if len(f) > 3 else "",
                          "size": f[-1]})
    return parts


def mount_ro(dev, where, options="ro"):
    os.makedirs(where, exist_ok=True)
    r = run(["mount", "-o", options, dev, where])
    return r.returncode == 0


def read_file(path):
    try:
        return open(path).read()
    except OSError:
        return ""


def verify_common(c, root, grub, fstab):
    """Checks shared by every scenario. root = installed / path."""
    passwd = read_file(root + "/etc/passwd")
    c.check("user tester", re.search(r"^tester:", passwd, re.M) is not None)
    c.check("live user gone", re.search(r"^simorgh:", passwd, re.M) is None)
    log("fstab:\n" + fstab)
    log("cleanup log:\n" + read_file(root + "/var/log/simorgh-cleanup.log"))
    c.check("grub linux entry", "vmlinuz-linux" in grub)
    c.check("grub lts entry", "vmlinuz-linux-lts" in grub)
    c.check("no autologin",
            not os.path.exists(root + "/etc/sddm.conf.d/autologin.conf"))
    c.check("no calamares binary", not os.path.exists(root + "/usr/bin/calamares"))
    c.check("paru kept", os.path.exists(root + "/usr/bin/paru"))
    c.check("welcome kept", os.path.exists(root + "/usr/bin/simorgh-welcome"))
    mirrorlist = read_file(root + "/etc/pacman.d/mirrorlist")
    c.check("pacman mirrorlist has servers",
            bool(re.search(r"^Server\s*=", mirrorlist, re.M)))
    c.check("os-release simorgh logo",
            "LOGO=simorgh-logo" in read_file(root + "/etc/os-release"))


def verify_snapper(c, root, expect=True):
    snapcfg = read_file(root + "/etc/snapper/configs/root")
    if expect:
        c.check("snapper root config", 'SUBVOLUME="/"' in snapcfg)
        c.check("initial snapshot",
                "initial install" in read_file("/mnt/verify/@snapshots/1/info.xml"))
    else:
        c.check("snapper skipped (no config)", snapcfg == "",
                "manual layout without @snapshots must skip cleanly")


def verify_scenario():
    """Generalized verification for pre-release scenarios."""
    c = Checker()
    log("lsblk:\n" + run(["lsblk", "-f", "/dev/vda"]).stdout)
    parts = lsblk_parts()
    log(f"partitions: {parts}")
    by_label = {p["label"]: p for p in parts if p["label"]}
    by_fs = {}
    for p in parts:
        by_fs.setdefault(p["fstype"], []).append(p)

    # Locate installed root.
    root = None
    root_dev = None
    if SCENARIO == "luks":
        luks = by_fs.get("crypto_LUKS", [])
        c.check("luks partition exists", bool(luks), str(luks))
        if not luks:
            return False
        r = run(["cryptsetup", "open", "--type", "luks", luks[0]["name"],
                 "simorgh-verify"],
                input=LUKS_PASSPHRASE + "\n")
        c.check("luks opens with passphrase", r.returncode == 0,
                r.stderr.strip())
        if r.returncode != 0:
            return False
        root_dev = "/dev/mapper/simorgh-verify"
        inner = run(["blkid", "-o", "value", "-s", "TYPE", root_dev]).stdout.strip()
        log(f"luks inner fs: {inner}")
        c.check("luks inner btrfs", inner == "btrfs")
        if mount_ro(root_dev, "/mnt/verify", "ro,subvol=/"):
            root = "/mnt/verify/@"
    elif SCENARIO == "manual-ext4":
        for p in by_fs.get("ext4", []):
            if mount_ro(p["name"], "/mnt/verify"):
                if "Simorgh" in read_file("/mnt/verify/etc/os-release"):
                    root, root_dev = "/mnt/verify", p["name"]
                    break
                run(["umount", "/mnt/verify"])
        c.check("ext4 root found", root is not None)
        if not root:
            return False
    else:
        btrfs = by_fs.get("btrfs", [])
        c.check("root btrfs exists", bool(btrfs), str(btrfs))
        if not btrfs:
            return False
        root_dev = btrfs[0]["name"]
        if mount_ro(root_dev, "/mnt/verify", "ro,subvol=/"):
            root = "/mnt/verify/@"
    c.check("root mounted", root is not None and os.path.isdir(root))
    if not root:
        return False

    if SCENARIO != "manual-ext4":
        subs = run(["btrfs", "subvolume", "list", "/mnt/verify"]).stdout
        log("subvolumes:\n" + subs)
        for sv in ("@", "@home", "@var_log", "@snapshots"):
            c.check(f"subvol {sv}",
                    re.search(rf"path {re.escape(sv)}$", subs, re.M) is not None)

    fstab = read_file(root + "/etc/fstab")
    # GRUB config: on the ext4 /boot partition (or root /boot fallback).
    grub = ""
    for p in by_fs.get("ext4", []):
        if mount_ro(p["name"], "/mnt/verify-boot"):
            g = read_file("/mnt/verify-boot/grub/grub.cfg")
            if g:
                grub = g
                log(f"grub.cfg from {p['name']}")
                break
            run(["umount", "/mnt/verify-boot"])
    if not grub:
        grub = read_file(root + "/boot/grub/grub.cfg")
    log("grub menuentries: " + repr(
        [l.strip() for l in grub.splitlines()
         if "menuentry" in l or "submenu" in l][:12]))
    verify_common(c, root, grub, fstab)

    if SCENARIO in ("alongside", "replace", "manual", "luks",
                    "swap-file", "swap-partition", "locale-fa"):
        verify_snapper(c, root, expect=True)
    if SCENARIO == "manual-ext4":
        verify_snapper(c, root, expect=False)

    if SCENARIO == "alongside":
        other = by_label.get("OTHEROS")
        c.check("otheros partition still exists", other is not None)
        if other and mount_ro(other["name"], "/mnt/verify-other"):
            marker = read_file("/mnt/verify-other/simorgh-other-marker.txt")
            c.check("otheros marker untouched",
                    marker.strip() == "other-os-data", repr(marker[:60]))
            run(["umount", "/mnt/verify-other"])
        esp = by_fs.get("vfat", [None])[0]
        if esp and mount_ro(esp["name"], "/mnt/verify-esp"):
            efi = []
            for dp, _, fn in os.walk("/mnt/verify-esp"):
                efi += [os.path.join(dp, f) for f in fn]
            log("esp files: " + ", ".join(sorted(efi)))
            c.check("esp otheros marker untouched",
                    any("OTHEROS" in e for e in efi))
            c.check("esp simorgh grub present",
                    any("simorgh" in e.lower() and e.lower().endswith(".efi")
                        for e in efi))
            run(["umount", "/mnt/verify-esp"])
        c.soft("grub other-os entry (os-prober)",
               "OtherOS" in grub or "other" in grub.lower())
    if SCENARIO == "replace":
        c.check("replaced partition gone", "OTHEROS" not in by_label)
        data = by_label.get("DATA")
        c.check("data partition still exists", data is not None)
        if data and mount_ro(data["name"], "/mnt/verify-data"):
            marker = read_file("/mnt/verify-data/simorgh-data-marker.txt")
            c.check("data marker untouched",
                    marker.strip() == "data-partition", repr(marker[:60]))
            run(["umount", "/mnt/verify-data"])
    if SCENARIO == "manual":
        home = by_label.get("HOME")
        c.check("home partition still exists", home is not None)
        c.check("fstab /home ext4", bool(re.search(r"\s/home\s+ext4\s", fstab)))
        if home and mount_ro(home["name"], "/mnt/verify-home"):
            marker = read_file("/mnt/verify-home/simorgh-home-marker.txt")
            c.check("home marker untouched (no format)",
                    marker.strip() == "home-data", repr(marker[:60]))
            c.check("tester home on home partition",
                    os.path.isdir("/mnt/verify-home/tester"))
            run(["umount", "/mnt/verify-home"])
    if SCENARIO == "luks":
        crypttab = read_file(root + "/etc/crypttab")
        log("crypttab:\n" + crypttab)
        c.check("crypttab entry", bool(crypttab.strip()))
        c.check("no keyfile in crypttab (unencrypted /boot)",
                "crypto_keyfile" not in crypttab)
        dump = run(["cryptsetup", "luksDump", luks[0]["name"]]).stdout
        log("luksDump head:\n" + "\n".join(dump.splitlines()[:6]))
        c.check("luks version 2", "Version:" in dump and
                re.search(r"Version:\s+2", dump) is not None)
        hooks = [l for l in read_file(root + "/etc/mkinitcpio.conf").splitlines()
                 if l.startswith("HOOKS")]
        log(f"mkinitcpio hooks: {hooks}")
        c.check("encrypt hook", any("encrypt" in h for h in hooks))
        c.check("grub cryptdevice param", "cryptdevice=" in grub)
    if SCENARIO == "swap-file":
        c.check("fstab swapfile", "/swap/swapfile" in fstab)
        c.check("fstab /swap @swap mount",
                bool(re.search(r"\s/swap\s+btrfs\s+subvol=/@swap", fstab)))
    if SCENARIO == "swap-partition":
        c.check("swap partition exists", bool(by_fs.get("swap")),
                str(by_fs.get("swap")))
        c.check("fstab swap entry", bool(re.search(r"\snone\s+swap\s", fstab)))
    if SCENARIO == "locale-fa":
        locale_conf = read_file(root + "/etc/locale.conf")
        log("locale.conf:\n" + locale_conf)
        c.check("LANG fa_IR", "fa_IR" in locale_conf)
        vconsole = read_file(root + "/etc/vconsole.conf")
        log("vconsole.conf:\n" + vconsole)
        c.soft("vconsole persian keymap", "ir" in vconsole)
        kxk = read_file("/mnt/verify/@home/tester/.config/kxkbrc")
        log("kxkbrc:\n" + kxk)
        c.check("keyboard layouts include ir", "ir" in kxk)

    run(["umount", "/mnt/verify-boot"])
    run(["umount", "/mnt/verify"])
    if SCENARIO == "luks":
        run(["cryptsetup", "close", "simorgh-verify"])
    return c.ok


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
    log("cleanup log:\n" + read_file(root + "/var/log/simorgh-cleanup.log"))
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
        ("ydotool", ["bash", "-c",
                     "ls -l /tmp/.ydotool_socket; lsmod | grep uinput; "
                     "YDOTOOL_SOCKET=/tmp/.ydotool_socket ydotool mousemove "
                     "--absolute -x 640 -y 400; echo ydotool-rc=$?"]),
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
    verify_fn = verify if SCENARIO in ("erase", "welcome") else verify_scenario
    if not verify_fn():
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
