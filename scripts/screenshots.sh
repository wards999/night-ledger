#!/bin/bash
# Opens each part of the built app with example data and takes a picture.
# Fails if the app doesn't stay running.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p shots
values() { pmset -g custom | grep -v SleepServices | tr -s ' ' | sort; pmset -g | grep -i sleepdisabled || true; }
original="$(values)" # To compare with once the app has been removed.
shoot() {
  local name="$1"; shift
  open -n "build/Wake Trace.app" "$@"
  sleep "${WAIT:-8}"
  pgrep -x WakeTrace
  screencapture -x "shots/$name.png" || echo "no screenshot for $name"
  pkill -x WakeTrace
  sleep 1
}
open build/WakeTrace-*.dmg
sleep 6
screencapture -x shots/disk-image.png || echo "no screenshot for disk-image"
hdiutil detach "/Volumes/Wake Trace" -force

# The app was called Night Ledger up to 0.4: its saved files must move to the new name.
support="$HOME/Library/Application Support"
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  mkdir -p "$support/Night Ledger"
  echo '{}' > "$support/Night Ledger/kept.json"
fi
shoot plain-launch
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  [ -f "$support/Wake Trace/kept.json" ]
  [ ! -e "$support/Night Ledger" ]
  echo "FILES MOVED: $(ls "$support/Wake Trace" | tr '\n' ' ')"
fi

# In the menu bar: no window or Dock icon at login or once the window is closed.
kind() { lsappinfo info -only ApplicationType "$(lsappinfo find LSDisplayName="Wake Trace" | head -1)"; }
expect() { # what, wanted kind
  local now; now="$(kind)"
  echo "MENU BAR: $1: $now"
  [[ "$now" == *"\"$2\""* ]]
}
front() { # The app must be in front, with its own menus.
  local now; now="$(lsappinfo info -only name "$(lsappinfo front)")"
  echo "MENU BAR: $1: in front: $now"
  [[ "$now" == *'"Wake Trace"'* ]]
}
open -n "build/Wake Trace.app" --args -example YES -atLogin YES
sleep 8; screencapture -x shots/menu-bar-login.png || true
expect "started at login" UIElement
pkill -x WakeTrace; sleep 1
open -n --stderr "$PWD/shots/panel.log" "build/Wake Trace.app" --args -example YES -atLogin YES -testPanel YES
sleep 8; screencapture -x shots/menu-bar-panel.png || true
sed 's/^/MENU BAR: /' shots/panel.log
expect "panel open" UIElement
first="$(pgrep -x WakeTrace)"
open "build/Wake Trace.app"
sleep 5; screencapture -x shots/menu-bar-reopened.png || true
expect "opened again" Foreground
front "opened again"
[ "$(pgrep -x WakeTrace)" = "$first" ]
pkill -x WakeTrace; sleep 1
open -n "build/Wake Trace.app" --args -example YES -atLogin YES -testPanel YES -testExpand YES
sleep 12; screencapture -x shots/menu-bar-expanded.png || true
expect "expanded from the panel" Foreground
front "expanded from the panel"
pkill -x WakeTrace; sleep 1
open -n "build/Wake Trace.app" --args -example YES -testClose YES
sleep 3; expect "opened by the user" Foreground
front "opened by the user"
sleep 7; screencapture -x shots/menu-bar-closed.png || true
expect "window closed" UIElement
pgrep -x WakeTrace
open "build/Wake Trace.app"
sleep 5; screencapture -x shots/menu-bar-window-again.png || true
expect "window opened a second time" Foreground
front "window opened a second time"
pkill -x WakeTrace; sleep 1

# Ask GitHub for real. There must always be an answer, even if it is an error.
echo "UPDATE CHECK: opened $(date -u +%T)"
open -n --stderr "$PWD/shots/update-check.log" "build/Wake Trace.app" --args -example YES -checkUpdates YES
answer="Message on screen: true"
sleep 8
if ! grep -Eqs "$answer" shots/update-check.log; then
  # Show what the app is waiting for.
  sample WakeTrace 2 -file shots/update-check-sample.txt > /dev/null || true
  sed -n '/Call graph/,/^$/p' shots/update-check-sample.txt | head -70 | cut -c1-170 | sed 's/^/WAITING: /'
