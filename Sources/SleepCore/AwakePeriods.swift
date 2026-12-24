import Foundation

/// A stretch when the screen was off for an hour or more but the Mac didn't sleep.
public struct AwakePeriod: Identifiable, Equatable, Sendable {
    /// Something that asked macOS to stay awake during it.
    public struct Holder: Identifiable, Equatable, Sendable {
        public let process: String
        /// What it is, in plain English, or the reason it gave.
        public let explanation: String
        public let seconds: Int
        public var id: String { process }
    }

    public static let shortest: TimeInterval = 3600

    public let start: Date
    public let end: Date
    /// Longest first. Empty when macOS recorded nothing, for example if sleep is switched off.
    public let holders: [Holder]
    public var id: Date { start }
    public var seconds: Int { Int(end.timeIntervalSince(start)) }
}

/// macOS logs the screen going off, then every request to stay awake at that moment and each
/// 15 minutes after. The screen being off is what separates "kept awake" from "in use".
public enum AwakeBuilder {
    /// A screen lit briefly, such as by a notification, doesn't split a period in two.
    static let briefly: TimeInterval = 120

    private struct Hold {
        let id: String, process: String, explanation: String, start: Date, end: Date
    }
    private struct Span {
        let start: Date
        var end: Date
        /// Position in the log of the last line about each request.
        var holds: [String: (index: Int, hold: Hold)] = [:]
        var screenLines: [Int]
    }

    public static func periods(in entries: [LogEntry]) -> [AwakePeriod] {
        spans(in: entries).map { span in
            let apps = Dictionary(grouping: span.holds.values.map(\.hold), by: \.process)
            let holders = apps.compactMap { process, holds -> AwakePeriod.Holder? in
                // Requests from one app can overlap, so count each moment once.
                var seconds = 0.0, reached = span.start
                for hold in holds.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
                    let from = max(hold.start, reached), to = min(hold.end, span.end)
                    if to > from { (seconds, reached) = (seconds + to.timeIntervalSince(from), to) }
                }
                guard seconds >= 60, let longest = holds.max(by: {
                    ($0.end.timeIntervalSince($0.start), $0.id) < ($1.end.timeIntervalSince($1.start), $1.id)
                }) else { return nil }
                return .init(process: process, explanation: longest.explanation, seconds: Int(seconds))
            }
            return AwakePeriod(start: span.start, end: span.end,
                               holders: holders.sorted { ($1.seconds, $0.process) < ($0.seconds, $1.process) })
        }
    }

    /// The lines worth saving: enough to work out the same periods again.
    static func linesToKeep(in entries: [LogEntry]) -> Set<Int> {
        spans(in: entries).reduce(into: []) { kept, span in
            kept.formUnion(span.screenLines)
            kept.formUnion(span.holds.values.map(\.index))
        }
    }

    private static func spans(in entries: [LogEntry]) -> [Span] {
        var found: [Span] = []
        var open: Span?
        var isAsleep = false
        /// The last span ended because the screen came on, and the Mac hasn't slept since.
        var canContinue = false

        func close(at end: Date) {
            guard var span = open else { return }
            span.end = end
            found.append(span)
            open = nil
        }

        for (index, entry) in entries.enumerated() {
            switch entry.domain {
            case "Notification" where entry.message.hasPrefix("Display is turned off"):
                guard !isAsleep, open == nil else { continue }
                if canContinue, let last = found.last, entry.date.timeIntervalSince(last.end) <= briefly {
                    open = found.removeLast()
                } else {
                    open = Span(start: entry.date, end: entry.date, screenLines: [])
                }
                open?.screenLines.append(index)
            case "Notification" where entry.message.hasPrefix("Display is turned on"):
                guard open != nil else { continue }
                open?.screenLines.append(index)
                close(at: entry.date)
                canContinue = true
            case "Assertions":
                guard open != nil, let hold = parse(entry) else { continue }
                open?.holds[hold.id] = (index, hold)
                open?.end = entry.date
            case "Sleep":
                close(at: entry.date)
                (isAsleep, canContinue) = (true, false)
            case "Wake":
                isAsleep = false
            case "Start":
                // The Mac may have been off for a while, so stop at the last sign of life.
                if let end = open?.end { close(at: end) }
                (isAsleep, canContinue) = (false, false)
            default:
                break
            }
        }
        // One still going on is left out: it isn't known yet how it ends.
        return found.filter { $0.end.timeIntervalSince($0.start) >= AwakePeriod.shortest }
    }

    // PID 210(coreaudiod) Summary PreventUserIdleSystemSleep "reason" 00:41:07  id:0x0x100000001 [System: PrevIdle]
    private static let pattern = try! NSRegularExpression(
        pattern: #"^PID (\d+)\((.*?)\) \w+ (\w+) (?:"(.*)")? ?(\d+):(\d\d):(\d\d) +id:(\S+)"#)

    /// Nil for lines that aren't about a request that stops the Mac sleeping.
    private static func parse(_ entry: LogEntry) -> Hold? {
        let text = entry.message
        guard text.hasPrefix("PID "),
              let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func part(_ number: Int) -> String {
            Range(match.range(at: number), in: text).map { String(text[$0]) } ?? ""
        }
        let age = (Int(part(5)) ?? 0) * 3600 + (Int(part(6)) ?? 0) * 60 + (Int(part(7)) ?? 0)
        guard let request = Blocker(id: 0, process: part(2), pid: Int(part(1)) ?? 0, type: part(3), reason: part(4), since: nil),
              request.effect == .system else { return nil }
        return Hold(id: "\(request.pid) \(part(8))", process: request.process, explanation: request.explanation,
                    start: entry.date.addingTimeInterval(-TimeInterval(age)), end: entry.date)
    }
}

