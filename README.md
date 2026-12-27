<p align="center">
  <img src="packages/simorgh-core/files/usr/share/pixmaps/simorgh-logo.svg" width="140" alt="Simorgh logo">
</p>

<h1 align="center">سیمرغ — Simorgh</h1>

<p align="center"><b>Arch Linux، آمادهٔ استفاده. KDE Plasma، فارسی از اول، بدون اضافه‌کاری.</b></p>

<p align="center">
  <img src="packages/simorgh-core/files/usr/share/plasma/look-and-feel/org.simorgh.dawn/contents/previews/preview.png" width="720" alt="Simorgh desktop">
</p>

سیمرغ یک ریمستر Arch است، نه یک توزیع جدا: مخزن‌های رسمی Arch،
pacman واقعی، بدون تله‌متری. Plasma روی Wayland، نصاب Calamares،
Btrfs با اسنپ‌شات Snapper، فونت وزیرمتن و کیبورد فارسی/انگلیسی با
Alt+Shift. فقط چیزهایی که لازم‌اند: Firefox، Dolphin، Konsole،
Kate، Ark، paru. بقیه را خودت انتخاب می‌کنی، از اپ Welcome.

## دانلود و نصب

ISO از [Releases](https://github.com/mmdos32/simorgh/releases) دانلود
می‌شود. چون سقف هر فایل ریلیز گیت‌هاب ۲ گیگابایت است، ISO در دو بخش
منتشر شده؛ نگران نباش، یا اسکریپت `download-simorgh.sh` در همان ریلیز
را اجرا کن تا هر دو بخش را دانلود کند، بچسباند و هش را بررسی کند، یا
دستی:

```sh
cat simorgh-2026.12.24-x86_64.iso.part-00 simorgh-2026.12.24-x86_64.iso.part-01 > simorgh-2026.12.24-x86_64.iso
sha256sum -c simorgh-2026.12.24-x86_64.iso.sha256
```

بعد روی فلش بنویس، با UEFI بوت کن و «Install Simorgh» را بزن.
فقط UEFI؛ Secure Boot باید خاموش باشد. درایور NVIDIA بعد از نصب از
Welcome نصب می‌شود.

## آپدیت

```sh
simorgh-update
```

همین. اول اسنپ‌شات گرفته می‌شود، بعد Arch و خود سیمرغ با pacman
آپدیت می‌شوند. ISO تازه لازم نیست. برگشت هم با
`sudo simorgh-rollback <شماره>`.

نصب قدیمی‌تر از v0.2 داری؟ یک بار ریپوی سیمرغ را فعال کن:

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

## ساخت

ورک‌فلوی **build iso** در تب Actions؛ دستی اجرا می‌شود، ISO در
QEMU بوت و روی دیسک مجازی نصب آزمایشی می‌شود. روی Arch محلی:
`./scripts/build-aur.sh && ./build.sh`

## لایسنس

MIT
