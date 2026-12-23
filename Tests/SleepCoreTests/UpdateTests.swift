import XCTest
@testable import SleepCore

final class UpdateTests: XCTestCase {
    private let current = AppVersion("0.2.1")!
    private let digest64 = String(repeating: "ab", count: 32)

    private func release(_ tag: String, draft: Bool = false, test: Bool = false, file: String? = nil,
                         url: String = "https://github.com/wards999/x/update.dmg", digest: String? = nil) -> String {
        let name = file ?? "SleepManager-\(tag.dropFirst()).dmg"
        return #"{"tag_name":"\#(tag)","draft":\#(draft),"prerelease":\#(test),"assets":[{"name":"\#(name)","browser_download_url":"\#(url)","digest":\#(digest ?? "\"sha256:\(digest64)\"")}]}"#
    }

    private func evaluate(_ releases: String...) throws -> UpdateResult {
        try Updates.evaluate(Data("[\(releases.joined(separator: ","))]".utf8), current: current)
    }

    private func update(_ version: String, test: Bool = false) -> UpdateResult {
        .available(AvailableUpdate(version: version, isTest: test, url: URL(string: "https://github.com/wards999/x/update.dmg")!, sha256: digest64))
    }

    func testVersionOrder() {
        XCTAssertLessThan(AppVersion("0.9")!, AppVersion("0.10")!)
        XCTAssertLessThan(AppVersion("v0.2.1")!, AppVersion("1.0")!)
        XCTAssertEqual(AppVersion("0.2"), AppVersion("v0.2.0"))
        for bad in ["", "v", "1..2", "1.x", "0.3-beta", "-1", "1.99999999999999999999"] {
            XCTAssertNil(AppVersion(bad), bad)
        }
    }

    func testNewestReleaseWinsWhateverTheOrder() throws {
        XCTAssertEqual(try evaluate(release("v0.3.0"), release("v0.10.0", test: true), release("v0.2.0")), update("0.10.0", test: true))
    }

    func testNothingNewer() throws {
        XCTAssertEqual(try evaluate(release("v0.2.1")), .upToDate)
        XCTAssertEqual(try evaluate(release("v0.1.0")), .upToDate)
    }

    func testDraftsAndOddTagsAreIgnored() throws {
        XCTAssertEqual(try evaluate(release("v9.0.0", draft: true), release("nightly")), .noReleases)
        XCTAssertEqual(try evaluate(), .noReleases)
    }

    /// Anything that can't be checked must never be installed.
    func testUncheckableFilesAreNeverOffered() throws {
        for bad in [release("v9.0.0", digest: "null"), release("v9.0.0", digest: "\"sha256:abc\""),
                    release("v9.0.0", digest: "\"md5:\(digest64)\""), release("v9.0.0", file: "Other-9.0.0.dmg"),
                    release("v9.0.0", url: "https://example.com/update.dmg"),
                    release("v9.0.0", url: "http://github.com/wards999/x/update.dmg")] {
            XCTAssertEqual(try evaluate(bad), .upToDate, bad)
            XCTAssertEqual(try evaluate(bad, release("v0.3.0")), update("0.3.0"), bad)
        }
    }

    func testUnexpectedReplyIsAnError() {
        XCTAssertThrowsError(try Updates.evaluate(Data(#"{"message":"Not Found"}"#.utf8), current: current))
    }

    func testDataFolderMovesToTheNewNameOnce() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? files.removeItem(at: base) }
        let old = base.appending(path: "Night Ledger"), new = base.appending(path: "Sleep Manager")
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("saved".utf8).write(to: old.appending(path: "history.json"))

        XCTAssertEqual(Archive.folder(in: base).lastPathComponent, "Sleep Manager")
        XCTAssertEqual(try Data(contentsOf: new.appending(path: "history.json")), Data("saved".utf8))
        XCTAssertFalse(files.fileExists(atPath: old.path))

        // An old copy run later must not replace what the new one has saved.
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        XCTAssertEqual(Archive.folder(in: base).lastPathComponent, "Sleep Manager")
        XCTAssertEqual(try Data(contentsOf: new.appending(path: "history.json")), Data("saved".utf8))
    }
}
