import AppKit
import Observation
import ServiceManagement

/// Opens Sleep Manager when the user logs in. Off unless chosen, and macOS keeps the setting.
@MainActor @Observable
final class LoginItem {
    private(set) var isOn = false
    private(set) var problem: String?
    /// The user has switched it off in System Settings, so only they can allow it again.
    private(set) var needsApproval = false

    init() {
        refresh()
        #if SCREENSHOTS
        if UserDefaults.standard.bool(forKey: "testLogin") {
            note("Before: \(SMAppService.mainApp.status.rawValue)")
            if !isOn { set(true) }
            note("After: \(SMAppService.mainApp.status.rawValue) \(problem ?? "")")
        }
        #endif
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
        if needsApproval { problem = nil }
    }

    /// True if macOS opened this copy at login, not the user.
    static var startedThisCopy: Bool {
        #if SCREENSHOTS
        if UserDefaults.standard.bool(forKey: "atLogin") { return true }
        #endif
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    #if SCREENSHOTS
    private func note(_ text: String) { FileHandle.standardError.write(Data("\(text)\n".utf8)) }
    #endif
}
