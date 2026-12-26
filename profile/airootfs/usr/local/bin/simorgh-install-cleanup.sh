#!/usr/bin/env bash
# Runs INSIDE the target chroot during Calamares exec (shellprocess@cleanup),
# after unpackfs and before users/displaymanager/initcpiocfg.
# Removes every live-only bit so the installed system is a clean Simorgh:
# live user + autologin + passwordless sudo, evidence service, installer
# icon/launcher/config, archiso initramfs preset. Keeps paru, fonts,
# keyboard config (skel kxkbrc) and the minimal apps.
set -euo pipefail
echo "simorgh-install-cleanup: stripping live-only bits"

# SDDM autologin + live sudoers (displaymanager writes its own autologin
# config later only if the user asked for it)
rm -f /etc/sddm.conf.d/autologin.conf
rm -f /etc/sudoers.d/simorgh

# Snapshot stack note: simorgh-rollback is a product tool and stays;
# simorgh-snapper-setup.sh runs later (shellprocess@snapper, after the
# packages module) and deletes itself. The grub-btrfs-overlayfs
# mkinitcpio hook below makes read-only snapshot boots writable via a
# tmpfs overlay.

# Evidence + install-test tooling
rm -f /etc/systemd/system/simorgh-evidence.service
rm -f /etc/systemd/system/graphical.target.wants/simorgh-evidence.service
rm -f /usr/local/bin/simorgh-evidence.sh
rm -f /usr/local/bin/simorgh-install-test.py

# Installer launcher, icons, config (calamares package itself is removed
# by the packages module at the end of exec)
rm -f /usr/local/bin/simorgh-installer
rm -f /usr/share/applications/simorgh-installer.desktop
rm -f /etc/skel/Desktop/install-simorgh.desktop
rm -rf /etc/calamares

# Live user (manual edit: userdel refuses while the live session runs;
# this is the target's passwd, the created user comes later and may even
# reuse the name "simorgh")
for f in /etc/passwd /etc/shadow /etc/group /etc/gshadow; do
  [ -f "$f" ] && sed -i '/^simorgh:/d' "$f"
done
rm -rf /home/simorgh

# Initramfs: replace the archiso preset/drop-in with standard
# default+fallback presets for both kernels. initcpiocfg runs after this
# and adds encrypt/lvm hooks when LUKS was chosen; mkinitcpio -P follows.
rm -f /etc/mkinitcpio.conf.d/archiso.conf
cat > /etc/mkinitcpio.conf <<'EOF'
MODULES=()
BINARIES=()
FILES=()
HOOKS=(base udev autodetect microcode modconf kms plymouth keyboard keymap consolefont block filesystems fsck grub-btrfs-overlayfs)
COMPRESSION="zstd"
EOF
for k in linux linux-lts; do
  cat > "/etc/mkinitcpio.d/${k}.preset" <<EOF
ALL_kver="/boot/vmlinuz-${k}"
PRESETS=('default' 'fallback')
default_image="/boot/initramfs-${k}.img"
fallback_image="/boot/initramfs-${k}-fallback.img"
fallback_options="-S autodetect"
EOF
done

# fstab fix: Calamares 3.4 fstab module misses btrfs subvolume entries
# when KPMCore reports the fs type as "Btrfs" (capital B, kpmcore 26),
# misses the @swap mount for swapfile installs (so /swap/swapfile
# never activates), and misses the swap-partition entry entirely
# (both caught by the swap pre-release scenario tests 2026-12-24).
# Subvolumes/partitions exist and were mounted during install; make
# fstab match. Only touches entries that are missing, so manual
# layouts with separate partitions keep their own fstab lines.
echo "simorgh-install-cleanup: checking fstab completeness"
python3 - > /var/log/simorgh-cleanup.log 2>&1 <<'PYEOF'
import re, subprocess

def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout

lines = open("/etc/fstab").read().splitlines()
out, root_uuid, root_opts = [], None, "defaults,noatime,compress=zstd,space_cache=v2"
have = set()
if subprocess.run(["stat", "-f", "-c", "%T", "/"],
                  capture_output=True, text=True).stdout.strip() == "btrfs":
    subs = run(["btrfs", "subvolume", "list", "/"])
    have = {m.group(1) for m in re.finditer(r"path (\S+)$", subs, re.M)}
for line in lines:
    f = line.split()
    if len(f) >= 4 and f[1] == "/" and f[2] == "btrfs":
        root_uuid, root_opts = f[0], f[3]
        if "subvol=" not in f[3] and "@" in have:
            line = f"{f[0]} / btrfs subvol=/@,{f[3]} 0 0"
    out.append(line)
