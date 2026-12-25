import Foundation

extension ScheduledEvent {
    /// A scheduled event in plain English. The original text is still shown with it.
    public struct Description: Equatable, Sendable {
        public let title: String
        /// Nil for repeating events, and when the date couldn't be read.
        public let date: Date?
        /// Short facts to show after the date, in order.
        public let notes: [String]
    }

    public func description(calendar: Calendar = .current) -> Description {
        if repeats {
            guard let match = text.wholeMatch(of: #/([a-z]+) at (.+)/#), let action = Self.action(String(match.1)) else {
                return Description(title: "Repeating event", date: nil, notes: ["Wake Trace doesn't recognise this"])
            }
            return Description(title: action, date: nil, notes: [String(match.2), "Set by an app or a command, not by macOS itself"])
        }
        guard let match = text.wholeMatch(
            of: #/([a-z]+) at ([0-9]{2})\/([0-9]{2})\/([0-9]{4}|[0-9]{2}) ([0-9]{2}):([0-9]{2}):([0-9]{2})(?: by '(.*?)')?(?: .*)?/#),
              let action = Self.action(String(match.1)) else {
            return Description(title: "Scheduled event", date: nil, notes: ["Wake Trace doesn't recognise this"])
        }
        let year = Int(match.4).map { $0 < 100 ? 2000 + $0 : $0 }
        // macOS always writes month, day, year, in the Mac's own time zone.
        let date = calendar.date(from: DateComponents(year: year, month: Int(match.2), day: Int(match.3),
                                                      hour: Int(match.5), minute: Int(match.6), second: Int(match.7)))
        let owner = match.8.map(String.init) ?? ""
        let wakes = match.1 == "wake"
        let what = wakes ? [] : [action]

        guard owner.hasPrefix("com.apple.") else {
            return Description(title: owner.isEmpty ? action : owner, date: date,
                               notes: what + [owner.isEmpty ? "macOS didn't record what booked it" : "Booked by an app or a command, not by macOS itself"])
        }
        let normal = wakes ? ["Normal, no need to cancel"] : []
        if owner.localizedCaseInsensitiveContains("travelEngine") {
            return Description(title: "Calendar: travel time refresh", date: date, notes: what + ["Booked by macOS"] + normal)
        }
        if owner.contains("alarm.user-visible") {
            return Description(title: "macOS alarm", date: date, notes: what + ["Booked by macOS", "May be an alarm or reminder you set"])
        }
        return Description(title: "macOS background task", date: date, notes: what + ["Booked by macOS"] + normal)
    }

    private static func action(_ word: String) -> String? {
        ["wake": "Wakes the Mac", "poweron": "Turns the Mac on", "wakeorpoweron": "Wakes the Mac or turns it on",
         "wakepoweron": "Wakes the Mac or turns it on", "sleep": "Puts the Mac to sleep",
         "shutdown": "Shuts the Mac down", "restart": "Restarts the Mac"][word]
    }
}
