import AppKit
import CoreWLAN
import Observation
import SleepCore

/// Wi-Fi, Bluetooth and external drives off during sleep. All are off unless chosen, and work
/// only while Wake Trace is running.
@MainActor @Observable
final class SleepActions {
    var wifiOff = SourceChoice(saved: "wifiOffInSleep") {
        didSet {
            wifiOff.save("wifiOffInSleep")
            changed()
        }
    }
    var bluetoothOff = SourceChoice(saved: "bluetoothOffInSleep") {
        didSet {
            bluetoothOff.save("bluetoothOffInSleep")
            changed()
        }
    }
    var drivesOff = UserDefaults.standard.bool(forKey: "drivesOffInSleep") {
        didSet {
            UserDefaults.standard.set(drivesOff, forKey: "drivesOffInSleep")
            changed()
        }
    }
    /// Called after any of the choices above changes.
    @ObservationIgnored var changed: @MainActor () -> Void = {}

    /// These choices in the same form as macOS's settings, for the diary.
    func watched(_ scopes: [SettingScope]) -> [SettingID: String] {
        var found = [SettingID(.wholeMac, "drivesOffInSleep"): drivesOff ? "1" : "0"]
        for scope in scopes {
            found[SettingID(scope, "wifiOffInSleep")] = wifiOff[scope] ? "1" : "0"
            found[SettingID(scope, "bluetoothOffInSleep")] = bluetoothOff[scope] ? "1" : "0"
        }
        return found
    }
    private(set) var radioProblem: String?
    private var driveProblem: String?
    var problem: String? {
        let all = [radioProblem, driveProblem].compactMap { $0 }
        return all.isEmpty ? nil : all.joined(separator: " ")
    }

    /// Drives this app disconnected and hasn't yet brought back. Saved, in case it stops first.
    private var drivesOwed: [ExternalDrives.Volume] {
        get { UserDefaults.standard.data(forKey: "drivesOwed").flatMap { try? JSONDecoder().decode([ExternalDrives.Volume].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "drivesOwed") }
    }
    @ObservationIgnored private var driveTask: Task<Void, Never>?

    #if SCREENSHOTS
    let hasWifi = Wifi.isOn() != nil || UserDefaults.standard.string(forKey: "testNap") != nil
    #else
    let hasWifi = Wifi.isOn() != nil
    #endif
    let hasBluetooth = Bluetooth.isAvailable

    @ObservationIgnored private let wifi = SleepActions.remembered("wifiOwed", isOn: Wifi.isOn, set: Wifi.set)
    @ObservationIgnored private let bluetooth = SleepActions.remembered("bluetoothOwed", isOn: Bluetooth.isOn, set: Bluetooth.set)

    init() {
        // Something may still be off if the app stopped while the Mac was asleep.
        restore()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.beforeSleep() }
        }
        // Sent for a full wake only, so background wakes leave them off.
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restore() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restore() }
        }
    }

    /// Drives can take a while to spin up, so this keeps trying in the background.
    private func restoreDrives() {
        driveTask?.cancel()
        guard !drivesOwed.isEmpty else { return }
        driveTask = Task {
            for _ in 0..<8 {
                let waiting = drivesOwed
                let back = await Task.detached {
                    let mounted = Set(ExternalDrives.mounted().map(\.uuid))
                    return waiting.filter { mounted.contains($0.uuid) || ExternalDrives.mount($0) }
                }.value
                drivesOwed.removeAll { back.contains($0) }
                if drivesOwed.isEmpty {
                    driveProblem = nil
                    return
                }
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            }
            driveProblem = "Not reconnected after sleep: \(drivesOwed.map(\.name).joined(separator: ", ")). Unplug and plug in the drive."
            drivesOwed = []
        }
    }

    private static func remembered(_ key: String, isOn: @escaping () -> Bool?, set: @escaping (Bool) -> Void) -> SleepSwitch {
        SleepSwitch(isOn: isOn, set: set, owed: { UserDefaults.standard.bool(forKey: key) },
                    setOwed: { UserDefaults.standard.set($0, forKey: key) })
    }

    private func beforeSleep() {
        driveTask?.cancel()
        if drivesOff {
            // macOS waits up to 30 seconds for an app before sleeping, so stop short.
            let deadline = Date().addingTimeInterval(20)
            for drive in ExternalDrives.mounted() where Date() < deadline {
                drivesOwed = drivesOwed.filter { $0.uuid != drive.uuid } + [drive]
                // Still remembered if this fails, because a slow disconnect can finish later.
                // A drive that stayed connected needs nothing doing on wake.
                _ = ExternalDrives.unmount(drive, limit: deadline.timeIntervalSinceNow)
            }
        }
        let source = MacReader.currentPowerSource()
        if wifiOff.applies(on: source) { wifi.beforeSleep() }
        if bluetoothOff.applies(on: source) { bluetooth.beforeSleep() }
    }

    func turnEverythingOff() {
        (wifiOff, bluetoothOff, drivesOff) = (SourceChoice(), SourceChoice(), false)
        restore()
    }

    func restore() {
        let failed = [(wifi.restore(), "Wi-Fi"), (bluetooth.restore(), "Bluetooth")].filter { !$0.0 }.map(\.1)
        restoreDrives()
        radioProblem = failed.isEmpty ? nil : "\(failed.joined(separator: " and ")) didn't come back on after sleep. Turn it on in Control Center."
    }
}

private extension SourceChoice {
    /// Up to 0.5 there was one choice for both, so that is the starting point.
    init(saved key: String) {
        let saved = UserDefaults.standard, both = saved.bool(forKey: key)
        self.init(battery: saved.object(forKey: key + "OnBattery") as? Bool ?? both,
                  mains: saved.object(forKey: key + "OnMains") as? Bool ?? both)
    }

    func save(_ key: String) {
        UserDefaults.standard.set(battery, forKey: key + "OnBattery")
        UserDefaults.standard.set(mains, forKey: key + "OnMains")
    }
}

private enum Wifi {
    static func isOn() -> Bool? { CWWiFiClient.shared().interface()?.powerOn() }

    static func set(_ on: Bool) {
        guard let name = CWWiFiClient.shared().interface()?.interfaceName else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        process.arguments = ["-setairportpower", name, on ? "on" : "off"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
        waitUntil { isOn() == on }
    }
}

/// Apple has no public way to switch Bluetooth, so this looks up a private one and does
/// nothing if a macOS update has removed it.
private enum Bluetooth {
    private static let library = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)
    private static let getter = library.flatMap { dlsym($0, "IOBluetoothPreferenceGetControllerPowerState") }
    private static let setter = library.flatMap { dlsym($0, "IOBluetoothPreferenceSetControllerPowerState") }

    static var isAvailable: Bool { getter != nil && setter != nil }

    static func isOn() -> Bool? {
        guard let getter, setter != nil else { return nil }
        return unsafeBitCast(getter, to: (@convention(c) () -> Int32).self)() == 1
    }

    static func set(_ on: Bool) {
        guard let setter else { return }
        unsafeBitCast(setter, to: (@convention(c) (Int32) -> Void).self)(on ? 1 : 0)
        waitUntil { isOn() == on }
    }
}

/// Radios take a moment to switch. macOS allows an app a short delay before sleep.
private func waitUntil(_ done: () -> Bool) {
    for _ in 0..<20 where !done() { Thread.sleep(forTimeInterval: 0.1) }
}
