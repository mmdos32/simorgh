<p align="center">
  <img src="packages/simorgh-core/files/usr/share/pixmaps/simorgh-logo.svg" width="140" alt="Simorgh logo">
</p>

<h1 align="center">Simorgh</h1>

<p align="center"><b>Arch Linux, ready to use. KDE Plasma, Persian from the start, nothing extra.</b></p>

<p align="center">
  <img src="packages/simorgh-core/files/usr/share/plasma/look-and-feel/org.simorgh.dawn/contents/previews/preview.png" width="720" alt="Simorgh desktop">
</p>

Simorgh is an Arch remaster, not another distribution: official Arch
repos, real pacman, no telemetry. Plasma on Wayland, the Calamares
installer, Btrfs with Snapper snapshots, the Vazirmatn font, and
Persian/English keyboards on Alt+Shift. Only what you need is
preinstalled: Firefox, Dolphin, Konsole, Kate, Ark, paru. Everything
else is your choice, from the Welcome app: gaming, printer,
virtualization, creator and backup bundles included.

## Download and install

Grab the ISO, one file:

**[Download Simorgh ISO](https://downloads.simorghlinux.ir/simorgh-2026.12.24-x86_64.iso)**

Check it against the
[sha256](https://downloads.simorghlinux.ir/simorgh-2026.12.24-x86_64.iso.sha256):

```sh
sha256sum -c simorgh-2026.12.24-x86_64.iso.sha256
```

The same ISO is mirrored on
[Releases](https://github.com/mmdos32/simorgh/releases).

Write it to a USB stick, boot with UEFI, and hit "Install Simorgh".
UEFI only; Secure Boot must be off. The NVIDIA driver installs after
setup, from Welcome.

## Update

```sh
simorgh-update
```

That's it. A snapshot is taken first, then Arch and Simorgh update
through pacman. No new ISO needed. Roll back with
`sudo simorgh-rollback <number>`. Simorgh tells you when updates are
waiting, and `simorgh-doctor` checks the system's health in one go.
Updates only download firmware and microcode for hardware you
actually have; `simorgh-hardware` shows what was skipped. Guest
agents for QEMU/KVM, GNOME Boxes, VirtualBox and VMware are
included, so Simorgh resizes and shares the clipboard in a VM.

On an install older than v0.2? Enable updates once, with one command:

```sh
curl -fsSL https://updates.simorghlinux.ir/enable-updates.sh | sh
```

It trusts the Simorgh signing key (after checking its fingerprint),
adds the Simorgh repo, and updates you to the current version. After
that, it's just `simorgh-update`.

## Build

Run the **build iso** workflow from the Actions tab; it builds the
ISO, boots it in QEMU, and test-installs it on a virtual disk. On a
local Arch system: `./scripts/build-aur.sh && ./build.sh`

## License

MIT
