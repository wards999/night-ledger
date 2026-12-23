import XCTest
@testable import SleepCore

final class UpdateTests: XCTestCase {
    private let current = AppVersion("0.2.1")!

    private func reply(_ releases: (tag: String, draft: Bool, test: Bool)...) -> Data {
        Data(("[" + releases.map { #"{"tag_name":"\#($0.tag)","draft":\#($0.draft),"prerelease":\#($0.test),"html_url":"x"}"# }
            .joined(separator: ",") + "]").utf8)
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
        XCTAssertEqual(try Updates.evaluate(reply(("v0.3.0", false, false), ("v0.10.0", false, true), ("v0.2.0", false, false)), current: current),
                       .available(version: "0.10.0", isTest: true))
    }

    func testNothingNewer() throws {
        XCTAssertEqual(try Updates.evaluate(reply(("v0.2.1", false, false)), current: current), .upToDate)
        XCTAssertEqual(try Updates.evaluate(reply(("v0.1.0", false, false)), current: current), .upToDate)
    }

    func testDraftsAndOddTagsAreIgnored() throws {
        XCTAssertEqual(try Updates.evaluate(reply(("v9.0.0", true, false), ("nightly", false, false)), current: current), .noReleases)
        XCTAssertEqual(try Updates.evaluate(reply(), current: current), .noReleases)
    }

    func testUnexpectedReplyIsAnError() {
        XCTAssertThrowsError(try Updates.evaluate(Data(#"{"message":"Not Found"}"#.utf8), current: current))
    }
}