fi
for _ in $(seq 60); do grep -Eqs "$answer" shots/update-check.log && break; sleep 1; done
sleep 2; screencapture -x shots/update-check.png || true
sed 's/^/UPDATE CHECK: /' shots/update-check.log
if ! grep -Eq "$answer" shots/update-check.log; then
  sample WakeTrace 3 -file shots/update-check-sample.txt || true
  exit 1
fi
pkill -x WakeTrace; sleep 1
shoot advanced --args -example YES -section settings -advanced YES
shoot review --args -section settings -testReview YES

# Throwaway build machines only: make a real change from inside the app.
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  open -n "build/Wake Trace.app" --args -section settings -testReview YES -testApply YES
  sleep 20
  screencapture -x shots/password.png || true
  echo "PROMPT process: $(pgrep -l SecurityAgent || echo none)"
  pkill -x WakeTrace; pkill -x SecurityAgent || true
  sleep 2

  # Nobody can type a password here, so let this machine approve administrator requests.
  sudo security authorizationdb read system.privilege.admin > build/admin-right.plist
  sudo security authorizationdb write system.privilege.admin allow
  WAIT=20 shoot applied --args -section settings -testReview YES -testApply YES
  echo "APPLIED: $(pmset -g custom | grep -E '^ (sleep|displaysleep) ' | tr -s ' ' | tr '\n' ';')"
  sudo security authorizationdb write system.privilege.admin < build/admin-right.plist
  # The app must have noticed both changes for its diary.
  python3 -c 'import json,sys; n=[x["change"]["id"]["key"] for x in json.load(open(sys.argv[1]))["notes"]]; print("DIARY:", n); assert sorted(n)==["displaysleep","sleep"]' "$support/Wake Trace/settings-diary.json"
  shoot changes --args -section settings -testChanges YES
  # Go back to the backup, which must match how this Mac began, then make the changes again.
  sudo security authorizationdb write system.privilege.admin allow
  WAIT=20 shoot went-back --args -section settings -testGoBack YES -testApply YES
  [ "$(values)" = "$original" ] || { echo "BACKUP: failed: $(diff <(echo "$original") <(values))"; exit 1; }
  defaults read io.github.wards999.night-ledger originalSettings > /dev/null
  echo "BACKUP: every setting went back, and both copies exist: $(ls "$support/Wake Trace" | tr '\n' ' ')"
  WAIT=20 shoot applied-again --args -section settings -testReview YES -testApply YES
  sudo security authorizationdb write system.privilege.admin < build/admin-right.plist
  shoot undo-offered --args -section settings

  sudo pmset schedule wake "03/01/30 03:00:00" "Example alarm"
  tomorrow="$(date -v+1d +%m/%d/%y)"
  sudo pmset schedule wake "$tomorrow 11:54:32" "com.apple.alarm.user-invisible-com.apple.acmd.alarm"
  sudo pmset schedule wake "$tomorrow 19:44:05" "com.apple.alarm.user-invisible-com.apple.calaccessd.travelEngine.periodicRefreshTimer"
  sudo pmset repeat wakeorpoweron MTWRF 07:00:00
