import Foundation

public enum EventKind: String, Sendable {
    case sleep, darkWake, fullWake, failure

    public var title: String {
        switch self {
        case .sleep: "Went to sleep"
        case .darkWake: "Background wake"
        case .fullWake: "Woke up"
        case .failure: "Sleep problem"
        }
    }
}

/// The process macOS recorded as having booked a wake.
public struct WakeRequest: Equatable, Sendable {
    public let process: String
    public let request: String
    public let info: String?
}

public struct SleepEvent: Identifiable, Equatable, Sendable {
    public let id: Int
    public let date: Date
    public let kind: EventKind
    /// What macOS wrote after "due to", untouched. Nil when it gave nothing.
    public let rawCause: String?
    public let cause: Cause
    /// "AC" or "Battery" when recorded.
    public let powerSource: String?
    public let charge: Int?
    /// Seconds until the next change of state.
    public let duration: Int?
    public var request: WakeRequest?
    public var wakeDetails: String?
    public let rawMessage: String

    public var isWake: Bool { kind == .darkWake || kind == .fullWake }
    public var title: String { kind == .sleep && isAfterBackgroundWake ? "Went back to sleep" : kind.title }
    /// The normal end of a background wake, not the start of a night.
    var isAfterBackgroundWake: Bool {
        ["maintenance sleep", "sleep service"].contains { (rawCause ?? "").lowercased().contains($0) }
    }
    public var isLidClose: Bool { kind == .sleep && (rawCause ?? "").contains("Clamshell") }
}

public struct SleepHistory: Equatable, Sendable {
    /// Oldest first.
    public var events: [SleepEvent] = []
    public var unrecognised: [String] = []
    public var entryCount = 0
    /// Times the Mac started up. A sleep that was cut short by one has no known end.
    public var restarts: [Date] = []

    public init(events: [SleepEvent] = [], unrecognised: [String] = [], entryCount: Int = 0) {
        self.events = events
        self.unrecognised = unrecognised
        self.entryCount = entryCount
    }

    public func count(_ kind: EventKind) -> Int { events.filter { $0.kind == kind }.count }
}

public enum HistoryBuilder {
    /// How far a wake may fall from its booked time and still be credited to that booking.
    static let requestTolerance: TimeInterval = 90

    public static func build(from text: String) -> SleepHistory {
        build(from: LogParser.parse(text))
    }

    public static func build(from log: ParsedLog) -> SleepHistory {
        var history = SleepHistory(unrecognised: log.unrecognised, entryCount: log.entries.count)
        var booking: (due: Date, request: WakeRequest)?

        for entry in log.entries {
            switch entry.domain {
            case "Wake Requests":
                booking = chosenRequest(in: entry)
            case "WakeDetails":
                if let last = history.events.indices.last, history.events[last].isWake {
                    history.events[last].wakeDetails = entry.message
                }
            case "Sleep", "Wake", "DarkWake", "Failure":
                var event = makeEvent(entry, id: history.events.count)
                if event.isWake {
                    if let booked = booking, event.cause.category.canBeBooked,
                       abs(event.date.timeIntervalSince(booked.due)) <= requestTolerance {
                        event.request = booked.request
                    }
                    booking = nil
                }
                history.events.append(event)
            case "Start":
                history.restarts.append(entry.date)
                booking = nil
            default:
                break
            }
        }
        return history
    }

    static func makeEvent(_ entry: LogEntry, id: Int) -> SleepEvent {
        let kind: EventKind
        switch entry.domain {
        case "Sleep": kind = .sleep
        case "DarkWake": kind = .darkWake
        case "Wake": kind = .fullWake
        default: kind = .failure
        }

        var description = entry.message
        var tail = ""
        var source: String?
        if let using = entry.message.range(of: #" Using (AC|Batt)\b"#,
                                           options: [.regularExpression, .caseInsensitive]) {
            description = String(entry.message[..<using.lowerBound])
            tail = String(entry.message[using.upperBound...])
            source = entry.message[using].uppercased().hasSuffix("AC") ? "AC" : "Battery"
        }

        var rawCause: String?
        if let due = description.range(of: "due to") {
            var text = String(description[due.upperBound...])
            if let keepAlive = text.range(of: ":TCPKeepAlive=") {
                text = String(text[..<keepAlive.lowerBound])
            }
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: "'").union(.whitespaces))
            // Without a power source the duration column runs straight on from the cause.
            if source == nil, let seconds = text.range(of: #"\s+\d+ secs\b.*$"#, options: .regularExpression) {
                tail = String(text[seconds])
                text = String(text[..<seconds.lowerBound])
            }
            rawCause = text.isEmpty ? nil : text
        }

        return SleepEvent(
            id: id, date: entry.date, kind: kind, rawCause: rawCause,
            cause: CauseRules.explain(rawCause, kind: kind),
            powerSource: source,
            charge: firstNumber(#"Charge:\s*(\d+)"#, in: tail).flatMap { (0...100).contains($0) ? $0 : nil },
            duration: firstNumber(#"(\d+) secs"#, in: tail),
            rawMessage: entry.message)
    }

    /// The booking macOS marked with `*` as the one it would wake for.
    static func chosenRequest(in entry: LogEntry) -> (due: Date, request: WakeRequest)? {
        guard let start = entry.message.range(of: "[*process=") else { return nil }
        let text = String(entry.message[start.upperBound...])
        guard let process = capture(#"^(.*?) request="#, in: text),
              let request = capture(#" request=(.*?) deltaSecs="#, in: text),
              let delta = firstNumber(#" deltaSecs=(\d+)"#, in: text) else { return nil }
        // Only accept info that belongs to this booking, not a later one on the line.
        let ownText = text.range(of: "] [").map { String(text[..<$0.lowerBound]) } ?? text
        return (entry.date.addingTimeInterval(TimeInterval(delta)),
                WakeRequest(process: process, request: request,
                            info: capture(#" info="(.*?)""#, in: ownText)))
    }

    static func capture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func firstNumber(_ pattern: String, in text: String) -> Int? {
        capture(pattern, in: text).flatMap { Int($0) }
    }
}
