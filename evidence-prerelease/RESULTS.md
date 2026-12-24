# Pre-release test results (2026-12-24)

CI run: https://github.com/mmdos32/simorgh/actions/runs/51586837264
ISO: simorgh-2026.12.24-x86_64.iso, artifact 2,343,432,584 bytes
(~2.18 GiB incl. checksum), sha256 in sha256sums.txt.
Snapshot pin unchanged: 2026/12/20. Virtual disks only.

Pass: build, boot-test, install-test (erase + snapshot rollback
regression, Calamares sidebar readable in calamares-sidebar.png),
swap-file, swap-partition, welcome (NVIDIA confirm/cancel path,
Spectacle optional install, snapshot create, rollback, reboot
verify; NVIDIA driver itself not installed - no NVIDIA hardware).

Fail (GUI automation, not proven product failures): alongside,
replace, manual, manual-ext4, luks, locale-fa. The Calamares
custom partition bar / manual table / LUKS passphrase fields /
locale+keyboard lists need real pointer input; AT-SPI actions,
ydotool (absolute and relative), and host QEMU monitor injection
(usb-tablet, virtio-tablet, PS/2 relative) all failed to select a
partition segment/row or focus the passphrase fields in the
Wayland live session, so Next stayed disabled and the driver timed
out. These paths are configured but NOT verified; they must be
checked manually (docs/real-hardware-checklist-fa.md) before any
public release. Do not ship claiming dual-boot/manual/LUKS/
fa_IR-installer support as tested.

Bugs found and fixed during this pass: Welcome optional install
now `pacman -Syu --noconfirm --needed` (fresh installs have no
sync DBs; in-app confirm already given); NVIDIA label corrected
to open kernel modules; LUKS2 instead of LUKS1 (separate
unencrypted /boot); swapfile and swap-partition fstab entries
were missing so swap never activated; installed system had no
pacman mirrorlist servers; Welcome Install button stayed disabled
(QML object identity); Welcome snapshot list was empty (snapper
table uses unicode box separators, and /.snapshots permissions);
Welcome rollback now passes --yes (already confirmed in-app).

Still unverified: alongside/replace/manual partitioning, LUKS
install+unlock, fa_IR locale / Persian-first keyboard in the
installer, snapshot setup on manual layouts, real hardware
(Wi-Fi/Bluetooth/audio/GPU), Plymouth look on real hardware
(masked in live ISO, installed only), Secure Boot (unsupported
in v1), NVIDIA driver install on real NVIDIA hardware, kernel
rollback (ext4 /boot by design; linux-lts is the fallback),
ISO hosting (exceeds GitHub 2 GiB release limit; undecided).
