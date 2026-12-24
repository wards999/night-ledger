import XCTest
@testable import SleepCore

final class LogTests: XCTestCase {
    private func event(_ line: String) throws -> SleepEvent {
        try XCTUnwrap(HistoryBuilder.build(from: line).events.first)
    }

    func testTimestampUsesItsOwnZone() throws {
        let (date, rest) = try XCTUnwrap(LogParser.splitTimestamp("2026-09-08 03:39:10 +0300 DarkWake"))
        XCTAssertEqual(date, ISO8601DateFormatter().date(from: "2026-09-08T00:39:10Z"))
        XCTAssertEqual(rest, " DarkWake")
        let leap = try XCTUnwrap(LogParser.splitTimestamp("2028-02-29 23:00:00 -0830 x"))
        XCTAssertEqual(leap.0, ISO8601DateFormatter().date(from: "2028-03-01T07:30:00Z"))
        XCTAssertNil(LogParser.splitTimestamp("2026-13-08 03:39:10 +0300 x"))
        XCTAssertNil(LogParser.splitTimestamp("08/09/2026 03:39:10 +0300 x"))
        XCTAssertNil(LogParser.splitTimestamp("2026-09-08"))
    }

    func testAppleSiliconDarkWake() throws {
        let wake = try event("2026-09-08 03:39:10 +0300 DarkWake            \tDarkWake from Deep Idle [CDNPB] : due to NUB.SPMI0Sw3IRQ nub-spmi0.0x02 rtc/Maintenance Using AC (Charge:79%) 21 secs   ")
        XCTAssertEqual(wake.kind, .darkWake)
        XCTAssertEqual(wake.rawCause, "NUB.SPMI0Sw3IRQ nub-spmi0.0x02 rtc/Maintenance")
        XCTAssertEqual(wake.cause.category, .timer)
        XCTAssertEqual(wake.powerSource, "AC")
        XCTAssertEqual(wake.charge, 79)
        XCTAssertEqual(wake.duration, 21)
    }

    func testIntelLidWake() throws {
        let wake = try event("2026-02-01 08:00:00 +0000 Wake                \tWake from Normal Sleep [CDNVA] : due to EC.LidOpen/Lid Open Using BATT (Charge:55%) 900 secs")
        XCTAssertEqual(wake.kind, .fullWake)
        XCTAssertEqual(wake.cause.title, "Lid opened")
        XCTAssertEqual(wake.powerSource, "Battery")
    }

    func testDarkWakeToFullWakeIsAFullWake() throws {
        let wake = try event("2026-02-01 08:00:00 +0000 Wake                \tDarkWake to FullWake from Deep Idle [CDNVA] : due to UserActivity Assertion Using BATT (Charge:55%)")
        XCTAssertEqual(wake.kind, .fullWake)
        XCTAssertEqual(wake.cause.category, .user)
        XCTAssertNil(wake.duration)
    }

    func testClamshellSleep() throws {
        let sleep = try event("2026-02-01 23:00:00 +0000 Sleep               \tEntering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:66%) 2 secs")
        XCTAssertEqual(sleep.rawCause, "Clamshell Sleep")
        XCTAssertTrue(sleep.isLidClose)
        XCTAssertEqual(sleep.charge, 66)
    }

    func testSpecificCauseBeatsChipName() {
        XCTAssertEqual(CauseRules.explain("smc.sysState.Wake wifibt E_RX_IP_PACKET ARPT/", kind: .darkWake).title, "Network traffic arrived")
        XCTAssertEqual(CauseRules.explain("bluetooth-pcie", kind: .darkWake).category, .bluetooth)
        XCTAssertEqual(CauseRules.explain("smc.sysState.Wake wifibt", kind: .darkWake).category, .network)
    }

    func testSensorChipWake() throws {
        let wake = try event("2026-12-24 08:48:32 +0000 DarkWake            \tDarkWake from Deep Idle [CDN] : due to AOP.OutboxNotEmpty AOP.MBIEndpoint.40 spu_queue_overflow_ep40/ Using BATT (Charge:60%) 6 secs")
        XCTAssertEqual(wake.kind, .darkWake)
        XCTAssertEqual(wake.cause.category, .system)
        XCTAssertEqual(wake.cause.title, "Sensor chip had data waiting")
        XCTAssertEqual(wake.duration, 6)
        // A clearer reason on the same line still wins.
        XCTAssertEqual(CauseRules.explain("AOP.OutboxNotEmpty lidopen", kind: .fullWake).title, "Lid opened")
    }

