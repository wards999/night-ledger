import XCTest
@testable import SleepCore

final class UsualTests: XCTestCase {
    private let example = NightBuilder.nights(in: HistoryBuilder.build(from: ExampleLog.text))

    /// Eight hours from 23:00 each day, with background wakes of the given lengths in seconds.
    private func nights(_ wakes: [[Int]], power: String = "Batt (Charge:90%)") -> [Night] {
        var lines: [String] = []
        for (index, lengths) in wakes.enumerated() {
            let (day, next) = (String(format: "2026-02-%02d", index + 1), String(format: "2026-02-%02d", index + 2))
            lines.append("\(day) 23:00:00 +0000 Sleep               \tEntering Sleep state due to 'Clamshell Sleep' Using \(power) 10 secs")
            for (number, seconds) in lengths.enumerated() {
                let minute = String(format: "%02d:%02d", number / 60, number % 60)
                lines.append("\(next) \(minute):00 +0000 DarkWake            \tDarkWake from Deep Idle [CDN] : due to rtc Using \(power) \(seconds) secs")
            }
            lines.append("\(next) 07:00:00 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity Using \(power) 10 secs")
        }
        return NightBuilder.nights(in: HistoryBuilder.build(from: lines.joined(separator: "\n")))
    }
    private func wakes(_ count: Int) -> [Int] { Array(repeating: 5, count: count) }

    func testComparesOnlyWithEarlierNights() throws {
        let found = nights([wakes(8), wakes(80), wakes(8), wakes(40), wakes(0)])
        let usual = Usual.find(in: found)
        XCTAssertEqual(found.map { usual[$0.id] == nil }, [true, true, true, false, false])
        let fourth = try XCTUnwrap(usual[found[3].id])
        XCTAssertEqual(fourth.wakesPerHour, 1) // One wild night doesn't move it.
        XCTAssertEqual(fourth.nights, 3)
        XCTAssertEqual(fourth.verdict(on: found[3]), "More wakes than usual")
        let fifth = try XCTUnwrap(usual[found[4].id])
        XCTAssertEqual(fifth.wakesPerHour, 3)
        XCTAssertEqual(fifth.verdict(on: found[4]), "Fewer wakes than usual")
        XCTAssertEqual(fourth.comparison(with: found[3]).first, "Wakes an hour: 5.0, usually 1.0")
    }

    func testSmallDifferencesAreNotPointedOut() throws {
        let found = nights([wakes(1), wakes(1), wakes(1), wakes(3)])
        XCTAssertNil(try XCTUnwrap(Usual.find(in: found)[found[3].id]).verdict(on: found[3]))
    }

    func testBatteryAndMainsAreKeptApart() {
        let battery = nights([wakes(1), wakes(1), wakes(1)])
        let mains = nights([wakes(1)], power: "AC (Charge:100%)")
        XCTAssertTrue(Usual.find(in: battery + mains).isEmpty)
    }

    func testExampleBadNight() throws {
        let night = try XCTUnwrap(example.last)
        XCTAssertEqual(night.warnings, [.hot, .long])
        XCTAssertEqual(night.longWakes.count, 1)
        XCTAssertEqual(Usual.find(in: example)[night.id]?.verdict(on: night), "More wakes than usual")
        XCTAssertEqual(Advice.suggestions(for: night, profile: nil).prefix(2).map(\.title), ["Got too hot", "Stayed awake a long time"])
        XCTAssertTrue(example.dropLast().allSatisfy(\.warnings.isEmpty))
    }

    func testReportIncludesComparisonAndChanges() throws {
        let night = try XCTUnwrap(example.last)
        let cards = example.map(SleepCard.night)
        let changes = ExampleLog.diary.changes(before: cards)
        XCTAssertEqual(Array(changes.keys), [SleepCard.night(night).id])
        let text = ReportWriter(format: .plainText).write([.night(night)], usual: Usual.find(in: example), changes: changes) { _ in [] }
        XCTAssertTrue(text.contains("- Wakes an hour: 1.5, usually 0.4"), text)
        XCTAssertTrue(text.contains("- Warnings: Got too hot, Stayed awake a long time"), text)
        XCTAssertTrue(text.contains("- Power Nap (wake for maintenance), on battery: On to Off"), text)
    }

    // MARK: Setting changes

    private let womp = SettingID(.battery, "womp"), nap = SettingID(.mains, "powernap")
    private func at(_ night: Night, _ hours: Double) -> Date { night.start.addingTimeInterval(hours * 3600) }

    func testDiaryNotesOnlyRealChanges() {
        let start = Date(timeIntervalSince1970: 1000)
        var diary = SettingsDiary()
        diary.look([womp: "1", nap: "1"], at: start)
        XCTAssertTrue(diary.notes.isEmpty) // The first look has nothing to compare with.
        diary.look([womp: "1"], at: start + 10) // One missing isn't a change.
        diary.look([womp: "0", nap: "1"], at: start + 20)
        XCTAssertEqual(diary.notes, [.init(since: start + 10, date: start + 20, change: SettingChange(womp, from: "1", to: "0"))])
        diary.look([womp: "1", nap: "0"], at: start + 15) // A late, older look.
        XCTAssertEqual(diary.notes.count, 1)
    }

