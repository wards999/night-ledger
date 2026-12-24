import Foundation
import SleepCore

/// This Mac's saved sleep history: ~/Library/Application Support/Wake Trace/history.json
enum HistoryStore {
    static let folder = Archive.folder(in: .applicationSupportDirectory)
    static let file = folder.appending(path: "history.json")

    private static let backupFile = folder.appending(path: "original-settings.json")
    private static let backupKey = "originalSettings"

    /// Kept in two places, so losing one doesn't lose the original values.
    static func readBackup() -> SettingsBackup? {
        [try? Data(contentsOf: backupFile), UserDefaults.standard.data(forKey: backupKey)]
            .compactMap { $0.flatMap { try? JSONDecoder().decode(SettingsBackup.self, from: $0) } }.first
    }

    /// Fills in whichever copy is missing. One that exists is never replaced, even if damaged.
    static func save(_ backup: SettingsBackup) throws {
        let data = try JSONEncoder().encode(backup)
        if UserDefaults.standard.data(forKey: backupKey) == nil { UserDefaults.standard.set(data, forKey: backupKey) }
        guard !FileManager.default.fileExists(atPath: backupFile.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: backupFile, options: .atomic)
    }

    private static let diaryFile = folder.appending(path: "settings-diary.json")

    static func readDiary() throws -> SettingsDiary {
        guard FileManager.default.fileExists(atPath: diaryFile.path) else { return SettingsDiary() }
        return try JSONDecoder().decode(SettingsDiary.self, from: Data(contentsOf: diaryFile))
    }

    static func write(_ diary: SettingsDiary) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(diary).write(to: diaryFile, options: .atomic)
    }

    /// Two refreshes close together must not write over each other.
    private static let lock = NSLock()

    /// Reads macOS's log, adds it to the saved history and returns both together.
    /// The warning is set when history could be read but not saved.
    static func update() throws -> (log: ParsedLog, warning: String?) {
        lock.lock()
        defer { lock.unlock() }

        var stored: [LogEntry] = []
        var warning: String?
        let exists = FileManager.default.fileExists(atPath: file.path)
        if exists {
            do {
                stored = try Archive.decode(Data(contentsOf: file))
            } catch {
                // Leave the damaged file alone so it can still be rescued.
                warning = "Saved history couldn't be read, so only macOS's recent log is shown. Nothing was overwritten."
            }
        }

        // macOS shows seven days unless asked for everything, so ask once, on first use.
        var text = try MacReader.pmset(exists ? ["-g", "log"] : ["-g", "log", "-all"])
        #if SCREENSHOTS
        if let path = UserDefaults.standard.string(forKey: "testLog") { text = try String(contentsOfFile: path, encoding: .utf8) }
        #endif
        let fresh = LogParser.parse(text)
        let merged = Archive.merge(stored: stored, fresh: fresh.entries)

        if warning == nil, merged != stored {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Archive.encode(merged).write(to: file, options: .atomic)
            } catch {
                warning = "History couldn't be saved: \(error.localizedDescription)"
            }
        }
        return (ParsedLog(entries: merged, unrecognised: fresh.unrecognised), warning)
    }
}
