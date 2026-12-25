import XCTest
@testable import SleepCore

final class PeriodTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2 // Monday
        return calendar
    }

    private func list(_ text: String, by length: Calendar.Component) -> [PeriodSummary] {
        let history = HistoryBuilder.build(from: text)
        return PeriodSummary.list(events: history.events, nights: NightBuilder.nights(in: history), by: length, calendar: calendar)
    }

    /// Eight hours of sleep that lose 4%, with one background wake of a minute.
    private func night(_ evening: String, _ small: String, _ morning: String) -> String {
        """
        \(evening) 23:00:00 +0000 Sleep               \tEntering Sleep state due to 'Clamshell Sleep' Using Batt (Charge:90%) 10800 secs
        \(small) 02:00:00 +0000 DarkWake            \tDarkWake from Deep Idle [CDN] : due to bluetooth-pcie Using BATT (Charge:88%) 60 secs
        \(small) 02:01:00 +0000 Sleep               \tEntering Sleep state due to 'Maintenance Sleep' Using Batt (Charge:88%) 17940 secs
        \(morning) 07:00:00 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to lidopen Using BATT (Charge:86%) 10 secs

        """
    }

    func testWeeksAndMonths() throws {
        // Two nights in one week, then one from Sunday 1 February into Monday 2 February.
        let log = night("2026-01-27", "2026-01-28", "2026-01-28") + night("2026-01-28", "2026-01-29", "2026-01-29")
            + night("2026-02-01", "2026-02-02", "2026-02-02")
        let weeks = list(log, by: .weekOfYear)
        XCTAssertEqual(weeks.map(\.span.start), ["2026-02-02T00:00:00Z", "2026-01-26T00:00:00Z"].map { ISO8601DateFormatter().date(from: $0) })
        // The third sleep had an hour on the Sunday, then seven hours and both its wakes on the Monday.
        XCTAssertEqual(weeks.map(\.secondsAsleep), [7 * 3600 - 60, 2 * (8 * 3600 - 60) + 3600])
        XCTAssertEqual(weeks.map(\.backgroundWakes), [1, 2])
        XCTAssertEqual(weeks.map(\.fullWakes), [1, 2])
        XCTAssertNil(weeks[0].percentPerHour)
        XCTAssertEqual(try XCTUnwrap(weeks[1].percentPerHour), 0.5, accuracy: 0.001)
        XCTAssertEqual(weeks[1].causes.first?.cause.title, "Bluetooth device")

        let months = list(log, by: .month)
        XCTAssertEqual(months.map(\.fullWakes), [1, 2])
        XCTAssertEqual(months.map(\.secondsAsleep), [8 * 3600 - 60, 2 * (8 * 3600 - 60)])
    }

    func testTotalsMatchTheHistory() {
        let history = HistoryBuilder.build(from: ExampleLog.text)
        for length in [Calendar.Component.weekOfYear, .month] {
            let found = list(ExampleLog.text, by: length)
            XCTAssertEqual(found.map(\.backgroundWakes).reduce(0, +), history.count(.darkWake))
            XCTAssertEqual(found.map(\.fullWakes).reduce(0, +), history.count(.fullWake))
            XCTAssertTrue(history.events.allSatisfy { event in found.filter { $0.contains(event.date) }.count == 1 })
        }
    }

    func testNothingRecorded() {
        XCTAssertTrue(list("", by: .month).isEmpty)
    }
}
