import Foundation

/// Which power source a setting belongs to. Raw values are the names macOS uses.
public enum SettingScope: String, Codable, Sendable {
    case battery = "Battery Power"
    case mains = "AC Power"
    case ups = "UPS Power"
    /// Settings with a single value for the whole Mac.
    case wholeMac = "Whole Mac"

    var flag: String {
        switch self {
        case .battery: "-b"
        case .mains: "-c"
        case .ups: "-u"
        case .wholeMac: "-a"
        }
    }

    public var title: String {
        switch self {
        case .battery: "on battery"
        case .mains: "when plugged in"
        case .ups: "on UPS power"
        case .wholeMac: "for the whole Mac"
        }
    }
}

public struct SettingID: Hashable, Codable, Sendable {
    public let scope: SettingScope
    public let key: String

    public init(_ scope: SettingScope, _ key: String) {
        self.scope = scope
        self.key = key
    }
}

public struct SettingChange: Equatable, Codable, Sendable {
    public let id: SettingID
    public let from: String
    public let to: String

    public init(_ id: SettingID, from: String, to: String) {
        self.id = id
        self.from = from
        self.to = to
    }

    public var turnsPowerNapOff: Bool { id.key == "powernap" && to == "0" }

    /// Something the user should know before agreeing to this change.
    public var warning: String? {
        switch (id.key, to) {
        case ("tcpkeepalive", "0"):
            "Find My may not be able to locate this Mac while it sleeps, and messages may arrive only after it wakes."
        case ("powernap", "0"):
            "Some Apple Silicon Macs then wake every few seconds. Turning Wi-Fi off during sleep as well can help. If it happens, turn Power Nap back on."
        case ("sleep", "0"):
            "This Mac will no longer sleep by itself \(id.scope.title)."
        case ("lidwake", "0"):
            "Opening the lid won't wake this Mac. You'll need to press a key or the power button."
        case (EditableSettings.sleepDisabledKey, "1"):
            "This Mac won't sleep at all, even with the lid closed. It can overheat in a bag and run its battery flat."
        case ("standby", "0"):
            "This Mac will use more battery during long periods of sleep."
        case ("hibernatemode", "0"):
            "Memory won't be saved to disk. If the battery runs out during sleep, unsaved work is lost."
        case ("hibernatemode", _):
            "Apple advises against changing this. Waking may be slower."
        default: nil
        }
    }
}

/// The settings this app is willing to change. Everything else is only shown.
public enum EditableSettings {
    public enum Group: String, CaseIterable, Sendable {
        case normal = "Sleep and wake"
        case care = "Change with care"
        case advanced = "Advanced"
    }
    public enum Control: Equatable, Sendable { case onOff, minutes, choice([String]) }

    /// `pmset -g` calls this SleepDisabled, but it is set with this name.
    public static let sleepDisabledKey = "disablesleep"

    private static let all: [(key: String, group: Group, control: Control)] = [
        ("womp", .normal, .onOff), ("proximitywake", .normal, .onOff), ("acwake", .normal, .onOff),
        ("lidwake", .normal, .onOff), ("ttyskeepawake", .normal, .onOff), ("autorestart", .normal, .onOff),
        ("lowpowermode", .normal, .onOff),
        ("displaysleep", .normal, .minutes), ("sleep", .normal, .minutes), ("disksleep", .normal, .minutes),
        ("tcpkeepalive", .care, .onOff), ("powernap", .care, .onOff),
        ("standby", .advanced, .onOff), ("hibernatemode", .advanced, .choice(["0", "3", "25"])),
        (sleepDisabledKey, .advanced, .onOff),
    ]

    public static func keys(in group: Group) -> [String] { all.filter { $0.group == group }.map(\.key) }
    public static func control(for key: String) -> Control? { all.first { $0.key == key }?.control }

    /// Only plain numbers in the expected range ever reach the administrator command.
    static func allows(_ id: SettingID, _ value: String) -> Bool {
        guard let control = control(for: id.key), let number = Int(value), String(number) == value,
              (id.scope == .wholeMac) == (id.key == sleepDisabledKey) else { return false }
        switch control {
        case .onOff: return number == 0 || number == 1
        case .minutes: return (0...10_000).contains(number)
        case .choice(let values): return values.contains(value)
        }
    }
}

public struct ChangeError: LocalizedError, Equatable {
    public let errorDescription: String?
    public init(_ text: String) { errorDescription = text }
}

public enum SettingCommand {
    /// Arguments for one `/usr/bin/pmset` run that makes every change together.
    public static func arguments(for changes: [SettingChange]) throws -> [String] {
        guard !changes.isEmpty else { throw ChangeError("There is nothing to change.") }
        guard Set(changes.map(\.id)).count == changes.count else {
            throw ChangeError("The same setting was changed twice.")
        }
        var arguments: [String] = []
        var scope: SettingScope?
        for change in changes.sorted(by: { ($0.id.scope.flag, $0.id.key) < ($1.id.scope.flag, $1.id.key) }) {
            guard EditableSettings.allows(change.id, change.to) else {
                throw ChangeError("Wake Trace can't set \(change.id.key) to \(change.to).")
            }
            if change.id.scope != scope { arguments.append(change.id.scope.flag) }
            scope = change.id.scope
            arguments += [change.id.key, change.to]
        }
        return arguments
    }
}

/// The values macOS reports at one moment.
public struct SettingsSnapshot: Equatable, Sendable {
    public var profiles: [PowerProfile]
    public var sleepDisabled: Bool

    public init(profiles: [PowerProfile] = [], sleepDisabled: Bool = false) {
        self.profiles = profiles
        self.sleepDisabled = sleepDisabled
    }

    public func value(_ id: SettingID) -> String? {
        if id.key == EditableSettings.sleepDisabledKey { return sleepDisabled ? "1" : "0" }
        return profiles.first { $0.source == id.scope.rawValue }?.value(id.key)
    }
}

/// Every change this app has made, kept so each one can be undone.
public struct ChangeLedger: Equatable, Codable, Sendable {
    public struct Record: Equatable, Codable, Sendable {
        public let date: Date
        public let change: SettingChange
    }
    /// A setting that isn't at the value it had before this app touched it.
    public struct Undoable: Equatable, Sendable {
        public let id: SettingID
        public let original: String
        public let lastSet: String
    }

    public private(set) var records: [Record] = []
    public init() {}

    public mutating func add(_ changes: [SettingChange], date: Date = Date()) {
        records += changes.map { Record(date: date, change: $0) }
    }

    public var undoable: [Undoable] {
        var found: [Undoable] = []
        for change in records.map(\.change) {
            let index = found.firstIndex { $0.id == change.id }
            let original = index.map { found[$0].original } ?? change.from
            if let index { found.remove(at: index) }
            if change.to != original {
                found.append(Undoable(id: change.id, original: original, lastSet: change.to))
            }
        }
        return found
    }

    /// Changes that put back the user's own earlier values. Settings already back, or no
    /// longer offered by this Mac, are left out.
    public func undoChanges(from now: SettingsSnapshot) -> [SettingChange] {
        undoable.compactMap { item in
            guard let current = now.value(item.id), current != item.original else { return nil }
            return SettingChange(item.id, from: current, to: item.original)
        }
    }
}
