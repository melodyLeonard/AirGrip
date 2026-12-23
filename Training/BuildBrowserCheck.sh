#!/bin/bash
# Build only. Run the resulting tester with the local BrowserTarget server.
set -eu
cd "$(dirname "$0")/.."
dir=${1:?Use an empty absolute output directory}
baseline=${2:?Supply the original Motion 37 Express.swift}
[[ $dir = /* && -f $baseline ]] || exit 1
mkdir -p "$dir"
app="$dir/AirGrip Browser Check.app"
if [[ -e "$app" ]]; then echo 'Choose a new directory to preserve the previous tester.'; exit 1; fi
mkdir -p "$app/Contents/MacOS"
sed -e '/^typealias Joints/d' -e 's/MotionProfile/MotionProfile37/g;s/Express/Express37/g;s/SwipeRouter/SwipeRouter37/g' "$baseline" > "$dir/Old.swift"
cp Info.plist "$app/Contents/"
plutil -remove NSCameraUsageDescription "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.airgrip.browsercheck "$app/Contents/Info.plist"
plutil -replace CFBundleName -string 'AirGrip Browser Check' "$app/Contents/Info.plist"
plutil -replace CFBundleExecutable -string Check "$app/Contents/Info.plist"
swiftc -swift-version 5 Gesture.swift Natural.swift Express.swift Desktop.swift "$dir/Old.swift" Training/BrowserCheck.swift -o "$app/Contents/MacOS/Check"
codesign -s - --force "$app"
codesign --verify --strict "$app"