    func testDiarySurvivesSaving() throws {
        var diary = SettingsDiary()
        diary.look([womp: "1"], at: Date(timeIntervalSince1970: 1000))
        var restored = try JSONDecoder().decode(SettingsDiary.self, from: JSONEncoder().encode(diary))
        XCTAssertEqual(restored, diary)
        restored.look([womp: "0"], at: Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(restored.notes.count, 1)
    }

    func testChangesGoToTheNextCard() {
        let found = nights([[], [], []])
        let cards = found.map(SleepCard.night)
        var diary = SettingsDiary()
        diary.look([womp: "1", nap: "1"], at: at(found[0], -2))
        diary.look([womp: "0", nap: "0"], at: at(found[1], -2))
        diary.look([womp: "0", nap: "1"], at: at(found[1], -1)) // Changed back the same evening.
        diary.look([womp: "1", nap: "1"], at: at(found[2], 9)) // No night since.
        let changes = diary.changes(before: cards)
        XCTAssertEqual(Array(changes.keys), [cards[1].id])
        XCTAssertEqual(changes[cards[1].id]?.map(\.change), [SettingChange(womp, from: "1", to: "0")])
    }

    // MARK: Settings and sharing that stop sleep

    func testSettingsThatStopSleep() {
        let mains = PowerProfile(source: "AC Power", settings: [PowerSetting(key: "sleep", value: "0"), PowerSetting(key: "displaysleep", value: "0")])
        let battery = PowerProfile(source: "Battery Power", settings: [PowerSetting(key: "sleep", value: "1"), PowerSetting(key: "displaysleep", value: "2")])
        let settings = SettingsSnapshot(profiles: [mains, battery])
        XCTAssertEqual(SleepStopper.find(in: settings, source: "AC Power").map(\.fix.id.key), ["sleep", "displaysleep"])
        XCTAssertTrue(SleepStopper.find(in: settings, source: "Battery Power").isEmpty)
        let off = SleepStopper.find(in: SettingsSnapshot(profiles: [mains, battery], sleepDisabled: true), source: "Battery Power")
        XCTAssertEqual(off.map(\.fix.id.key), ["disablesleep"])
        for stopper in SleepStopper.find(in: settings, source: "AC Power") + off {
            XCTAssertNoThrow(try SettingCommand.arguments(for: [stopper.fix]))
        }
    }

    func testInternetSharingIsNamed() throws {
        let blocker = try XCTUnwrap(Blocker(id: 0, process: "sharingd", pid: 1, type: "PreventSystemSleep", reason: "com.apple.InternetSharing", since: nil))
        XCTAssertTrue(blocker.isInternetSharing)
        XCTAssertTrue(blocker.explanation.contains("Internet Sharing is on"))
        XCTAssertFalse(try XCTUnwrap(Blocker(id: 0, process: "sharingd", pid: 1, type: "PreventSystemSleep", reason: "Handoff", since: nil)).isInternetSharing)
    }

    func testChoicePerPowerSource() {
        var choice = SourceChoice(battery: true)
        XCTAssertTrue(choice.applies(on: "Battery Power"))
        XCTAssertTrue(choice.applies(on: "UPS Power"))
        XCTAssertFalse(choice.applies(on: "AC Power"))
        XCTAssertFalse(choice.applies(on: nil))
        choice[.mains] = true
        choice[.battery] = false
        XCTAssertEqual(choice, SourceChoice(mains: true))
        XCTAssertTrue(choice.isAny)
    }

    // MARK: Backup and the list of changes

    private func snapshot(_ values: [String: String]) -> SettingsSnapshot {
        SettingsSnapshot(profiles: [PowerProfile(source: "Battery Power", settings: values.map { PowerSetting(key: $0.key, value: $0.value) })])
    }

    func testBackupGoesBackToTheFirstValues() throws {
        let timer = SettingID(.battery, "sleep")
        var ledger = ChangeLedger()
        ledger.add([SettingChange(womp, from: "1", to: "0"), SettingChange(timer, from: "5", to: "10")])
        // An earlier version turned womp off. Something else has changed the timer since.
        let start = snapshot(["womp": "0", "sleep": "20", "hibernatemode": "3"])
        let backup = SettingsBackup(of: start, smartPowerNapOn: true, ledger: ledger, date: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(backup.values[womp], "1")
        XCTAssertEqual(backup.values[timer], "20")
        XCTAssertTrue(backup.smartPowerNapWasOn)
        XCTAssertEqual(try JSONDecoder().decode(SettingsBackup.self, from: JSONEncoder().encode(backup)), backup)

        let changes = backup.changes(from: snapshot(["womp": "0", "sleep": "45"])) // One is no longer offered.
        XCTAssertEqual(changes, [SettingChange(timer, from: "45", to: "20"), SettingChange(womp, from: "0", to: "1")])
        XCTAssertNoThrow(try SettingCommand.arguments(for: changes))
        XCTAssertTrue(backup.changes(from: snapshot(["womp": "1", "sleep": "20"])).isEmpty)
    }

    func testListSaysWhoMadeEachChange() {
        let start = Date(timeIntervalSince1970: 1000)
        let smart = SettingsBackup.smartPowerNap
        var ledger = ChangeLedger()
        ledger.add([SettingChange(womp, from: "0", to: "1")], date: start - 500) // Before there was a diary.
        var diary = SettingsDiary()
        diary.look([womp: "1", nap: "1", smart: "1"], at: start)
        ledger.add([SettingChange(womp, from: "1", to: "0")], date: start + 5)
        diary.look([womp: "0"], at: start + 10)
        diary.look([nap: "0"], at: start + 20)
        diary.look([smart: "0"], at: start + 30)
        diary.look([smart: "1"], at: start + 40)
        let list = ChangeEntry.list(diary: diary, ledger: ledger, smartNapChanges: [start + 25])
        XCTAssertEqual(list.map(\.note.change.id), [smart, smart, nap, womp, womp])
        XCTAssertEqual(list.map(\.madeHere), [false, true, false, true, true])
        XCTAssertEqual(ChangeEntry.list(diary: nil, ledger: ledger, smartNapChanges: []).count, 2)
    }
}
