import XCTest
@testable import SleepCore

final class BatteryTests: XCTestCase {
    private func read(_ lines: [String]) -> (SleepHistory, [Night]) {
        let history = HistoryBuilder.build(from: lines.joined(separator: "\n"))
        return (history, NightBuilder.nights(in: history))
    }
    private func sleep(_ time: String, _ charge: Int, _ source: String = "Batt") -> String {
        "2026-02-0\(time):00 +0000 Sleep               \tEntering Sleep state due to 'Clamshell Sleep' Using \(source) (Charge:\(charge)%) 10 secs"
    }
    private func wake(_ time: String, _ charge: Int, _ source: String = "BATT", dark: Bool = false) -> String {
        "2026-02-0\(time):00 +0000 \(dark ? "DarkWake            \tDarkWake" : "Wake                \tWake") from Deep Idle [CDNVA] : due to lidopen Using \(source) (Charge:\(charge)%) 10 secs"
    }

    func testAsleepAwakeAndCharging() throws {
        let (history, nights) = read([
            sleep("1 00:00", 90), wake("1 04:00", 88, dark: true), sleep("1 04:01", 88), wake("1 08:00", 86), // Asleep: 4% in 8 hours.
            sleep("1 10:00", 66), wake("1 12:00", 66), // Awake: 20% in 2 hours. Then a nap that loses nothing.
            sleep("1 20:00", 95), // Charged since.
        ])
        let found = BatteryStretch.find(in: history, nights: nights)
        XCTAssertEqual(found.map(\.kind), [.asleep, .asleep, .asleep, .awake, .asleep, .charging])
        let use = BatteryUse(stretches: found, nights: nights, since: .distantPast)
        XCTAssertEqual(try XCTUnwrap(use.asleepPerHour), 0.4, accuracy: 0.001) // 4% in 10 hours.
        XCTAssertEqual(try XCTUnwrap(use.awakePerHour), 10, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(use.hoursAsleepFromFull), 250, accuracy: 0.1)
        XCTAssertEqual(use.sleeps, 2)
        XCTAssertNil(BatteryUse(stretches: found, nights: nights, since: .distantFuture).asleepPerHour)
    }

    func testDaysShareASleepAcrossMidnight() throws {
        let (history, nights) = read([
            wake("1 18:00", 90), sleep("1 20:00", 80), // Awake: 10% in 2 hours.
            wake("1 22:00", 79, dark: true), sleep("1 22:01", 79), // A background wake on the first day.
            wake("2 02:01", 75), // Asleep: 4% over 4 hours, half of it after midnight.
            sleep("2 03:00", 95), // Charged since.
        ])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let days = BatteryDay.list(BatteryStretch.find(in: history, nights: nights), nights: nights, calendar: calendar)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].end, days[1].id)
        XCTAssertEqual(days[0].awake, .init(percent: 10, seconds: 7200))
        XCTAssertEqual(days[0].asleep.percent, 3, accuracy: 0.02)
        XCTAssertEqual(days[1].asleep.percent, 2, accuracy: 0.02)
        XCTAssertEqual(days.map(\.backgroundWakes), [1, 0])
        XCTAssertEqual(days[1].charged, 20, accuracy: 0.001)
        XCTAssertEqual([days[0].from, days[1].to], [90, 95])
        XCTAssertEqual(days[0].to, days[1].from, accuracy: 0.001)
    }

    func testTodayIsAlwaysNamed() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func at(_ day: Int, _ hour: Double) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: day))).addingTimeInterval(hour * 3600)
        }
        // 9:00 on the 26th, before midday: the day used to have no name.
        let week = BatteryDay.labels(in: try at(19, 9)...at(26, 9), calendar: calendar)
        XCTAssertEqual(week.map { calendar.component(.day, from: $0) }, Array(19...26))
        XCTAssertEqual(week.first, try at(19, 16.5))
        XCTAssertEqual(week[1], try at(20, 12))
        XCTAssertEqual(week.last, try at(26, 4.5))
        // Late in the evening, only a sliver of the first day shows.
        let late = BatteryDay.labels(in: try at(19, 22)...at(26, 22), calendar: calendar)
        XCTAssertEqual(late.map { calendar.component(.day, from: $0) }, Array(20...26))
        // At midnight exactly, nothing of the new day shows yet.
        XCTAssertEqual(BatteryDay.labels(in: try at(19, 0)...at(26, 0), calendar: calendar).last, try at(25, 12))
        let month = BatteryDay.labels(in: try at(1, 9)...at(31, 9), every: 5, calendar: calendar)
        XCTAssertEqual(month.map { calendar.component(.day, from: $0) }, [6, 11, 16, 21, 26, 31])
    }

    func testFlatStretchesAreJoined() {
        let (history, nights) = read([
            sleep("1 00:00", 60), wake("1 01:00", 60, dark: true), sleep("1 01:01", 60),
            wake("1 02:00", 60, dark: true), sleep("1 02:01", 60), wake("1 03:00", 59),
        ])
        let found = BatteryStretch.find(in: history, nights: nights)
        XCTAssertEqual(found.map(\.to), [60, 59])
        XCTAssertEqual(found[0].end, history.events[4].date)
    }

    func testARestartIsShownButNotCounted() {
        let (history, nights) = read([
            wake("1 08:00", 80), "2026-02-01 09:00:00 +0000 Start               \tpowerd process is started", sleep("1 10:00", 70),
        ])
        let found = BatteryStretch.find(in: history, nights: nights)
        XCTAssertEqual(found.map(\.kind), [.unknown])
        XCTAssertNil(BatteryUse(stretches: found, nights: nights, since: .distantPast).awakePerHour)
    }

    func testAMissingWakeLeavesNoGapInTheLine() {
        // Asleep, a background wake, then a new sleep with the lid closed after a restart: no full wake was recorded.
        let (history, nights) = read([
            sleep("1 00:00", 80), wake("1 02:00", 80, dark: true), "2026-02-01 03:00:00 +0000 Start               \tpowerd process is started",
            sleep("1 05:00", 60), wake("1 09:00", 60),
        ])
        let found = BatteryStretch.find(in: history, nights: nights)
        XCTAssertEqual(found.map(\.kind), [.asleep, .unknown, .asleep])
        XCTAssertTrue(zip(found, found.dropFirst()).allSatisfy { $0.end == $1.start && $0.to == $1.from })
    }

    func testChartFitsSmallLosses() {
        XCTAssertEqual(BatteryUse.chartTop([0.1, 0.15]), 0.2)
        XCTAssertEqual(BatteryUse.chartTop([0.4]), 0.5)
        XCTAssertEqual(BatteryUse.chartTop([1.8, 2.8]), 3)
        XCTAssertEqual(BatteryUse.chartTop([6.2]), 7)
        XCTAssertEqual(BatteryUse.chartTop([]), 0.2)
    }

    func testMainsIsNeverCountedAsUse() {
        let (history, nights) = read([sleep("1 00:00", 100, "AC"), wake("1 08:00", 100, "AC"), sleep("1 10:00", 95)])
        let found = BatteryStretch.find(in: history, nights: nights)
        XCTAssertEqual(found.map(\.kind), [.charging, .charging])
        let use = BatteryUse(stretches: found, nights: nights, since: .distantPast)
        XCTAssertNil(use.asleepPerHour)
        XCTAssertNil(use.awakePerHour)
        XCTAssertNil(use.hoursAsleepFromFull)
    }
}
