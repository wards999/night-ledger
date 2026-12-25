import Foundation

/// The battery level between two moments when macOS recorded it.
public struct BatteryStretch: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        case asleep, awake
        /// Plugged in at either end, or the level rose. What happened in between isn't known.
        case charging
    }

    public let id: Int
    public let kind: Kind
    public let start: Date
    public internal(set) var end: Date
    public let from: Int
    public let to: Int

    public var hours: Double { end.timeIntervalSince(start) / 3600 }

    /// Oldest first. Time across a restart, or after sleep with no recorded end, is left out.
    public static func find(in history: SleepHistory, nights: [Night]) -> [BatteryStretch] {
        var nightOf: [Int: Int] = [:]
        for night in nights { for event in night.events { nightOf[event.id] = night.id } }
        var restarts = history.restarts.sorted()[...]
        var found: [BatteryStretch] = []
        var last: SleepEvent?

        for event in history.events where event.charge != nil {
            defer { last = event }
            guard let before = last, let from = before.charge, let to = event.charge, event.date > before.date else { continue }
            while let restart = restarts.first, restart <= before.date { restarts.removeFirst() }
            if let restart = restarts.first, restart < event.date { continue }

            let isAsleep = nightOf[before.id] != nil && nightOf[before.id] == nightOf[event.id]
            guard isAsleep || before.kind == .fullWake else { continue }
            // One point is allowed for rounding, as it is for a night.
            let isCharging = before.powerSource == "AC" || event.powerSource == "AC" || to > from + 1
            let kind: Kind = isCharging ? .charging : isAsleep ? .asleep : .awake

            // Many wakes at the same level would otherwise make hundreds of pieces of one flat line.
            if let previous = found.last, previous.kind == kind, previous.end == before.date,
               previous.from == previous.to, from == to, previous.to == from {
                found[found.count - 1].end = event.date
            } else {
                found.append(BatteryStretch(id: before.id, kind: kind, start: before.date, end: event.date, from: from, to: to))
            }
        }
        return found
    }
}

/// Average battery loss over a period.
public struct BatteryUse: Equatable, Sendable {
    /// Percent an hour across sleep of an hour or more on battery. Nil if there was none.
    public let asleepPerHour: Double?
    /// Percent an hour while in use on battery. Nil with under an hour of it.
    public let awakePerHour: Double?
    public let percentLostAsleep: Int
    public let sleeps: Int

    public init(stretches: [BatteryStretch], nights: [Night], since: Date) {
        let measured = nights.filter { $0.start >= since && $0.percentPerHour != nil }
        let hours = measured.compactMap(\.hours).reduce(0, +)
        percentLostAsleep = measured.compactMap(\.percentLost).reduce(0, +)
        sleeps = measured.count
        asleepPerHour = hours > 0 ? Double(percentLostAsleep) / hours : nil

        let awake = stretches.filter { $0.kind == .awake && $0.start >= since }
        let hoursAwake = awake.map(\.hours).reduce(0, +)
        awakePerHour = hoursAwake >= 1 ? Double(awake.map { max(0, $0.from - $0.to) }.reduce(0, +)) / hoursAwake : nil
    }

    /// How long a full battery would last asleep at this rate. Nil when nothing measurable was lost.
    public var hoursAsleepFromFull: Double? {
        asleepPerHour.flatMap { $0 > 0 ? 100 / $0 : nil }
    }
}
