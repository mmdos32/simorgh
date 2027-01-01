#!/bin/sh
# Enable Simorgh updates on an install older than v0.2.
# Run once; after that, updates are just: simorgh-update
# Interactive commands read from /dev/tty: this script arrives on
# stdin (curl | sh), and a prompt reading stdin would swallow the
# rest of the script.
set -eu

FINGERPRINT="7B3E38756D88A221F89855337A4A0EDF0A06B540"

if grep -q '^\[simorgh\]' /etc/pacman.conf 2>/dev/null; then
  echo "Simorgh updates are already enabled."
  exec sudo pacman -Syu simorgh-core simorgh-welcome \
    --overwrite 'etc/fastfetch/*' --overwrite 'etc/sddm.conf.d/*' \
    --overwrite 'etc/skel/*' --overwrite 'etc/xdg/*' \
    --overwrite 'usr/local/bin/simorgh-*' \
    --overwrite 'usr/bin/simorgh-*' \
    --overwrite 'usr/share/backgrounds/simorgh/*' \
    --overwrite 'usr/share/color-schemes/*' \
    --overwrite 'usr/share/fastfetch/*' \
    --overwrite 'usr/share/icons/hicolor/*/apps/simorgh-*' \
    --overwrite 'usr/share/pixmaps/simorgh-*' \
    --overwrite 'usr/share/plasma/look-and-feel/org.simorgh.dawn/*' \
    --overwrite 'usr/share/plymouth/themes/simorgh/*' \
    --overwrite 'usr/share/sddm/themes/breeze/*' \
    --overwrite 'usr/share/simorgh/*' \
    --overwrite 'usr/share/wallpapers/*' </dev/tty
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/simorgh.pub.asc" <<'KEY'
-----BEGIN PGP PUBLIC KEY BLOCK-----

mDMEazBLnxYJKwYBBAHaRw8BAQdAf0YlZB0WtYPcTKqatt0Ubpc5djs5ksUdDJ7f
oXy9F+20KFNpbW9yZ2ggUGFja2FnZXMgPG0uZmF0aGlhbjA2QGdtYWlsLmNvbT6I
kwQTFgoAOxYhBHs+OHVtiKIh+JhVM3pKDt8KBrVABQJrMEufAhsDBQsJCAcCAiIC
BhUKCQgLAgQWAgMBAh4HAheAAAoJEHpKDt8KBrVAcfwA/05mfaE9OEwwtPKI5Ss2
JDHQn8QFWBEEDuV9/5QSGjgeAQCp4E2B/mcraG+F5J8QEMvEgZzePz3+cYkljxir
Bg2kDA==
=EPxI
-----END PGP PUBLIC KEY BLOCK-----
KEY

actual="$(gpg --batch --with-colons --show-keys "$tmp/simorgh.pub.asc" \
  | awk -F: '$1 == "fpr" { print $10; exit }')"
if [ "$actual" != "$FINGERPRINT" ]; then
  echo "Signing key fingerprint mismatch; refusing to continue." >&2
  exit 1
fi

sudo pacman-key --init </dev/tty
sudo pacman-key --add "$tmp/simorgh.pub.asc" </dev/tty
sudo pacman-key --lsign-key "$FINGERPRINT" </dev/tty

# pages.dev and github.io are filtered in Iran; the custom domains
# (same Cloudflare Pages project) are the ones that connect there.
curl -fsSL --connect-timeout 15 \
  https://updates.simorghlinux.ir/x86_64/simorgh-keyring-0.2.0-1-any.pkg.tar.zst \
  -o "$tmp/simorgh-keyring.pkg.tar.zst" \
  || curl -fsSL --connect-timeout 15 \
  https://simorgh.hesabist-app.ir/x86_64/simorgh-keyring-0.2.0-1-any.pkg.tar.zst \
  -o "$tmp/simorgh-keyring.pkg.tar.zst" \
  || curl -fsSL \
  https://simorgh-8xe.pages.dev/x86_64/simorgh-keyring-0.2.0-1-any.pkg.tar.zst \
  -o "$tmp/simorgh-keyring.pkg.tar.zst"
sudo pacman -U "$tmp/simorgh-keyring.pkg.tar.zst" </dev/tty

printf '\n[simorgh]\nSigLevel = Required\nServer = https://updates.simorghlinux.ir/$arch\nServer = https://simorgh.hesabist-app.ir/$arch\nServer = https://simorgh-8xe.pages.dev/$arch\nServer = https://mmdos32.github.io/simorgh/$arch\n' \
  | sudo tee -a /etc/pacman.conf >/dev/null

# Old installs carry these files unowned (they came from the ISO,
# not a package), so pacman would refuse simorgh-core with
# "exists in filesystem" without the overwrites.
sudo pacman -Syu simorgh-core simorgh-welcome \
    --overwrite 'etc/fastfetch/*' --overwrite 'etc/sddm.conf.d/*' \
    --overwrite 'etc/skel/*' --overwrite 'etc/xdg/*' \
    --overwrite 'usr/local/bin/simorgh-*' \
    --overwrite 'usr/bin/simorgh-*' \
    --overwrite 'usr/share/backgrounds/simorgh/*' \
    --overwrite 'usr/share/color-schemes/*' \
    --overwrite 'usr/share/fastfetch/*' \
    --overwrite 'usr/share/icons/hicolor/*/apps/simorgh-*' \
    --overwrite 'usr/share/pixmaps/simorgh-*' \
    --overwrite 'usr/share/plasma/look-and-feel/org.simorgh.dawn/*' \
    --overwrite 'usr/share/plymouth/themes/simorgh/*' \
    --overwrite 'usr/share/sddm/themes/breeze/*' \
    --overwrite 'usr/share/simorgh/*' \
    --overwrite 'usr/share/wallpapers/*' </dev/tty

echo
echo "Done. From now on, update with: simorgh-update"
