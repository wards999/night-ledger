import Foundation

public enum ReportFormat: String, CaseIterable, Identifiable, Sendable {
    case plainText = "Plain text", markdown = "Markdown"
    public var id: String { rawValue }
    public var fileExtension: String { self == .markdown ? "md" : "txt" }
}

public struct ReportWriter {
    let format: ReportFormat
    private let dates = DateFormatter()
    private let times = DateFormatter()

    public init(format: ReportFormat, timeZone: TimeZone = .current, locale: Locale = .current) {
        self.format = format
        for formatter in [dates, times] {
            formatter.locale = locale
            formatter.timeZone = timeZone
        }
        dates.setLocalizedDateFormatFromTemplate("EEEdMMMyyyy")
        times.timeStyle = .short
    }

    /// `advice` supplies the settings to check for each night.
    public func write(_ nights: [Night], advice: (Night) -> [Suggestion]) -> String {
        var lines = [heading("Sleep report", level: 1), ""]
        if nights.isEmpty { lines.append("No nights to report.") }
        for night in nights {
            lines += section(night, advice: advice(night)) + [""]
        }
        if nights.contains(where: { $0.rating != nil }) {
            lines.append("Battery ratings: " + DrainRating.explanation)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    private func section(_ night: Night, advice: [Suggestion]) -> [String] {
        var lines = [heading(dates.string(from: night.start), level: 2), ""]
        let began = night.isLidClose ? "Lid closed" : "Went to sleep"
        lines.append(item("\(began): \(times.string(from: night.start))"))
        lines.append(item(night.end.map { "Woke up: \(times.string(from: $0)) (\(Self.duration(Int($0.timeIntervalSince(night.start)))))" }
                          ?? "Woke up: not recorded"))
        lines.append(item("Battery: \(Self.battery(night))"))
        lines.append(item("Background wakes: \(night.backgroundWakes.count), awake for \(Self.duration(night.secondsAwake)) in total"))

        if !night.causes.isEmpty {
            lines += ["", heading("Causes", level: 3), ""]
            for tally in night.causes {
                let booked = tally.bookedBy.isEmpty ? "" : ", booked by \(tally.bookedBy.sorted().joined(separator: ", "))"
                lines.append(item(escape("\(tally.cause.title) (\(tally.cause.category.rawValue)): \(tally.wakes)\(booked)")))
            }
        }
        if !advice.isEmpty {
            lines += ["", heading("Settings to check", level: 3), ""]
            lines += advice.map { item(escape("\($0.title): \($0.detail)")) }
        }
        return lines
    }

    public static func battery(_ night: Night) -> String {
        switch night.battery {
        case .drained(let from, let to):
            let rate = night.percentPerHour.map { rate in
                String(format: ", %.1f%% an hour", locale: Locale(identifier: "en_US_POSIX"), rate)
                    + (night.rating.map { " (\($0.rawValue))" } ?? "")
            } ?? ""
            return "lost \(from - to)% (\(from)% to \(to)%)\(rate)"
        case .onMains: return "plugged in"
        case .charged: return "plugged in for part of the time, so no loss is given"
        case .unknown: return "not recorded"
        }
    }

    public static func duration(_ seconds: Int) -> String {
        let (hours, minutes) = (seconds / 3600, seconds % 3600 / 60)
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        return minutes > 0 ? "\(minutes)m" : "\(seconds)s"
    }

    private func heading(_ text: String, level: Int) -> String {
        format == .markdown ? String(repeating: "#", count: level) + " " + text : level == 1 ? text.uppercased() : text
    }

    private func item(_ text: String) -> String { "- " + text }

    /// Process names come from the log, so stop them being read as Markdown.
    private func escape(_ text: String) -> String {
        guard format == .markdown else { return text }
        return text.reduce(into: "") { result, character in
            if "\\`*_[]<|#".contains(character) { result.append("\\") }
            result.append(character)
        }
    }
}
