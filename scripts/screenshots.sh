#!/bin/bash
# Opens each part of the built app with example data and takes a picture.
# Fails if the app doesn't stay running.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p shots
shoot() {
  local name="$1"; shift
  open -n "build/Night Ledger.app" "$@"
  sleep "${WAIT:-8}"
  pgrep -x NightLedger
  screencapture -x "shots/$name.png" || echo "no screenshot for $name"
  pkill -x NightLedger
  sleep 1
}
open build/NightLedger-*.dmg
sleep 6
screencapture -x shots/disk-image.png || echo "no screenshot for disk-image"
hdiutil detach "/Volumes/Night Ledger" -force

shoot plain-launch
# Longer than the app's own 15-second limit, so there is always an answer to see.
WAIT=25 shoot update-check --args -example YES -checkUpdates YES
shoot advanced --args -example YES -section settings -advanced YES
shoot review --args -section settings -testReview YES
shoot password --args -section settings -testReview YES -testApply YES
for section in nights repeat history awake settings scheduled; do
  shoot "$section" --args -example YES -section "$section"
done
