#if os(macOS)
import XCTest
@testable import SleepCore

/// Compares the parsers with this Mac's own output. Reads only, unless a build machine
/// asks for the change tests.
final class LiveTests: XCTestCase {
    private func pmset(_ arguments: String...) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    func testHistoryCountsMatchThisMac() throws {
        let text = try pmset("-g", "log")
        let history = HistoryBuilder.build(from: text)
        for (kind, domain) in [(EventKind.sleep, "Sleep"), (.darkWake, "DarkWake"), (.fullWake, "Wake")] {
            // An independent count: date, time, zone, then the domain and a tab.
            let expected = text.split(whereSeparator: \.isNewline).filter {
                $0.range(of: "^[0-9-]{10} [0-9:]{8} [+-][0-9]{4} \(domain) *\t", options: .regularExpression) != nil
            }.count
            XCTAssertEqual(history.count(kind), expected, domain)
        }
        print("LIVE entries=\(history.entryCount) events=\(history.events.count) unrecognised=\(history.unrecognised.count)")
    }

    func testAskingForAllHistoryLosesNothing() throws {
        let recent = Archive.worthKeeping(LogParser.parse(try pmset("-g", "log")).entries)
        let all = Archive.worthKeeping(LogParser.parse(try pmset("-g", "log", "-all")).entries)
        XCTAssertGreaterThanOrEqual(all.count, recent.count)
        XCTAssertEqual(Archive.merge(stored: all, fresh: recent).count, all.count)
        print("LIVE kept recent=\(recent.count) all=\(all.count)")
    }

