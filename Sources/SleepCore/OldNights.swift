import Foundation

/// All that is kept of a night once its full detail is too old: one line.
public struct OldNight: Identifiable, Equatable, Codable, Sendable {
    public let start: Date
    public let end: Date
    public let summary: String
    public var id: Date { start }
}

extension Archive {
    /// Full detail is kept this long.
    public static let fullDetail: TimeInterval = 365 * 86_400
    /// Enough for the menu bar: the last sleep, the health check and what is usual.
    public static let recentDetail: TimeInterval = 40 * 86_400
    /// Never shortened, however old they look, in case the Mac's clock was wrong.
    static let alwaysKept = 90

    /// Splits a log in two without cutting through a night.
    public static func split(_ entries: [LogEntry], at cutoff: Date) -> (old: [LogEntry], kept: [LogEntry]) {
        guard let first = entries.first?.date, first < cutoff else { return ([], entries) }
        let nights = NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: entries)))
        let across = nights.first { $0.start < cutoff && ($0.events.last?.date ?? $0.start) >= cutoff }
        let edge = across?.start ?? cutoff
        return (entries.filter { $0.date < edge }, entries.filter { $0.date >= edge })
    }

    /// Replaces the detail of nights over a year old with one line each. `older` holds the lines
    /// already made. Making the same one again adds nothing.
    public static func shorten(_ entries: [LogEntry], older: [OldNight], now: Date) -> (entries: [LogEntry], older: [OldNight]) {
        guard let newest = entries.last?.date else { return (entries, older) }
        var cutoff = min(now, newest).addingTimeInterval(-fullDetail)
        guard let first = entries.first?.date, first < cutoff else { return (entries, older) }
        let nights = NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: entries)))
        if nights.count <= alwaysKept { return (entries, older) }
        cutoff = min(cutoff, nights[nights.count - alwaysKept].start)

        let (old, kept) = split(entries, at: cutoff)
        let known = Set(older.map(\.start))
        let new = summaries(of: old).filter { !known.contains($0.start) }
        return (kept, (older + new).sorted { $0.start < $1.start })
    }

    static func summaries(of entries: [LogEntry]) -> [OldNight] {
        let nights = NightBuilder.nights(in: HistoryBuilder.build(from: ParsedLog(entries: entries))).filter { !$0.isShort }
        return SleepCard.all(nights: nights, awake: AwakeBuilder.periods(in: entries), instant: []).compactMap { card in
            switch card {
            case .night(let night):
                guard let end = night.end else { return nil }
                let wakes = night.backgroundWakes.count
                var parts = [ReportWriter.battery(night), wakes == 1 ? "1 background wake" : "\(wakes) background wakes"]
                if let cause = night.causes.first?.cause.title { parts.append("mostly \(cause)") }
                parts += night.warnings.map { $0.rawValue.lowercased() }
                return OldNight(start: night.start, end: end, summary: parts.joined(separator: ", "))
            case .awake(let period):
                return OldNight(start: period.start, end: period.end,
                                summary: "didn't sleep" + (period.holders.first.map { ", kept awake by \($0.process)" } ?? ""))
            case .instant:
                return nil
            }
        }
    }
}

/// What the helper that reads the log hands back to the app.
public struct LogReading: Codable, Sendable {
    public var entries: [LogEntry]
    public var unrecognised: [String]
    public var older: [OldNight]
    public var warning: String?
    public var error: String?

    public init(entries: [LogEntry] = [], unrecognised: [String] = [], older: [OldNight] = [], warning: String? = nil, error: String? = nil) {
        (self.entries, self.unrecognised, self.older, self.warning, self.error) = (entries, unrecognised, older, warning, error)
    }
}
