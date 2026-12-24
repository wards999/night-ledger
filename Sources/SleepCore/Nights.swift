import Foundation

public enum DrainRating: String, Sendable {
    case low = "Low", medium = "Medium", high = "High"

    /// Percent of battery per hour. A starting point, to be adjusted against real nights.
    public static let mediumFrom = 1.0
    public static let highFrom = 2.0

    public init(percentPerHour: Double) {
        self = percentPerHour >= Self.highFrom ? .high : percentPerHour >= Self.mediumFrom ? .medium : .low
    }

    public static let explanation = "Low is under 1% an hour, Medium is 1% to 2%, High is 2% or more."
}

/// How often one cause woke the Mac.
public struct CauseTally: Identifiable, Equatable, Sendable {
    public let cause: Cause
    public var wakes = 0
    public var secondsAwake = 0
    /// Processes macOS recorded as having booked these wakes.
    public var bookedBy: Set<String> = []
    public var id: String { cause.title }

    static func tally(_ wakes: [SleepEvent]) -> [CauseTally] {
        var found: [String: CauseTally] = [:]
        for wake in wakes {
            var tally = found[wake.cause.title] ?? CauseTally(cause: wake.cause)
            tally.wakes += 1
            tally.secondsAwake += wake.duration ?? 0
            if let process = wake.request?.process { tally.bookedBy.insert(process) }
            found[wake.cause.title] = tally
        }
        return found.values.sorted {
            ($1.wakes, $1.secondsAwake, $0.id) < ($0.wakes, $0.secondsAwake, $1.id)
        }
    }
}

/// One stretch of sleep, from falling asleep to the next full wake.
/// Background wakes in between belong to it.
public struct Night: Identifiable, Equatable, Sendable {
    public enum Battery: Equatable, Sendable {
        /// Ran on battery throughout.
        case drained(from: Int, to: Int)
        case onMains
        /// Changed between battery and mains, or gained charge, so a loss can't be worked out.
        case charged
        case unknown
    }

    /// Everything from the first sleep up to and including the full wake, if there was one.
    public let events: [SleepEvent]
    public var id: Int { events[0].id }
    public var start: Date { events[0].date }
    /// Nil when the log stops, or the Mac restarted, before it woke fully.
    public var end: Date? { events.last.flatMap { $0.kind == .fullWake ? $0.date : nil } }
    public var isLidClose: Bool { events[0].isLidClose }
    public var backgroundWakes: [SleepEvent] { events.filter { $0.kind == .darkWake } }

    public var hours: Double? { end.map { $0.timeIntervalSince(start) / 3600 } }
    /// Under an hour: too short for the battery figure to mean much.
    public var isShort: Bool { hours.map { $0 < 1 } ?? false }

    public var battery: Battery {
        let sources = Set(events.compactMap(\.powerSource))
        if sources == ["AC"] { return .onMains }
        if sources.count > 1 { return .charged }
        let charges = events.compactMap(\.charge)
        guard sources == ["Battery"], end != nil, let first = events[0].charge, let last = events.last?.charge,
              events.count > 1 else { return .unknown }
        // Plugged in and unplugged again between two events. One point is allowed for rounding.
        if zip(charges, charges.dropFirst()).contains(where: { $1 > $0 + 1 }) { return .charged }
        return .drained(from: first, to: min(first, last))
    }

    /// Woke again and again, seconds apart: 20 background wakes or more inside ten minutes.
    public var wokeConstantly: Bool {
        let times = backgroundWakes.map(\.date)
        return zip(times, times.dropFirst(19)).contains { $1.timeIntervalSince($0) <= 600 }
    }

    public var percentLost: Int? {
        if case .drained(let from, let to) = battery { from - to } else { nil }
    }

    public var percentPerHour: Double? {
        guard let percentLost, let hours, hours >= 1 else { return nil }
        return Double(percentLost) / hours
    }

    public var rating: DrainRating? { percentPerHour.map(DrainRating.init) }
    /// Most frequent first.
    public var causes: [CauseTally] { CauseTally.tally(backgroundWakes) }
    public var secondsAwake: Int { backgroundWakes.compactMap(\.duration).reduce(0, +) }
}

public enum NightBuilder {
    /// Oldest first.
    public static func nights(in history: SleepHistory) -> [Night] {
        var nights: [Night] = []
        var open: [SleepEvent] = []
        var restarts = history.restarts.sorted()[...]

        func close() {
            if !open.isEmpty { nights.append(Night(events: open)) }
            open = []
        }

        for event in history.events {
            while let restart = restarts.first, restart <= event.date {
                if let start = open.first, restart >= start.date { close() }
                restarts.removeFirst()
            }
            if open.isEmpty && event.kind != .sleep { continue }
            open.append(event)
            if event.kind == .fullWake { close() }
        }
        close()
        return nights
    }
}

/// A cause added up across several nights.
public struct RepeatCause: Identifiable, Equatable, Sendable {
    public let tally: CauseTally
    public let nightsSeen: Int
    public let nightsTotal: Int
    public var id: String { tally.id }

    /// Seen on at least three nights, and on at least half of them.
    public var isRepeatOffender: Bool { nightsSeen >= 3 && nightsSeen * 2 >= nightsTotal }

    public static func find(in nights: [Night]) -> [RepeatCause] {
        CauseTally.tally(nights.flatMap(\.backgroundWakes)).map { tally in
            RepeatCause(tally: tally,
                        nightsSeen: nights.filter { $0.causes.contains { $0.id == tally.id } }.count,
                        nightsTotal: nights.count)
        }
        .sorted { ($1.nightsSeen, $1.tally.wakes, $0.id) < ($0.nightsSeen, $0.tally.wakes, $1.id) }
    }
}
