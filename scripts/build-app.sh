#!/usr/bin/env bash
# Builds dist/TrueDrive.app (universal: Apple Silicon + Intel), ad-hoc signed.
# Usage: ./scripts/build-app.sh            ARCHS="arm64" ./scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="TrueDrive"
VERSION="${VERSION:-$(cat VERSION)}"
BUILD="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCHS="${ARCHS:-arm64 x86_64}"
APP="dist/${APP_NAME}.app"

echo "==> Building ${APP_NAME} ${VERSION} (${ARCHS})"
bins=()
for arch in $ARCHS; do
  swift build -c release --arch "$arch" --product "$APP_NAME"
  bins+=(".build/${arch}-apple-macosx/release/${APP_NAME}")
done

[ -f Resources/AppIcon.icns ] || ./scripts/make-icon.sh

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/${APP_NAME}"
sed -e "s/__VERSION__/${VERSION}/" -e "s/__BUILD__/${BUILD}/" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signature: free, no Apple Developer account needed. Users approve the
# first launch with right-click > Open (see README).
codesign --force --sign - --timestamp=none "$APP"
echo "==> $APP"
lipo -info "$APP/Contents/MacOS/${APP_NAME}"
