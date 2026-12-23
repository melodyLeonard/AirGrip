#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$PWD/AirGrip.app"
mkdir -p "$dest/Contents/MacOS"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" Gesture.swift Natural.swift Express.swift Camera.swift Desktop.swift Controller.swift UI.swift -o "$dest/Contents/MacOS/AirGrip"
cp Info.plist "$dest/Contents/"
codesign --force --sign - "$dest"
codesign --verify --strict "$dest"
