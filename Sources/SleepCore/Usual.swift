import Foundation

/// What is normal for this Mac: the middle value of recent nights on the same kind of power.
public struct Usual: Equatable, Sendable {
    public let nights: Int
    public let onBattery: Bool
    public let wakesPerHour: Double
    public let percentPerHour: Double?

    static let fewest = 3, most = 14

    /// Compares each night only with nights before it, so a change shows up. Keyed by night.
    /// Nights with fewer than three earlier ones to compare with are left out.
    public static func find(in nights: [Night]) -> [Int: Usual] {
        var earlier: [Bool: [Night]] = [:]
        var found: [Int: Usual] = [:]
        for night in nights {
            guard night.wakesPerHour != nil, let source = night.events[0].powerSource else { continue }
            let onBattery = source == "Battery"
            let recent = (earlier[onBattery] ?? []).suffix(most)
            if recent.count >= fewest {
                let drains = recent.compactMap(\.percentPerHour)
                found[night.id] = Usual(nights: recent.count, onBattery: onBattery,
                                        wakesPerHour: middle(recent.compactMap(\.wakesPerHour)),
                                        percentPerHour: drains.count >= fewest ? middle(drains) : nil)
            }
            earlier[onBattery, default: []].append(night)
        }
        return found
    }

    private static func middle(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let half = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
    }

    /// Only for a clear difference: at least double or half, and half a wake an hour apart.
    public func verdict(on night: Night) -> String? {
        guard let rate = night.wakesPerHour, abs(rate - wakesPerHour) >= 0.5 else { return nil }
        if rate >= wakesPerHour * 2 { return "More wakes than usual" }
        return rate <= wakesPerHour / 2 ? "Fewer wakes than usual" : nil
    }

    /// Both figures side by side, for the details and reports.
    public func comparison(with night: Night) -> [String] {
        var lines: [String] = []
        if let rate = night.wakesPerHour {
            lines.append("Wakes an hour: \(Self.number(rate)), usually \(Self.number(wakesPerHour))")
        }
        if let drain = night.percentPerHour, let percentPerHour {
            lines.append("Battery lost an hour: \(Self.number(drain))%, usually \(Self.number(percentPerHour))%")
        }
        return lines
    }

    public var basis: String {
        "Usual is the middle value of your last \(nights) sleeps \(onBattery ? "on battery" : "plugged in") before this one."
    }

    private static func number(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

public enum NightWarning: String, CaseIterable, Sendable {
    case constant = "Constant waking"
    case hot = "Got too hot"
    case long = "Stayed awake a long time"
}

extension Night {
    /// A background wake normally lasts seconds or a few minutes.
    public static let longWake = 15 * 60

    /// Nil without a recorded end, or for a sleep too short to judge.
    public var wakesPerHour: Double? {
        guard let hours, hours >= 1 else { return nil }
        return Double(backgroundWakes.count) / hours
    }

    /// macOS sent the Mac back to sleep to cool it down.
    public var gotTooHot: Bool { events.contains { $0.kind == .sleep && $0.cause == CauseRules.tooHot } }
    public var longWakes: [SleepEvent] { backgroundWakes.filter { ($0.duration ?? 0) >= Self.longWake } }

    public var warnings: [NightWarning] {
        NightWarning.allCases.filter {
            switch $0 {
            case .constant: wokeConstantly
            case .hot: gotTooHot
            case .long: !longWakes.isEmpty
            }
        }
    }
}
