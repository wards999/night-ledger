import Foundation

public enum CauseCategory: String, CaseIterable, Identifiable, Sendable {
    case user = "You"
    case timer = "Timer"
    case powerNap = "Power Nap"
    case network = "Network"
    case bluetooth = "Bluetooth"
    case power = "Power and devices"
    case system = "System"
    case unknown = "Unknown"

    public var id: String { rawValue }
    /// Timed wakes can be matched to the process that booked them; the rest can't.
    var canBeBooked: Bool { self == .timer || self == .powerNap || self == .unknown }
}

public struct Cause: Equatable, Sendable {
    public let category: CauseCategory
    public let title: String
    public let explanation: String
}

/// Fixed rules turning macOS's internal wording into plain English. When nothing
/// matches, the answer is "unknown" and the raw text is shown.
public enum CauseRules {
    private typealias Rule = (needles: [String], cause: Cause)

    private static func rule(_ needles: [String], _ category: CauseCategory,
                             _ title: String, _ explanation: String) -> Rule {
        (needles.map { $0.lowercased() }, Cause(category: category, title: title, explanation: explanation))
    }

    static let tooHot = Cause(category: .system, title: "Too hot", explanation: "The Mac slept to cool down.")

    private static let sleepRules: [Rule] = [
        rule(["clamshell"], .user, "Lid closed", "The Mac slept because its lid was closed."),
        rule(["software sleep"], .user, "Sleep was requested",
             "You chose Sleep, or an app asked the Mac to sleep."),
        rule(["idle sleep"], .timer, "Not being used", "The Mac slept after sitting idle."),
        rule(["maintenance sleep"], .system, "Background wake over",
             "The Mac had woken by itself with the screen off, and went back to sleep. The time shown is how long it then slept."),
        rule(["sleep service"], .powerNap, "Background wake over",
             "The Mac had woken to do background tasks, and went back to sleep. The time shown is how long it then slept."),
        rule(["low power", "low battery"], .power, "Battery was low",
             "The Mac slept to protect itself because the battery was nearly empty."),
        (["thermal"], tooHot),
    ]

    // Order matters: one line often names a chip and then the real cause, so the
    // most specific wording is tested first.
    private static let wakeRules: [Rule] = [
        rule(["lidopen", "lid open"], .user, "Lid opened", "The Mac woke because its lid was opened."),
        rule(["pwrbtn", "powerbutton", "power button"], .user, "Power button",
             "The power button or Touch ID was pressed."),
        rule(["hid activity"], .user, "Keyboard, mouse or trackpad",
             "A key press, click or movement woke the Mac. A knocked desk can be enough."),
        rule(["useractivity"], .user, "Someone or something used the Mac",
             "macOS recorded user activity. That is usually you, but apps can report it too."),
        rule(["usb-c_plug", "acattach", "acdetach", "ac attach", "ac detach"], .power,
             "Charger or cable changed", "A charger or USB-C cable was plugged in or unplugged."),
        rule(["rtc/sleepservice", "sleepservice"], .powerNap, "Background updates",
             "macOS woke briefly to do background tasks such as checking for mail or backing up."),
        rule(["rtc/maintenance"], .timer, "Scheduled maintenance",
             "A timer woke the Mac for routine macOS work. The screen stays off."),
        rule(["notification"], .network, "Notification", "An incoming notification woke the Mac."),
        rule(["e_tko", "tcpkeepalive"], .network, "Keeping a connection alive",
             "The Mac woke to look after an open network connection, such as the one used for notifications or Find My."),
        rule(["e_pfn"], .network, "Known Wi-Fi found",
             "The Mac noticed a Wi-Fi network it knows."),
        rule(["e_rx", "magic packet"], .network, "Network traffic arrived",
             "Another device or service sent something to this Mac over the network."),
        rule(["bluetooth", "bt.hid", "bthid"], .bluetooth, "Bluetooth device",
             "A Bluetooth device, such as a mouse, keyboard or headphones, woke the Mac."),
        rule(["arpt", "wlan", "wifi", "gige", "ethernet"], .network, "Wi-Fi or network",
             "The network hardware woke the Mac. On many Macs one chip handles both Wi-Fi and Bluetooth, so either is possible."),
        rule(["usb", "xhc"], .power, "USB device", "Something connected by USB woke the Mac."),
        rule(["rtc", "alarm"], .timer, "Timer", "A scheduled timer woke the Mac."),
        // Apple doesn't document this one. AOP is the always-on processor, SPU its sensor side.
        rule(["aop.outboxnotempty", "spu_queue_overflow"], .system, "Sensor chip had data waiting",
             "A small chip stays on during sleep to watch the Mac's sensors. It appears to have run out of room for its readings and woken the Mac to collect them. Other Apple Silicon Macs do this too. Apple doesn't explain it, and no setting is known to stop it."),
    ]

    public static func explain(_ raw: String?, kind: EventKind) -> Cause {
        if kind == .failure {
            return Cause(category: .system, title: "Sleep or wake went wrong",
                         explanation: "macOS recorded a problem going to sleep or waking. The original text may say more.")
        }
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else {
            return Cause(category: .unknown, title: "No reason recorded",
                         explanation: "macOS didn't write down a reason.")
        }
        let text = raw.lowercased()
        for rule in kind == .sleep ? sleepRules : wakeRules
        where rule.needles.contains(where: { text.contains($0) }) {
            return rule.cause
        }
        return Cause(category: .unknown, title: "Unknown reason",
                     explanation: "macOS recorded a code that Wake Trace doesn't recognise. History shows the original text.")
    }
}
