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
else is your choice, from the Welcome app.

## Download and install

Grab the ISO from
[Releases](https://github.com/mmdos32/simorgh/releases). GitHub caps
release files at 2 GB, so the ISO ships in two parts. No drama: run
the `download-simorgh.sh` script from the release and it downloads
both parts, joins them, and checks the hash. Or do it by hand:

```sh
cat simorgh-2026.12.24-x86_64.iso.part-00 simorgh-2026.12.24-x86_64.iso.part-01 > simorgh-2026.12.24-x86_64.iso
sha256sum -c simorgh-2026.12.24-x86_64.iso.sha256
```

Write it to a USB stick, boot with UEFI, and hit "Install Simorgh".
UEFI only; Secure Boot must be off. The NVIDIA driver installs after
setup, from Welcome.

## Update

```sh
simorgh-update
```

That's it. A snapshot is taken first, then Arch and Simorgh update
through pacman. No new ISO needed. Roll back with
`sudo simorgh-rollback <number>`.

On an install older than v0.2? Enable the Simorgh repo once:

```sh
curl -LO https://raw.githubusercontent.com/mmdos32/simorgh/main/packages/simorgh-keyring/simorgh.pub.asc
sudo pacman-key --init
sudo pacman-key --add simorgh.pub.asc
sudo pacman-key --lsign-key 7B3E38756D88A221F89855337A4A0EDF0A06B540
curl -LO https://simorgh-8xe.pages.dev/x86_64/simorgh-keyring-0.2.0-1-any.pkg.tar.zst
sudo pacman -U simorgh-keyring-0.2.0-1-any.pkg.tar.zst
printf '\n[simorgh]\nSigLevel = Required\nServer = https://simorgh-8xe.pages.dev/$arch\nServer = https://mmdos32.github.io/simorgh/$arch\n' | sudo tee -a /etc/pacman.conf
sudo pacman -Syu simorgh-core simorgh-welcome
```

## Build

Run the **build iso** workflow from the Actions tab; it builds the
ISO, boots it in QEMU, and test-installs it on a virtual disk. On a
local Arch system: `./scripts/build-aur.sh && ./build.sh`

## License

MIT
