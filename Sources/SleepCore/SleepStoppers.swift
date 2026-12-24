import Foundation

/// A setting that by itself stops the Mac going to sleep.
public struct SleepStopper: Identifiable, Equatable, Sendable {
    public let title: String
    public let detail: String
    public let fix: SettingChange
    public var id: String { title }

    /// `source` is the power source in use now, as macOS names it.
    public static func find(in settings: SettingsSnapshot, source: String?) -> [SleepStopper] {
        var found: [SleepStopper] = []
        if settings.sleepDisabled {
            found.append(SleepStopper(
                title: "Sleep is switched off completely", detail: "The Mac won't sleep at all, even with the lid closed.",
                fix: SettingChange(SettingID(.wholeMac, EditableSettings.sleepDisabledKey), from: "1", to: "0")))
        }
        guard let source, let scope = SettingScope(rawValue: source) else { return found }
        let sleep = SettingID(scope, "sleep"), display = SettingID(scope, "displaysleep")
        if settings.value(sleep) == "0" {
            found.append(SleepStopper(
                title: "Set never to sleep by itself \(scope.title)",
                detail: "It still sleeps when you close the lid or choose Sleep. Some people want this, for example to reach the Mac remotely.",
                fix: SettingChange(sleep, from: "0", to: "10")))
        }
        if settings.value(display) == "0" {
            found.append(SleepStopper(
                title: "The screen is set never to turn off \(scope.title)",
                detail: "A Mac doesn't go to sleep by itself while its screen is on.",
                fix: SettingChange(display, from: "0", to: "10")))
        }
        return found
    }
}
