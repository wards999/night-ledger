import XCTest
@testable import SleepCore

final class ChangeTests: XCTestCase {
    private let womp = SettingID(.battery, "womp")
    private func snapshot(womp value: String) -> SettingsSnapshot {
        SettingsSnapshot(profiles: [PowerProfile(source: "Battery Power", settings: [PowerSetting(key: "womp", value: value)])])
    }

    func testOneCommandCoversEveryChange() throws {
        XCTAssertEqual(try SettingCommand.arguments(for: [
            SettingChange(SettingID(.mains, "sleep"), from: "10", to: "0"),
            SettingChange(womp, from: "1", to: "0"),
            SettingChange(SettingID(.wholeMac, "disablesleep"), from: "0", to: "1"),
            SettingChange(SettingID(.battery, "tcpkeepalive"), from: "1", to: "0"),
        ]), ["-a", "disablesleep", "1", "-b", "tcpkeepalive", "0", "womp", "0", "-c", "sleep", "0"])
    }

    func testUnsafeValuesNeverReachTheCommand() {
        let bad: [(SettingID, String)] = [
            (womp, "2"), (womp, "0; rm -rf /"), (womp, " 0"), (womp, "-1"), (womp, "+1"), (womp, "٠"), (womp, ""),
            (SettingID(.battery, "sleep"), "10001"), (SettingID(.battery, "hibernatemode"), "1"),
            (SettingID(.battery, "networkoversleep"), "0"), (SettingID(.battery, "restoredefaults"), "0"),
            (SettingID(.battery, "womp 0; reboot"), "0"),
            (SettingID(.battery, "disablesleep"), "1"), (SettingID(.wholeMac, "womp"), "0"),
        ]
        for (id, value) in bad {
            XCTAssertThrowsError(try SettingCommand.arguments(for: [SettingChange(id, from: "1", to: value)]), "\(id.key)=\(value)")
        }
        XCTAssertThrowsError(try SettingCommand.arguments(for: []))
        let twice = SettingChange(womp, from: "1", to: "0")
        XCTAssertThrowsError(try SettingCommand.arguments(for: [twice, twice]))
    }

    func testUndoGoesBackToTheFirstValue() {
        let timer = SettingID(.battery, "sleep")
        var ledger = ChangeLedger()
        ledger.add([SettingChange(timer, from: "7", to: "10")])
        ledger.add([SettingChange(timer, from: "10", to: "30")])
        XCTAssertEqual(ledger.undoable, [.init(id: timer, original: "7", lastSet: "30")])
        ledger.add([SettingChange(timer, from: "30", to: "7")])
        XCTAssertTrue(ledger.undoable.isEmpty)
        // A later change starts again from the value at that time.
        ledger.add([SettingChange(timer, from: "12", to: "15")])
        XCTAssertEqual(ledger.undoable.first?.original, "12")
    }

    func testUndoUsesWhatTheMacReportsNow() {
        var ledger = ChangeLedger()
        ledger.add([SettingChange(womp, from: "1", to: "0")])
        XCTAssertEqual(ledger.undoChanges(from: snapshot(womp: "0")), [SettingChange(womp, from: "0", to: "1")])
        XCTAssertTrue(ledger.undoChanges(from: snapshot(womp: "1")).isEmpty)
        XCTAssertTrue(ledger.undoChanges(from: SettingsSnapshot()).isEmpty)
    }

    func testLedgerSurvivesSaving() throws {
        var ledger = ChangeLedger()
        ledger.add([SettingChange(womp, from: "1", to: "0")])
        XCTAssertEqual(try JSONDecoder().decode(ChangeLedger.self, from: JSONEncoder().encode(ledger)), ledger)
    }

    func testRiskyChangesCarryAWarning() {
        for (id, value) in [(SettingID(.battery, "tcpkeepalive"), "0"), (SettingID(.battery, "sleep"), "0"),
                            (SettingID(.battery, "hibernatemode"), "0"), (SettingID(.wholeMac, "disablesleep"), "1")] {
            XCTAssertNotNil(SettingChange(id, from: "", to: value).warning, id.key)
        }
        XCTAssertNil(SettingChange(womp, from: "1", to: "0").warning)
    }

    func testEveryEditableSettingIsDescribed() {
        for group in EditableSettings.Group.allCases {
            for key in EditableSettings.keys(in: group) { XCTAssertTrue(SettingInfo.isKnown(key), key) }
        }
    }

    func testAdviceOffersAFixOnlyWhenTheSettingIsOn() {
        let night = NightBuilder.nights(in: HistoryBuilder.build(from: ExampleLog.text))[2]
        func fixes(_ value: String) -> [SettingChange] {
            Advice.suggestions(for: night, profile: snapshot(womp: value).profiles[0]).compactMap(\.fix)
        }
        XCTAssertEqual(fixes("1"), [SettingChange(womp, from: "1", to: "0")])
        XCTAssertTrue(fixes("0").isEmpty)
        XCTAssertTrue(Advice.suggestions(for: night, profile: nil).allSatisfy { $0.fix == nil })
    }
}
