#!/bin/bash
# Builds dist/Disk Lens.app, signed for this Mac only.
# Set SIGN_IDENTITY to a development certificate to keep Full Disk Access between builds; distribution certificates are never picked on their own.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="dist/Disk Lens.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/DiskLens "$app/Contents/MacOS/DiskLens"
cp Support/Info.plist "$app/Contents/Info.plist"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R Support/Fonts "$app/Contents/Resources/Fonts"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
