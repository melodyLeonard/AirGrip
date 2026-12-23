#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target="$HOME/Applications/AirGrip Canvas.app"
test ! -e "$target" || { echo "AirGrip Canvas is already installed."; exit 1; }
codesign --verify --strict AirGrip.app
mkdir -p "$HOME/Applications"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/AirGrip Canvas.app"
ditto AirGrip.app "$app"
plutil -replace CFBundleIdentifier -string local.airgrip.canvas "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "AirGrip Canvas" "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string "AirGrip Canvas" "$app/Contents/Info.plist"
mv "$app/Contents/MacOS/AirGrip" "$app/Contents/MacOS/AirGrip Canvas"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mv "$app" "$target"
