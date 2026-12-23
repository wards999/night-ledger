import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import SleepCore

/// Everything the app reads from this Mac. Nothing here changes a setting; see SettingsChanger.
enum MacReader {
    struct ReadError: LocalizedError {
        let errorDescription: String?
    }

    /// Runs `/usr/bin/pmset` with fixed, read-only arguments.
    static func pmset(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Read before waiting: a long log would fill the pipe and stall both sides.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ReadError(errorDescription: "macOS couldn't provide this (pmset \(arguments.joined(separator: " ")) returned \(process.terminationStatus)).")
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func blockers() throws -> [Blocker] {
        var unmanaged: Unmanaged<CFDictionary>?
        let result = IOPMCopyAssertionsByProcess(&unmanaged)
        guard result == kIOReturnSuccess else {
            throw ReadError(errorDescription: "macOS couldn't list what is keeping it awake (code \(result)).")
        }
        guard let all = unmanaged?.takeRetainedValue() as NSDictionary? else { return [] }

        var found: [Blocker] = []
        for (key, value) in all {
            guard let pid = (key as? NSNumber)?.intValue, let assertions = value as? [[String: Any]] else { continue }
            for assertion in assertions {
                if let level = assertion["AssertLevel"] as? Int, level == 0 { continue }
                if let blocker = Blocker(
                    id: found.count,
                    process: assertion["Process Name"] as? String ?? processName(pid),
                    pid: pid,
                    type: assertion["AssertType"] as? String ?? "",
                    reason: assertion["AssertName"] as? String ?? "",
                    since: assertion["AssertStartWhen"] as? Date) {
                    found.append(blocker)
                }
            }
        }
        return found.sorted { ($0.effect.rawValue, $0.process.lowercased(), $0.id) < ($1.effect.rawValue, $1.process.lowercased(), $1.id) }
    }

    /// The app behind a blocker, if it is one the user could sensibly quit. Parts of macOS aren't.
    static func quittableApp(_ blocker: Blocker) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: pid_t(blocker.pid)), app.activationPolicy != .prohibited,
              app != .current, let path = app.bundleURL?.path,
              !path.hasPrefix("/System/Library/"), !path.hasPrefix("/usr/") else { return nil }
        return app
    }

    private static func processName(_ pid: Int) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(Int32(pid), &buffer, UInt32(buffer.count))
        return length > 0 ? String(cString: buffer) : "Process \(pid)"
    }

    /// "AC Power", "Battery Power" or "UPS Power", matching the names `pmset` uses.
    static func currentPowerSource() -> String? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
    }
}
