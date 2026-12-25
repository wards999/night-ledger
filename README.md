# Wake Trace

A sleep health check for your Mac. It shows how each sleep went, day or night, why your Mac woke up and what kept it awake.

macOS manages sleep well by itself, so this is for finding out what is wrong when it doesn't. If your Mac is sleeping normally, you don't need to change anything. Requires an Apple Silicon Mac (M1 or later) with macOS 26 or later.

It was called Night Ledger up to version 0.4. Saved history and settings carry over.

**Status: early version 0.6.** It changes a setting only after you review the change and enter your Mac password. It uses the network only when you choose Check for Updates.

**[Download the newest version](https://github.com/wards999/wake-trace/releases)**, then follow [Install](#install). To take it off again, see [Uninstall](#uninstall).

- One plain verdict on the last seven days recorded, such as "Sleeping normally", with the sleep that explains any problem
- A card for each sleep: battery lost, drain rating, background wakes, causes and settings to check
- A Battery page: the level over the last 7 or 30 days, with details of the day you point at, how fast each sleep used it, and averages asleep and awake. Each sleep has its own chart, with a tick for every background wake
- A "Didn't sleep" card when the screen was off for an hour or more but the Mac stayed awake, naming the apps responsible
- A "Woke straight away" card when sleep ended by itself within a minute, with what ended it
- Each sleep compared with your usual, and the sleep settings that changed before it, whoever changed them, so you can see whether a change helped
- A backup of your sleep settings, made the first time you open the app and never overwritten, with a button to go back to it, and a dated list of every change and whether Wake Trace or something else made it
- Warnings when the Mac got too hot, woke constantly or stayed awake a long time during sleep
- Repeat causes over time
- Reports as plain text or Markdown, shown to you before you copy or save them
- Sleep and wake history with plain-English causes, filters and search, or added up by week or month
- What is keeping the Mac or its screen awake now, with a Quit button for apps. It also shows sleep settings that stop the Mac sleeping, and names Internet Sharing
- Sleep settings for battery and mains, side by side, with switches, a review step and undo back to your own earlier values
- Experimental, off by default: Wi-Fi and Bluetooth off during sleep (separately for battery and mains), external drives disconnected during sleep, and an unofficial off switch for Smart Power Nap
- Scheduled wakes in plain English, which you can cancel
- Runs from the menu bar. Click the moon for a summary of the last sleep, and open the full window from there. The Dock icon shows only while the window is open, and closing the window leaves the app running. Open at login, in Settings, starts it quietly with the Mac
- Check for Updates, in Settings, the Wake Trace menu and the menu bar item: asks GitHub for the list of releases. If there is a newer one, Update Now downloads it, checks it against the SHA-256 fingerprint GitHub publishes, replaces the app and reopens it. Nothing is checked or installed unless you ask
- Open a saved log (`pmset -g log > sleep.txt`), or try the example data

The app keeps its own copy of this Mac's sleep history, because macOS normally shows only seven days. It keeps full detail for a year, and one line for each older night. It stays on your Mac, in `~/Library/Application Support/Wake Trace/history.json`. Nights are only added while the app is running or when you open it, so open it at least weekly. Delete that file, and `older-nights.json` beside it, to forget the saved history.

It reads Apple's undocumented `pmset` log, so a macOS update may change what it can understand. Lines it can't place are counted, not hidden.

## Install

1. If you use another app that turns Wi-Fi or Bluetooth off during sleep, turn those options off in it first, so the two don't interfere.
2. Download the `.dmg` file from the [releases page](https://github.com/wards999/wake-trace/releases). If you have Night Ledger, quit it.
3. Open the download and drag **Wake Trace** onto **Applications**.
4. Open Wake Trace. macOS blocks it the first time, because it isn't notarised by Apple.
5. Go to **System Settings > Privacy & Security**, scroll down, choose **Open Anyway** and enter your password.
6. Click the moon in the menu bar, then **Open Wake Trace**.
7. In **Settings**, turn on **Open at login** so your nights keep being recorded.
8. Leave the other settings alone for two or three nights, to see what is normal for your Mac. Then change one thing at a time.

If you had Night Ledger, move it to the Trash once Wake Trace shows your history. Later versions can install themselves: choose **Check for Updates**.

## Close it or quit it

- **Close the window but keep it running:** click the red button. **Close to Menu Bar** at the bottom of the sidebar does the same.
- **Open it again:** click the moon in the menu bar, then **Open Wake Trace**.
- **Stop it completely:** click the moon, then **Quit**. Wi-Fi, Bluetooth and drive options do nothing while it isn't running.

## Uninstall

In **Settings**, choose **Remove Wake Trace**. It shows what it changed, puts your original settings back, turns off its other options and moves itself to the Trash. Your saved history stays unless you choose to delete it.

Don't just drag the app to the Trash. macOS stores the sleep settings, so they would stay as they are.

**By hand:**

1. In **Settings**, choose **Undo All** and confirm. If it is greyed out, there is nothing to undo.
2. Under **While asleep**, turn off the Wi-Fi, Bluetooth and external drive options.
3. If Smart Power Nap shows **Restore**, choose it. It takes effect after a restart.
4. Turn off **Open at login**.
5. Choose **Quit** from the moon in the menu bar, then drag Wake Trace from Applications to the Trash.
6. Restart the Mac, and check that Wi-Fi and Bluetooth are on.

Scheduled wakes you cancelled can't be put back by the app. Whatever booked them may do so again.

To remove what it saved as well, in Finder choose **Go > Go to Folder** and move these to the Trash. This deletes your saved sleep history.

- `~/Library/Application Support/Wake Trace`
- `~/Library/Preferences/io.github.wards999.night-ledger.plist`

Already deleted the app? Install it again and follow the steps from the top. It remembers what it changed, unless you deleted those files.

## Build it yourself

`swift test` runs the tests. `bash scripts/build-app.sh` makes `build/Wake Trace.app` and a disk image of it.

Builds aren't notarised by Apple, so macOS asks you to approve a downloaded copy the first time, in System Settings > Privacy & Security.

See [SPEC.md](SPEC.md) for the plan. Not affiliated with Apple or with any other sleep app.
