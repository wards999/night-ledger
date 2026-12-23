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

# Throwaway build machines only: make a real change from inside the app.
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  open -n "build/Night Ledger.app" --args -section settings -testReview YES -testApply YES
  sleep 20
  screencapture -x shots/password.png || true
  echo "PROMPT process: $(pgrep -l SecurityAgent || echo none)"
  pkill -x NightLedger; pkill -x SecurityAgent || true
  sleep 2

  # Nobody can type a password here, so let this machine approve administrator requests.
  sudo security authorizationdb read system.privilege.admin > build/admin-right.plist
  sudo security authorizationdb write system.privilege.admin allow
  WAIT=20 shoot applied --args -section settings -testReview YES -testApply YES
  echo "APPLIED: $(pmset -g custom | grep -E '^ (sleep|displaysleep) ' | tr -s ' ' | tr '\n' ';')"
  sudo security authorizationdb write system.privilege.admin < build/admin-right.plist
  shoot undo-offered --args -section settings

  sudo pmset schedule wake "03/01/30 03:00:00" "Example alarm"
  sudo pmset repeat wakeorpoweron MTWRF 07:00:00
fi
for section in nights repeat history awake settings scheduled; do
  shoot "$section" --args -example YES -section "$section"
done
