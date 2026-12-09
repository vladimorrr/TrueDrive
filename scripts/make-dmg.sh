#!/usr/bin/env bash
# Packages dist/TrueDrive.app into a branded drag-to-Applications installer:
# dist/TrueDrive-<version>.dmg (+ .sha256). Only creates a new image file;
# it never touches any connected drive.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_NAME="TrueDrive"
VERSION="${VERSION:-$(cat VERSION)}"
[ -d "dist/${APP_NAME}.app" ] || ./scripts/build-app.sh

# dmgbuild lays out the Finder window without needing Finder automation.
VENV=.build/dmgenv
if [ ! -x "$VENV/bin/dmgbuild" ]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --disable-pip-version-check "dmgbuild>=1.6"
fi

BG=.build/dmg
swift scripts/make-dmg-background.swift "$BG" >/dev/null
tiffutil -cathidpicheck "$BG/background.png" "$BG/background@2x.png" -out "$BG/background.tiff" 2>/dev/null

out="dist/${APP_NAME}-${VERSION}.dmg"
rm -f "$out"
"$VENV/bin/dmgbuild" -s scripts/dmg-settings.py -D app="dist/${APP_NAME}.app" -D bg="$BG" "${APP_NAME}" "$out" >/dev/null
(cd dist && shasum -a 256 "$(basename "$out")" > "$(basename "$out").sha256")
echo "==> $out"
cat "$out.sha256"
