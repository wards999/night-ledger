# Wake Trace (called Night Ledger up to 0.4): spec, stage 1

A Mac app that shows why your Mac woke, what is keeping it awake, and what it cost in battery, and later changes sleep settings with undo.
Written 23 December 2026, before any app code. See the README for current status.

**How facts are marked**
- **[Source]** read in Apple's published source code or Apple documentation.
- **[Report]** from a third-party page; plausible, not confirmed by Apple.
- **[Mac test]** can only be settled on a real Mac.

## 1. Build it, or buy Sleep Aid?

Both tools can only change the settings macOS offers, so ours would not have more *control*. It can do more in explaining, reporting, alerting and undoing.

| | Sleep Aid 1.5 | Lid Close Drain Detective 1.0.2 | Wake Trace |
|---|---|---|---|
| Last release | 8 April 2025 | 14 December 2026 | not built |
| Listed macOS support | 10.13 to 15 | 14 and later | 26 and 27 |
| Sleep history and wake reasons | Yes | Yes | Milestone 1 |
| Open a saved sleep log | Not mentioned | Yes | Milestone 1 |
| What is blocking sleep now | Yes | Not mentioned | Milestone 1 |
| Overnight battery report | Not mentioned | Yes | Milestone 2 |
| Changes sleep settings | Yes | No | Milestone 3 |
| Undo to your original values | Restore defaults only, as far as seen | No | Milestone 3 |
| Repeat-offender alerts | Not mentioned | No (not a background monitor) | Milestone 4 |
| Profiles and schedules | Not mentioned | No | Milestone 5 |
| Cost | Price not checked; 14-day free trial | $19 | Free; needs testing on a real Mac |

"Not mentioned" means the product page does not mention it, not that it is proven absent.

**Recommendation**
1. Do not buy Sleep Aid before running its free trial on your Mac. macOS 26 is not on its supported list, and macOS updates have broken its log reading before.
2. If the trial reads your history correctly and its settings work, buying it is the least effort.
3. If you only want the overnight drain explained, Lid Close Drain Detective is current and does that.
4. Build this if the trial fails on your macOS, or if you want alerts, undo and profiles in one app.

## 2. What works on macOS 26

The main evidence is Apple's own source: PowerManagement-1846.0.25.0.1 (`pmset` and the `powerd` service, published October 2025) and IOKitUser-100231.100.18.0.1. That PowerManagement release is taken here to be macOS 26.0's; later 26.x and 27 may differ.

### Reading (no administrator rights expected)

| Need | Method | Status |
|---|---|---|
| Settings per power source | `pmset -g custom` | [Source] Prints a block per power source, in no fixed order. |
| Sleep/wake history | `pmset -g log` | [Source] Works, but is described as "for admin & debugging". Shows the last 7 days; `-all` shows everything kept. `-all` and `-json` are not in the man page. |
| What blocks sleep now | `IOPMCopyAssertionsByProcess` | [Source] Public API, so no text parsing. |
| Scheduled wakes | `pmset -g sched` | [Source] One-off events also have a public API; repeating events only a private one. |
| Live sleep/wake events | `IORegisterForSystemPower`, `NSWorkspace` notifications | [Source] Documented. Forced sleep (closing the lid) can be delayed, not prevented. |
| Battery level now | IOKit power source API | [Mac test] Public API, not re-checked for this spec. |

**Parsing rules that follow from the source**
- Use the text log, not `-json`. The JSON output has a non-JSON first line and escapes only some messages, so it can be invalid.
- Log times are `yyyy-MM-dd HH:mm:ss ZZZ`, formatted using the user's locale. A non-Gregorian calendar could change the digits.
- The wake reason follows `due to`. The bracketed letters, such as `[CDNVA]`, are not the reason.
- Sleep and wake lines carry the power source and usually `(Charge:NN%)`. This is what makes a battery report possible from existing history.
- The source name appears as `AC`, `Batt` or `BATT`, so match without case.
- Setting names can contain spaces (`Sleep On Power Button`), so split each settings line at the value, not the first space.
- `pmset` prints names it does not recognise unchanged. The parser must keep unknown settings, events and reasons and show them raw, never drop them.

**Wake reasons differ by Mac [Report].** `EC.*` names (such as `EC.LidOpen`) come from Intel Macs. Apple Silicon logs show `smc.sysState.Wake`, `NUB.SPMI…`, `rtc/Maintenance`, `wifibt` and `UserActivity Assertion`. Samples from 26.6.2 and 27.0.1 share the same basic line shape.

