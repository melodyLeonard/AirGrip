#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$HOME/Applications/AirGrip Motion 46.app"
if [[ -e "$dest" ]]; then echo "AirGrip Motion 46 is already installed."; exit 1; fi
mkdir -p "$HOME/Applications"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/AirGrip Motion 46.app"
mkdir -p "$app/Contents/MacOS"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" Gesture.swift Natural.swift Express.swift Camera.swift Desktop.swift Controller.swift UI.swift -o "$app/Contents/MacOS/AirGrip Motion 46"
cp Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string local.airgrip.motion46 "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "AirGrip Motion 46" "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string "AirGrip Motion 46" "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp Artwork/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
mv "$app" "$dest"
