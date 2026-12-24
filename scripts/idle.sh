#!/bin/bash
# Measures what the app uses while it sits in the menu bar. Build machines only, because it
# replaces this Mac's saved history. Needs a build made with SCREENSHOTS=1.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "Build machines only."; exit 1; }
saved="$HOME/Library/Application Support/Wake Trace/history.json"
log="$PWD/build/big.log"

# A busy week: about 100,000 lines, with a sleep and wake for each of 400 stretches.
awk 'BEGIN {
  for (i = 0; i < 400; i++) {
    d = 1 + int(i / 60); h = int(i % 60 * 24 / 60); m = i % 60 * 24 % 60
    t = sprintf("2026-02-%02d %02d:%02d:", d, h, m)
    printf "%s00 +0000 Sleep               \tEntering Sleep state due to \047Idle Sleep\047:TCPKeepAlive=active Using Batt (Charge:90%%) 600 secs\n", t
    printf "2026-02-%02d %02d:%02d:20 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity Using BATT (Charge:90%%) 600 secs\n", d, h, m + 10
    for (j = 0; j < 250; j++) printf "%s%02d +0000 Assertions          \tPID %d(ExampleProcess) Released PreventUserIdleSystemSleep \"com.example.some.background.activity\" 00:01:07  id:0x0x1000%05d [System: PrevIdle DeclUser kDisp]\n", t, 21 + j % 39, 300 + j, i * 250 + j
  }
}' > "$log"
echo "IDLE: log of $(wc -l < "$log" | tr -d ' ') lines, $(du -h "$log" | cut -f1 | tr -d ' ')"

seconds() { ps -o time= -p "$1" | awk -F: '{ print ($1 * 60) + $2 }'; } # Processor time used so far.
measure() { # what
  local pid before after
  pid="$(pgrep -o -x WakeTrace)" # The oldest, because the log is read by a second copy.
  sleep 20 # Let it settle.
  before="$(seconds "$pid")"; sleep 60; after="$(seconds "$pid")"
  echo "IDLE: $1: processor $(echo "$after - $before" | bc) s in 60 s ($after s since it opened), $(footprint -p "$pid" 2>/dev/null | grep -m1 -oE 'Footprint: [0-9.]+ [KMG]B' || echo 'memory not read')"
  echo "IDLE: $1: $(top -l 2 -s 10 -pid "$pid" -stats cpu,idlew,power,mem | tail -1 | awk '{ print "top: cpu " $1 "%, idle wakeups " $2 ", power " $3 ", memory " $4 }')"
}
run() { # what, options
  local name="$1"; shift
  rm -f "$saved"
  open -n "build/Wake Trace.app" --args "$@"
  sleep 5
  measure "$name"
  footprint -p "$(pgrep -o -x WakeTrace)" 2>/dev/null | sed -n '1,22p' | sed "s/^/DETAIL: $name: /" || true
  pkill -x WakeTrace; sleep 1
}
run "menu bar, short log" -atLogin YES
run "menu bar, big log" -atLogin YES -testLog "$log"
run "window open, big log" -testLog "$log"
run "window opened and closed, short log" -testClose YES -toldAboutMenuBar YES
run "window opened and closed, big log" -testLog "$log" -testClose YES -toldAboutMenuBar YES
rm -f "$saved" "$log"
