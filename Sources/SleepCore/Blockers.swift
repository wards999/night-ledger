import Foundation

/// Something asking macOS to stay awake right now.
public struct Blocker: Identifiable, Equatable, Sendable {
    public enum Effect: String, Sendable {
        case system = "Keeps the Mac awake"
        case display = "Keeps the screen on"
    }

    public let id: Int
    public let process: String
    public let pid: Int
    public let type: String
    public let reason: String
    public let since: Date?
    public let effect: Effect

    public init?(id: Int, process: String, pid: Int, type: String, reason: String, since: Date?) {
        guard let effect = Self.effect(of: type) else { return nil }
        self.id = id
        self.process = process
        self.pid = pid
        self.type = type
        self.reason = reason
        self.since = since
        self.effect = effect
    }

    /// Nil for requests that don't stop sleep, such as "the user is active".
    public static func effect(of type: String) -> Effect? {
        switch type {
        case "PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion", "DenySystemSleep",
             "InternalPreventSleep", "NetworkClientActive", "SystemIsActive": .system
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion": .display
        default: nil
        }
    }

    /// Matched loosely, because Apple doesn't document the wording.
    public var isInternetSharing: Bool {
        (process + " " + reason).lowercased().replacingOccurrences(of: " ", with: "").contains("internetsharing")
    }

    public var explanation: String {
        if isInternetSharing { return "Internet Sharing is on, so this Mac stays awake to share its connection." }
        return switch process {
        case "powerd": "macOS itself. This is normal while the screen is on."
        case "coreaudiod": "Sound is playing, or an app is holding the speakers or microphone open."
        case "caffeinate": "A keep-awake command is running, often started by another app or script."
        case "sharingd": "AirDrop, Handoff or another sharing feature is in use."
        case "backupd": "Time Machine is backing up."
        case "bluetoothd": "A Bluetooth device is in use."
        default: reason.isEmpty ? "The app gave no reason." : "Reason given: \(reason)"
        }
    }
}
