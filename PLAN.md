# Simorgh (سیمرغ) — Phase 0 Plan

Status: Phase 2 DONE 2026-12-22. KDE Plasma 6.8.4 Wayland live desktop,
SDDM autologin (Wayland greeter via KWin + layer-shell-qt), paru 2.2.1,
minimal apps (dolphin/konsole/kate/firefox/ark), Vazirmatn + Noto fonts,
fa_IR locale, us+ir keyboard. CI run:
https://github.com/mmdos32/simorgh/actions/runs/50955773157 (success)
ISO simorgh-2026.12.22-x86_64.iso, 2.2 GiB, sha256
24f4a8b38d66c986535da1466433f602b0abd7be79eb65de6207a77058cf37e7.
Evidence: QEMU+OVMF+KVM boot, SIMORGH_DESKTOP_READY at 30.6s guest uptime,
desktop screenshot + serial log in the run's boot-evidence artifact.
Phase 1 (base ISO, run 50930578067) done earlier the same day.
Phase 3 (Calamares installer) needs owner gate approval.
Date: 2026-12-22. Agent: غلام (Muse). Owner host: NixOS.

## 1. Architecture

- Arch Linux remaster built with archiso from the official releng profile.
- KDE Plasma on Wayland, SDDM, NetworkManager, PipeWire.
- Calamares graphical installer (built from AUR as non-root, served from a local
  build-time-only repository; no permanent custom repo for installed systems).
- GRUB, UEFI only in v1. Kernels: `linux` + `linux-lts` fallback.
- Btrfs default with fixed subvolumes `@`, `@home`, `@var_log`, `@snapshots`
  (zstd compression), decided at installer phase so Snapper can arrive later
  without reinstalling. Optional LUKS. Manual partitioning and dual boot via Calamares.
- Open graphics drivers in the ISO (Intel/AMD/NVIDIA-open/nouveau), safe-graphics
  boot entry; proprietary NVIDIA installed post-install via Welcome.
- Each build pins a dated Arch snapshot for reproducibility.
- Branding: original Simorgh identity (logo, wallpaper, GRUB theme, boot splash,
  Calamares + Welcome branding). `os-release`: ID=simorgh, ID_LIKE=arch.
  Arch logo is never used as the Simorgh logo.

## 2. Proposed package list (default install, minimal)

- Base: base, linux, linux-lts, linux-firmware, intel-ucode, amd-ucode, sof-firmware
- Boot/install: grub, efibootmgr, os-prober (optional), calamares (local build repo),
  btrfs-progs, dosfstools, rsync and full Calamares runtime deps (checklist in repo)
- Desktop: plasma-desktop, plasma-nm, plasma-pa, sddm, kwin, kscreen, powerdevil,
  power-profiles-daemon, xdg-desktop-portal-kde
- Apps (locked Phase 2): dolphin, konsole, kate, firefox, ark only.
  spectacle/gwenview/discover are Welcome-optional later.
- System: networkmanager, pipewire + wireplumber, bluez, flatpak, git, base-devel
- AUR helper (locked Phase 2): paru, PKGBUILD review at its default (on),
  built from AUR as non-root into a local build-time repo.
- Fonts/i18n: vazirmatn-fonts, noto-fonts, noto-fonts-emoji; en_US UI, fa_IR generated,
  us+ir keyboard layouts, Alt+Shift toggle
- NOT preinstalled: KDE Discover (Welcome-optional), gaming/dev bundles (Welcome-optional),
  proprietary NVIDIA, Snapper stack (Phase 4)

## 3. Build environment — inspected 2026-12-22 (read-only)

Muse's VM (where the agent runs):
- Ubuntu 24.04, x86_64, 4 CPUs, 7.8 GiB RAM, 50 GiB free disk
- git present; qemu-system-x86_64 present but NO /dev/kvm (emulation only, slow)
- docker/podman: NOT installed; mkarchiso/pacman: NOT installed
- VM is replaceable; anything installed at system level can vanish — project files
  and caches must live in the workspace

Consequences / options (owner decision needed):
- A. Build in CI (e.g. GitHub Actions): privileged archiso build works there, cache
  persists between runs, bandwidth is CI's not owner's; owner downloads only the ISO.
  QEMU install tests also run in CI with logs/screenshots as evidence.
