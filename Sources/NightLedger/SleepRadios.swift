import AppKit
import CoreWLAN
import Observation
import SleepCore

/// Wi-Fi and Bluetooth off during sleep. Both are off unless chosen, and work only while
/// Night Ledger is running.
@MainActor @Observable
final class SleepRadios {
    var wifiOff = UserDefaults.standard.bool(forKey: "wifiOffInSleep") {
        didSet { UserDefaults.standard.set(wifiOff, forKey: "wifiOffInSleep") }
    }
    var bluetoothOff = UserDefaults.standard.bool(forKey: "bluetoothOffInSleep") {
        didSet { UserDefaults.standard.set(bluetoothOff, forKey: "bluetoothOffInSleep") }
    }
    private(set) var problem: String?

    let hasWifi = Wifi.isOn() != nil
    let hasBluetooth = Bluetooth.isAvailable

    @ObservationIgnored private let wifi = SleepRadios.remembered("wifiOwed", isOn: Wifi.isOn, set: Wifi.set)
    @ObservationIgnored private let bluetooth = SleepRadios.remembered("bluetoothOwed", isOn: Bluetooth.isOn, set: Bluetooth.set)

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

    private static func remembered(_ key: String, isOn: @escaping () -> Bool?, set: @escaping (Bool) -> Void) -> SleepSwitch {
        SleepSwitch(isOn: isOn, set: set, owed: { UserDefaults.standard.bool(forKey: key) },
                    setOwed: { UserDefaults.standard.set($0, forKey: key) })
    }

    private func beforeSleep() {
        if wifiOff { wifi.beforeSleep() }
        if bluetoothOff { bluetooth.beforeSleep() }
    }

    func restore() {
        let failed = [(wifi.restore(), "Wi-Fi"), (bluetooth.restore(), "Bluetooth")].filter { !$0.0 }.map(\.1)
        problem = failed.isEmpty ? nil : "\(failed.joined(separator: " and ")) didn't come back on after sleep. Turn it on in Control Center."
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
