import Foundation

/// The battery level between two moments when macOS recorded it.
public struct BatteryStretch: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        case asleep, awake
        /// Plugged in at either end, or the level rose. What happened in between isn't known.
        case charging
        /// The Mac restarted, or macOS didn't record it waking. Shown, but never counted.
        case unknown
    }

    public let id: Int
    public let kind: Kind
    public let start: Date
    public internal(set) var end: Date
    public let from: Int
    public let to: Int

    public var hours: Double { end.timeIntervalSince(start) / 3600 }

    /// The level part way through, taken as a straight line.
    public func level(at date: Date) -> Double {
        let part = date.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))
        return Double(from) + Double(to - from) * min(1, max(0, part))
    }

    /// Oldest first, with no gaps between one recorded level and the next.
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
            let hasRestart = restarts.first.map { $0 < event.date } ?? false
            let isAsleep = nightOf[before.id] != nil && nightOf[before.id] == nightOf[event.id]
            // One point is allowed for rounding, as it is for a night.
            let isCharging = before.powerSource == "AC" || event.powerSource == "AC" || to > from + 1
            let kind: Kind = isCharging ? .charging : hasRestart ? .unknown : isAsleep ? .asleep
                : before.kind == .fullWake ? .awake : .unknown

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

/// What the battery did in one calendar day. A stretch that crosses midnight is shared by time.
public struct BatteryDay: Identifiable, Equatable, Sendable {
    /// Percent and time on battery.
    public struct Use: Equatable, Sendable {
        public internal(set) var percent = 0.0
        public internal(set) var seconds = 0.0
    }

    /// Midnight at the start of the day.
    public let id: Date
    /// The next midnight.
    public let end: Date
    /// The level at the first and last moments known that day.
    public let from: Double
    public internal(set) var to: Double
    public internal(set) var asleep = Use()
    public internal(set) var awake = Use()
    public internal(set) var unknown = Use()
    public internal(set) var charged = 0.0
    public internal(set) var backgroundWakes = 0

    /// Oldest first.
    public static func list(_ stretches: [BatteryStretch], nights: [Night], calendar: Calendar = .current) -> [BatteryDay] {
        var days: [BatteryDay] = []
        for stretch in stretches {
            var start = stretch.start
            while start < stretch.end {
                let midnight = calendar.startOfDay(for: start)
                guard let next = calendar.date(byAdding: .day, value: 1, to: midnight), next > start else { break }
                let end = min(next, stretch.end)
                let from = stretch.level(at: start), to = stretch.level(at: end), seconds = end.timeIntervalSince(start)
                if days.last?.id != midnight { days.append(BatteryDay(id: midnight, end: next, from: from, to: to)) }
                let last = days.count - 1
                days[last].to = to
                switch stretch.kind {
                case .asleep: days[last].asleep.add(from - to, seconds)
                case .awake: days[last].awake.add(from - to, seconds)
                case .unknown: days[last].unknown.add(from - to, seconds)
                case .charging: days[last].charged += max(0, to - from)
                }
                start = end
            }
        }
        let wakes = Dictionary(grouping: nights.flatMap(\.backgroundWakes)) { calendar.startOfDay(for: $0.date) }
        for index in days.indices { days[index].backgroundWakes = wakes[days[index].id]?.count ?? 0 }
        return days
    }

    /// Where to name the days on a chart: the middle of the part of each day that shows. Counts back from the
    /// last day, so that one always has a name, however early it is.
    public static func labels(in span: ClosedRange<Date>, every step: Int = 1, calendar: Calendar = .current) -> [Date] {
        let last = calendar.startOfDay(for: span.upperBound)
        let room = span.upperBound.timeIntervalSince(span.lowerBound) * 0.025
        var labels: [Date] = []
        for back in stride(from: 0, through: 366, by: step) {
            guard let day = calendar.date(byAdding: .day, value: -back, to: last),
                  let next = calendar.date(byAdding: .day, value: 1, to: day), next > span.lowerBound else { break }
            let start = max(day, span.lowerBound), end = min(next, span.upperBound)
            let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            // A sliver of the first day has no room for its name.
            if end > start, middle.timeIntervalSince(span.lowerBound) > room { labels.insert(middle, at: 0) }
        }
        return labels
    }
}

extension BatteryDay.Use {
    mutating func add(_ percent: Double, _ seconds: Double) {
        self.percent += percent
        self.seconds += seconds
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

    /// The top of a chart of these rates: a round number just above the highest, so small losses can still be seen.
    public static func chartTop(_ rates: [Double]) -> Double {
        let highest = rates.max() ?? 0
        return [0.2, 0.5, 1, 2, 3].first { $0 >= highest * 1.05 } ?? (highest * 1.05).rounded(.up)
    }

    /// How long a full battery would last asleep at this rate. Nil when nothing measurable was lost.
    public var hoursAsleepFromFull: Double? {
        asleepPerHour.flatMap { $0 > 0 ? 100 / $0 : nil }
    }
}
