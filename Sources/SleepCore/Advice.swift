import Foundation

public struct Suggestion: Identifiable, Equatable, Sendable {
    public let title: String
    public let detail: String
    /// A change this app can make, if the setting is on now.
    public var fix: SettingChange?
    public var id: String { title }
}

public enum Advice {
    /// Things to check for a night's causes, most frequent cause first.
    /// `profile` is this Mac's settings for the power source used that night. It is nil
    /// for a log from elsewhere, and then no claim is made about current settings.
    public static func suggestions(for night: Night, profile: PowerProfile?) -> [Suggestion] {
        var suggestions: [Suggestion] = []
        /// Offers to turn a setting off, but only if this Mac reports it as on.
        func turnOff(_ key: String) -> SettingChange? {
            guard let profile, let scope = SettingScope(rawValue: profile.source), profile.value(key) == "1" else { return nil }
            return SettingChange(SettingID(scope, key), from: "1", to: "0")
        }
        func add(_ title: String, _ detail: String, fix: SettingChange? = nil) {
            if !suggestions.contains(where: { $0.title == title }) {
                suggestions.append(Suggestion(title: title, detail: detail, fix: fix))
            }
        }

        if night.wokeConstantly {
            let isOff = profile?.value("powernap") == "0"
            add("Constant waking",
                "The Mac woke again and again, often only seconds apart. "
                + (isOff ? "Power Nap (wake for maintenance) is off now for this power source, which can cause this on Apple Silicon. Turn it back on, or turn Wi-Fi off during sleep in Settings."
                   : "Check that Power Nap (wake for maintenance) is on, then try a night with Wi-Fi or Bluetooth off during sleep."),
                fix: isOff ? profile.flatMap { SettingScope(rawValue: $0.source) }.map { SettingChange(SettingID($0, "powernap"), from: "0", to: "1") } : nil)
        }
        if night.gotTooHot {
            add("Got too hot",
                "macOS put the Mac back to sleep to cool it down. Don't leave it asleep in a bag or under covers, and check what was running from the wakes listed here.")
        }
        if let longest = night.longWakes.compactMap(\.duration).max() {
            let booked = Set(night.longWakes.compactMap(\.request?.process)).sorted()
            add("Stayed awake a long time",
                "One background wake lasted \(ReportWriter.duration(longest)). "
                + (booked.isEmpty ? "" : "Booked by \(booked.joined(separator: ", ")). ")
                + "A backup or a large update can do this once in a while. If it happens often, check Awake now for an app that never lets go.")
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
                        + "On a laptop, look in System Settings > Battery > Options; on some versions and on desktops it is under Energy. Turning it off stops other devices waking this Mac.",
                        fix: turnOff("womp"))
                }
                if let fix = turnOff("tcpkeepalive") {
                    add("Keep connections alive in sleep",
                        "It is on now for this power source. Turning it off can cut these wakes, but Find My may not locate this Mac while it sleeps.",
                        fix: fix)
                }
            case .bluetooth:
                add("Bluetooth devices",
                    "Try a night with nearby mice, keyboards and headphones switched off, to see which one is waking the Mac.")
            case .powerNap:
                add("Background updates",
                    (tally.bookedBy.isEmpty ? "macOS chose to do background work."
                        : "Booked by \(tally.bookedBy.sorted().joined(separator: ", ")).")
                    + " Turning off Power Nap (wake for maintenance) can cut these, but some Apple Silicon Macs then wake every few seconds. If yours wakes about hourly, try Smart Power Nap in Settings first.",
                    fix: turnOff("powernap"))
            case .power:
                add("Charger and USB devices",
                    "A loose cable, a dock or a USB device can wake the Mac. Try a night with them unplugged.")
            case .timer where tally.wakes > 12:
                add("Many timed wakes",
                    "A few during a long sleep are normal. Check the Scheduled page for anything you don't recognise.")
            case .user, .system, .timer, .unknown:
                break
            }
        }
        return suggestions
    }
}
