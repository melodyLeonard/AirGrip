#!/bin/bash
# Pass the extracted landmark JSONL for IMG_0033 and IMG_0034 in that order.
set -euo pipefail
if [[ $# != 2 ]]; then echo "Usage: $0 pinch33.jsonl pinch34.jsonl" >&2; exit 2; fi
base="$(cd "$(dirname "$0")/.." && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
swiftc "$base"/{Gesture,Natural,Express}.swift "$base/Training/PinchReplay.swift" -o "$dir/replay"
check_series() {
  local result
  result=$("$dir/replay" "$1" --steps "$2" | tail -1)
  python3 - "$result" "$3" "$4" <<'PY'
import re, sys
trace, sign, targets = sys.argv[1:]
expected = [float(x) for x in targets.split()]
assert trace.startswith("Canvas "), trace
events = re.findall(r"(\d+\.\d+)([+-]|fist|two)", trace)
assert len(events) == len(expected), trace
for (stamp, direction), t in zip(events, expected):
    assert direction == sign and t - .2 <= float(stamp) <= t + .48, trace
print(f"Passed {len(events)} {sign} steps with no reverse, grab or scroll starts")
PY
}
check_series "$1" --fan + "0.94 2.12 3.39 4.6 6.34 8.29 10.01 11.57"
check_series "$2" --close - "1.6 3.8 5.25 6.7 8.1 9.6 11.1 12.5 13.9 15.3 16.95 18.85 20.5 21.8"
