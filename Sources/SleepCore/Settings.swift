import Foundation

public struct PowerSetting: Identifiable, Equatable, Sendable {
    public let key: String
    public let value: String
    public var id: String { key }

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

public struct PowerProfile: Identifiable, Equatable, Sendable {
    /// As macOS names it: "AC Power", "Battery Power" or "UPS Power".
    public let source: String
    public var settings: [PowerSetting]
    public var id: String { source }

    public init(source: String, settings: [PowerSetting]) {
        self.source = source
        self.settings = settings
    }

    public func value(_ key: String) -> String? { settings.first { $0.key == key }?.value }
}

public enum SettingsParser {
    /// Reads `pmset -g custom`. Settings this app has never heard of are kept as they are.
    public static func parseProfiles(_ text: String) -> [PowerProfile] {
        var profiles: [PowerProfile] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if line.first?.isWhitespace == false {
                if trimmed.hasSuffix(":") {
                    profiles.append(PowerProfile(source: String(trimmed.dropLast()), settings: []))
                }
            } else if !profiles.isEmpty, let setting = parseSetting(trimmed) {
                profiles[profiles.count - 1].settings.append(setting)
            }
        }
        return profiles
    }

    /// Names are padded to 20 characters, but some are longer and some contain spaces
    /// ("Sleep On Power Button 1").
    static func parseSetting(_ line: String) -> PowerSetting? {
        let split = line.range(of: #"\s{2,}|\t"#, options: .regularExpression)
            ?? line.range(of: " ", options: .backwards)
        guard let split else { return nil }
        let key = line[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
        let value = line[split.upperBound...].trimmingCharacters(in: .whitespaces)
        return key.isEmpty || value.isEmpty ? nil : PowerSetting(key: key, value: value)
    }

    /// `pmset -g` reports whether sleep has been switched off completely.
    public static func sleepDisabled(in text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains {
            let words = $0.split(whereSeparator: \.isWhitespace)
            return words.count == 2 && words[0] == "SleepDisabled" && words[1] == "1"
        }
    }

    /// Reads `pmset -g sched` into one line per event.
    public static func parseSchedule(_ text: String) -> [ScheduledEvent] {
        var repeating = false
        var events: [ScheduledEvent] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Repeating power events") { repeating = true; continue }
            if line.hasPrefix("Scheduled power events") { repeating = false; continue }
            if line.isEmpty || line.hasPrefix("No scheduled events") { continue }
            if let index = line.range(of: #"^\[\d+\]\s*"#, options: .regularExpression) {
                line.removeSubrange(index)
            }
            events.append(ScheduledEvent(id: events.count, text: line, repeats: repeating))
        }
        return events
    }
}

public struct ScheduledEvent: Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    public let repeats: Bool

    /// Cancels this one event. Nil for repeating events, which macOS only cancels together,
    /// and for anything not in the plain form that is safe to pass to a command.
    public var cancelCommand: String? {
        guard !repeats, let match = text.wholeMatch(
            of: #/(wake|poweron|wakeorpoweron|sleep|shutdown|restart) at ([0-9]{2}\/[0-9]{2}\/)(?:[0-9]{2})?([0-9]{2}) ([0-9]{2}:[0-9]{2}:[0-9]{2}) by '([A-Za-z0-9._ -]+)'(?: leeway secs: [0-9]+)?(?: User visible: true)?/#)
        else { return nil }
        return "/usr/bin/pmset schedule cancel \(match.1) '\(match.2)\(match.3) \(match.4)' '\(match.5)'"
    }

    public static let cancelAllCommand = "/usr/bin/pmset schedule cancelall"
    public static let cancelRepeatingCommand = "/usr/bin/pmset repeat cancel"
}

public enum SettingInfo {
    public struct Description: Equatable, Sendable {
        /// An SF Symbols name.
        public let icon: String
        public let name: String
        public let help: String
    }

