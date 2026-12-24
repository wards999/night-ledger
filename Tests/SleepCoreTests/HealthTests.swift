import XCTest
@testable import SleepCore

final class HealthTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// One eight-hour night on battery for each loss, from 90%.
    private func nights(losing losses: [Int]) -> [Night] {
        let lines = losses.enumerated().flatMap { index, loss -> [String] in [
            String(format: "2026-02-%02d 23:00:00 +0000 ", index + 1) + "Sleep               \tEntering Sleep state due to 'Clamshell Sleep' Using Batt (Charge:90%) 10 secs",
            String(format: "2026-02-%02d 02:00:00 +0000 ", index + 2) + "DarkWake            \tDarkWake from Deep Idle [CDN] : due to bluetooth-pcie Using BATT (Charge:\(90 - loss)%) 5 secs",
            String(format: "2026-02-%02d 07:00:00 +0000 ", index + 2) + "Wake                \tWake from Deep Idle [CDNVA] : due to lidopen Using BATT (Charge:\(90 - loss)%) 10 secs",
        ] }
        return NightBuilder.nights(in: HistoryBuilder.build(from: lines.joined(separator: "\n")))
    }
    private func check(_ losses: [Int]) -> HealthCheck {
        HealthCheck.check(nights: nights(losing: losses), awake: [], instant: [], calendar: utc)
    }

    func testVerdicts() {
        XCTAssertEqual(check([]).detail, "0 of 3 days recorded.")
        XCTAssertEqual(check([30, 30]).level, .unknown)
        XCTAssertEqual(check([2, 2, 2]).detail, "No changes needed, going by the last 3 days recorded.")
        // One bad night is mentioned but isn't a problem.
        XCTAssertEqual(check([2, 30, 2]).level, .normal)
        XCTAssertTrue(check([2, 30, 2]).detail.contains("High battery drain on 1 of them"))
        XCTAssertEqual(check([2, 30, 2, 30]).level, .look)
        XCTAssertEqual(check([30, 30, 2, 30]).level, .wrong)
        XCTAssertEqual(check([30, 30, 2, 30]).detail, "High battery drain on 3 of the last 4 days recorded. Main cause: Bluetooth device.")
        // Medium drain never counts as more than worth a look.
        XCTAssertEqual(check([10, 10, 2]).level, .normal)
        XCTAssertEqual(check([10, 10, 10, 10]).level, .look)
    }

    func testOnlyTheLastSevenNightsCount() {
        let recovered = check([30, 30, 30, 2, 2, 2, 2, 2, 2, 2])
        XCTAssertEqual(recovered.level, .normal)
        XCTAssertEqual(recovered.detail, "No changes needed, going by the last 7 days recorded.")
        XCTAssertNil(recovered.card)
    }

    func testGoingBackToSleepIsNamed() {
        let events = HistoryBuilder.build(from: ExampleLog.text).events
        XCTAssertEqual(events.prefix(5).map(\.title), ["Went to sleep", "Background wake", "Went back to sleep", "Background wake", "Went back to sleep"])
    }

    func testExampleIsWorthALook() throws {
        let log = LogParser.parse(ExampleLog.text)
        let nights = NightBuilder.nights(in: HistoryBuilder.build(from: log))
        let found = HealthCheck.check(nights: nights, awake: AwakeBuilder.periods(in: log.entries),
                                      instant: InstantWakes.find(in: nights), calendar: utc)
        XCTAssertEqual(found.level, .look)
        XCTAssertEqual(found.detail, "High battery drain on 2 of the last 5 days recorded. Main cause: Keeping a connection alive. Also: got too hot.")
        XCTAssertEqual(found.card, SleepCard.night(try XCTUnwrap(nights.last)).id)
    }

    func testAMacSetNeverToSleepIsNotBlamed() {
        let log = LogParser.parse(ExampleLog.text)
        let awake = AwakeBuilder.periods(in: log.entries)
        XCTAssertEqual(awake.count, 1)
        let healthy = nights(losing: [2, 2, 2])
        let nightly = (0..<3).flatMap { _ in awake }
        let ignored = HealthCheck.check(nights: healthy, awake: nightly, instant: [], ignoringAwake: true, calendar: utc)
        XCTAssertEqual(ignored.level, .normal)
        XCTAssertTrue(ignored.detail.contains("set never to sleep"))
        // Several in one night are still one night.
        XCTAssertEqual(HealthCheck.check(nights: healthy, awake: nightly, instant: [], calendar: utc).level, .normal)
    }
}
