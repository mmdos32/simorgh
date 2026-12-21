# Simorgh (سیمرغ) — Agent Rules

Owner: Mohamad. Development agent: غلام (Muse), by owner's order 2026-12-22.
Owner's host: NixOS. Build host: GitHub Actions CI (owner decision 2026-12-22), manual trigger only.

## Philosophy

- Simorgh is an Arch Linux remaster, not an independent distribution.
- Official Arch repositories only; no custom kernel, package manager, or permanent custom repo.
- Full pacman / Arch update compatibility. Simplicity, stability, performance, low maintenance.
- No telemetry, ads, forced updates, or unnecessary background services. Everything open source.

## Decisions locked 2026-12-22 (owner approved Muse's amendments)

- KDE Plasma, Wayland by default. Firefox is the browser (not Chromium).
- UEFI only for v1; legacy BIOS later only if real users need it.
- Secure Boot: explicitly NOT supported in v1.
- No proprietary NVIDIA driver in the ISO. Open drivers by default, a "safe graphics"
  boot entry, proprietary driver install offered after install via Simorgh Welcome.
- Btrfs subvolume layout is fixed at installer phase, before Snapper exists:
  `@`, `@home`, `@var_log`, `@snapshots` (compression zstd).
- Each build pins a dated Arch package snapshot (archive.archlinux.org) so builds are
  reproducible; installed systems update normally from rolling repos.
- Flatpak included; KDE Discover optional (installable via Welcome), not preinstalled.
- `linux` + `linux-lts` fallback boot entry.
- Persian support is concrete: Vazirmatn + Noto fonts, en_US UI, fa_IR locale generated,
  English/Persian keyboard layouts, Alt+Shift switching.
- Simorgh Welcome is Qt/Kirigami (native KDE), never Electron; it only shortcuts to
  existing tools, no separate package manager.
- ISO hosting must be planned before release: a KDE ISO will likely exceed GitHub's
  2 GiB release-asset limit.

## Bandwidth rules (owner's connection is limited)

- Persist the pacman package cache across builds; never re-download the same packages.
- Estimate download size before large downloads; ask before >1 GB additional data.
- Never delete package caches without permission.
- Incremental builds; no full environment rebuild for minor changes.
- Prefer build routes that spend CI/server bandwidth, not the owner's.

## Hard rules

- Never modify the owner's NixOS configuration without permission.
- Never write to physical disks; installer tests only on QEMU virtual disk images.
- Never modify an existing ISO; always rebuild from the profile.
- Ask before destructive commands, host-level installs, or privileged containers.
- Never claim a test passed unless it was actually executed; report failed/skipped tests.
- Every phase has a written definition of done; closing a phase requires evidence
  (test log, QEMU screenshot, checksum) shown to the owner.
- Calamares dependency checklist is maintained from day one (the previous Simorgh ISO
  failed at unpackfs over a missing rsync — never again).
- Commit each completed milestone to Git. Keep dependencies minimal, official packages first.
- One command rebuilds the ISO; build process documented in README.md.
- Report progress to the owner in Persian, concise and practical.
- Wait for owner approval at each phase gate before proceeding.