### Changing (administrator rights required [Source])

`pmset -c` changes mains settings, `-b` battery, `-a` all. A setting may not apply on a given Mac, so the app must offer only what that Mac reports and re-read the value after every change.

| Setting | Key | Status on macOS 26 |
|---|---|---|
| Display off, disk sleep, system sleep | `displaysleep`, `disksleep`, `sleep` | [Source] Documented. |
| Wake for network access | `womp` | [Source] Documented. |
| Power Nap | `powernap` | Apple's guide offers the switch on Intel Macs only. [Report] Apple Silicon still lists the key as 1. [Report] Sleep Aid calls it "Wake for Maintenance"; turning it off cuts wakes on some Apple Silicon Macs and makes others wake every few seconds, so the app warns and offers Wi-Fi off with it. Effect on 26: [Mac test]. |
| Keep connections alive | `tcpkeepalive` | [Source] In the code, not in the man page. [Report] 0 is reflected in the log on 27. Turning it off affects Find My. |
| Wake on power source change | `acwake` | [Source] Documented; may be absent on your Mac. |
| Stay awake for remote users | `ttyskeepawake` | [Source] Documented. |
| Wake for nearby devices | `proximitywake` | [Source] Documented, "on supported systems". |
| Hibernation and standby | `hibernatemode`, `standby*` | [Source] Documented with a caution. `standby` and `hibernatemode` are editable under Advanced, with warnings; the delays are shown only. |
| Stay awake for networking | `networkoversleep` | [Source] Apple says changing it is unsupported. Show only. |
| Never sleep | `disablesleep` | [Source] In the code, not in the man page. Risky with the lid closed, so it is under Advanced with a warning. |

**Smart Power Nap (the hourly wakes)**
- [Source] It is a separate system feature called `CoreSmartPowerNap`, switched on in Apple's published feature-flag file. There is no `pmset` key for it. Its state-changing calls are reserved for Apple's testing tools.
- [Report] Users turn it off with an override file, `/Library/Preferences/FeatureFlags/Domain/powerd.plist`, then restart. In the log it appears as `CSPNEvaluation`.
- This is undocumented and an update could undo it. Offer it only as a clearly labelled experimental option, after a Mac test.

**Wi-Fi and Bluetooth during sleep**
- Wi-Fi: `networksetup -setairportpower`. Not verified on 26: [Mac test], including whether it finishes before sleep.
- Bluetooth: there is no public switch. The `blueutil` tool uses a private Apple API; Homebrew lists it for Tahoe [Report]. It could break in any update.

### macOS 27 and Intel
- macOS 27 is out, and it runs on Apple Silicon only. macOS 26 is the last version for Intel.
- Target macOS 26 as the minimum and support 27 from the start, or the app dates quickly.
- **Apple Silicon only**, decided by the owner on 23 December 2026. Intel facts above are kept as background.

## 3. Features

### Matching Sleep Aid
- **First:** history timeline, wake reasons, sleep blockers, scheduled events, settings on both power sources, menu bar item.
- **Then:** changing the documented settings above, per-source warnings, restore.
- **Added in 0.3 as experimental, at the owner's request, still needing a test on a real Mac:** Wi-Fi/Bluetooth off during sleep, Smart Power Nap.
- **Later, each needing a Mac test:** pausing Music, sleep and wake scripts, launch at login, process CPU use.
- **Buttons to System Settings only:** notification wakes, Apple Watch unlock, Siri, Location Services. No supported way to change these was found.

### Matching Lid Close Drain Detective
Everything its product page and tutorial describe, in our own design and wording. Its support site was not read.

| Feature | Milestone |
|---|---|
| Open a saved `.txt` or `.log` sleep log, by picking or dragging | 1 |
| Built-in example log (made up by us) | 1 |
| List of every background wake: time, category, cause, seconds awake, battery level, explanation | 1 |
| Filter by category (background wake, timer, Bluetooth, network, Power Nap) and search by cause | 1 |
| Night cards: lid closed and opened times, battery lost, % per hour, background wake count, top cause, battery or mains | 2 |
| Drain rating per night, with a visual bar | 2 |
| Report for one night or all nights, copied or saved as plain text or Markdown | 2 |
| Settings to check for each night's causes; one-click fixes follow in milestone 3 | 2 |

Not copied: its licence key and daily update check. Ours checks for updates only when asked.

