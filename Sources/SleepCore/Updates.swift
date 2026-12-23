import Foundation

/// A dotted version such as 0.2.1. A leading "v" is allowed; anything else isn't.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    let parts: [Int]

    public init?(_ text: String) {
        let body = text.lowercased().hasPrefix("v") ? text.dropFirst() : text[...]
        let pieces = body.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { piece in piece.allSatisfy(\.isASCII) && piece.allSatisfy(\.isNumber) ? Int(piece) : nil }
        guard !numbers.isEmpty, numbers.count == pieces.count else { return nil }
        parts = numbers
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    private func part(_ index: Int) -> Int { index < parts.count ? parts[index] : 0 }

    /// Missing parts count as zero, so 0.2 equals 0.2.0.
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for index in 0..<max(a.parts.count, b.parts.count) where a.part(index) != b.part(index) {
            return a.part(index) < b.part(index)
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

public enum UpdateResult: Equatable, Sendable {
    case noReleases
    case upToDate
    case available(version: String, isTest: Bool)
}

public enum Updates {
    /// The full list, because GitHub's "latest" address leaves out test releases.
    public static let feed = URL(string: "https://api.github.com/repos/wards999/night-ledger/releases?per_page=20")!
    /// Always this page. Addresses in GitHub's reply are never opened.
    public static let page = URL(string: "https://github.com/wards999/night-ledger/releases")!

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    public static func evaluate(_ reply: Data, current: AppVersion) throws -> UpdateResult {
        let releases = try JSONDecoder().decode([Release].self, from: reply)
            .filter { !$0.draft }
            .compactMap { release in AppVersion(release.tag_name).map { (version: $0, isTest: release.prerelease) } }
        guard let newest = releases.max(by: { $0.version < $1.version }) else { return .noReleases }
        return newest.version > current
            ? .available(version: newest.version.description, isTest: newest.isTest) : .upToDate
    }
}
