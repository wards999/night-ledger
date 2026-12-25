import Foundation

/// A week or a month of history added up into one row.
public struct PeriodSummary: Identifiable, Equatable, Sendable {
    /// From the first moment of the period up to, but not including, `span.end`.
    public let span: DateInterval
    /// Sleep that runs from one period into the next is split between them. Sleep with no recorded end isn't counted.
    public fileprivate(set) var secondsAsleep = 0
    public fileprivate(set) var fullWakes = 0
    /// Background wakes, most frequent cause first.
    public fileprivate(set) var causes: [CauseTally] = []
    fileprivate var percentLost = 0
    fileprivate var hoursMeasured = 0.0

    public var id: Date { span.start }
    public var backgroundWakes: Int { causes.map(\.wakes).reduce(0, +) }
    /// Across sleep of an hour or more on battery that started in this period. Nil if there was none.
    public var percentPerHour: Double? { hoursMeasured > 0 ? Double(percentLost) / hoursMeasured : nil }

    public func contains(_ date: Date) -> Bool { date >= span.start && date < span.end }

    /// Newest first. Periods with no sleep or wakes are left out.
    public static func list(events: [SleepEvent], nights: [Night], by length: Calendar.Component,
                            calendar: Calendar = .current) -> [PeriodSummary] {
        var found: [Date: PeriodSummary] = [:]
        var wakes: [Date: [SleepEvent]] = [:]
        var current: DateInterval?

        /// Neighbours are nearly always in the same period, so the calendar is rarely asked.
        func start(of date: Date) -> Date? {
            if let current, date >= current.start, date < current.end { return current.start }
            guard let span = calendar.dateInterval(of: length, for: date) else { return nil }
            current = span
            if found[span.start] == nil { found[span.start] = PeriodSummary(span: span) }
            return span.start
        }

        for event in events {
            guard let period = start(of: event.date) else { continue }
            if event.kind == .fullWake { found[period]?.fullWakes += 1 }
            if event.kind == .darkWake { wakes[period, default: []].append(event) }
        }
        for night in nights {
            guard let end = night.end, let hours = night.hours else { continue }
            var from = night.start
            while from < end, let period = start(of: from), let edge = found[period]?.span.end, edge > from {
                let to = min(end, edge)
                found[period]?.secondsAsleep += Int(to.timeIntervalSince(from))
                from = to
            }
            for wake in night.backgroundWakes {
                if let period = start(of: wake.date) { found[period]?.secondsAsleep -= wake.duration ?? 0 }
            }
            guard let period = start(of: night.start) else { continue }
            if let lost = night.percentLost, night.percentPerHour != nil {
                found[period]?.percentLost += lost
                found[period]?.hoursMeasured += hours
            }
        }
        for (period, events) in wakes { found[period]?.causes = CauseTally.tally(events) }
        // A wake can run past midnight into the next period.
        for period in found.keys { found[period]?.secondsAsleep = max(0, found[period]?.secondsAsleep ?? 0) }
        return found.values.sorted { $0.span.start > $1.span.start }
    }
}
