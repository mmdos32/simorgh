# Simorgh (سیمرغ)

A polished, lightweight Arch Linux remaster for daily use, gaming, and development.
KDE Plasma, Calamares installer, Btrfs snapshots, first-class Persian support.
Not an independent distribution: official Arch repos, full pacman compatibility,
no telemetry. See [PLAN.md](PLAN.md) and [AGENTS.md](AGENTS.md).

Status: Phase 3 done — KDE Plasma 6.8 Wayland live desktop with SDDM autologin,
paru, minimal apps (dolphin/konsole/kate/firefox/ark), Persian fonts/keyboard,
and a working Calamares installer ("Install Simorgh" on the live desktop).
Automated CI test installs onto a virtual disk (Btrfs @/@home/@var_log/
@snapshots + zstd, ext4 /boot, GRUB UEFI, linux + linux-lts) and boots the
installed system to SDDM/Plasma (run 51198497988, screenshots + serial logs
in the install-evidence artifact). Snapper rollback (Phase 4) comes next,
after owner approval.

## Build

CI (recommended): run the **build iso** workflow manually from the Actions tab.
It builds in a privileged Arch container, caches pacman packages between runs,
pins a dated Arch snapshot, boot-tests the ISO and runs an automated
Calamares install test in QEMU+OVMF, and uploads the ISO plus boot/install
evidence (serial logs + screenshots) as artifacts.

Locally on Arch:

```sh
sudo pacman -S archiso qemu-base edk2-ovmf
./scripts/build-aur.sh    # paru/calamares/fonts from AUR into localrepo/ (cached)
./build.sh            # ISO + sha256 in out/
./test.sh out/*.iso   # UEFI boot test, evidence in evidence/
```

`SNAPSHOT=YYYY/MM/DD ./build.sh` overrides the pinned package snapshot.

## License

MIT