    func testUnknownCauseIsKept() throws {
        let wake = try event("2026-02-01 08:00:00 +0000 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to brand.new.thing Using BATT (Charge:55%) 3 secs")
        XCTAssertEqual(wake.cause.category, .unknown)
        XCTAssertEqual(wake.rawCause, "brand.new.thing")
    }

    func testMissingChargeSourceAndReason() throws {
        let noCharge = try event("2026-02-01 08:00:00 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity Using AC 60 secs")
        XCTAssertNil(noCharge.charge)
        XCTAssertEqual(noCharge.duration, 60)
        let noSource = try event("2026-02-01 08:00:00 +0000 Wake                \tWake from Deep Idle [CDNVA] : due to HID Activity 60 secs")
        XCTAssertEqual(noSource.rawCause, "HID Activity")
        XCTAssertEqual(noSource.duration, 60)
        let noReason = try event("2026-02-01 08:00:00 +0000 Wake                \tWake from Deep Idle [CDNVA]")
        XCTAssertNil(noReason.rawCause)
        XCTAssertEqual(noReason.cause.title, "No reason recorded")
    }

    func testCutOffLine() throws {
        let history = HistoryBuilder.build(from: "2026-02-01 08:00:00 +0000 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to rtc/Maint\n2026-02-01 08:")
        XCTAssertEqual(history.events.count, 1)
        XCTAssertTrue(history.events[0].rawMessage.hasSuffix("2026-02-01 08:"))
    }

    func testWrappedLineIsJoined() throws {
        let wake = try event("2026-02-01 08:00:00 +0000 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to rtc/Maintenance \n Using BATT (Charge:55%) 3 secs")
        XCTAssertEqual(wake.rawCause, "rtc/Maintenance")
        XCTAssertEqual(wake.charge, 55)
    }

    func testTabsTurnedIntoSpaces() throws {
        let wake = try event("2026-02-01 08:00:00 +0000 DarkWake DarkWake from Deep Idle [CDNP] : due to rtc/Maintenance Using BATT (Charge:55%) 3 secs")
        XCTAssertEqual(wake.kind, .darkWake)
        XCTAssertEqual(wake.cause.category, .timer)
    }

    func testUnfamiliarFormatIsReportedNotDropped() {
        let history = HistoryBuilder.build(from: "[08/Feb/2030] slept\n[08/Feb/2030] woke")
        XCTAssertTrue(history.events.isEmpty)
        XCTAssertEqual(history.unrecognised.count, 2)
    }

    func testEmptyLog() {
        XCTAssertEqual(HistoryBuilder.build(from: ""), SleepHistory())
    }

    func testExampleLog() throws {
        let history = HistoryBuilder.build(from: ExampleLog.text)
        XCTAssertEqual(history.count(.sleep), 27)
        XCTAssertEqual(history.count(.darkWake), 21)
        XCTAssertEqual(history.count(.fullWake), 7)
        XCTAssertTrue(history.unrecognised.isEmpty)

        let booked = try XCTUnwrap(history.events.first { $0.kind == .darkWake })
        XCTAssertEqual(booked.request, WakeRequest(process: "dasd", request: "SleepService", info: "com.apple.example.backup"))
        XCTAssertEqual(booked.wakeDetails, "DriverReason:rtc - DriverDetails:")
        XCTAssertEqual(history.events.filter { $0.request != nil }.count, 1)
        XCTAssertFalse(history.events.last!.rawMessage.contains("Assertion status"))
    }

    func testRequestIsNotCreditedWhenTheTimeIsWrong() {
        let history = HistoryBuilder.build(from: """
        2026-02-01 01:00:00 +0000 Wake Requests       \t[*process=dasd request=SleepService deltaSecs=7200 wakeAt=2026-02-01 03:00:00]
        2026-02-01 01:10:00 +0000 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to rtc/Maintenance Using BATT (Charge:55%) 3 secs
        """)
        XCTAssertNil(history.events[0].request)
    }

    func testInfoIsNotBorrowedFromAnotherRequest() throws {
        let entry = LogEntry(date: Date(), domain: "Wake Requests", message: #"[*process=powerd request=Maintenance deltaSecs=10 wakeAt=x] [process=dasd request=SleepService deltaSecs=20 wakeAt=y info="other"]"#)
        XCTAssertNil(try XCTUnwrap(HistoryBuilder.chosenRequest(in: entry)).request.info)
    }

    func testLargeLogIsQuick() {
        let line = "2026-02-01 08:00:00 +0000 Assertions          \tPID 1(x) Created PreventUserIdleSystemSleep \"y\" 00:00:00  id:0x1 [System: PrevIdle]\n"
        let text = String(repeating: line, count: 100_000)
        let start = Date()
        XCTAssertEqual(LogParser.parse(text).entries.count, 100_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }
}
