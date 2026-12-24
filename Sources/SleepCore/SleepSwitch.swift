import Foundation

/// Turns something off before sleep and back on afterwards, such as Wi-Fi.
/// It only ever turns back on what it turned off itself, and remembers that across restarts.
public struct SleepSwitch {
    let isOn: () -> Bool?
    let set: (Bool) -> Void
    /// True from just before switching off until it is confirmed on again. Must be saved.
    let owed: () -> Bool
    let setOwed: (Bool) -> Void

    public init(isOn: @escaping () -> Bool?, set: @escaping (Bool) -> Void,
                owed: @escaping () -> Bool, setOwed: @escaping (Bool) -> Void) {
        (self.isOn, self.set, self.owed, self.setOwed) = (isOn, set, owed, setOwed)
    }

    public func beforeSleep() {
        guard isOn() == true else { return }
        setOwed(true)
        set(false)
    }

    /// Safe to call at any time. Returns false if it should be on again but isn't.
    @discardableResult
    public func restore() -> Bool {
        guard owed() else { return true }
        if isOn() != true { set(true) }
        guard isOn() == true else { return false }
        setOwed(false)
        return true
    }
}

/// A choice made separately for battery and mains power.
public struct SourceChoice: Equatable, Sendable {
    public var battery: Bool
    public var mains: Bool

    public init(battery: Bool = false, mains: Bool = false) { (self.battery, self.mains) = (battery, mains) }

    public var isAny: Bool { battery || mains }

    /// A UPS is a battery too.
    public subscript(scope: SettingScope) -> Bool {
        get { scope == .battery || scope == .ups ? battery : mains }
        set { if scope == .battery || scope == .ups { battery = newValue } else { mains = newValue } }
    }

    /// `source` as macOS names it. A Mac that reports none has no battery.
    public func applies(on source: String?) -> Bool { self[source.flatMap(SettingScope.init) ?? .mains] }
}

/// Smart Power Nap has no official switch. This uses the override file people report using,
/// which macOS reads at startup. The commands are fixed: nothing from outside goes into them.
public enum SmartPowerNap {
    public static let file = "/Library/Preferences/FeatureFlags/Domain/powerd.plist"
    static let feature = "CoreSmartPowerNap"

    public static let turnOffCommand = "/bin/mkdir -p /Library/Preferences/FeatureFlags/Domain && "
        + "/usr/bin/defaults write \(file) \(feature) -dict Enabled -bool NO && /bin/chmod 644 \(file)"
    /// Removes only this override, so macOS goes back to its own choice.
    public static let restoreCommand = "/usr/bin/defaults delete \(file) \(feature) && /bin/chmod 644 \(file)"

    public static func isTurnedOff(_ contents: Data?) -> Bool {
        guard let contents,
              let list = try? PropertyListSerialization.propertyList(from: contents, format: nil) as? [String: Any],
              let entry = list[feature] as? [String: Any] else { return false }
        return entry["Enabled"] as? Bool == false
    }
}
