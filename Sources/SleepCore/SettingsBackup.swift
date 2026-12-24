import Foundation

/// This Mac's sleep settings as they were when Wake Trace first saw them. Made once.
public struct SettingsBackup: Equatable, Codable, Sendable {
    public let date: Date
    public let values: [SettingID: String]

    /// Settings an earlier version of this app had already changed are saved at their older value.
    public init(of settings: SettingsSnapshot, smartPowerNapOn: Bool, ledger: ChangeLedger, date: Date) {
        var values = settings.watched
        for item in ledger.undoable where values[item.id] == item.lastSet { values[item.id] = item.original }
        values[Self.smartPowerNap] = smartPowerNapOn ? "1" : "0"
        self.date = date
        self.values = values
    }

    public static let smartPowerNap = SettingID(.wholeMac, "smartpowernap")
    /// Smart Power Nap isn't an ordinary setting, so it isn't among `changes`.
    public var smartPowerNapWasOn: Bool { values[Self.smartPowerNap] == "1" }

    /// What it takes to go back. Settings this Mac no longer offers are left out.
    public func changes(from now: SettingsSnapshot) -> [SettingChange] {
        values.compactMap { id, saved in
            guard let current = now.value(id), current != saved, EditableSettings.allows(id, saved) else { return nil }
            return SettingChange(id, from: current, to: saved)
        }
        .sorted { ($0.id.key, $0.id.scope.rawValue) < ($1.id.key, $1.id.scope.rawValue) }
    }
}

/// One line of the list of changes.
public struct ChangeEntry: Identifiable, Equatable, Sendable {
    public let id: Int
    public let note: SettingsDiary.Note
    public let madeHere: Bool

    /// Newest first. The diary sees every change; the ledger tells which were made here, and
    /// has those from before there was a diary. `smartNapChanges` are the times this app made one.
    public static func list(diary: SettingsDiary?, ledger: ChangeLedger, smartNapChanges: [Date]) -> [ChangeEntry] {
        let began = diary?.began ?? .distantFuture
        let older = ledger.records.filter { $0.date < began }
            .map { (SettingsDiary.Note(since: $0.date, date: $0.date, change: $0.change), true) }
        let noted = (diary?.notes ?? []).map { note in
            func isWithin(_ date: Date) -> Bool { date >= note.since && date <= note.date }
            let here = switch note.change.id.key {
            case "wifiOffInSleep", "bluetoothOffInSleep", "drivesOffInSleep": true
            case SettingsBackup.smartPowerNap.key: smartNapChanges.contains(where: isWithin)
            default: ledger.records.contains { isWithin($0.date) && $0.change.id == note.change.id && $0.change.to == note.change.to }
            }
            return (note, here)
        }
        return (older + noted).enumerated().map { ChangeEntry(id: $0, note: $1.0, madeHere: $1.1) }.reversed()
    }
}
