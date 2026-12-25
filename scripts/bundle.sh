#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Builds Headroom.app (a universal binary for Apple silicon and Intel) and a
# zip of it in dist/. Signs it ad hoc unless CODESIGN_IDENTITY names a
# Developer ID certificate in the keychain.
#
#   scripts/bundle.sh            # version from VERSION
#   VERSION=0.2.0 scripts/bundle.sh

set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(cat VERSION)}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
IDENTITY="${CODESIGN_IDENTITY:--}"
APP="dist/Headroom.app"

scripts/check-toolchain.sh

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Headroom"

rm -rf "$APP" dist/Headroom-macOS.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Headroom"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/activity.sh "$APP/Contents/Resources/activity.sh"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"

if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" dist/Headroom-macOS.zip
echo "Built $APP ($VERSION, build $BUILD) and dist/Headroom-macOS.zip"
