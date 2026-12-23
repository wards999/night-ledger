import XCTest
@testable import SleepCore

final class SleepSwitchTests: XCTestCase {
    private var on: Bool? = true
    private var owed = false
    private var works = true
    private var radio: SleepSwitch {
        SleepSwitch(isOn: { self.on }, set: { if self.works { self.on = $0 } }, owed: { self.owed }, setOwed: { self.owed = $0 })
    }

    func testOffForSleepAndBackOnAfter() {
        radio.beforeSleep()
        XCTAssertEqual(on, false)
        XCTAssertTrue(radio.restore())
        XCTAssertEqual(on, true)
        XCTAssertFalse(owed)
    }

    func testLeftOffIfTheUserHadItOff() {
        on = false
        radio.beforeSleep()
        XCTAssertTrue(radio.restore())
        XCTAssertEqual(on, false)
    }

    func testKeepsTryingUntilItIsBackOn() {
        radio.beforeSleep()
        works = false
        XCTAssertFalse(radio.restore())
        XCTAssertTrue(owed)
        works = true
        XCTAssertTrue(radio.restore())
        XCTAssertEqual(on, true)
    }

    func testMissingHardwareIsLeftAlone() {
        on = nil
        radio.beforeSleep()
        XCTAssertFalse(owed)
    }

    func testSmartPowerNapState() throws {
        func plist(_ value: Any) throws -> Data { try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0) }
        XCTAssertTrue(SmartPowerNap.isTurnedOff(try plist(["CoreSmartPowerNap": ["Enabled": false]])))
        XCTAssertFalse(SmartPowerNap.isTurnedOff(try plist(["CoreSmartPowerNap": ["Enabled": true]])))
        XCTAssertFalse(SmartPowerNap.isTurnedOff(try plist(["Other": ["Enabled": false]])))
        XCTAssertFalse(SmartPowerNap.isTurnedOff(Data("broken".utf8)))
        XCTAssertFalse(SmartPowerNap.isTurnedOff(nil))
    }
}
