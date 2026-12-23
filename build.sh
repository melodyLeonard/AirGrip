#!/bin/bash
# Builds AirGrip.app without opening Xcode.
set -euo pipefail
cd "$(dirname "$0")"
dest="${AIRGRIP_OUT:-$PWD/AirGrip.app}"

setting() { [[ -f Local.xcconfig ]] && sed -n "s/^$1 *= *//p" Local.xcconfig | tail -1 || true; }
id=$(setting AIRGRIP_ID)
sign=$(setting CODE_SIGN_IDENTITY)

mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
xcrun swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" \
  Gesture.swift Natural.swift Express.swift Smoothing.swift Fist.swift Dial.swift DialHUD.swift \
  Camera.swift Desktop.swift Controller.swift Permission.swift UI.swift \
  -o "$dest/Contents/MacOS/AirGrip"
cp Info.plist "$dest/Contents/"
plutil -replace CFBundleIdentifier -string "${id:-local.airgrip.mac}" "$dest/Contents/Info.plist"
cp Artwork/AppIcon.icns "$dest/Contents/Resources/"
codesign --force --sign "${sign:--}" "$dest"
codesign --verify --strict "$dest"
