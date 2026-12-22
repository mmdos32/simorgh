# Simorgh (سیمرغ)

A polished, lightweight Arch Linux remaster for daily use, gaming, and development.
KDE Plasma, Calamares installer, Btrfs snapshots, first-class Persian support.
Not an independent distribution: official Arch repos, full pacman compatibility,
no telemetry. See [PLAN.md](PLAN.md) and [AGENTS.md](AGENTS.md).

Status: Phase 1 done — minimal live ISO (1.4 GiB), UEFI boot verified in QEMU on CI
(run 50930578067, ISO + boot evidence in the run artifacts).
Phase 2 in progress: KDE Plasma live desktop, paru, minimal apps.
The Calamares installer (Phase 3) comes next.

## Build

CI (recommended): run the **build iso** workflow manually from the Actions tab.
It builds in a privileged Arch container, caches pacman packages between runs,
pins a dated Arch snapshot, boot-tests the ISO in QEMU+OVMF, and uploads the ISO
plus boot evidence (serial log + screenshot) as artifacts.

Locally on Arch:

```sh
sudo pacman -S archiso qemu-base edk2-ovmf
./scripts/build-paru.sh   # paru from AUR into localrepo/ (cached)
./build.sh            # ISO + sha256 in out/
./test.sh out/*.iso   # UEFI boot test, evidence in evidence/
```

`SNAPSHOT=YYYY/MM/DD ./build.sh` overrides the pinned package snapshot.

## License

MIT
