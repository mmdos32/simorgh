#!/usr/bin/env bash
# Download Simorgh v0.1.0-experimental ISO (two parts, because GitHub
# release files are capped at 2 GiB), join them and verify the SHA256.
# This script only downloads and checks the ISO in the current folder.
# It does not install anything and does not write to any disk.
set -euo pipefail
TAG="v0.1.0-experimental"
ISO="simorgh-2026.12.24-x86_64.iso"
BASE="https://github.com/mmdos32/simorgh/releases/download/$TAG"
for f in "$ISO.part-00" "$ISO.part-01" "$ISO.sha256"; do
  echo "در حال دانلود $f ..."
  curl -fL --progress-bar -o "$f" "$BASE/$f"
done
echo "در حال چسباندن دو بخش ..."
cat "$ISO.part-00" "$ISO.part-01" > "$ISO"
echo "در حال بررسی هش SHA256 ..."
if sha256sum -c "$ISO.sha256"; then
  echo "✅ موفق: $ISO آماده است و هش آن درست است."
  echo "حالا می‌توانی آن را روی فلش بنویسی یا در ماشین مجازی بوت کنی."
else
  echo "❌ ناموفق: هش ISO درست نیست. فایل‌ها را حذف کن و دوباره دانلود کن." >&2
  exit 1
fi
