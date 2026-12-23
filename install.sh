#!/bin/bash
# Builds AirGrip and puts it in ~/Applications.
#   ./install.sh             install or update
#   ./install.sh uninstall   remove it
set -euo pipefail
cd "$(dirname "$0")"
app="$HOME/Applications/AirGrip.app"

quit() {
  pkill -x AirGrip 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x AirGrip >/dev/null || return 0; sleep 0.3; done
}

if [[ "${1:-}" == "uninstall" ]]; then
  quit
  rm -rf "$app"
  echo "AirGrip is removed."
  exit 0
fi

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Xcode from the App Store, open it once, then run this again."
  exit 1
fi

echo "Building AirGrip. This takes a minute or two…"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
AIRGRIP_OUT="$work/AirGrip.app" ./build.sh

quit
mkdir -p "$HOME/Applications"
rm -rf "$app"
mv "$work/AirGrip.app" "$app"
open "$app"
echo "Done. AirGrip is in ~/Applications."
