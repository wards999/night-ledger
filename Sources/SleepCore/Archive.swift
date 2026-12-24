import Foundation

/// Keeps sleep history after macOS has dropped it. The original log lines are stored, not
/// the conclusions, so better cause rules also improve old nights.
public enum Archive {
    /// Where the app keeps its files. It was called Night Ledger up to 0.4, so that folder is
    /// renamed the first time. If that fails, the old folder stays in use and nothing is lost.
    public static func folder(in base: URL) -> URL {
        let new = base.appending(path: "Wake Trace", directoryHint: .isDirectory)
        let old = base.appending(path: "Night Ledger", directoryHint: .isDirectory)
        let files = FileManager.default
        guard !files.fileExists(atPath: new.path), files.fileExists(atPath: old.path) else { return new }
        do {
            try files.moveItem(at: old, to: new)
            return new
        } catch {
            return old
        }
    }

    static let keptDomains: Set = ["Sleep", "Wake", "DarkWake", "Failure", "Wake Requests", "WakeDetails", "Start"]

    /// Sleeps and wakes, and the few lines that explain a night without sleep.
    public static func worthKeeping(_ entries: [LogEntry]) -> [LogEntry] {
        let awake = AwakeBuilder.linesToKeep(in: entries)
        return entries.enumerated().filter { keptDomains.contains($1.domain) || awake.contains($0) }.map(\.element)
    }

    private struct Key: Hashable {
        let date: Date, domain: String, message: String

        init(_ entry: LogEntry) {
            date = entry.date
            domain = entry.domain
            // macOS adds the duration later, once the next event has happened.
            message = entry.message
                .replacingOccurrences(of: #"\s*\d+ secs\b.*$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
    }

    /// Adds a fresh log to the stored one. Nothing stored is lost, even if macOS has
    /// cleared its log or the clock was wrong. Where both have a line, the fresh one wins.
    public static func merge(stored: [LogEntry], fresh: [LogEntry]) -> [LogEntry] {
        let fresh = worthKeeping(fresh)
        guard let earliest = fresh.map(\.date).min() else { return stored }
        let freshKeys = Set(fresh.map(Key.init))
        let kept = stored.filter { $0.date < earliest || !freshKeys.contains(Key($0)) }
        let all = (kept + fresh).enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
        // Again, because a request saved earlier may have a newer line now.
        return worthKeeping(all)
    }

    public static func encode(_ entries: [LogEntry]) throws -> Data { try JSONEncoder().encode(entries) }
    public static func decode(_ data: Data) throws -> [LogEntry] { try JSONDecoder().decode([LogEntry].self, from: data) }
}