    static let known: [String: Description] = [
        "displaysleep": .init(icon: "display", name: "Turn display off after", help: "How long the Mac sits idle before the screen turns off."),
        "sleep": .init(icon: "moon.fill", name: "Sleep after", help: "How long the Mac sits idle before it sleeps. Never means it won't sleep by itself."),
        "disksleep": .init(icon: "internaldrive.fill", name: "Rest hard disks after", help: "Only matters for spinning hard disks."),
        "womp": .init(icon: "network", name: "Wake for network access", help: "Lets other devices wake this Mac over the network."),
        "powernap": .init(icon: "powersleep", name: "Power Nap (wake for maintenance)", help: "Lets the Mac wake now and then to do background work in one go. Best left on for most Apple Silicon Macs."),
        "tcpkeepalive": .init(icon: "link", name: "Keep connections alive in sleep", help: "Used by Find My and notifications."),
        "acwake": .init(icon: "powerplug.fill", name: "Wake when the charger changes", help: "Wakes the Mac when power is connected or removed."),
        "lidwake": .init(icon: "laptopcomputer", name: "Wake when the lid opens", help: "Wakes a laptop when you open it."),
        "ttyskeepawake": .init(icon: "terminal.fill", name: "Stay awake for remote users", help: "Stops idle sleep while a remote login is in use."),
        "proximitywake": .init(icon: "iphone.radiowaves.left.and.right", name: "Wake for nearby devices", help: "Lets your other Apple devices nearby wake this Mac."),
        "standby": .init(icon: "bed.double.fill", name: "Deep sleep (standby)", help: "Saves memory to disk after a long sleep to use less power."),
        "standbydelayhigh": .init(icon: "timer", name: "Deep sleep delay, battery high", help: "Seconds asleep before deep sleep, when the battery is well charged."),
        "standbydelaylow": .init(icon: "timer", name: "Deep sleep delay, battery low", help: "Seconds asleep before deep sleep, when the battery is low."),
        "highstandbythreshold": .init(icon: "battery.75percent", name: "Battery level counted as high", help: "The percentage that decides which deep sleep delay is used."),
        "hibernatemode": .init(icon: "memorychip.fill", name: "Hibernation mode", help: "Where open work is kept during sleep. Memory and disk is safest on a laptop."),
        "hibernatefile": .init(icon: "doc.fill", name: "Hibernation file", help: "Where memory is saved."),
        "lessbright": .init(icon: "sun.min.fill", name: "Dim the screen slightly", help: "Lowers brightness on this power source."),
        "halfdim": .init(icon: "sun.haze.fill", name: "Dim before turning display off", help: "Shows a dimmed screen first."),
        "autorestart": .init(icon: "arrow.clockwise", name: "Restart after a power cut", help: "Starts the Mac again when power returns."),
        "lowpowermode": .init(icon: "battery.25percent", name: "Low Power Mode", help: "Uses less energy by slowing the Mac a little."),
        "powermode": .init(icon: "speedometer", name: "Energy mode", help: "Automatic, Low Power or High Power."),
        "networkoversleep": .init(icon: "globe", name: "Network services in sleep", help: "Apple says changing this isn't supported."),
        "disablesleep": .init(icon: "cup.and.saucer.fill", name: "Never sleep at all", help: "Stops every kind of sleep, even with the lid closed."),
        // Wake Trace's own options, so its record of changes can name them.
        "wifiOffInSleep": .init(icon: "wifi", name: "Turn Wi-Fi off during sleep", help: "Done by Wake Trace."),
        "bluetoothOffInSleep": .init(icon: "wave.3.right", name: "Turn Bluetooth off during sleep", help: "Done by Wake Trace."),
        "drivesOffInSleep": .init(icon: "externaldrive.fill", name: "Disconnect external drives during sleep", help: "Done by Wake Trace."),
        "smartpowernap": .init(icon: "powersleep", name: "Smart Power Nap (after a restart)", help: "Can wake the Mac about once an hour."),
        "Sleep On Power Button": .init(icon: "power", name: "Power button sleeps the Mac", help: "Whether pressing the power button starts sleep."),
    ]
    private static let minutes: Set = ["displaysleep", "sleep", "disksleep"]
    private static let switches: Set = [
        "womp", "powernap", "tcpkeepalive", "acwake", "lidwake", "ttyskeepawake", "proximitywake",
        "standby", "lessbright", "halfdim", "autorestart", "lowpowermode", "disablesleep", "Sleep On Power Button",
        "wifiOffInSleep", "bluetoothOffInSleep", "drivesOffInSleep", "smartpowernap",
    ]

    public static func describe(_ key: String) -> Description {
        known[key] ?? Description(icon: "gearshape.fill", name: key, help: "This app doesn't know this setting, so it shows what macOS reports.")
    }

    public static func isKnown(_ key: String) -> Bool { known[key] != nil }

    public static func display(_ setting: PowerSetting) -> String {
        if minutes.contains(setting.key), let value = Int(setting.value) {
            return value == 0 ? "Never" : value == 1 ? "1 minute" : "\(value) minutes"
        }
        if switches.contains(setting.key) {
            if setting.value == "1" { return "On" }
            if setting.value == "0" { return "Off" }
        }
        if setting.key == "hibernatemode" {
            return ["0": "Memory only", "3": "Memory and disk", "25": "Disk only"][setting.value] ?? setting.value
        }
        if setting.key == "powermode" {
            return ["0": "Automatic", "1": "Low Power", "2": "High Power"][setting.value] ?? setting.value
        }
        return setting.value
    }
}
