#!/usr/bin/env python3
"""Pre-create virtual test disks for pre-release install scenarios.

Runs on the CI host (Arch container). Builds partition images as
plain files, formats + populates them without loop mounts
(debugfs/mtools), writes them into the disk image at fixed offsets,
then writes a matching GPT with sgdisk. Virtual disk images only.

Usage: make-disk.py <scenario> <disk.raw>
Scenarios needing a pre-partitioned disk: alongside, replace,
manual, manual-ext4. Others get a blank disk of scenario size.
"""
import os
import subprocess
import sys
import tempfile

SECTOR = 512
MIB = 1024 * 1024


def run(cmd, check=True, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if check and r.returncode != 0:
        print("FAIL", cmd, r.stdout[-1000:], r.stderr[-1000:])
        sys.exit(1)
    return r


def part_image(tmp, name, size_mib, fstype, label=None, files=None):
    """Create a formatted partition image file with marker files.

    files: {path_in_fs: content_str} (directories auto-created for
    ext4 via debugfs mkdir; for vfat via mmd).
    """
    path = os.path.join(tmp, name + ".img")
    with open(path, "wb") as f:
        f.truncate(size_mib * MIB)
    files = files or {}
    if fstype == "vfat":
        run(["mkfs.vfat", "-F", "32", "-n", label or "ESP", path])
        for dest, content in files.items():
            parts = dest.strip("/").split("/")
            for i in range(1, len(parts)):
                run(["mmd", "-i", path, "::" + "/".join(parts[:i])], check=False)
            src = os.path.join(tmp, "srcfile")
            open(src, "w").write(content)
            run(["mcopy", "-i", path, src, "::" + dest.strip("/")])
    elif fstype == "ext4":
        cmd = ["mkfs.ext4", "-q", "-F"]
        if label:
            cmd += ["-L", label]
        run(cmd + [path])
        for dest, content in files.items():
            parts = dest.strip("/").split("/")
            for i in range(1, len(parts)):
                run(["debugfs", "-w", "-R",
                     f"mkdir /{'/'.join(parts[:i])}", path], check=False)
            src = os.path.join(tmp, "srcfile")
            open(src, "w").write(content)
            run(["debugfs", "-w", "-R", f"write {src} {dest}", path])
    elif fstype == "btrfs":
        cmd = ["mkfs.btrfs", "-q", "-f"]
        if label:
            cmd += ["-L", label]
        run(cmd + [path])
    else:
        raise ValueError(fstype)
    return path


# (size_mib, typecode, name, fstype, label, files)
LAYOUTS = {
    # Dual boot: existing ESP (with another OS's EFI marker) +
    # 20G "other OS" ext4 with marker + os-release for os-prober,
    # rest of the 40G disk unallocated.
    "alongside": (40 * 1024, [
        (512, "EF00", "EFI", "vfat", "ESP",
         {"/EFI/OTHEROS/marker.txt": "other-os-efi\n",
          "/EFI/OTHEROS/bootx64.efi": "dummy\n"}),
        (20 * 1024, "8300", "otheros", "ext4", "OTHEROS",
         {"/simorgh-other-marker.txt": "other-os-data\n",
          "/etc/os-release": 'NAME="OtherOS"\nID=otheros\n'
                             'PRETTY_NAME="OtherOS 1.0"\n',
          "/etc/fstab": "# otheros fstab\n",
          "/boot/vmlinuz-6.1.0-other": "dummy kernel\n",
          "/boot/initrd.img-6.1.0-other": "dummy initrd\n"}),
    ]),
    # Replace the OTHEROS partition; DATA partition must survive.
    "replace": (40 * 1024, [
        (512, "EF00", "EFI", "vfat", "ESP",
         {"/EFI/OTHEROS/marker.txt": "other-os-efi\n"}),
        (20 * 1024, "8300", "otheros", "ext4", "OTHEROS",
         {"/simorgh-other-marker.txt": "other-os-data\n"}),
        (10 * 1024, "8300", "data", "ext4", "DATA",
         {"/simorgh-data-marker.txt": "data-partition\n"}),
    ]),
    # Manual: ESP + boot + btrfs root + ext4 home with marker.
    "manual": (32 * 1024, [
        (512, "EF00", "EFI", "vfat", "ESP", {}),
        (1024, "8300", "boot", "ext4", "BOOT", {}),
        (16 * 1024, "8304", "root", "btrfs", "ROOT", {}),
        (8 * 1024, "8302", "home", "ext4", "HOME",
         {"/simorgh-home-marker.txt": "home-data\n"}),
    ]),
    # Manual with ext4 root: no @snapshots, Snapper must skip.
    "manual-ext4": (24 * 1024, [
        (512, "EF00", "EFI", "vfat", "ESP", {}),
        (1024, "8300", "boot", "ext4", "BOOT", {}),
        (16 * 1024, "8304", "root", "ext4", "ROOT", {}),
    ]),
}

BLANK_SIZES = {  # MiB
    "erase": 20 * 1024, "welcome": 24 * 1024, "luks": 20 * 1024,
    "swap-file": 20 * 1024, "swap-partition": 24 * 1024,
    "locale-fa": 20 * 1024,
}


def main():
    scenario, disk = sys.argv[1], sys.argv[2]
    if scenario in BLANK_SIZES:
        with open(disk, "wb") as f:
            f.truncate(BLANK_SIZES[scenario] * MIB)
        print(f"blank disk {scenario} {BLANK_SIZES[scenario]}MiB")
        return
    total_mib, parts = LAYOUTS[scenario]
    with tempfile.TemporaryDirectory() as tmp:
        with open(disk, "wb") as f:
            f.truncate(total_mib * MIB)
        offset_mib = 1  # GPT alignment, first partition at 1MiB
        sgdisk_args = ["sgdisk", "--clear"]
        for i, (size, typecode, name, fstype, label, files) in \
                enumerate(parts, 1):
            img = part_image(tmp, f"p{i}", size, fstype, label, files)
            with open(img, "rb") as src, open(disk, "r+b") as dst:
                dst.seek(offset_mib * MIB)
                while True:
                    chunk = src.read(8 * MIB)
                    if not chunk:
                        break
                    dst.write(chunk)
            start = offset_mib * MIB // SECTOR
            end = (offset_mib + size) * MIB // SECTOR - 1
            sgdisk_args += [f"--new={i}:{start}:{end}",
                            f"--typecode={i}:{typecode}",
                            f"--change-name={i}:{name}"]
            print(f"p{i} {name} {size}MiB {fstype} label={label} "
                  f"at {offset_mib}MiB")
            offset_mib += size
        run(sgdisk_args + [disk])
    print(run(["sgdisk", "--print", disk]).stdout)


if __name__ == "__main__":
    main()
