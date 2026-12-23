#!/bin/bash
# Pass four extracted landmark JSONL files in this order.
set -euo pipefail
if [[ $# -lt 4 ]]; then echo "Usage: $0 pinch33 pinch34 zoom out [control clips...]" >&2;exit 2;fi
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
root=$(cd "$(dirname "$0")/.." && pwd)
python3 "$root/Training/ZoomOcclusion.py" single < "$1" > "$dir/masked33"
python3 "$root/Training/ZoomOcclusion.py" single < "$2" > "$dir/masked34"
python3 "$root/Training/ZoomOcclusion.py" extra < "$1" > "$dir/extra"
python3 "$root/Training/ZoomOcclusion.py" spread < "$3" > "$dir/maskedZoom"
python3 "$root/Training/ZoomOcclusion.py" close < "$4" > "$dir/maskedOut"
shift 4
mkdir "$dir/controls"
controls=()
for source in "$@";do
  for lag in 0 1 2; do
    mkdir -p "$dir/controls/$lag"
    file="$dir/controls/$lag/$(basename "$source")"
    python3 "$root/Training/ZoomOcclusion.py" single "$lag" < "$source" > "$file"
    controls+=("$file")
  done
done
swiftc "$root"/{Gesture,Natural,Express}.swift "$root/Training/VerifyZoom.swift" -o "$dir/verify"
"$dir/verify" "$dir/extra" "$dir"/masked* ${controls[@]+"${controls[@]}"}
