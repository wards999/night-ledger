#if os(macOS)
import XCTest
@testable import SleepCore

/// Compares the parsers with this Mac's own output. Reads only; changes nothing.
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
}
#endif
