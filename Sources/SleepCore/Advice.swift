import Foundation

public struct Suggestion: Identifiable, Equatable, Sendable {
    public let title: String
    public let detail: String
    public var id: String { title }
}

public enum Advice {
    /// Things to check for a night's causes, most frequent cause first.
    /// `profile` is this Mac's settings for the power source used that night. It is nil
    /// for a log from elsewhere, and then no claim is made about current settings.
    public static func suggestions(for night: Night, profile: PowerProfile?) -> [Suggestion] {
        var suggestions: [Suggestion] = []
        func add(_ title: String, _ detail: String) {
            if !suggestions.contains(where: { $0.title == title }) {
                suggestions.append(Suggestion(title: title, detail: detail))
            }
        }

        for tally in night.causes {
            switch tally.cause.category {
            case .network:
                switch profile?.value("womp") {
                case "0":
                    add("Network wakes happen with the setting off",
                        "Wake for network access is already off for this power source. macOS can still wake to keep Find My and notifications connected.")
                case let value:
                    add("Wake for network access",
                        (value == "1" ? "It is on now for this power source. " : "")
                        + "On a laptop, look in System Settings > Battery > Options; on some versions and on desktops it is under Energy. Turning it off stops other devices waking this Mac.")
                }
            case .bluetooth:
                add("Bluetooth devices",
                    "Try a night with nearby mice, keyboards and headphones switched off, to see which one is waking the Mac.")
            case .powerNap:
                add("Background updates",
                    tally.bookedBy.isEmpty
                        ? "macOS chose to do background work. Apple offers no switch for this on Apple Silicon."
                        : "Booked by \(tally.bookedBy.sorted().joined(separator: ", ")). Apple offers no switch for this on Apple Silicon.")
            case .power:
                add("Charger and USB devices",
                    "A loose cable, a dock or a USB device can wake the Mac. Try a night with them unplugged.")
            case .timer where tally.wakes > 12:
                add("Many timed wakes",
                    "A few a night are normal. Check the Scheduled page for anything you don't recognise.")
            case .user, .system, .timer, .unknown:
                break
            }
        }
        return suggestions
    }
}
