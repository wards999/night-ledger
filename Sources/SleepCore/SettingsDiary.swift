import Foundation

/// Notices when a sleep setting has changed, whoever changed it, so nights can be compared
/// before and after. It only learns of a change when it next looks.
public struct SettingsDiary: Equatable, Codable, Sendable {
    public struct Note: Equatable, Codable, Sendable {
        /// The change happened after `since` and no later than `date`.
        public let since: Date
        public let date: Date
        public let change: SettingChange

        public init(since: Date, date: Date, change: SettingChange) {
            (self.since, self.date, self.change) = (since, date, change)
        }

        public var text: String {
            func shown(_ value: String) -> String { SettingInfo.display(PowerSetting(key: change.id.key, value: value)) }
            return "\(SettingInfo.describe(change.id.key).name), \(change.id.scope.title): \(shown(change.from)) to \(shown(change.to))"
        }
    }

    /// Oldest first.
    public private(set) var notes: [Note] = []
    private var seen: [SettingID: String] = [:]
    private var seenAt: Date?
    /// The first look. Changes made before it are unknown here.
    public private(set) var began: Date?

    public init(notes: [Note] = []) { self.notes = notes }

    /// Settings that are missing this time are left as they were last seen.
    public mutating func look(_ now: [SettingID: String], at date: Date) {
        // An earlier look can finish late, and would then undo what a newer one saw.
        if let seenAt, date < seenAt { return }
        for (id, value) in now.sorted(by: { ($0.key.scope.rawValue, $0.key.key) < ($1.key.scope.rawValue, $1.key.key) }) {
            if let old = seen[id], let seenAt, old != value {
                notes.append(Note(since: seenAt, date: date, change: SettingChange(id, from: old, to: value)))
            }
            seen[id] = value
        }
        seenAt = date
        began = began ?? date
    }

    /// The changes made between each card and the one before it. `cards` must be oldest first.
    public func changes(before cards: [SleepCard]) -> [SleepCard.ID: [Note]] {
        var found: [SleepCard.ID: [Note]] = [:]
        var rest = notes[...]
        for card in cards {
            var net: [Note] = []
            while let note = rest.first, note.date <= card.start {
                rest.removeFirst()
                // Changed twice counts once, and changed back doesn't count at all.
                if let index = net.firstIndex(where: { $0.change.id == note.change.id }) {
                    let first = net.remove(at: index)
                    if first.change.from != note.change.to {
                        net.append(Note(since: first.since, date: note.date,
                                        change: SettingChange(note.change.id, from: first.change.from, to: note.change.to)))
                    }
                } else {
                    net.append(note)
                }
            }
            if !net.isEmpty { found[card.id] = net }
        }
        return found
    }
}

extension SettingsSnapshot {
    /// The settings worth noting in the diary: those that can be changed and affect sleep.
    public var watched: [SettingID: String] {
        var found = [SettingID(.wholeMac, EditableSettings.sleepDisabledKey): sleepDisabled ? "1" : "0"]
        for profile in profiles {
            guard let scope = SettingScope(rawValue: profile.source) else { continue }
            for setting in profile.settings where EditableSettings.control(for: setting.key) != nil {
                found[SettingID(scope, setting.key)] = setting.value
            }
        }
        return found
    }
}
