import Foundation

/// One plain verdict on recent nights. The limits are a starting point, to be adjusted
/// against real nights.
public struct HealthCheck: Equatable, Sendable {
    public enum Level: String, Sendable {
        case unknown = "Not enough recorded yet"
        case normal = "Sleeping normally"
        case look = "Worth a look"
        case wrong = "Something's wrong"
    }

    public let level: Level
    public let detail: String
    /// The newest card that shows the main problem.
    public let card: SleepCard.ID?

    static let fewest = 3, most = 7

    /// Worst first.
    private enum Problem: String, CaseIterable {
        case didntSleep = "Didn't sleep"
        case hot = "Got too hot"
        case constant = "Woke constantly"
        case drain = "High battery drain"
        case instant = "Woke straight away"
        case long = "Stayed awake a long time"
        case someDrain = "Medium battery drain"

        /// Once is usually nothing, except for these two.
        func isWorthALook(_ nights: Int) -> Bool {
            switch self {
            case .hot, .constant: nights >= 1
            case .someDrain: nights >= 3
            default: nights >= 2
            }
        }
        /// What woke the Mac says little about why it got hot or stayed awake.
        var hasCause: Bool { self != .hot && self != .long }
        func isWrong(_ nights: Int) -> Bool { self != .someDrain && nights >= 3 }
    }

    /// `ignoringAwake` is for a Mac that is set never to sleep by itself, where that is a choice.
    public static func check(nights: [Night], awake: [AwakePeriod], instant: [InstantWakes],
                             ignoringAwake: Bool = false, calendar: Calendar = .current) -> HealthCheck {
        let finished = nights.filter { !$0.isShort && ($0.end != nil || !$0.warnings.isEmpty) }
        let cards = SleepCard.all(nights: finished, awake: ignoringAwake ? [] : awake, instant: instant)
        // Noon to noon counts as one day, so a night isn't split in two, however often the Mac slept in it.
        let byNight = Dictionary(grouping: cards) { calendar.startOfDay(for: $0.start.addingTimeInterval(-12 * 3600)) }
        let recent = byNight.sorted { $0.key < $1.key }.suffix(most).map(\.value)
        let count = recent.count
        let note = ignoringAwake ? " This Mac is set never to sleep by itself, so times it stayed awake aren't counted." : ""
        guard count >= fewest else {
            return HealthCheck(level: .unknown, detail: "\(count) of \(fewest) days recorded." + note, card: nil)
        }

        // Most frequent first, then worst.
        var found: [(problem: Problem, nights: Int, cards: [SleepCard])] = []
        for problem in Problem.allCases {
            let affected = recent.map { $0.filter { problems(in: $0).contains(problem) } }.filter { !$0.isEmpty }
            guard !affected.isEmpty else { continue }
            let place = found.firstIndex { $0.nights < affected.count } ?? found.count
            found.insert((problem, affected.count, affected.flatMap { $0 }), at: place)
        }
        let wrong = found.filter { $0.problem.isWrong($0.nights) }
        let shown = wrong.isEmpty ? found.filter { $0.problem.isWorthALook($0.nights) } : wrong
        guard let main = shown.first else {
            let oneOff = found.first.map { " \($0.problem.rawValue) on \($0.nights) of them, which is nothing to worry about on its own." } ?? ""
            return HealthCheck(level: .normal, detail: "No changes needed, going by the last \(count) days recorded.\(oneOff)" + note, card: nil)
        }
        var detail = "\(main.problem.rawValue) on \(main.nights) of the last \(count) days recorded."
        if main.problem.hasCause, let cause = mainCause(main.cards) { detail += " Main cause: \(cause)." }
        let others = found.filter { $0.problem != main.problem && $0.problem.isWorthALook($0.nights) }.map(\.problem)
        if !others.isEmpty { detail += " Also: \(others.map { $0.rawValue.lowercased() }.joined(separator: ", "))." }
        return HealthCheck(level: wrong.isEmpty ? .look : .wrong, detail: detail + note, card: main.cards.last?.id)
    }

    private static func problems(in card: SleepCard) -> Set<Problem> {
        switch card {
        case .awake: return [.didntSleep]
        case .instant: return [.instant]
        case .night(let night):
            var found: Set<Problem> = Set(night.warnings.map { warning -> Problem in
                switch warning {
                case .constant: .constant
                case .hot: .hot
                case .long: .long
                }
            })
            if night.rating == .high { found.insert(.drain) }
            if night.rating == .medium { found.insert(.someDrain) }
            return found
        }
    }

    /// What was behind these cards most of the time.
    private static func mainCause(_ cards: [SleepCard]) -> String? {
        var counts: [String: Int] = [:]
        for card in cards {
            switch card {
            case .night(let night): for tally in night.causes { counts[tally.cause.title, default: 0] += tally.wakes }
            case .instant(let wakes): for tally in wakes.causes { counts[tally.cause.title, default: 0] += tally.wakes }
            case .awake(let period): for holder in period.holders { counts[holder.process, default: 0] += holder.seconds }
            }
        }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}