fi
# A whole update, from a release list on this machine. update/ is made before the app is built.
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  installed="/Applications/Wake Trace.app"
  version() { plutil -extract CFBundleShortVersionString raw "$installed/Contents/Info.plist"; }
  offer() { # fingerprint
    printf '[{"tag_name":"v99.0.0","draft":false,"prerelease":false,"assets":[{"name":"WakeTrace-99.0.0.dmg","browser_download_url":"file://%s/update/WakeTrace-99.0.0.dmg","digest":"sha256:%s"}]}]' "$PWD" "$1" > update/feed.json
  }
  ditto "build/Wake Trace.app" "$installed"
  before="$(version)"
  login() { # Prints macOS's answer: 1 is on.
    open -n --stderr "$PWD/update/login.log" "$installed" --args -example YES -testLogin YES -section settings -advanced YES
    sleep 8; screencapture -x "shots/login-$1.png" || true
    sed "s/^/LOGIN ITEM $1: /" update/login.log
    pkill -x WakeTrace; sleep 1
  }
  login before-update

  offer "$(shasum -a 256 update/WakeTrace-99.0.0.dmg | cut -d' ' -f1)"
  open -n "$installed" --args -example YES -section settings -checkUpdates YES -updateFeed "file://$PWD/update/feed.json"
  sleep 12; screencapture -x shots/update-offered.png || true
  pkill -x WakeTrace; sleep 1

  # A file that doesn't match its fingerprint must change nothing.
  offer "$(printf '0%.0s' {1..64})"
  open -n --stderr "$PWD/update/refused.log" "$installed" --args -example YES -checkUpdates YES -testInstall YES -updateFeed "file://$PWD/update/feed.json"
  for _ in $(seq 60); do grep -qs "$answer" update/refused.log && break; sleep 1; done
  sleep 2; screencapture -x shots/update-refused.png || true
  sed 's/^/REFUSAL: /' update/refused.log
  grep -q "didn't match the fingerprint" update/refused.log
  grep -q "$answer" update/refused.log
  pkill -x WakeTrace; sleep 1
  [ "$(version)" = "$before" ]
  echo "BAD UPDATE REFUSED: still $(version)"

  offer "$(shasum -a 256 update/WakeTrace-99.0.0.dmg | cut -d' ' -f1)"
  open -n "$installed" --args -example YES -testInstall YES -checkUpdates YES -updateFeed "file://$PWD/update/feed.json"
  until first="$(pgrep -x WakeTrace)"; do sleep 0.1; done
  for _ in $(seq 30); do
    now="$(pgrep -x WakeTrace || true)"
    [ "$(version 2>/dev/null)" = 99.0.0 ] && [ -n "$now" ] && [ "$now" != "$first" ] && break
    sleep 1
  done
  sleep 10; screencapture -x shots/updated.png || true
  if [ -z "$now" ] || [ "$(version)" != 99.0.0 ]; then
    echo "UPDATE FAILED: version $(version), running: ${now:-nothing}, was $first"
    ls -la /Applications ~/Library/Logs/DiagnosticReports | sed 's/^/UPDATE FAILED: /' || true
    log show --last 2m --style compact --predicate 'eventMessage CONTAINS "Wake Trace" OR eventMessage CONTAINS "night-ledger"' | tail -40 | cut -c1-300 | sed 's/^/UPDATE FAILED: /' || true
  fi
  [ "$(version)" = 99.0.0 ]
  [ -n "$now" ]
  [ "$now" != "$first" ]
  codesign --verify --deep --strict "$installed"
  [ -z "$(ls -A /Applications | grep '^\.WakeTrace' || true)" ]
  echo "UPDATED: $before to $(version), reopened by itself, nothing left behind"
  pkill -x WakeTrace; sleep 1
  login after-update
fi