    func testEverySettingIsRead() throws {
        let text = try pmset("-g", "custom")
        let profiles = SettingsParser.parseProfiles(text)
        let expected = text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(" ") }.count
        XCTAssertFalse(profiles.isEmpty)
        XCTAssertEqual(profiles.map(\.settings.count).reduce(0, +), expected)
        print("LIVE settings: \(profiles.flatMap { p in p.settings.map { "\(p.source)/\($0.key)=\($0.value)" } })")
    }

    private func snapshot() throws -> SettingsSnapshot {
        SettingsSnapshot(profiles: SettingsParser.parseProfiles(try pmset("-g", "custom")),
                         sleepDisabled: SettingsParser.sleepDisabled(in: try pmset("-g")))
    }

    private func change(_ changes: [SettingChange]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", "/usr/bin/pmset"] + (try SettingCommand.arguments(for: changes))
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        // macOS stores settings a moment after the command returns.
        for _ in 0..<20 {
            let now = try snapshot()
            if changes.allSatisfy({ now.value($0.id) == $0.to }) { return }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// Really changes every setting this Mac offers, then undoes it. Only for throwaway build
    /// machines, so it does nothing unless asked.
    func testChangeAndUndoOnThisMac() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WAKE_TRACE_CHANGE_SETTINGS"] == "1")
        let before = try snapshot()
        var changes: [SettingChange] = []
        for scope in [SettingScope.mains, .battery, .wholeMac] {
            for key in EditableSettings.Group.allCases.flatMap(EditableSettings.keys) {
                let id = SettingID(scope, key)
                if (scope == .wholeMac) != (key == EditableSettings.sleepDisabledKey) { continue }
                guard let old = before.value(id), let control = EditableSettings.control(for: key) else { continue }
                let new = switch control {
                case .onOff: old == "1" ? "0" : "1"
                case .minutes: old == "20" ? "21" : "20"
                case .choice: old == "3" ? "0" : "3"
                }
                changes.append(SettingChange(id, from: old, to: new))
            }
        }
        try change(changes)
        let changed = try snapshot()
        let kept = changes.filter { changed.value($0.id) == $0.to }
        print("LIVE changed \(kept.count) of \(changes.count): \(kept.map(\.id.key)) not kept: \(changes.filter { !kept.contains($0) }.map(\.id.key))")
        XCTAssertFalse(kept.isEmpty)

        var ledger = ChangeLedger()
        ledger.add(kept)
        try change(ledger.undoChanges(from: changed))
        // On Apple Silicon macOS itself drops its read-only "SleepServices" line once anything
        // is changed, and lists the rest in another order. Every value must be as it was.
        func comparable(_ snapshot: SettingsSnapshot) -> [String] {
            snapshot.profiles.flatMap { p in p.settings.filter { $0.key != "SleepServices" }.map { "\(p.source)/\($0.key)=\($0.value)" } }
                .sorted() + ["never sleep=\(snapshot.sleepDisabled)"]
        }
        XCTAssertEqual(comparable(try snapshot()), comparable(before))
    }

    func testSmartPowerNapOverrideOnThisMac() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WAKE_TRACE_CHANGE_SETTINGS"] == "1")
        func run(_ command: String) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            process.arguments = ["-n", "/bin/sh", "-c", command]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        func isOff() -> Bool { SmartPowerNap.isTurnedOff(FileManager.default.contents(atPath: SmartPowerNap.file)) }
        XCTAssertFalse(isOff())
        try run(SmartPowerNap.turnOffCommand)
        XCTAssertTrue(isOff())
        try run(SmartPowerNap.restoreCommand)
        XCTAssertFalse(isOff())
    }

    @discardableResult
    private func shell(_ command: String, asRoot: Bool = false) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: asRoot ? "/usr/bin/sudo" : "/bin/sh")
        process.arguments = (asRoot ? ["-n", "/bin/sh"] : []) + ["-c", command]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    func testCancelScheduledWakesOnThisMac() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WAKE_TRACE_CHANGE_SETTINGS"] == "1")
        func schedule() throws -> [ScheduledEvent] { SettingsParser.parseSchedule(try pmset("-g", "sched")) }
        for day in ["01", "02"] {
            XCTAssertEqual(try shell("/usr/bin/pmset schedule wake '03/\(day)/30 03:00:00' 'night ledger-test'", asRoot: true), 0)
        }
        XCTAssertEqual(try shell("/usr/bin/pmset repeat wakeorpoweron MTWRF 07:00:00", asRoot: true), 0)
        Thread.sleep(forTimeInterval: 1)

        let mine = try schedule().filter { $0.text.contains("night ledger-test") }
        XCTAssertEqual(mine.count, 2)
        XCTAssertTrue(try schedule().contains(where: \.repeats))
        XCTAssertEqual(try shell(try XCTUnwrap(mine.first?.cancelCommand), asRoot: true), 0)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(try schedule().filter { $0.text.contains("night ledger-test") }.map(\.text), mine.dropFirst().map(\.text))

        try shell(ScheduledEvent.cancelAllCommand, asRoot: true)
        try shell(ScheduledEvent.cancelRepeatingCommand, asRoot: true)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(try schedule().contains { $0.repeats || $0.text.contains("night ledger-test") })
    }

    /// Uses a disk image in place of a real drive.
    func testDriveComesBackAndIsNeverForced() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WAKE_TRACE_CHANGE_SETTINGS"] == "1")
        let image = NSTemporaryDirectory() + "drive-\(UUID().uuidString).dmg"
        XCTAssertEqual(try shell("hdiutil create -size 20m -fs APFS -volname NLTest '\(image)' && hdiutil attach '\(image)'"), 0)
        defer { _ = try? shell("hdiutil detach -force /Volumes/NLTest; rm -f '\(image)'") }
        let file = "/Volumes/NLTest/note.txt"
        try "kept".write(toFile: file, atomically: true, encoding: .utf8)

        XCTAssertFalse(ExternalDrives.mounted().contains { $0.name == "NLTest" }, "Disk images are left alone in normal use")
        func drive() -> ExternalDrives.Volume? { ExternalDrives.mounted(includingDiskImages: true).first { $0.name == "NLTest" } }
        let volume = try XCTUnwrap(drive())

        let open = try XCTUnwrap(FileHandle(forReadingAtPath: file))
        let began = Date()
        XCTAssertFalse(ExternalDrives.unmount(volume, limit: 60), "A drive in use must stay")
        print("LIVE unmount in use: refused after \(Date().timeIntervalSince(began)) s")
        XCTAssertNotNil(drive())
        try open.close()

        let start = Date()
        let isGone = ExternalDrives.unmount(volume, limit: 60)
        print("LIVE unmount: \(isGone) after \(Date().timeIntervalSince(start)) s")
        if !isGone {
            // Still a failure, but show who refuses and whether it ever stops.
            try shell("""
                { sudo -n lsof /Volumes/NLTest | sed 's/^/LIVE unmount open: /'
                for i in $(seq 40); do diskutil unmount /Volumes/NLTest > /dev/null 2>&1 && echo "LIVE unmount worked $i s later" && break; sleep 1; done
                sudo -n log show --last 2m --info --debug --style compact --predicate 'process == "diskarbitrationd" OR eventMessage CONTAINS "NLTest"' \
                  | grep -iE "unmount|dissent|NLTest|busy" | cut -c1-300 | tail -60 | sed 's/^/LIVE unmount log: /'; } >&2
                """)
        }
        XCTAssertTrue(isGone)
        XCTAssertNil(drive())
        XCTAssertTrue(ExternalDrives.mount(volume))
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "kept")
    }
}
#endif
