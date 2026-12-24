import XCTest
@testable import SleepCore

final class NightTests: XCTestCase {
    private let example = NightBuilder.nights(in: HistoryBuilder.build(from: ExampleLog.text))

    private func nights(_ lines: String...) -> [Night] {
        NightBuilder.nights(in: HistoryBuilder.build(from: lines.map { "2026-02-0" + $0 }.joined(separator: "\n")))
    }
    private func sleep(_ time: String, _ power: String) -> String {
        "\(time) +0000 Sleep               \tEntering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using \(power) 10 secs"
    }
    private func wake(_ time: String, _ power: String, dark: Bool = false, _ cause: String = "HID Activity") -> String {
        "\(time) +0000 \(dark ? "DarkWake            \tDarkWake" : "Wake                \tWake") from Deep Idle [CDNVA] : due to \(cause) Using \(power) 10 secs"
    }

    func testExampleNights() {
        XCTAssertEqual(example.count, 7)
        XCTAssertEqual(example.map(\.isLidClose), [true, false, true, true, false, false, true])
        XCTAssertEqual(example[0].battery, .drained(from: 91, to: 76))
        XCTAssertEqual(example[0].backgroundWakes.count, 4)
        XCTAssertEqual(example[0].secondsAwake, 85)
        XCTAssertEqual(example[1].battery, .onMains)
        XCTAssertNil(example[1].rating)
        XCTAssertEqual(example.map(\.rating), [.medium, nil, .high, .low, nil, nil, .high])
        XCTAssertEqual(example[2].percentPerHour!, 2.25, accuracy: 0.001)
        XCTAssertEqual(example[2].causes.first?.cause.title, "Bluetooth device")
        XCTAssertEqual(example[2].causes.first?.wakes, 2)
    }

    func testUnfinishedNightHasNoRating() {
        let found = nights(sleep("1 23:00:00", "Batt (Charge:90%)"), wake("2 02:00:00", "BATT (Charge:80%)", dark: true))
        XCTAssertEqual(found.count, 1)
        XCTAssertNil(found[0].end)
        XCTAssertEqual(found[0].battery, .unknown)
        XCTAssertNil(found[0].rating)
    }

    func testRestartEndsTheNight() {
        let found = nights(sleep("1 23:00:00", "Batt (Charge:90%)"), "2 03:00:00 +0000 Start               \tpowerd process is started",
                           sleep("2 23:00:00", "Batt (Charge:90%)"), wake("3 07:00:00", "BATT (Charge:88%)"))
        XCTAssertEqual(found.count, 2)
        XCTAssertNil(found[0].end)
        XCTAssertEqual(found[1].percentLost, 2)
    }

    func testChargingIsNotCountedAsLoss() {
        XCTAssertEqual(nights(sleep("1 23:00:00", "Batt (Charge:90%)"), wake("2 07:00:00", "AC (Charge:95%)"))[0].battery, .charged)
        XCTAssertEqual(nights(sleep("1 23:00:00", "Batt (Charge:50%)"), wake("2 02:00:00", "BATT (Charge:80%)", dark: true),
                              wake("2 07:00:00", "BATT (Charge:40%)"))[0].battery, .charged)
        // A one-point rise is rounding.
        XCTAssertEqual(nights(sleep("1 23:00:00", "Batt (Charge:90%)"), wake("2 07:00:00", "BATT (Charge:91%)"))[0].percentLost, 0)
    }

    func testShortSleepIsNotRated() {
        let found = nights(sleep("1 12:00:00", "Batt (Charge:90%)"), wake("1 12:20:00", "BATT (Charge:88%)"))
        XCTAssertTrue(found[0].isShort)
        XCTAssertEqual(found[0].percentLost, 2)
        XCTAssertNil(found[0].rating)
    }

    func testWakesOutsideASleepAreIgnored() {
        XCTAssertTrue(nights(wake("1 12:00:00", "AC")).isEmpty)
    }

    func testRatingLimits() {
        XCTAssertEqual(DrainRating(percentPerHour: 0.99), .low)
        XCTAssertEqual(DrainRating(percentPerHour: 1), .medium)
        XCTAssertEqual(DrainRating(percentPerHour: 2), .high)
    }

    func testRepeatCauses() throws {
        let causes = RepeatCause.find(in: example.dropLast().filter(\.isLidClose))
        XCTAssertEqual(causes.first?.id, "Bluetooth device")
        XCTAssertEqual(causes.first?.nightsSeen, 3)
        XCTAssertEqual(causes.first?.tally.wakes, 4)
        XCTAssertEqual(causes.filter(\.isRepeatOffender).map(\.id), ["Bluetooth device"])
        XCTAssertTrue(RepeatCause.find(in: []).isEmpty)
    }

    func testAdviceOnlyQuotesSettingsItWasGiven() {
        let on = PowerProfile(source: "Battery Power", settings: [PowerSetting(key: "womp", value: "1")])
        let off = PowerProfile(source: "Battery Power", settings: [PowerSetting(key: "womp", value: "0")])
        func network(_ profile: PowerProfile?) -> String {
            Advice.suggestions(for: example[2], profile: profile).first { $0.title.lowercased().contains("network") }?.detail ?? ""
        }
        XCTAssertTrue(network(on).contains("on now"))
        XCTAssertTrue(network(off).contains("already off"))
        XCTAssertFalse(network(nil).contains("now"))
        XCTAssertTrue(Advice.suggestions(for: example[1], profile: nil).contains { $0.title.contains("Charger") })
    }