Its page does not publish these rules, so they are ours:
- A night starts at a lid-close sleep (`Clamshell Sleep` in the log) and ends at the next full wake. Background wakes in between belong to that night. [Mac test] for full wakes that happen with the lid still closed.
- Macs without a lid, and sleeps started another way, are shown as ordinary sleep sessions.
- **Didn't sleep:** the screen was off for at least an hour and the Mac stayed awake. [Source] macOS logs `Display is turned off`, then lists every request to stay awake at once and every 15 minutes, with its age. Only the last line for each request is saved. [Mac test] on a real night.
- **Woke straight away:** a full wake within 60 seconds of going to sleep. Opening the lid or pressing the power button doesn't count. Ones within an hour of each other share a card.
- Drain is only rated for sleeps spent wholly on battery. Mains nights still list their wakes.
- Rating limits are visible in the app: Low under 1% an hour, Medium 1% to 2%, High 2% or more. They are provisional until checked against real nights. Sleeps under an hour are not rated.
- A repeat offender is a cause seen on at least three nights, and at least half of the nights in the chosen period.
- The log often gives a hardware or system code rather than an app. When it does, the app says so instead of guessing.

### New
| Idea | Verdict |
|---|---|
| Plain-English wake explanations | **Yes, core.** A tested rule table, with the raw text always one click away. "Unknown" is an allowed answer. |
| Repeat-offender alerts | **Yes.** Ranks causes across nights. Notification permission with our signing: [Mac test]. |
| One-click fixes with undo | **Yes.** Shows the exact change first and restores your original value, not Apple's default. |
| Before/after check | **Yes.** Compares nights before and after a fix, so you can see whether it helped. |
| History beyond 7 days | **Yes.** The app keeps its own copy. |
| Profiles and schedules | **Later.** Unattended changes need a background helper with administrator rights. |
| Shortcuts actions | **Later.** Needs a full Xcode build; discovery with our signing is a [Mac test]. |
| Widgets, Control Center | **Doubtful without an Apple developer account.** Shared data between app and widget relies on an Apple team ID. |
| AI-written explanations | **No.** Fixed rules are testable and cannot invent a cause. |

### Not possible, or not worth it
- Blocking one specific wake source chosen from the log. macOS offers categories, not individual sources.
- Preventing sleep when the lid closes, by normal means.
- A guaranteed cause for every wake. Some reasons are hardware codes with no public meaning.
- "Delay background tasks by decades". No documented method was found, and it could hold back security updates.
- The Mac App Store. Its sandbox does not suit administrator changes.

## 4. Architecture

Native Swift and SwiftUI, in two parts:
- **SleepCore:** parsers, wake rules, night grouping, battery maths. Plain Swift, no Mac-only frameworks. All unit tests live here.
- **App:** menu bar item, main window, and thin readers that run `pmset` and call IOKit.

**Privacy:** everything stays on the Mac. No analytics. The only network use is Check for Updates, which asks GitHub for the release list when the user chooses it and sends nothing about the Mac's sleep. Update Now then downloads the new version from GitHub, checks its SHA-256 fingerprint and replaces the app, as Vault and Glance do. Nothing happens unless asked. Logs name your apps and processes, so exports are previewed first.

**Resource use:** read on launch, on wake and when a window opens. No constant polling.

**Administrator changes**
- *Milestone 3:* the standard macOS password prompt for each batch, running `/usr/bin/pmset` with fixed arguments. No helper stays installed.
- *Milestone 5, only if wanted:* a small helper that accepts a fixed list of settings and values, never free-form commands. Without an Apple team ID it cannot strongly prove which app is calling it, so it needs its own security review.
- Opening at login uses `SMAppService.mainApp`, which needs no helper. macOS keeps the setting and lists the app in Login Items.
- Apple's newer way of installing a helper (`SMAppService`) is reported as unreliable with home-made signatures. Do not depend on it.

**Undo**
- Save both power sources' values before the first change, then log each change with old and new values.
- Undo only settings the app changed. If something else has changed one since, ask first.
- Re-read after each change and report a failure if the value did not stick.

**Signing (assumes no Apple Developer ID; please confirm)**
- A downloaded build needs System Settings > Privacy & Security > Open Anyway the first time.
- That is fine for personal use, and a poor fit for giving the app to other people.

