# Night Ledger

A Mac app that shows why your Mac woke up and what is keeping it awake. Requires an Apple Silicon Mac (M1 or later) with macOS 26 or later.

**Status: early version 0.4.** It changes a setting only after you review the change and enter your Mac password. It uses the network only when you choose Check for Updates.

**[Download the newest version](https://github.com/wards999/night-ledger/releases)**, open the disk image and drag Night Ledger onto Applications.

- A card for each night: battery lost, drain rating, background wakes, causes and settings to check
- Repeat causes across nights
- Reports as plain text or Markdown, shown to you before you copy or save them
- Sleep and wake history with plain-English causes, filters and search
- What is keeping the Mac or its screen awake now, with a Quit button for apps
- Sleep settings for battery and mains, side by side, with switches, a review step and undo back to your own earlier values
- Experimental, off by default: Wi-Fi and Bluetooth off during sleep, external drives disconnected during sleep, and an unofficial off switch for Smart Power Nap
- Scheduled wakes, which you can cancel
- Check for Updates, in the Night Ledger menu and the menu bar item: asks GitHub for the list of releases, and opens the download page if there is a newer one
- Open a saved log (`pmset -g log > sleep.txt`), or try the example data

The app keeps its own copy of this Mac's sleep history, because macOS normally shows only seven days. It stays on your Mac, in `~/Library/Application Support/Night Ledger/history.json`. Nights are only added while the app is running or when you open it, so open it at least weekly. Delete that file to forget the saved history.

It reads Apple's undocumented `pmset` log, so a macOS update may change what it can understand. Lines it can't place are counted, not hidden.

## Build it yourself

`swift test` runs the tests. `bash scripts/build-app.sh` makes `build/Night Ledger.app` and a disk image of it.

Builds aren't notarised by Apple, so macOS asks you to approve a downloaded copy the first time, in System Settings > Privacy & Security.

See [SPEC.md](SPEC.md) for the plan. Not affiliated with Apple or with any other sleep app.