shoot power-nap-review --args -section settings -testReview YES -testNap 1
shoot while-asleep --args -section settings -testNap 0 -middle YES
shoot power-nap-off --args -section settings -testNap 0
shoot night-card --args -example YES -card night
shoot awake-card --args -example YES -card awake
shoot instant-card --args -example YES -card instant
# A week like a healthy Mac's: long sleeps that lose almost nothing, short uses between, and a restart.
python3 - > build/quiet.log <<'LOG'
from datetime import datetime, timedelta
now, level = datetime(2026, 3, 1, 12), 100.0 # Ends early on the last day, which must still have its name.
def line(domain, text): print(f"{now:%Y-%m-%d %H:%M:%S} +0000 {domain:<20}\t{text} Using BATT (Charge:{round(level)}%)")
for day in range(7):
    line("Sleep", "Entering Sleep state due to 'Clamshell Sleep'")
    for wake in range(14):
        now += timedelta(minutes=88); level -= 0.13 + 0.04 * (day % 3)
        line("DarkWake", "DarkWake from Deep Idle [CDN] : due to AOP.OutboxNotEmpty AOP.MBIEndpoint.40 spu_queue_overflow_ep40/")
        now += timedelta(seconds=6)
        line("Sleep", "Entering Sleep state due to 'Maintenance Sleep'")
    if day == 4: # Restarted without a recorded wake.
        now += timedelta(hours=1); print(f"{now:%Y-%m-%d %H:%M:%S} +0000 Start               \tpowerd process is started")
    else:
        line("Wake", "Wake from Deep Idle [CDNVA] : due to lidopen")
    now += timedelta(hours=2 + day % 2); level -= 6 + 4 * (day % 2)
LOG
shoot battery-quiet --args -log "$PWD/build/quiet.log" -section battery
shoot battery-quiet-dark --args -log "$PWD/build/quiet.log" -section battery -dark YES -pointAt 0.5
shoot battery-day --args -log "$PWD/build/quiet.log" -section battery -pointAt 0.68
shoot battery-month --args -example YES -section battery -batteryDays 30
shoot battery-dark --args -example YES -section battery -dark YES -pointAt 0.97
shoot nights-dark --args -example YES -section sleep -dark YES -pointAt 0.22
shoot history-weeks --args -example YES -section history -historyView Weeks
shoot history-one-week --args -example YES -section history -showPeriod YES
shoot history-months --args -example YES -section history -historyView Months
for section in nights battery repeat history awake settings scheduled; do
  shoot "$section" --args -example YES -section "$section"
done

# Removing the app must leave this Mac as it was. The changes made above are still in place.
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  override=/Library/Preferences/FeatureFlags/Domain/powerd.plist
  sudo mkdir -p "$(dirname "$override")"
  sudo defaults write "$override" CoreSmartPowerNap -dict Enabled -bool NO
  sudo chmod 644 "$override"
  defaults write io.github.wards999.night-ledger turnedSmartNapOff -bool YES
  defaults write io.github.wards999.night-ledger bluetoothOffInSleep -bool YES
  [ "$(values)" != "$original" ]
  echo "REMOVE: before: $(diff <(echo "$original") <(values) | grep '^[<>]' | tr '\n' ';')"
  sudo security authorizationdb write system.privilege.admin allow
  open -n --stderr "$PWD/update/remove.log" "$installed" --args -section settings -advanced YES -testRemove YES
  sleep 7; screencapture -x shots/remove.png || true
  for _ in $(seq 40); do pgrep -x WakeTrace > /dev/null || break; sleep 1; done
  screencapture -x shots/removed.png || true
  sudo security authorizationdb write system.privilege.admin < build/admin-right.plist
  sed 's/^/REMOVE: /' update/remove.log
  if pgrep -x WakeTrace; then echo "REMOVE: still running"; exit 1; fi
  [ ! -e "$installed" ]
  echo "REMOVE: after: $(diff <(echo "$original") <(values) && echo "settings are as they were")"
  [ "$(values)" = "$original" ]
  if defaults read "$override" CoreSmartPowerNap 2> /dev/null; then echo "REMOVE: Smart Power Nap still off"; exit 1; fi
  fail() { echo "REMOVE: failed: $1"; exit 1; }
  for source in OnBattery OnMains; do
    [ "$(defaults read io.github.wards999.night-ledger "bluetoothOffInSleep$source")" = 0 ] || fail "Bluetooth option still on"
  done
  grep -q "Login item: false" update/remove.log || fail "still opens at login"
  [ -f "$support/Wake Trace/history.json" ] || fail "history was lost"
  echo "REMOVED: app gone, every setting back, history kept"
fi
