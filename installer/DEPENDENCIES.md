# Calamares dependency checklist

Maintained from day one (AGENTS.md): the previous Simorgh ISO failed at
`unpackfs` over a missing `rsync`. Every package Calamares or its modules
need at runtime is listed explicitly in `profile/packages.x86_64` — never
rely on transitive dependencies of the AUR package, whose `depends` list
is incomplete (it omits e.g. python-yaml). CI verifies the built airootfs
with `scripts/verify-deps.sh` before uploading the ISO.

## Installer core (AUR, built in CI into the local build repo)

- `calamares` — the installer (AUR; runtime deps below are explicit)
- `ckbcomp` — keyboard module: converts XKB layout to console keymap (AUR)

## Calamares runtime libraries

- `kpmcore` — partition module backend
- `solid`, `kcoreaddons`, `kconfig`, `ki18n`, `kiconthemes`, `kio` — KF6
- `polkit-qt6`, `polkit` — privilege handling
- `qt6-declarative`, `qt6-svg`, `qt6-wayland` — Qt6 UI + Wayland client
- `yaml-cpp` — config parsing
- `libpwquality` — users module password checks
- `boost-libs`
- `python`, `python-yaml`, `python-jsonschema` — Python job modules
  (mount, unpackfs, fstab, bootloader, …)
- `hwinfo` — welcome/hardware checks

## Exec-phase tools (the rsync lesson)

- `rsync` — **unpackfs copies the squashfs with rsync; missing = dead install**
- `squashfs-tools` — unsquashfs for unpackfs
- `grub`, `efibootmgr` — bootloader module (UEFI)
- `os-prober` — dual-boot detection in grub-mkconfig
- `cryptsetup` — LUKS automated/manual partitioning
- `lvm2` — manual partitioning on LVM
- `parted`, `gptfdisk` — partition table tools kpmcore shells out to

## Filesystem tools (manual partitioning + formatting)

- `btrfs-progs` — default filesystem, subvolumes
- `dosfstools` — EFI system partition (vfat)
- `e2fsprogs` — ext4 option
- `xfsprogs`, `ntfs-3g`, `exfatprogs`, `f2fs-tools` — manual choices /
  dual-boot neighbours

## CI install-test tooling (live only, removed on install)

- `ydotool` — synthetic typing fallback for the AT-SPI driver
- `python-atspi` — accessibility-tree GUI automation

Removed from the installed system by the packages module:
`calamares`, `ckbcomp`, `mkinitcpio-archiso`, `ydotool`, `python-atspi`.

## Snapshot stack (Phase 4, all official extra, kept on install)

- `snapper` — snapshot management; root config created at install time
  by `simorgh-snapper-setup.sh` (shellprocess@snapper, after the
  packages module so snap-pac hooks cannot fire mid-install)
- `snap-pac` — pacman hooks creating pre/post snapshots per transaction
- `grub-btrfs` — GRUB snapshots submenu, `grub-btrfsd` daemon, and the
  `grub-btrfs-overlayfs` mkinitcpio hook for writable snapshot boots
- `inotify-tools` — grub-btrfsd watches `/.snapshots` with inotifywait

Rollback is `simorgh-rollback <number>` (shipped in /usr/local/bin):
`snapper rollback` alone cannot work here because GRUB/fstab pin
`subvol=@`, so the helper swaps @ with a writable copy of the snapshot
and keeps the old root as `@pre-rollback-<date>`.
