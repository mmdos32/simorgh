#!/usr/bin/env python3
"""Drive the Simorgh Welcome GUI inside the installed system (CI).

Run as the created user in the graphical session (AT-SPI on the
session bus). Subcommands:
  install-spectacle  tick Spectacle, Install selected, confirm OK
  create-snapshot    Create snapshot now, confirm OK
  rollback <n>       Roll back button on snapshot <n> row, confirm OK
  nvidia-confirm     tick NVIDIA, Install selected, verify the confirm
                     dialog names the driver packages, then Cancel
                     (no NVIDIA hardware in CI: command path only)
After confirm, Welcome opens Konsole running sudo; the caller
(serial harness) types the sudo password via ydotool and waits for
the command result. Markers: SIMORGH_WELCOME_DRIVE ...
"""
import os
import re
import subprocess
import sys
import time


def log(msg):
    print(f"SIMORGH_WELCOME_DRIVE {msg}", flush=True)


def walk(obj, out=None):
    if out is None:
        out = []
    try:
        import pyatspi
        state = obj.getState()
        out.append((obj, obj.name or "", obj.getRoleName(),
                    state.contains(pyatspi.STATE_SHOWING),
                    state.contains(pyatspi.STATE_ENABLED),
                    state.contains(pyatspi.STATE_CHECKED)))
        for i in range(obj.childCount):
            child = obj.getChildAtIndex(i)
            if child:
                walk(child, out)
    except Exception:
        pass
    return out


def find_app():
    import pyatspi
    desktop = pyatspi.Registry.getDesktop(0)
    for i in range(desktop.childCount):
        app = desktop.getChildAtIndex(i)
        if app and "welcome" in (app.name or "").lower():
            return app
    return None


def items():
    app = find_app()
    return walk(app) if app else []


def dump(label):
    rows = [(r, n.strip()[:70], en, ck)
            for (o, n, r, sh, en, ck) in items() if n.strip()]
    log(f"tree {label}: {rows[:80]}")


def find(pattern, roles=None):
    for (o, n, r, sh, en, ck) in items():
        if en and (roles is None or r in roles) \
                and re.search(pattern, n.strip(), re.I):
            return o, n.strip(), r, ck
    return None


def click(obj, label):
    log(f"click {label!r}")
    try:
        obj.queryAction().doAction(0)
        return True
    except Exception as e:
        log(f"click failed {label!r}: {e}")
        return False


def wait_find(pattern, roles=None, timeout=60):
    end = time.time() + timeout
    while time.time() < end:
        hit = find(pattern, roles)
        if hit:
            return hit
        time.sleep(2)
    return None


def confirm_ok():
    hit = wait_find(r"^OK$", roles=("push button", "button"), timeout=30)
    if not hit:
        dump("confirm-missing")
        return False
    dump("confirm-dialog")
    return click(hit[0], "confirm OK")


def tick_and_install(pattern, label):
    hit = wait_find(pattern, roles=("check box",), timeout=60)
    if not hit:
        dump(f"{label}-checkbox-missing")
        return False
    if not hit[3]:
        click(hit[0], f"{label} checkbox {hit[1]!r}")
        time.sleep(1)
    hit = wait_find(r"Install selected", roles=("push button", "button"))
    if not hit:
        dump("install-button-missing")
        return False
    click(hit[0], "Install selected")
    time.sleep(2)
    return True


def main():
    cmd = sys.argv[1]
    # Wait for Welcome window.
    for _ in range(30):
        if find_app():
            break
        time.sleep(2)
    else:
        log("FAIL welcome app not in a11y tree")
        return 1
    dump("initial")
    if cmd == "install-spectacle":
        if not tick_and_install(r"Spectacle", "spectacle"):
            return 1
        return 0 if confirm_ok() else 1
    if cmd == "nvidia-confirm":
        if not tick_and_install(r"NVIDIA", "nvidia"):
            return 1
        hit = wait_find(r"nvidia-open", timeout=30)
        dump("nvidia-confirm-dialog")
        log(f"nvidia packages in confirm dialog: {bool(hit)}")
        cancel = find(r"^Cancel$", roles=("push button", "button"))
        if cancel:
            click(cancel[0], "Cancel")
        time.sleep(1)
        # Untick NVIDIA so a later optional-install in the same
        # Welcome session installs only what it selects.
        box = find(r"NVIDIA", roles=("check box",))
        if box and box[3]:
            click(box[0], "untick NVIDIA")
        return 0 if hit else 1
    if cmd == "create-snapshot":
        hit = wait_find(r"Create snapshot now",
                        roles=("push button", "button"))
        if not hit:
            dump("create-snapshot-missing")
            return 1
        click(hit[0], "Create snapshot now")
        time.sleep(2)
        return 0 if confirm_ok() else 1
    if cmd == "rollback":
        num = sys.argv[2]
        refresh = find(r"^Refresh$", roles=("push button", "button"))
        if refresh:
            click(refresh[0], "Refresh snapshots")
            time.sleep(5)
        # Snapshot rows: label "#<n>  manual · date" + Roll back button.
        # Buttons appear in row order; find the row label index among
        # snapshot labels and click the matching Roll back button.
        rows = [(o, n) for (o, n, r, sh, en, ck) in items()
                if re.match(rf"#{num}\b", n.strip())]
        btns = [(o, n) for (o, n, r, sh, en, ck) in items()
                if en and r in ("push button", "button")
                and n.strip() == "Roll back"]
        labels = [n.strip() for (o, n, r, sh, en, ck) in items()
                  if re.match(r"#\d+\b", n.strip())]
        log(f"snapshot rows={labels} rollback buttons={len(btns)}")
        if not rows or not btns:
            dump("rollback-missing")
            return 1
        idx = labels.index(rows[0][1].strip())
        if idx >= len(btns):
            log("rollback button index out of range")
            return 1
        click(btns[idx][0], f"Roll back #{num}")
        time.sleep(2)
        return 0 if confirm_ok() else 1
    log(f"FAIL unknown command {cmd}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
