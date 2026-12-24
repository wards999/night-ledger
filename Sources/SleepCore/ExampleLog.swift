import Foundation

/// Made-up data for trying the app without a real log. Not taken from anyone's Mac.
public enum ExampleLog {
    private static func line(_ time: String, _ domain: String, _ message: String) -> String {
        "2026-03-\(time) +0000 " + domain.padding(toLength: 20, withPad: " ", startingAt: 0) + "\t" + message
    }

    /// A bad night: many wakes, one of them long and hot.
    private static let badNight: [String] = {
        var lines = [
            line("07 23:00:00", "Sleep", "Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:90%) 5400 secs"),
            line("08 00:30:00", "DarkWake", "DarkWake from Deep Idle [CDNPB] : due to NUB.SPMI0Sw3IRQ nub-spmi0.0x02 rtc/SleepService Using BATT (Charge:88%) 1500 secs"),
            line("08 00:55:00", "Sleep", "Entering Sleep state due to 'Dark Wake Thermal Emergency':TCPKeepAlive=active Using Batt (Charge:82%) 2100 secs"),
        ]
        for half in 3...13 {
            let time = String(format: "08 %02d:%02d", half / 2, half % 2 * 30), charge = 83 - half
            lines.append(line("\(time):00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake wifibt wlan E_TKO_TCP_DATA ARPT/ Using BATT (Charge:\(charge)%) 20 secs"))
            lines.append(line("\(time):20", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:\(charge)%) 1780 secs"))
        }
        lines.append(line("08 07:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake lidopen HID Activity Using BATT (Charge:68%)"))
        return lines
    }()

    /// Made the evening before the bad night.
    public static let diary = SettingsDiary(notes: [
        .init(since: Date(timeIntervalSince1970: 1772913000), date: Date(timeIntervalSince1970: 1772913600),
              change: SettingChange(SettingID(.battery, "powernap"), from: "1", to: "0")),
    ])

    private static let start: [String] = [
        "PM ASL data store: /var/log/powermanagement",
        "",
        "Time stamp                Domain              \tMessage\tDuration\tDelay",
        "==========                ======              \t=======\t========\t=====",
        "UUID: 00000000-0000-0000-0000-000000000001",
        line("03 22:58:04", "Assertions", "PID 210(coreaudiod) Released PreventUserIdleSystemSleep \"com.apple.audio.context\" 00:41:07  id:0x0x100000001 [System: PrevIdle DeclUser kDisp]"),
        line("03 23:04:10", "Sleep", "Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:91%) 1805 secs"),
        line("03 23:04:12", "Wake Requests", "[*process=dasd request=SleepService deltaSecs=1803 wakeAt=2026-03-03 23:34:15 info=\"com.apple.example.backup\"] [process=powerd request=Maintenance deltaSecs=7200 wakeAt=2026-03-04 01:04:12]"),
        line("03 23:34:15", "DarkWake", "DarkWake from Deep Idle [CDNPB] : due to NUB.SPMI0Sw3IRQ nub-spmi0.0x02 rtc/SleepService Using BATT (Charge:90%) 45 secs"),
        line("03 23:34:15", "WakeDetails", "DriverReason:rtc - DriverDetails:"),
        line("03 23:35:00", "Sleep", "Entering Sleep state due to 'Sleep Service Back to Sleep':TCPKeepAlive=active Using Batt (Charge:90%) 5100 secs"),
        line("04 01:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake wifibt wlan E_TKO_TCP_DATA ARPT/ Using BATT (Charge:87%) 12 secs"),
        line("04 01:00:12", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:87%) 7188 secs"),
        line("04 03:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to bluetooth-pcie Using BATT (Charge:82%) 20 secs"),
        line("04 03:00:20", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:82%) 9580 secs"),
        line("04 05:40:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to example.code.0x42 Using BATT (Charge:79%) 8 secs"),
        line("04 05:40:08", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:79%) 6300 secs"),
        line("04 07:25:08", "Wake", "Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake lidopen HID Activity Using BATT (Charge:76%) 14092 secs"),
        "Sleep/Wakes since boot at 2026-03-01 08:00:00 +0000:12   Dark Wake Count in this sleep cycle:4",
        "",
        "UUID: 00000000-0000-0000-0000-000000000002",
        line("04 11:20:00", "Sleep", "Entering Sleep state due to 'Idle Sleep':TCPKeepAlive=active Using AC (Charge:100%) 3600 secs"),
        line("04 12:20:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake USB-C_plug Using AC (Charge:100%) 5 secs"),
        line("04 12:20:05", "Wake", "DarkWake to FullWake from Deep Idle [CDNVA] : due to UserActivity Assertion Using AC (Charge:100%)"),
        line("04 23:10:00", "Sleep", "Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:88%) 7200 secs"),
        line("05 01:10:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to bluetooth-pcie Using BATT (Charge:84%) 30 secs"),
        line("05 01:10:30", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:84%) 7170 secs"),
        line("05 03:10:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake wifibt wlan E_TKO_TCP_DATA ARPT/ Using BATT (Charge:79%) 15 secs"),
        line("05 03:10:15", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:79%) 7185 secs"),
        line("05 05:10:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to bluetooth-pcie Using BATT (Charge:74%) 25 secs"),
        line("05 05:10:25", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:74%) 7175 secs"),
        line("05 07:10:00", "Wake", "Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake lidopen HID Activity Using BATT (Charge:70%) 57000 secs"),
        line("05 23:00:00", "Sleep", "Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:95%) 10800 secs"),
        line("06 02:00:00", "DarkWake", "DarkWake from Deep Idle [CDNP] : due to bluetooth-pcie Using BATT (Charge:94%) 10 secs"),
        line("06 02:00:10", "Sleep", "Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:94%) 17990 secs"),
        line("06 07:00:00", "Wake", "Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake lidopen HID Activity Using BATT (Charge:92%)"),
        line("06 22:15:00", "Sleep", "Entering Sleep state due to 'Idle Sleep':TCPKeepAlive=active Using AC (Charge:100%) 6 secs"),
        line("06 22:15:06", "Wake", "Wake from Deep Idle [CDNVA] : due to XHC1 usb-example Using AC (Charge:100%) 1494 secs"),
        line("06 22:40:00", "Sleep", "Entering Sleep state due to 'Idle Sleep':TCPKeepAlive=active Using AC (Charge:100%) 5 secs"),
        line("06 22:40:05", "Wake", "Wake from Deep Idle [CDNVA] : due to XHC1 usb-example Using AC (Charge:100%)"),
        line("06 23:40:00", "Notification", "Display is turned off"),
        line("06 23:40:01", "Assertions", "PID 512(Example Player) Summary PreventUserIdleSystemSleep \"Playing a film\" 01:12:00  id:0x0x100000002 [System: PrevIdle]"),
        line("07 05:55:01", "Assertions", "PID 512(Example Player) Summary PreventUserIdleSystemSleep \"Playing a film\" 07:27:00  id:0x0x100000002 [System: PrevIdle]"),
        line("07 05:55:01", "Assertions", "PID 88(backupd) Summary PreventUserIdleSystemSleep \"Backing up\" 00:42:00  id:0x0x100000003 [System: PrevIdle]"),
        line("07 06:02:00", "Notification", "Display is turned on"),
    ]

    public static let text = (start + badNight + [
        "",
        "Showing all currently held IOKit power assertions",
        "Assertion status system-wide:",
        "   PreventUserIdleSystemSleep     1",
    ]).joined(separator: "\n")
}
