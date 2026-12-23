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

public struct AvailableUpdate: Equatable, Sendable {
    public let version: String
    public let isTest: Bool
    public let url: URL
    /// 64 lowercase hex digits, worked out by GitHub when the file was uploaded.
    public let sha256: String
}

public enum UpdateResult: Equatable, Sendable {
    case noReleases
    case upToDate
    case available(AvailableUpdate)
}

public enum Updates {
    /// The full list, because GitHub's "latest" address leaves out test releases.
    public static let feed = URL(string: "https://api.github.com/repos/wards999/night-ledger/releases?per_page=20")!
    public static let page = URL(string: "https://github.com/wards999/night-ledger/releases")!
    /// Files are only ever downloaded from addresses that start like this.
    public static let downloads = "https://github.com/wards999/"

    /// The file each release must hold. scripts/build-app.sh names it.
    static func fileName(_ version: String) -> String { "SleepManager-\(version).dmg" }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let digest: String?
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    /// The newest release with a file that can be checked. Releases without one are never offered.
    public static func evaluate(_ reply: Data, current: AppVersion, downloads: String = Updates.downloads) throws -> UpdateResult {
        let releases = try JSONDecoder().decode([Release].self, from: reply)
            .filter { !$0.draft }
            .compactMap { release in AppVersion(release.tag_name).map { (version: $0, release: release) } }
        guard !releases.isEmpty else { return .noReleases }
        let updates = releases.filter { $0.version > current }.sorted { $0.version > $1.version }
        for (version, release) in updates {
            let name = version.description
            guard let file = release.assets.first(where: { $0.name == fileName(name) }),
                  file.browser_download_url.hasPrefix(downloads), let url = URL(string: file.browser_download_url),
                  let digest = file.digest?.lowercased(), digest.wholeMatch(of: #/sha256:[0-9a-f]{64}/#) != nil else { continue }
            return .available(AvailableUpdate(version: name, isTest: release.prerelease, url: url,
                                              sha256: String(digest.dropFirst("sha256:".count))))
        }
        return .upToDate
    }
}
