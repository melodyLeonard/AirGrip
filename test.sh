#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
hands=(Gesture.swift Natural.swift Express.swift Smoothing.swift Fist.swift Dial.swift DialHUD.swift)
xcrun swiftc "${hands[@]}" Camera.swift Desktop.swift Controller.swift Permission.swift Tests.swift -o "$dir/tests"
"$dir/tests"
xcrun swiftc -O "${hands[@]}" Training/DialCheck.swift -o "$dir/dial"
"$dir/dial"