existing = {l.split()[1] for l in lines if len(l.split()) >= 2
            and not l.startswith("#")}
for mp, sv in [("/home", "@home"), ("/var/log", "@var_log"),
               ("/.snapshots", "@snapshots")]:
    if root_uuid and sv in have and mp not in existing:
        out.append(f"{root_uuid} {mp} btrfs subvol=/{sv},{root_opts} 0 0")
        print(f"simorgh-install-cleanup: fstab += {mp} subvol=/{sv}")
# Swapfile lives in the @swap subvolume mounted at /swap; without
# this mount the fstab swapfile entry points at a nonexistent path.
# No compression on the swap subvolume.
if root_uuid and "@swap" in have and "/swap" not in existing:
    out.append(f"{root_uuid} /swap btrfs subvol=/@swap,defaults,noatime 0 0")
    print("simorgh-install-cleanup: fstab += /swap subvol=/@swap")
# Swap partition on the same disk as root: Calamares creates it but
# writes no fstab entry, so it never activates.
root_src = run(["findmnt", "-nlo", "SOURCE", "/"]).strip().split("[")[0]
print("root_src:", root_src)
blk = {}
for line in run(["lsblk", "-nlo", "NAME,PKNAME,FSTYPE,UUID"]).splitlines():
    f = line.split()
    if len(f) >= 2:
        blk["/dev/" + f[0]] = f
disk = root_src
for _ in range(3):
    row = blk.get(disk)
    if row and len(row) >= 2 and row[1]:
        disk = "/dev/" + row[1]
    else:
        break
print("root disk:", disk)
print("blk:", blk)
fstab_text = "\n".join(out)
for dev, f in blk.items():
    if len(f) == 4 and f[2] == "swap" and "/dev/" + f[1] == disk \
            and f[3] not in fstab_text:
        out.append(f"UUID={f[3]} none swap defaults 0 0")
        print(f"simorgh-install-cleanup: fstab += swap partition {dev}")
open("/etc/fstab", "w").write("\n".join(out) + "\n")
PYEOF

# GRUB cannot read zstd-compressed files on btrfs ("premature end of
# file" loading the kernel, seen in CI). Keep /boot uncompressed:
# set the compression property to none and rewrite the kernel files
# already copied by unpackfs. Initramfs/grub.cfg created later inherit
# the property from the /boot directory.
if [ "$(stat -f -c %T /)" = "btrfs" ]; then
  echo "simorgh-install-cleanup: disabling btrfs compression for /boot"
  btrfs property set /boot compression none || true
  for f in /boot/vmlinuz-* /boot/initramfs-* /boot/*-ucode.img; do
    [ -f "$f" ] || continue
    cp --reflink=never "$f" "$f.uncompressed" && mv "$f.uncompressed" "$f"
  done
fi

# Pacman keyring for the installed system (rolling updates from Arch repos)
pacman-key --init
pacman-key --populate archlinux
pacman-key --populate simorgh || true

# GRUB theme (Phase 5): shipped under /usr/share because airootfs /boot
# does not survive unpackfs; copy onto the /boot partition before the
# bootloader module runs grub-mkconfig (00_header only emits the theme
# if the file exists). GRUB_THEME is set by grubcfg.conf.
if [ -d /usr/share/simorgh/grub-theme ]; then
  mkdir -p /boot/grub/themes/simorgh
  cp -a /usr/share/simorgh/grub-theme/. /boot/grub/themes/simorgh/
fi

# Plymouth + SDDM deadlock: plymouth-quit-wait blocks multi-user.target
# waiting for a quit that only happens after it (SDDM does not conflict
# it like GDM does). Masking it lets graphical.target proceed; the splash
# still shows and plymouth-quit terminates it. Seen in CI boot-test.
systemctl mask plymouth-quit-wait.service || true
# Plymouth was masked in the live image (live-boot hang); the installed
# system gets the splash, so unmask start/quit here.
systemctl unmask plymouth-start.service plymouth-quit.service || true

# Services (already enabled in the live image; make it explicit + default)
systemctl enable NetworkManager.service sddm.service bluetooth.service \
  power-profiles-daemon.service
systemctl set-default graphical.target

# This script is live-only too
rm -f /usr/local/bin/simorgh-install-cleanup.sh
echo "simorgh-install-cleanup: done"
