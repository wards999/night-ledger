import XCTest
@testable import SleepCore

final class AwakeTests: XCTestCase {
    private func parse(_ lines: [String]) -> [LogEntry] {
        LogParser.parse(lines.map { "2026-02-0" + $0 }.joined(separator: "\n")).entries
    }
    private func periods(_ lines: String...) -> [AwakePeriod] { AwakeBuilder.periods(in: parse(lines)) }
    private func screen(_ time: String, _ state: String) -> String {
        "\(time) +0000 Notification        \tDisplay is turned \(state)"
    }
    private func hold(_ time: String, _ process: String = "Player", age: String, id: Int = 1, _ action: String = "Summary",
                      type: String = "PreventUserIdleSystemSleep", reason: String = "Playing \"a film\" (HD)") -> String {
        "\(time) +0000 Assertions          \tPID 51(\(process)) \(action) \(type) \"\(reason)\" \(age)  id:0x0x10000000\(id) [System: PrevIdle]"
    }
    private func sleep(_ time: String, _ cause: String = "Idle Sleep") -> String {
        "\(time) +0000 Sleep               \tEntering Sleep state due to '\(cause)':TCPKeepAlive=active Using AC 10 secs"
    }
    private func wake(_ time: String, _ cause: String = "HID Activity", dark: Bool = false) -> String {
        "\(time) +0000 \(dark ? "DarkWake            \tDarkWake" : "Wake                \tWake") from Deep Idle [CDNVA] : due to \(cause) Using AC 10 secs"
    }