    /// A night with this many background wakes, evenly spaced.
    private func night(wakes: Int, every seconds: Int) -> Night {
        let start = Date(timeIntervalSince1970: 1_770_000_000)
        func entry(_ after: Int, _ domain: String, _ message: String) -> LogEntry {
            LogEntry(date: start.addingTimeInterval(TimeInterval(after)), domain: domain, message: message + " Using Batt (Charge:80%)")
        }
        let entries = [entry(0, "Sleep", "Entering Sleep state due to 'Idle Sleep'")] + (1...wakes).flatMap {
            [entry($0 * seconds, "DarkWake", "DarkWake from Deep Idle [CDNP] : due to rtc/Maintenance"),
             entry($0 * seconds + 1, "Sleep", "Entering Sleep state due to 'Maintenance Sleep'")]
        } + [entry(30_000, "Wake", "Wake from Deep Idle [CDNVA] : due to HID Activity")]
        return NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: entries)))[0]
    }

    func testConstantWakingIsFlagged() {
        XCTAssertTrue(night(wakes: 200, every: 5).wokeConstantly)
        XCTAssertTrue(night(wakes: 20, every: 31).wokeConstantly)
        XCTAssertFalse(night(wakes: 19, every: 5).wokeConstantly)
        XCTAssertFalse(night(wakes: 100, every: 60).wokeConstantly)
        XCTAssertFalse(example.contains(where: \.wokeConstantly))
    }

    func testConstantWakingOffersPowerNapOnlyWhenItIsOff() throws {
        func advice(_ value: String?) throws -> Suggestion {
            let profile = value.map { PowerProfile(source: "Battery Power", settings: [PowerSetting(key: "powernap", value: $0)]) }
            return try XCTUnwrap(Advice.suggestions(for: night(wakes: 200, every: 5), profile: profile).first)
        }
        XCTAssertEqual(try advice("0").title, "Constant waking")
        XCTAssertEqual(try advice("0").fix, SettingChange(SettingID(.battery, "powernap"), from: "0", to: "1"))
        XCTAssertNil(try advice("1").fix)
        XCTAssertNil(try advice(nil).fix)
        XCTAssertFalse(try advice(nil).detail.contains("is off now"))
    }

    func testTurningPowerNapOffWarns() {
        XCTAssertTrue(SettingChange(SettingID(.battery, "powernap"), from: "1", to: "0").warning?.contains("every few seconds") == true)
        XCTAssertNil(SettingChange(SettingID(.battery, "powernap"), from: "0", to: "1").warning)
    }

    // MARK: Saved history

    func testMergeReplacesLinesThatGainedADuration() {
        let early = LogParser.parse("2026-02-01 23:00:00 +0000 Sleep               \tEntering Sleep state due to 'Idle Sleep':TCPKeepAlive=active Using Batt (Charge:90%)").entries
        let later = LogParser.parse("2026-02-01 23:00:00 +0000 Sleep               \tEntering Sleep state due to 'Idle Sleep':TCPKeepAlive=active Using Batt (Charge:90%) 600 secs\n2026-02-01 23:10:00 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity Using BATT (Charge:90%)").entries
        XCTAssertEqual(Archive.merge(stored: early, fresh: later), later)
    }

    func testMergeKeepsOldNightsAndRepeatsSafely() {
        let all = Archive.worthKeeping(LogParser.parse(ExampleLog.text).entries)
        let (old, recent) = (Array(all.prefix(12)), Array(all.suffix(from: 6)))
        XCTAssertEqual(Archive.merge(stored: old, fresh: recent), all)
        XCTAssertEqual(Archive.merge(stored: all, fresh: all), all)
        XCTAssertEqual(Archive.merge(stored: all, fresh: []), all)
    }

    func testMergeSurvivesAWrongClock() {
        let stored = Archive.worthKeeping(LogParser.parse(ExampleLog.text).entries)
        let fresh = LogParser.parse("2001-01-01 00:00:10 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity Using AC").entries
        XCTAssertEqual(Archive.merge(stored: stored, fresh: fresh).count, stored.count + 1)
    }

    func testArchiveGivesTheSameHistory() throws {
        let entries = Archive.worthKeeping(LogParser.parse(ExampleLog.text).entries)
        let restored = try Archive.decode(Archive.encode(entries))
        XCTAssertEqual(NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: restored))), example)
        XCTAssertThrowsError(try Archive.decode(Data("broken".utf8)))
    }

    // MARK: Reports

    private func report(_ format: ReportFormat, _ nights: [Night]) -> String {
        ReportWriter(format: format, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"))
            .write(nights.map(SleepCard.night)) { Advice.suggestions(for: $0, profile: nil) }
    }

    func testMarkdownReport() {
        let text = report(.markdown, example)
        XCTAssertTrue(text.hasPrefix("# Sleep report\n"))
        XCTAssertTrue(text.contains("- Lid closed: 23:04"))
        XCTAssertTrue(text.contains("- Battery: lost 15% (91% to 76%), 1.8% an hour (Medium)"))
        XCTAssertTrue(text.contains("- Battery: plugged in"))
        XCTAssertTrue(text.contains("### Settings to check"))
        XCTAssertTrue(text.contains("booked by dasd"))
    }

    func testPlainTextReport() {
        let text = report(.plainText, [example[0]])
        XCTAssertFalse(text.contains("#"))
        XCTAssertTrue(text.hasPrefix("SLEEP REPORT\n"))
        XCTAssertTrue(report(.plainText, []).contains("No sleep to report"))
    }

    func testDurations() {
        XCTAssertEqual(ReportWriter.duration(0), "0s")
        XCTAssertEqual(ReportWriter.duration(59), "59s")
        XCTAssertEqual(ReportWriter.duration(3600), "1h")
        XCTAssertEqual(ReportWriter.duration(30_058), "8h 20m")
    }
}
