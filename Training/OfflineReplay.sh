#!/bin/bash
# Run from the project with a Review-* directory containing the extracted clips.
# This build excludes Camera, Controller, Desktop and UI.
set -euo pipefail
root=$(cd "${1:?Supply a review directory}" && pwd)
cd "$(dirname "$0")/.."
clips=("$root/Motion9/grab29.jsonl" "$root/Motion11/grab30.jsonl" "$root/Motion12/grab31.jsonl")
zoom="$root/Motion20/pinch32.jsonl"
for path in "${clips[@]}" "$zoom"; do test -s "$path" || { echo "Missing $path" >&2; exit 1; }; done
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for suite in PalmLoss PinchReplay ReleaseReplay; do
  swiftc -O Gesture.swift Natural.swift Express.swift "Training/$suite.swift" -o "$tmp/$suite"
done
"$tmp/PalmLoss" --follow "${clips[@]}" | tee "$tmp/palm"
awk '/ held / && ($8 || $12 || $17) {exit 1}' "$tmp/palm"
for mode in noise dropout three four five six seven eight bursts; do
  echo "Pinch $mode, windows then canvas"
  "$tmp/PinchReplay" "$zoom" "--$mode" | awk '/^matches/ {print; if (!/unexpected zoom packets 0 /) exit 1; n++} END {if(n!=2) exit 1}'
done
for width in three long five six; do
  echo "Early loss --$width"
  for n in 29 30 31; do
    clip=${clips[$((n-29))]}
    "$tmp/ReleaseReplay" "$clip" "--$n" --early "--$width" --closed |
      awk '$(NF-6)!=0 || $NF!=0 {print "Closed grip failed", $0; exit 1} END {if(NR!=7) exit 1}'
    "$tmp/ReleaseReplay" "$clip" "--$n" --early "--$width" --trace |
      awk -v n="$n" '/^hit/ {if(n==31 && ($3==2 || $3==3 || $3==7 || $3==8)) up++
        else if(n==31 || (n==30 && $3<2)) down++
        total++; next}
        {rows++; if($NF!=0) exit 1}
        END {if(rows!=7) exit 1; print n, "hits",total+0,"up",up+0,"down",down+0}'
  done
done
