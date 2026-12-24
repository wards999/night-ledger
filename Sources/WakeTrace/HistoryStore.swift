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

    private static let olderFile = folder.appending(path: "older-nights.json")

    /// How much a reading covers.
    struct Scope: Sendable {
        /// Everything saved, or only the last few weeks.
        var everything: Bool
        /// Whether to ask macOS for its log first, or only use what is saved.
        var asksMacOS: Bool
    }

    /// Two readings close together must not write over each other.
    private static let lock = NSLock()
    private static let helperOption = "--read-log"

    /// Reads the log in a second, short-lived copy of the app. The log can be large, and macOS
    /// only gets all of that memory back when the process that used it ends.
    static func read(_ scope: Scope) throws -> LogReading {
        lock.lock()
        defer { lock.unlock() }
        // Without the helper, such as part-way through an update, do it here.
        let reading = (try? runHelper(scope)) ?? readHere(scope)
        if let error = reading.error { throw MacReader.ReadError(errorDescription: error) }
        return reading
    }

    private static func runHelper(_ scope: Scope) throws -> LogReading {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [helperOption, scope.everything ? "everything" : "recent", scope.asksMacOS ? "ask" : "saved"]
        #if SCREENSHOTS
        if let path = UserDefaults.standard.string(forKey: "testLog") { process.arguments? += ["-testLog", path] }
        #endif
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return try JSONDecoder().decode(LogReading.self, from: data)
    }

    /// True if this copy of the app is the helper. It then does its work and never opens as an app.
    static func runAsHelperIfAsked() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.count >= 4, arguments[1] == helperOption else { return false }
        let reading = readHere(Scope(everything: arguments[2] == "everything", asksMacOS: arguments[3] == "ask"))
        if let data = try? JSONEncoder().encode(reading) { FileHandle.standardOutput.write(data) }
        return true
    }

    private static func readHere(_ scope: Scope) -> LogReading {
        do {
            var reading = try update(askingMacOS: scope.asksMacOS)
            if !scope.everything {
                let newest = min(Date(), reading.entries.last?.date ?? Date())
                reading.entries = Archive.split(reading.entries, at: newest.addingTimeInterval(-Archive.recentDetail)).kept
                reading.older = []
            }
            return reading
        } catch {
            return LogReading(error: error.localizedDescription)
        }
    }

    /// Reads macOS's log, adds it to the saved history and returns both together.
    /// The warning is set when history could be read but not saved.
    private static func update(askingMacOS: Bool) throws -> LogReading {
        var stored: [LogEntry] = []
        var older: [OldNight] = []
        var warning: String?
        let exists = FileManager.default.fileExists(atPath: file.path)
        do {
            if exists { stored = try Archive.decode(Data(contentsOf: file)) }
            if FileManager.default.fileExists(atPath: olderFile.path) {
                older = try JSONDecoder().decode([OldNight].self, from: Data(contentsOf: olderFile))
            }
        } catch {
            // Leave the damaged file alone so it can still be rescued.
            warning = "Some saved history couldn't be read, so some nights may be missing. Nothing was overwritten."
        }
        if exists, !askingMacOS { return LogReading(entries: stored, older: older, warning: warning) }

        // macOS shows seven days unless asked for everything, so ask once, on first use.
        var text = try MacReader.pmset(exists ? ["-g", "log"] : ["-g", "log", "-all"])
        #if SCREENSHOTS
        if let path = UserDefaults.standard.string(forKey: "testLog") { text = try String(contentsOfFile: path, encoding: .utf8) }
        #endif
        let fresh = LogParser.parse(text)
        let merged = Archive.merge(stored: stored, fresh: fresh.entries)
        var reading = LogReading(entries: merged, unrecognised: fresh.unrecognised, older: older, warning: warning)
        guard warning == nil else { return reading }

        let short = Archive.shorten(merged, older: older, now: Date())
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The summaries first, so nothing is lost if the second one fails.
            if short.older != older { try JSONEncoder().encode(short.older).write(to: olderFile, options: .atomic) }
            if short.entries != stored { try Archive.encode(short.entries).write(to: file, options: .atomic) }
            (reading.entries, reading.older) = short
        } catch {
            reading.warning = "History couldn't be saved: \(error.localizedDescription)"
        }
        return reading
    }
}
