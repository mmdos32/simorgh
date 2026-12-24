# Simorgh (سیمرغ)

A polished, lightweight Arch Linux remaster for daily use, gaming, and development.
KDE Plasma, Calamares installer, Btrfs snapshots, first-class Persian support.
Not an independent distribution: official Arch repos, full pacman compatibility,
no telemetry. See [PLAN.md](PLAN.md) and [AGENTS.md](AGENTS.md).

Status: Phase 6 done — KDE Plasma 6.8 Wayland live desktop with SDDM autologin,
paru, minimal apps (dolphin/konsole/kate/firefox/ark), Persian fonts/keyboard,
a working Calamares installer ("Install Simorgh" on the live desktop), and
Btrfs snapshots: Snapper (timeline + cleanup timers, modest retention),
snap-pac pre/post snapshots on every pacman transaction, and a GRUB
"Simorgh snapshots" submenu (grub-btrfs). Roll back with
`sudo simorgh-rollback <snapshot-number>` from a snapshot boot or a normal
boot, then reboot; /home is not touched. Note: /boot is a separate ext4
partition, so snapshot entries boot the current kernel/initramfs with the
snapshot as root — kernels themselves are not rolled back.
Automated CI test installs onto a virtual disk (Btrfs @/@home/@var_log/
@snapshots + zstd, ext4 /boot, GRUB UEFI, linux + linux-lts), snapshots,
breaks a marker, boots the snapshot from the GRUB menu, rolls back, and
verifies the reverted system reaches SDDM/Plasma (run 51285526834,
screenshots + serial logs in the install-evidence artifact). Branding
(Phase 5, "Alborz Dawn": deep plum + amber, three-feather wing logo)
covers the GRUB theme, Plymouth splash on the installed system, SDDM
background, Plasma color scheme/wallpaper/panel, and Calamares
branding; the live ISO boots without a splash by design. CI run
51331802497 all green. Phase 6 adds the Simorgh Welcome app
(Kirigami, English/Persian): system info and update shortcut,
optional installs picked with checkboxes and installed in one
pacman run (Discover, Spectacle, Gwenview, VS Code, LibreOffice,
VLC, NVIDIA proprietary driver), Snapper snapshot list/create/
rollback, tool shortcuts and documentation links. Privileged
actions always confirm first and run visibly in a terminal.
Welcome autostarts on first login of the installed system (not in
the live ISO) and can be turned off with "Don't show this again".
Phase 6 also fixes the Calamares sidebar, which rendered black
with unreadable steps: the branding now uses the style keys
Calamares 3.4 actually reads (plum sidebar, cream steps, amber
current step). CI run 51443272149 all green (build, boot test,
install + rollback test on a virtual disk).
Pre-release tests (2026-12-24, CI run 51586837264): swap file,
swap partition and the Welcome flows (optional install, snapshot
create/rollback) pass in CI. Alongside/replace/manual
partitioning, LUKS and fa_IR installer locale are configured but
not yet verified (GUI automation limit in CI; manual check
required). Secure Boot is not supported in v1. See
evidence-prerelease/RESULTS.md and
docs/real-hardware-checklist-fa.md.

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