    func testNamesWhatKeptItAwake() throws {
        let found = periods(screen("1 23:00:00", "off"), hold("1 23:00:01", age: "02:00:00"), hold("2 04:00:00", age: "07:00:00"),
                            hold("2 04:00:00", "backupd", age: "00:30:00", id: 2), screen("2 05:00:00", "on"))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].seconds, 6 * 3600)
        XCTAssertEqual(found[0].holders.map(\.process), ["Player", "backupd"])
        // The request began before the screen went off: only the time inside the period counts.
        XCTAssertEqual(found[0].holders.map(\.seconds), [5 * 3600, 1800])
        XCTAssertEqual(found[0].holders[0].explanation, "Reason given: Playing \"a film\" (HD)")
        XCTAssertTrue(found[0].holders[1].explanation.contains("Time Machine"))
    }

    func testOverlappingRequestsAreCountedOnce() {
        let found = periods(screen("1 20:00:00", "off"), hold("1 22:00:00", age: "02:00:00"), hold("1 23:00:00", age: "02:00:00", id: 2),
                            screen("1 23:30:00", "on"))
        XCTAssertEqual(found[0].holders.map(\.seconds), [3 * 3600])
    }

    func testNormalUseAndNormalSleepAreNotReported() {
        // Slept a minute after the screen went off, then background wakes with the screen still off.
        XCTAssertTrue(periods(screen("1 23:00:00", "off"), hold("1 23:00:00", age: "00:10:00"), sleep("1 23:01:00"),
                              wake("2 01:00:00", dark: true), screen("2 01:00:01", "off"), hold("2 01:00:01", age: "00:00:10"),
                              sleep("2 01:00:30"), wake("2 07:00:00"), screen("2 07:00:01", "on")).isEmpty)
        // Screen on all day.
        XCTAssertTrue(periods(wake("1 08:00:00"), screen("1 08:00:01", "on"), hold("1 12:00:00", age: "04:00:00"), sleep("1 18:00:00")).isEmpty)
        // Under an hour.
        XCTAssertTrue(periods(screen("1 08:00:00", "off"), screen("1 08:59:59", "on")).isEmpty)
    }

    func testEndsWhenTheMacFinallySleeps() {
        let found = periods(screen("1 23:00:00", "off"), sleep("2 03:00:00"), wake("2 07:00:00"))
        XCTAssertEqual(found.map(\.seconds), [4 * 3600])
        XCTAssertTrue(found[0].holders.isEmpty)
    }

    func testABriefScreenDoesNotSplitTheNight() {
        let found = periods(screen("1 23:00:00", "off"), screen("2 01:00:00", "on"), screen("2 01:00:30", "off"), screen("2 07:00:00", "on"),
                            screen("2 09:00:00", "off"), screen("2 10:30:00", "on"))
        XCTAssertEqual(found.map(\.seconds), [8 * 3600, 5400])
    }

    func testTimeSwitchedOffIsNotCountedAsAwake() {
        let start = "2 09:00:00 +0000 Start               \tpowerd process is started"
        XCTAssertEqual(periods(screen("1 20:00:00", "off"), hold("1 22:00:00", age: "02:00:00"), start).map(\.seconds), [7200])
        XCTAssertTrue(periods(screen("1 20:00:00", "off"), start).isEmpty)
    }

    func testAPeriodStillGoingOnIsLeftOut() {
        XCTAssertTrue(periods(screen("1 20:00:00", "off"), hold("2 02:00:00", age: "06:00:00")).isEmpty)
    }

    func testRequestsThatDoNotStopSleepAreIgnored() {
        let found = periods(screen("1 20:00:00", "off"), hold("1 22:00:00", age: "02:00:00", type: "PreventUserIdleDisplaySleep"),
                            "1 22:00:00 +0000 Assertions          \tSummary- [System: PrevIdle kCPU] Using AC(Charge: 100)",
                            "1 22:00:00 +0000 Assertions          \tKernel Idle sleep preventers: -None-", screen("1 23:00:00", "on"))
        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found[0].holders.isEmpty)
    }

    func testSavedHistoryStaysSmallAndSaysTheSame() {
        var lines = [screen("1 00:00:00", "off")]
        for quarter in 1..<92 {
            let time = String(format: "%02d:%02d:00", quarter / 4, quarter % 4 * 15)
            lines.append(hold("1 " + time, age: time))
        }
        lines.append(screen("1 23:00:00", "on"))
        let all = parse(lines), kept = Archive.worthKeeping(all)
        XCTAssertEqual(kept.count, 3)
        XCTAssertEqual(AwakeBuilder.periods(in: kept), AwakeBuilder.periods(in: all))
        XCTAssertEqual(AwakeBuilder.periods(in: all)[0].holders[0].seconds, 22 * 3600 + 45 * 60)
        XCTAssertEqual(Archive.merge(stored: kept, fresh: all), kept)
        // macOS has since dropped the start of the night from its log.
        XCTAssertEqual(Archive.merge(stored: kept, fresh: Array(all.suffix(20))), kept)
    }

    func testAnEarlierSaveIsReplacedByTheWholeNight() {
        let early = parse([screen("1 20:00:00", "off"), hold("1 21:30:00", age: "01:30:00"), screen("1 21:40:00", "on")])
        let whole = parse([screen("1 20:00:00", "off"), hold("1 21:30:00", age: "01:30:00"), screen("1 21:40:00", "on"),
                           screen("1 21:41:00", "off"), hold("2 03:00:00", age: "07:00:00"), screen("2 04:00:00", "on")])
        let merged = Archive.merge(stored: Archive.worthKeeping(early), fresh: whole)
        XCTAssertEqual(merged, Archive.worthKeeping(whole))
        XCTAssertEqual(AwakeBuilder.periods(in: merged), AwakeBuilder.periods(in: whole))
    }

    // MARK: Woke straight away

    private func instant(_ lines: String...) -> [InstantWakes] {
        InstantWakes.find(in: NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: parse(lines)))))
    }

    func testRepeatedInstantWakesShareACard() {
        let found = instant(sleep("1 22:00:00"), wake("1 22:00:05", "XHC1 usb"), sleep("1 22:30:00"), wake("1 22:31:00", "XHC1 usb"),
                            sleep("2 03:00:00"), wake("2 03:00:05", "bluetooth-pcie"),
                            sleep("2 03:10:00"), wake("2 03:11:01", "XHC1 usb"))
        XCTAssertEqual(found.map(\.sleeps.count), [2, 1])
        XCTAssertEqual(found[0].causes.map(\.wakes), [2])
        XCTAssertEqual(found[0].causes[0].cause.title, "USB device")
    }

    func testOpeningTheLidAgainIsNotAFault() {
        XCTAssertTrue(instant(sleep("1 22:00:00", "Clamshell Sleep"), wake("1 22:00:20", "smc.sysState.Wake lidopen HID Activity")).isEmpty)
        XCTAssertTrue(instant(sleep("1 22:00:00"), wake("1 22:00:20", dark: true)).isEmpty)
    }

    // MARK: Cards and reports

    func testExampleShowsEveryKindOfCard() {
        let log = LogParser.parse(ExampleLog.text)
        let nights = NightBuilder.nights(in: HistoryBuilder.build(from: log))
        let cards = SleepCard.all(nights: nights, awake: AwakeBuilder.periods(in: log.entries), instant: InstantWakes.find(in: nights))
        XCTAssertEqual(cards.map { $0.id.prefix { $0 != " " } }, ["night", "night", "night", "night", "instant", "awake", "night"])
        XCTAssertEqual(Set(cards.map(\.id)).count, cards.count)

        let text = ReportWriter(format: .markdown, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"))
            .write(cards) { _ in [] }
        XCTAssertTrue(text.contains("- Screen off but Mac awake: 23:40 to 06:02 (6h 22m)"), text)
        XCTAssertTrue(text.contains("- Kept awake by Example Player for 6h 15m: Reason given: Playing a film"), text)
        XCTAssertTrue(text.contains("- Slept at 22:15, awake again 6s later: USB device"), text)
    }
}
