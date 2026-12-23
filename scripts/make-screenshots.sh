#!/bin/bash
# Redraws the README pictures in docs/images from the invented disk in DemoDisk.swift. Nothing of this Mac is read or shown.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Disk Lens.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$work/screens" docs/images
cp .build/debug/DiskLens "$app/MacOS/DiskLens"
cp Support/Info.plist "$app/Info.plist"
cp -R Support/Fonts "$app/Resources/Fonts"
CFFIXED_USER_HOME=/Users/ana "$app/MacOS/DiskLens" --render "$work/screens" --demo
for screen in overview cleanup worktrees explorer; do
    cp "$work/screens/$screen-light.png" "$work/screens/$screen-dark.png" docs/images/
done
