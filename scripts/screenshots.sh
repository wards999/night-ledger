#!/bin/bash
# Opens each part of the built app with example data and takes a picture.
# Fails if the app doesn't stay running.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p shots
for section in history awake settings scheduled; do
  open -n "build/Night Ledger.app" --args --example --section "$section"
  sleep 8
  pgrep -x NightLedger
  screencapture -x "shots/$section.png" || echo "no screenshot for $section"
  pkill -x NightLedger
  sleep 1
done
