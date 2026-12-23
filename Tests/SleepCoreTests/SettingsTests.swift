import AppKit
import XCTest
@testable import SleepCore

final class SettingsTests: XCTestCase {
    private let custom = """
    Battery Power:
     Sleep On Power Button 1
     standby              1
     hibernatefile        /var/vm/sleep image
     powernap             1
     displaysleep         2
     sleep                1
     highstandbythreshold 50
     brandnewsetting      7
    AC Power:
     womp                 1
     sleep                0
     powermode            2
    """

    func testProfiles() {
        let profiles = SettingsParser.parseProfiles(custom)
        XCTAssertEqual(profiles.map(\.source), ["Battery Power", "AC Power"])
        XCTAssertEqual(profiles[0].settings.count, 8)
        XCTAssertEqual(profiles[0].value("Sleep On Power Button"), "1")
        XCTAssertEqual(profiles[0].value("hibernatefile"), "/var/vm/sleep image")
        XCTAssertEqual(profiles[0].value("highstandbythreshold"), "50")
        XCTAssertEqual(profiles[0].value("brandnewsetting"), "7")
        XCTAssertEqual(profiles[1].value("sleep"), "0")
        XCTAssertNil(profiles[1].value("displaysleep"))
    }

    func testDisplayValues() {
        XCTAssertEqual(SettingInfo.display(PowerSetting(key: "sleep", value: "0")), "Never")
        XCTAssertEqual(SettingInfo.display(PowerSetting(key: "displaysleep", value: "1")), "1 minute")
        XCTAssertEqual(SettingInfo.display(PowerSetting(key: "womp", value: "1")), "On")
        XCTAssertEqual(SettingInfo.display(PowerSetting(key: "womp", value: "9")), "9")
        XCTAssertEqual(SettingInfo.display(PowerSetting(key: "powermode", value: "2")), "High Power")
        XCTAssertEqual(SettingInfo.describe("brandnewsetting").name, "brandnewsetting")
    }

    func testEmptyAndGarbage() {
        XCTAssertTrue(SettingsParser.parseProfiles("").isEmpty)
        XCTAssertTrue(SettingsParser.parseProfiles(" sleep 1\nnonsense").isEmpty)
    }

    func testSleepDisabled() {
        XCTAssertTrue(SettingsParser.sleepDisabled(in: "System-wide power settings:\n SleepDisabled\t\t1\n"))
        XCTAssertFalse(SettingsParser.sleepDisabled(in: "System-wide power settings:\n SleepDisabled\t\t0\n"))
        XCTAssertFalse(SettingsParser.sleepDisabled(in: ""))
    }

    func testSchedule() {
        let events = SettingsParser.parseSchedule("""
        Repeating power events:
          wakepoweron at 7:00AM weekdays only
        Scheduled power events:
         [0]  wake at 02/01/2026 03:00:00 by 'com.apple.alarm.user-visible-example' User visible: true
        """)
        XCTAssertEqual(events.count, 2)
        XCTAssertTrue(events[0].repeats)
        XCTAssertFalse(events[1].repeats)
        XCTAssertTrue(events[1].text.hasPrefix("wake at"))
        XCTAssertTrue(SettingsParser.parseSchedule("No scheduled events.").isEmpty)
    }

    func testCancelCommandOnlyTakesPlainEvents() {
        func command(_ text: String, repeats: Bool = false) -> String? {
            ScheduledEvent(id: 0, text: text, repeats: repeats).cancelCommand
        }
        XCTAssertEqual(command("wake at 02/01/2026 03:00:00 by 'com.apple.alarm.x-1' User visible: true"),
                       "/usr/bin/pmset schedule cancel wake '02/01/26 03:00:00' 'com.apple.alarm.x-1'")
        XCTAssertEqual(command("wakeorpoweron at 02/01/26 03:00:00 by 'My App'"),
                       "/usr/bin/pmset schedule cancel wakeorpoweron '02/01/26 03:00:00' 'My App'")
        XCTAssertNil(command("wake at 02/01/2026 03:00:00 by 'a'; reboot; ''"))
        XCTAssertNil(command("wake at 02/01/2026 03:00:00 by '$(reboot)'"))
        XCTAssertNil(command("wake at 02/01/2026 03:00:00 by 'a\" & x'"))
        XCTAssertNil(command("wake at 02/01/2026 03:00:00"))
        XCTAssertNil(command("cancelall at 02/01/2026 03:00:00 by 'a'"))
        XCTAssertNil(command("wake at 7:00AM weekdays only", repeats: true))
    }

    func testBlockers() {
        XCTAssertEqual(Blocker.effect(of: "PreventUserIdleSystemSleep"), .system)
        XCTAssertEqual(Blocker.effect(of: "PreventUserIdleDisplaySleep"), .display)
        XCTAssertNil(Blocker(id: 0, process: "WindowServer", pid: 1, type: "UserIsActive", reason: "", since: nil))
    }

    func testEverySettingHasARealIcon() {
        for (key, info) in SettingInfo.known {
            XCTAssertNotNil(NSImage(systemSymbolName: info.icon, accessibilityDescription: nil), "\(key): \(info.icon)")
        }
        XCTAssertNotNil(NSImage(systemSymbolName: SettingInfo.describe("new").icon, accessibilityDescription: nil))
    }
}