/// Sleeps that ended by themselves within a minute, close together.
public struct InstantWakes: Identifiable, Equatable, Sendable {
    public static let longest: TimeInterval = 60

    /// Oldest first, never empty.
    public private(set) var sleeps: [Night]
    public var id: Int { sleeps[0].id }
    public var start: Date { sleeps[0].start }
    public var end: Date { sleeps.last?.end ?? start }
    /// What ended them, most frequent first.
    public var causes: [CauseTally] { CauseTally.tally(sleeps.compactMap(\.events.last)) }

    public static func find(in nights: [Night]) -> [InstantWakes] {
        nights.filter(\.wokeStraightAway).reduce(into: []) { found, sleep in
            if let last = found.last, sleep.start.timeIntervalSince(last.end) <= 3600 {
                found[found.count - 1].sleeps.append(sleep)
            } else {
                found.append(InstantWakes(sleeps: [sleep]))
            }
        }
    }
}

extension Night {
    /// Opening the lid or pressing the power button is a change of mind, not a fault.
    public var wokeStraightAway: Bool {
        guard let end, end.timeIntervalSince(start) <= InstantWakes.longest, let wake = events.last else { return false }
        return !["Lid opened", "Power button"].contains(wake.cause.title)
    }
}

/// Anything shown as a card on the Nights page.
public enum SleepCard: Identifiable, Equatable, Sendable {
    case night(Night), awake(AwakePeriod), instant(InstantWakes)

    public var start: Date {
        switch self {
        case .night(let night): night.start
        case .awake(let period): period.start
        case .instant(let wakes): wakes.start
        }
    }

    public var id: String {
        switch self {
        case .night(let night): "night \(night.id)"
        case .awake(let period): "awake \(period.start.timeIntervalSince1970)"
        case .instant(let wakes): "instant \(wakes.id)"
        }
    }

    /// Oldest first. Sleeps that ended straight away share a card, so they aren't listed twice.
    public static func all(nights: [Night], awake: [AwakePeriod], instant: [InstantWakes]) -> [SleepCard] {
        let listed = Set(instant.flatMap(\.sleeps).map(\.id))
        let cards = nights.filter { !listed.contains($0.id) }.map(SleepCard.night)
            + awake.map(SleepCard.awake) + instant.map(SleepCard.instant)
        return cards.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}
