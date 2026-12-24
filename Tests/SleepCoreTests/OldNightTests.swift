import XCTest
@testable import SleepCore

final class OldNightTests: XCTestCase {
    /// One night a day from the start of 2025, with one background wake each.
    private func log(days: Int) -> [LogEntry] {
        let start = Date(timeIntervalSince1970: 1_735_772_400) // 1 January 2025, 23:00 UTC
        return (0..<days).flatMap { day -> [LogEntry] in
            let evening = start.addingTimeInterval(Double(day) * 86_400)
            return [
                LogEntry(date: evening, domain: "Sleep", message: "Entering Sleep state due to 'Clamshell Sleep' Using Batt (Charge:90%) 10 secs"),
                LogEntry(date: evening + 7200, domain: "DarkWake", message: "DarkWake from Deep Idle [CDN] : due to bluetooth-pcie Using BATT (Charge:88%) 5 secs"),
                LogEntry(date: evening + 28_800, domain: "Wake", message: "Wake from Deep Idle [CDNVA] : due to lidopen Using BATT (Charge:86%) 10 secs"),
            ]
        }
    }

    func testOnlyNightsOverAYearOldAreShortened() throws {
        let entries = log(days: 400)
        let now = try XCTUnwrap(entries.last?.date)
        let short = Archive.shorten(entries, older: [], now: now)
        XCTAssertEqual(short.entries.count + short.older.count * 3, entries.count) // Every night is in one or the other.
        XCTAssertEqual(short.entries.first?.domain, "Sleep") // And none is cut in two.
        XCTAssertEqual(short.older.count, 34)
        XCTAssertEqual(short.older.first?.summary, "lost 4% (90% to 86%), 0.5% an hour (Low), 1 background wake, mostly Bluetooth device")

        let again = Archive.shorten(short.entries, older: short.older, now: now)
        XCTAssertEqual(again.entries, short.entries)
        XCTAssertEqual(again.older, short.older)
        // macOS's own log can still hold old lines. They must not be counted twice.
        XCTAssertEqual(Archive.shorten(entries, older: short.older, now: now).older, short.older)
    }

    func testAYearOrLessIsLeftAlone() {
        let entries = log(days: 300)
        XCTAssertEqual(Archive.shorten(entries, older: [], now: entries[entries.count - 1].date).entries, entries)
        XCTAssertTrue(Archive.shorten([], older: [], now: Date()).entries.isEmpty)
    }

    func testAWrongClockCannotShortenEverything() {
        var entries = log(days: 100)
        let real = entries[entries.count - 1].date
        // The clock jumps ten years ahead for one night.
        entries.append(LogEntry(date: real + 3650 * 86_400, domain: "Sleep", message: "Entering Sleep state due to 'Idle Sleep' Using Batt (Charge:90%) 10 secs"))
        let short = Archive.shorten(entries, older: [], now: real + 3650 * 86_400)
        XCTAssertGreaterThanOrEqual(NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: short.entries))).count, 90)
    }

    func testSplitKeepsANightWhole() {
        let entries = log(days: 3)
        let middle = entries[3].date + 3600 // An hour into the second night.
        let (old, kept) = Archive.split(entries, at: middle)
        XCTAssertEqual(old, Array(entries.prefix(3)))
        XCTAssertEqual(kept, Array(entries.suffix(6)))
        XCTAssertEqual(Archive.split(entries, at: entries[0].date).kept, entries)
    }

    func testReadingSurvivesTheTripFromTheHelper() throws {
        let entries = log(days: 2)
        let sent = LogReading(entries: entries, unrecognised: ["odd"], older: Archive.summaries(of: entries), warning: "careful")
        let received = try JSONDecoder().decode(LogReading.self, from: JSONEncoder().encode(sent))
        XCTAssertEqual(received.entries, entries)
        XCTAssertEqual(received.older.count, 2)
        XCTAssertEqual(received.warning, "careful")
        XCTAssertNil(received.error)
    }
}
