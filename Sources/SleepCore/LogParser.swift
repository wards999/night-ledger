import Foundation

/// One timestamped line of `pmset -g log`, plus any lines that wrapped from it.
public struct LogEntry: Equatable, Codable, Sendable {
    public let date: Date
    public let domain: String
    public var message: String
}

public struct ParsedLog: Equatable, Sendable {
    public var entries: [LogEntry] = []
    /// Lines that could not be placed anywhere. Shown to the user, never dropped silently.
    public var unrecognised: [String] = []

    public init(entries: [LogEntry] = [], unrecognised: [String] = []) {
        self.entries = entries
        self.unrecognised = unrecognised
    }
}

/// Reads the text output of `pmset -g log`. The format is undocumented, so anything
/// unfamiliar is kept as it was found.
public enum LogParser {
    private static let knownDomains = [
        "Kernel Client Acks", "PM Client Acks", "Wake Requests", "WakeDetails",
        "Assertions", "DarkWake", "Sleep", "Wake", "Start", "HibernateStats",
    ]

    public static func parse(_ text: String) -> ParsedLog {
        var log = ParsedLog()
        for raw in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            // `pmset -g log` ends with the assertions held right now; that isn't history.
            if raw.hasPrefix("Showing all currently held IOKit power assertions") { break }
            let line = String(raw)
            if isFurniture(line) { continue }

            if let (date, rest) = splitTimestamp(line) {
                let (domain, message) = splitDomain(rest)
                log.entries.append(LogEntry(date: date, domain: domain, message: message))
            } else if !log.entries.isEmpty {
                let extra = line.trimmingCharacters(in: .whitespaces)
                log.entries[log.entries.count - 1].message += " " + extra
            } else {
                log.unrecognised.append(line)
            }
        }
        return log
    }

    /// Headings and totals that carry no event.
    private static func isFurniture(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty
            || ["Time stamp", "==========", "UUID:", "PM ASL data store:",
                "Sleep/Wakes since boot", "Total Sleep/Wakes since boot"]
                .contains { trimmed.hasPrefix($0) }
    }

    /// `2026-09-08 03:39:10 +0300 rest`. Done by hand because logs can run to 100,000+ lines.
    static func splitTimestamp(_ line: String) -> (Date, String)? {
        let bytes = Array(line.utf8.prefix(25))
        guard bytes.count == 25 else { return nil }

        func number(_ start: Int, _ length: Int) -> Int? {
            var value = 0
            for byte in bytes[start..<(start + length)] {
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        func at(_ index: Int, _ character: Character) -> Bool {
            bytes[index] == character.asciiValue
        }

        guard at(4, "-"), at(7, "-"), at(10, " "), at(13, ":"), at(16, ":"), at(19, " "),
              at(20, "+") || at(20, "-"),
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              let zoneHours = number(21, 2), let zoneMinutes = number(23, 2),
              (1...12).contains(month), (1...31).contains(day),
              hour < 24, minute < 60, second <= 60
        else { return nil }

        // Days since 1970-01-01 in the Gregorian calendar.
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        let days = era * 146_097 + dayOfEra - 719_468

        let offset = (zoneHours * 3600 + zoneMinutes * 60) * (at(20, "-") ? -1 : 1)
        let seconds = days * 86_400 + hour * 3600 + minute * 60 + second - offset
        let rest = String(decoding: line.utf8.dropFirst(25), as: UTF8.self)
        return (Date(timeIntervalSince1970: TimeInterval(seconds)), rest)
    }

    /// The domain is padded to 20 characters and followed by a tab. Copy and paste can
    /// turn the tab into spaces, so there are fallbacks.
    static func splitDomain(_ text: String) -> (String, String) {
        let body = text.trimmingCharacters(in: .whitespaces)
        if let tab = text.firstIndex(of: "\t") {
            let domain = text[..<tab].trimmingCharacters(in: .whitespaces)
            if domain.count <= 40 {
                return (domain, text[text.index(after: tab)...].trimmingCharacters(in: .whitespaces))
            }
        }
        for domain in knownDomains where body == domain || body.hasPrefix(domain + " ") {
            return (domain, body.dropFirst(domain.count).trimmingCharacters(in: .whitespaces))
        }
        if let gap = body.range(of: "  ") {
            return (String(body[..<gap.lowerBound]),
                    body[gap.upperBound...].trimmingCharacters(in: .whitespaces))
        }
        return ("", body)
    }
}
