# Night Ledger

A Mac app that shows why your Mac woke up and what is keeping it awake. Requires an Apple Silicon Mac (M1 or later) with macOS 26 or later.

**Status: early version 0.1.** It only reads information. It never asks for a password, changes a setting or uses the network.

- Sleep and wake history with plain-English causes, filters and search
- What is keeping the Mac or its screen awake now
- Sleep settings for battery and mains, side by side
- Scheduled wakes
- Open a saved log (`pmset -g log > sleep.txt`), or try the example data

It reads Apple's undocumented `pmset` log, so a macOS update may change what it can understand. Lines it can't place are counted, not hidden.

## Build it yourself

`swift test` runs the tests. `bash scripts/build-app.sh` makes `build/Night Ledger.app`.

Builds aren't notarised by Apple, so macOS asks you to approve a downloaded copy the first time, in System Settings > Privacy & Security.

See [SPEC.md](SPEC.md) for the plan. Not affiliated with Apple or with any other sleep app.
