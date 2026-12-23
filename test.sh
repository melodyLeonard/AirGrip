#!/bin/bash
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
swiftc Gesture.swift Natural.swift Express.swift Camera.swift Desktop.swift Controller.swift Tests.swift -o "$dir/tests"
"$dir/tests"
