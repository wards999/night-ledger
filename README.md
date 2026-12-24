# Wake Trace

A Mac app that shows why your Mac woke up and what is keeping it awake. Requires an Apple Silicon Mac (M1 or later) with macOS 26 or later.

It was called Night Ledger up to version 0.4. Saved history and settings carry over.

**Status: early version 0.6.** It changes a setting only after you review the change and enter your Mac password. It uses the network only when you choose Check for Updates.

**[Download the newest version](https://github.com/wards999/wake-trace/releases)**, open the disk image and drag Wake Trace onto Applications.

- A card for each night: battery lost, drain rating, background wakes, causes and settings to check
- A "Didn't sleep" card when the screen was off for an hour or more but the Mac stayed awake, naming the apps responsible
- A "Woke straight away" card when sleep ended by itself within a minute, with what ended it
- Repeat causes across nights
- Reports as plain text or Markdown, shown to you before you copy or save them
- Sleep and wake history with plain-English causes, filters and search
- What is keeping the Mac or its screen awake now, with a Quit button for apps
- Sleep settings for battery and mains, side by side, with switches, a review step and undo back to your own earlier values
- Experimental, off by default: Wi-Fi and Bluetooth off during sleep, external drives disconnected during sleep, and an unofficial off switch for Smart Power Nap
- Scheduled wakes, which you can cancel
- Runs from the menu bar. Click the moon for a summary of the last sleep, and open the full window from there. The Dock icon shows only while the window is open, and closing the window leaves the app running. Open at login, in Settings, starts it quietly with the Mac
- Check for Updates, in Settings, the Wake Trace menu and the menu bar item: asks GitHub for the list of releases. If there is a newer one, Update Now downloads it, checks it against the SHA-256 fingerprint GitHub publishes, replaces the app and reopens it. Nothing is checked or installed unless you ask
- Open a saved log (`pmset -g log > sleep.txt`), or try the example data

The app keeps its own copy of this Mac's sleep history, because macOS normally shows only seven days. It stays on your Mac, in `~/Library/Application Support/Wake Trace/history.json`. Nights are only added while the app is running or when you open it, so open it at least weekly. Delete that file to forget the saved history.

It reads Apple's undocumented `pmset` log, so a macOS update may change what it can understand. Lines it can't place are counted, not hidden.

## Build it yourself

`swift test` runs the tests. `bash scripts/build-app.sh` makes `build/Wake Trace.app` and a disk image of it.

Builds aren't notarised by Apple, so macOS asks you to approve a downloaded copy the first time, in System Settings > Privacy & Security.

See [SPEC.md](SPEC.md) for the plan. Not affiliated with Apple or with any other sleep app.
