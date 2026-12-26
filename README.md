<p align="center">
  <img src="packages/simorgh-core/files/usr/share/pixmaps/simorgh-logo.svg" width="140" alt="Simorgh logo">
</p>

<h1 align="center">سیمرغ — Simorgh</h1>

<p align="center">
ری‌مستر سبک و تمیز Arch Linux برای استفاده روزانه، بازی و توسعه؛
KDE Plasma، نصاب Calamares، اسنپ‌شات Btrfs و پشتیبانی درجه‌یک از فارسی.
</p>

<p align="center">
  <img src="packages/simorgh-core/files/usr/share/plasma/look-and-feel/org.simorgh.dawn/contents/previews/preview.png" width="720" alt="Simorgh desktop">
</p>

سیمرغ توزیع مستقلی نیست: از مخزن‌های رسمی Arch استفاده می‌کند، با pacman
کاملاً سازگار است و هیچ تله‌متری‌ای ندارد. اجزای خود سیمرغ (برندینگ،
اپ Welcome و تنظیمات) پکیج‌های pacman هستند و از ریپوی کوچک سیمرغ
آپدیت می‌شوند؛ برای آپدیت نیازی به دانلود ISO تازه نیست.

## امکانات

- KDE Plasma روی Wayland، مدیر ورود SDDM، PipeWire
- نصاب گرافیکی Calamares با Btrfs و ساب‌ولوم‌های `@`، `@home`،
  `@var_log`، `@snapshots`
- اسنپ‌شات خودکار Snapper و برگشت با `sudo simorgh-rollback <شماره>`
- فونت وزیرمتن، کیبورد فارسی/انگلیسی با Alt+Shift
- اپ Welcome برای نصب برنامه‌های اختیاری و مدیریت اسنپ‌شات‌ها
- Firefox، Dolphin، Konsole، Kate، Ark و paru؛ بدون برنامه اضافی
- کرنل `linux` و `linux-lts` به‌عنوان پشتیبان
- لوگوی سیمرغ در fastfetch به‌صورت پیش‌فرض

## دانلود و نصب

آخرین ISO از بخش
[Releases](https://github.com/mmdos32/simorgh/releases)
قابل دانلود است. چون سقف هر فایل ریلیز گیت‌هاب ۲ گیگابایت است، ISO
در دو بخش منتشر می‌شود؛ اسکریپت `download-simorgh.sh` در همان ریلیز
هر دو بخش را دانلود می‌کند، به هم می‌چسباند و هش SHA256 را بررسی
می‌کند. روش دستی هم در یادداشت ریلیز نوشته شده است.

ISO را روی فلش بنویسید، با UEFI بوت کنید و «Install Simorgh» را از
دسکتاپ زنده اجرا کنید.

**محدودیت‌ها:** فقط UEFI پشتیبانی می‌شود و Secure Boot در نسخه فعلی
پشتیبانی نمی‌شود (باید خاموش باشد). درایور اختصاصی NVIDIA داخل ISO
نیست و بعد از نصب از اپ Welcome قابل نصب است.

## آپدیت

روی سیستم نصب‌شده کافی است بزنید:

```sh
simorgh-update
```

اول یک اسنپ‌شات Snapper گرفته می‌شود، بعد همه‌چیز — هم پکیج‌های Arch
و هم پکیج‌های خود سیمرغ — با pacman آپدیت می‌شود.

اگر سیمرغ را از ISO قدیمی (قبل از v0.2) نصب کرده‌اید، یک بار این‌ها
را اجرا کنید تا ریپوی سیمرغ فعال شود:

```sh
curl -LO https://mmdos32.github.io/simorgh/x86_64/simorgh-keyring-0.2.0-1-any.pkg.tar.zst
sudo pacman -U simorgh-keyring-0.2.0-1-any.pkg.tar.zst
printf '\n[simorgh]\nSigLevel = Required\nServer = https://mmdos32.github.io/simorgh/$arch\n' | sudo tee -a /etc/pacman.conf
sudo pacman -Syu simorgh-core simorgh-welcome
```

از آن به بعد فقط `simorgh-update` کافی است.

## ساخت ISO

ساخت در CI انجام می‌شود: ورک‌فلوی **build iso** را از تب Actions به‌صورت
دستی اجرا کنید. ISO با اسنپ‌شات تاریخ‌دار Arch ساخته، در QEMU+OVMF
بوت و نصب آزمایشی روی دیسک مجازی تست می‌شود.

روی Arch محلی:

```sh
sudo pacman -S archiso qemu-base edk2-ovmf
./scripts/build-aur.sh   # پکیج‌های AUR و سیمرغ در localrepo/
./build.sh               # ISO و sha256 در out/
./test.sh out/*.iso      # تست بوت UEFI
```

انتشار پکیج‌های سیمرغ در ریپو با ورک‌فلوی **publish package repo**
انجام می‌شود (ساخت، امضا، تست مسیر آپدیت و انتشار).

## ساختار ریپو

- `profile/` — پروفایل archiso و تنظیمات نصاب
- `packages/` — پکیج‌های pacman سیمرغ (keyring، core، welcome)
- `welcome/` — سورس اپ Welcome
- `scripts/`، `tests/` — اسکریپت‌های ساخت و تست
- `docs/` — چک‌لیست تست روی سخت‌افزار واقعی

## لایسنس

MIT
