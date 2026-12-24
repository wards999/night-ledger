import Foundation
import SleepCore

/// The only part of the app that changes the Mac's settings. Each run shows the standard
/// macOS password prompt, and nothing with administrator rights stays behind.
@MainActor
enum SettingsChanger {
    static let ledgerFile = HistoryStore.folder.appending(path: "changes.json")

    static func readLedger() throws -> ChangeLedger {
        guard FileManager.default.fileExists(atPath: ledgerFile.path) else { return ChangeLedger() }
        do {
            return try JSONDecoder().decode(ChangeLedger.self, from: Data(contentsOf: ledgerFile))
        } catch {
            throw ChangeError("The record of earlier changes couldn't be read, so nothing was changed.")
        }
    }

    private static func write(_ ledger: ChangeLedger) throws {
        try FileManager.default.createDirectory(at: HistoryStore.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: ledgerFile, options: .atomic)
    }

    nonisolated static func snapshot() throws -> SettingsSnapshot {
        SettingsSnapshot(profiles: SettingsParser.parseProfiles(try MacReader.pmset(["-g", "custom"])),
                         sleepDisabled: SettingsParser.sleepDisabled(in: try MacReader.pmset(["-g"])))
    }

    /// Makes the changes and returns any that macOS didn't keep.
    /// Returns nil if the user cancelled the password prompt.
    /// `extra` is a fixed command to run after them, under the same password prompt.
    static func apply(_ changes: [SettingChange], extra: String? = nil) async throws -> [SettingChange]? {
        let arguments = try SettingCommand.arguments(for: changes)
        let before = try await Task.detached { try snapshot() }.value
        guard changes.allSatisfy({ before.value($0.id) == $0.from }) else {
            throw ChangeError("A setting has changed since you looked. Close this and check the values again.")
        }

        // Saved first, so the old values are safe even if the app stops part-way.
        let old = try readLedger()
        var planned = old
        planned.add(changes)
        try write(planned)

        do {
            guard try runAsAdministrator((["/usr/bin/pmset"] + arguments).joined(separator: " ") + (extra.map { " && " + $0 } ?? ""),
                                         prompt: "Wake Trace wants to change your sleep settings.") else {
                try write(old)
                return nil
            }
        } catch {
            // It may have changed something before failing, so record what is true now.
            try await record(changes, over: old)
            throw error
        }
        return try await record(changes, over: old)
    }

    /// Puts settings back with one password prompt, or none if there is nothing to do.
    static func restore(_ changes: [SettingChange], smartPowerNap: Bool) async throws -> [SettingChange]? {
        let extra = smartPowerNap ? SmartPowerNap.restoreCommand : nil
        if !changes.isEmpty { return try await apply(changes, extra: extra) }
        guard let extra else { return [] }
        return try runAsAdministrator(extra, prompt: "Wake Trace wants to restore Smart Power Nap.") ? [] : nil
    }

    @discardableResult
    private static func record(_ changes: [SettingChange], over old: ChangeLedger) async throws -> [SettingChange] {
        var after = try await Task.detached { try snapshot() }.value
        // macOS stores settings a moment after the command returns.
        for _ in 0..<12 where !changes.allSatisfy({ after.value($0.id) == $0.to }) {
            try await Task.sleep(for: .milliseconds(250))
            after = try await Task.detached { try snapshot() }.value
        }
        var actual = old
        actual.add(changes.filter { after.value($0.id) == $0.to })
        try write(actual)
        return changes.filter { after.value($0.id) != $0.to }
    }

    /// Returns false if the user cancelled. `command` must never contain outside text.
    static func runAsAdministrator(_ command: String, prompt: String) throws -> Bool {
        let source = "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return true }
        if error[NSAppleScript.errorNumber] as? Int == -128 { return false }
        throw ChangeError(error[NSAppleScript.errorMessage] as? String ?? "macOS refused the change.")
    }
}
