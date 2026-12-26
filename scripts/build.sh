#!/bin/bash
# Build TokenPlanBar.app using only the Swift command line tools (no Xcode needed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP="$ROOT/dist/TokenPlanBar.app"
ARCH="$(uname -m)"

mkdir -p "$BUILD_DIR"
echo "==> Compiling TokenPlanBar ($ARCH)"
swiftc -O -module-name TokenPlanBar \
    -target "${ARCH}-apple-macosx14.0" \
    -sdk "$(xcrun --show-sdk-path)" \
    "$ROOT"/Sources/TokenPlanBar/*.swift \
    -o "$BUILD_DIR/TokenPlanBar" \
    -framework SwiftUI -framework AppKit -framework UserNotifications

echo "==> Assembling app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD_DIR/TokenPlanBar" "$APP/Contents/MacOS/TokenPlanBar"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

/usr/bin/codesign --force --sign - --timestamp=none "$APP" >/dev/null
echo "==> Built $APP"