- B. Build on owner's NixOS in Podman: full control, KVM tests fast, but every
  package download spends owner's limited bandwidth and the agent cannot drive it
  directly (step-by-step with owner).
- C. Build on Muse's VM: needs container runtime + privileged loop mounts, which
  this VM may not permit, and QEMU tests crawl without KVM. Weakest option.
- Recommendation: A for builds/tests, owner verifies the ISO on real hardware.

## 4. Bandwidth strategy

- Persistent pacman cache (CI cache or local cache/ dir), reused across builds.
- Pinned snapshot also freezes the download set: rebuilds fetch ~nothing new.
- Estimate before any >1 GB download; ask first. Never delete caches unasked.
- Estimated first-build download: 2.5–4 GB (base + Plasma + Firefox + firmware +
  Calamares build deps). Estimated ISO size: 2.2–3 GB — exceeds GitHub's 2 GiB
  release limit, so release hosting (or ISO slimming) is a Phase 7 decision.
- Subsequent builds with warm cache + same snapshot: near zero.

## 5. UX design proposal (approve before implementing)

- macOS-inspired simplicity, KDE flexibility: bottom centered floating panel,
  clean launcher (Kickoff), minimal desktop, no widgets by default.
- Original Simorgh wallpaper set (mythical bird, deep teal/ink palette),
  matching dark + light Plasma color schemes, Papirus-style icon set or Breeze
  recolored — final pick shown as mockups at Phase 5 gate, no random theme installs.
- Lightweight animations, HiDPI-aware defaults, tiling via KWin scripts if stable.
- Welcome app (Kirigami): system info, updates, app/dev/gaming install shortcuts,
  graphics driver setup, snapshot management (Phase 4+), docs links.
  Privileged actions always confirm first (polkit).

## 6. Hardware compatibility

- x86_64, UEFI (v1). Intel/AMD graphics out of the box; NVIDIA via open drivers,
  proprietary optional post-install; legacy NVIDIA gets safe-graphics path.
- Wi-Fi via NetworkManager + linux-firmware; PipeWire audio incl. SOF firmware.
- Secure Boot not supported in v1 (documented, not hidden).

## 7. Risks and limitations

- Calamares is AUR-only: every upstream update needs a local rebuild + install test.
  Mitigation: pinned version, dependency checklist, automated QEMU install test.
- LUKS + Btrfs + grub-btrfs snapshot booting is the fiddliest stack; Snapper phase
  is gated separately and can slip without blocking release.
- Rolling Arch means the ISO ages; pinned snapshot + normal post-install updates.
- No KVM on the agent VM makes local install tests slow; CI or owner's machine needed.
- ISO >2 GiB hosting; trademark care with Arch branding; AUR helper bootstrapping
  (built locally, included in build repo).

## 8. Testing strategy

- Every phase: definition of done + evidence (log/screenshot/checksum) to owner.
- QEMU: UEFI boot test, full Calamares install onto virtual disk, installed-system
  boot test, snapshot rollback test (Phase 4). Virtual disks only, never physical.
- Package/dependency audit before each ISO build (Calamares checklist).
- Owner hardware test before any public release.

## 9. Milestones

- Phase 0 — Planning: this file + AGENTS.md. Gate: owner approval. DONE 2026-12-22.
- Phase 1 — Base ISO: DONE 2026-12-22 (CI run 50930578067, boot evidence artifact).
- Phase 2 — KDE desktop: DONE 2026-12-22 (run 50955773157, desktop screenshot
  + serial evidence in boot-evidence artifact).
- Phase 3 — Installer: Calamares, Btrfs layout, LUKS optional, install to virtual
  disk, installed system boots. Done = install log + boot screenshot.
- Phase 4 — Snapshots: Snapper + snap-pac + grub-btrfs, rollback test.
- Phase 5 — Branding: approved identity, themes, wallpaper, splash, GRUB theme.
- Phase 6 — Welcome app: Kirigami, all actions tested.
- Phase 7 — Release: final tests, checksums, known issues, hosting decision, ISO.

## 10. Open decisions for the owner

1. Build route: DECIDED 2026-12-22 — GitHub Actions CI, manual workflow_dispatch only.
2. Repo: DECIDED — public mmdos32/simorgh, MIT.
3. AUR helper: DECIDED 2026-12-22 — paru.
4. App list: DECIDED 2026-12-22 — minimal (dolphin/konsole/kate/firefox/ark).