**Building and testing**
- The code lives in a public GitHub repository, `wards999/wake-trace`, chosen by the owner on 23 December 2026.
- GitHub's `macos-26` machines compile it, run the tests, compare the parsers with that machine's own `pmset` output, and package the app.
- Those machines have little or no real sleep history, so wake reasons still need checking on a real Mac.

## 5. Milestones

1. **Read-only.** History with wake reasons, sleep blockers now, settings for both power sources, menu bar item. Wake list with categories, filter and search, plus opening saved logs and an example log. Unit tests for the log and settings parsers.
2. **Reports.** Night cards with battery loss and drain rating, settings to check, repeat offenders, long-term history, text and Markdown export.
3. **Changes.** Documented settings with preview, undo and re-check, plus experimental Wi-Fi, Bluetooth and Smart Power Nap switches.
4. **Alerts,** launch at login and before/after checks.
5. **Optional extras,** each tested first: Pausing Music, scripts, profiles, Shortcuts.

**Milestone 1 is done when**
- parser tests pass on an Apple Silicon Mac, covering Apple Silicon samples, unknown lines, missing charge values and cut-off output;
- the app's sleep and wake counts match `pmset -g log` for the same period;
- a saved copy of the log, opened as a file, gives the same history as reading it live;
- its settings match `pmset -g custom` exactly;
- it never asks for a password and changes nothing.

Test samples will be labelled as real (from your Mac, with names removed) or made up.

## 6. Open risks

| Risk | Handling |
|---|---|
| An update changes the log format | Keep unknown lines, show a "some lines not understood" notice, add samples as tests. |
| Published source differs from your macOS | Check against your Mac's real output before trusting it. |
| Home-made signing blocks notifications or login start | Small tests before milestone 4. |
| A settings change causes data loss or overheating | Hibernation and "never sleep" are under Advanced, warn before changing, and can be undone. |
| Every fix needs a round trip to your Mac | Keep milestones small; test the parsers separately. |

**Still unknown:** your Mac model, its exact macOS version, and whether anyone else will use the app.

## 7. Sources

Apple
- PowerManagement source: https://github.com/apple-oss-distributions/PowerManagement (`pmset/pmset.m`, `pmset/pmset.1`, `pmconfigd/PrivateLib.m`, `pmconfigd/FeatureFlag_osx/powerd.plist`, `LowPowerMode/CoreSmartPowerNap/`)
- IOKitUser source: https://github.com/apple-oss-distributions/IOKitUser (`pwr_mgt.subproj/IOPMLib.h`)
- Sleep/wake notifications: https://developer.apple.com/documentation/iokit/1557114-ioregisterforsystempower and https://developer.apple.com/library/archive/qa/qa1340/_index.html
- Power Nap (seen as a search extract, not the full page): https://support.apple.com/en-ca/guide/mac-help/-mh40774/mac
- Sleep settings: https://support.apple.com/guide/mac-help/mchle41a6ccd/mac
- Opening apps from unknown developers: https://support.apple.com/guide/mac-help/mh40616/mac

Products
- https://ohanaware.com/sleepaid/ and https://ohanaware.com/sleepaid/versionHistory.html
- https://flaviocopes.com/apps/lid-close-drain-detective/ and https://flaviocopes.com/apps/tutorials/find-what-woke-drained-battery-overnight-mac/

Third party
- Log samples: https://hop.tools/blog/why-your-mac-wakes-up-at-night/ (26.6.2), https://gordonbeeming.com/blog/2026-10-02/investigating-macbook-dark-wakes-during-sleep-with-pmset (27.0.1), https://macos-tahoe.com/blog/macos-27-battery-drain-overnight-sleep-idle-wake-reasons-fix-2026/ (27.0.1)
- Settings on 27.2.1: https://napless.io/guides/mac-sleep-settings/
- Smart Power Nap override (search extracts only): https://www.johnlarge.co.uk/mac-os-sonoma-waking-from-sleep-every-hour-with-cspnevaluation-in-logs/ and https://forums.macrumors.com/threads/sleep-issues-in-sonoma.2406806/page-2
- Bluetooth: https://github.com/toy/blueutil and https://formulae.brew.sh/formula/blueutil
- Helper and widget signing (search extracts only; the pages refused automated reading): https://developer.apple.com/forums/thread/799910, https://developer.apple.com/forums/thread/863910, https://developer.apple.com/forums/thread/776087
- Intel support ending: https://www.macrumors.com/2025/06/09/intel-macs-no-more-updates/
- Build machines: https://docs.github.com/en/actions/reference/runners/github-hosted-runners
