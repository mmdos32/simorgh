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
  echo "Downloading $f ..."
  curl -fL --progress-bar -o "$f" "$BASE/$f"
done
echo "Joining the two parts ..."
cat "$ISO.part-00" "$ISO.part-01" > "$ISO"
echo "Checking the SHA256 ..."
if sha256sum -c "$ISO.sha256"; then
  echo "Done: $ISO is ready and its hash checks out."
  echo "Write it to a USB stick, or boot it in a virtual machine."
else
  echo "Hash mismatch. Delete the files and download again." >&2
  exit 1
fi
