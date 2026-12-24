import AppKit
import ServiceManagement
import SwiftUI
import SleepCore

struct SettingsView: View {
    @Bindable var model: AppModel

    private var profiles: [PowerProfile] { model.settings.profiles.sorted { $0.source < $1.source } }
    private var reported: Set<String> { Set(profiles.flatMap { $0.settings.map(\.key) }) }
    private var readOnly: [String] {
        reported.filter { EditableSettings.control(for: $0) == nil }
            .sorted { SettingInfo.describe($0).name.localizedCompare(SettingInfo.describe($1).name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let error = model.settingsError ?? model.ledgerError {
                        Label(error, systemImage: "exclamationmark.triangle")
                    }
                    if model.settings.sleepDisabled {
                        Label("Sleep is switched off completely on this Mac.", systemImage: "exclamationmark.triangle")
                    }
                    Text("If your Mac is sleeping normally, leave these alone. Only settings this Mac reports are listed. Nothing changes until you review it and enter your password.")
                        .foregroundStyle(.secondary)
                    ForEach(EditableSettings.Group.allCases.filter { $0 != .advanced }, id: \.self) { group($0) }
                    WhileAsleepView(model: model)
                    DisclosureGroup("Advanced", isExpanded: $model.showsAdvanced) {
                        VStack(alignment: .leading, spacing: 26) {
                            grid(EditableSettings.keys(in: .advanced).filter(reported.contains), editable: true)
                            neverSleepRow
                            if !readOnly.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Shown only").font(.headline)
                                    grid(readOnly, editable: false)
                                }
                            }
                        }
                        .padding(.top, 12)
                    }
                    .font(.body)
                    SystemSettingsLinks()
                    backup
                    thisApp
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Screenshots of the advanced settings need the end of the page.
            .defaultScrollAnchor(UserDefaults.standard.bool(forKey: "advanced") ? .bottom : UserDefaults.standard.bool(forKey: "middle") ? .center : .top)
            Divider()
            bar
        }
        .navigationTitle("Settings")
        .onAppear {
            model.refreshStatus()
            model.loginItem.refresh()
        }
        // The user may have come back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.loginItem.refresh()
        }
    }

    @ViewBuilder private func group(_ group: EditableSettings.Group) -> some View {
        let keys = EditableSettings.keys(in: group).filter(reported.contains)
        if !keys.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(group.rawValue).font(.headline)
                grid(keys, editable: true)
            }
        }
    }

    private func grid(_ keys: [String], editable: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
            GridRow {
                Text("Setting").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(profiles) { profile in
                    Text(profile.title + (profile.source == model.powerSource ? " (now)" : ""))
                        .frame(width: 130, alignment: .leading)
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            ForEach(keys, id: \.self) { key in
                GridRow {
                    SettingName(key: key)
                    ForEach(profiles) { profile in
                        if let setting = profile.settings.first(where: { $0.key == key }) {
                            if editable, let scope = SettingScope(rawValue: profile.source) {
                                SettingControl(model: model, id: SettingID(scope, key))
                            } else {
                                Text(SettingInfo.display(setting)).textSelection(.enabled)
                            }
                        } else {
                            Text("Not offered").foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private var neverSleepRow: some View {
        HStack {
            SettingName(key: EditableSettings.sleepDisabledKey).frame(maxWidth: .infinity, alignment: .leading)
            SettingControl(model: model, id: SettingID(.wholeMac, EditableSettings.sleepDisabledKey))
        }
    }

    private var backup: some View {
        let changes = model.backupChanges
        return VStack(alignment: .leading, spacing: 10) {
            Text("Your original settings").font(.headline)
            HStack(spacing: 10) {
                SettingIcon("clock.arrow.circlepath", .green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Backup")
                    Text(backupText(changes.count)).font(.caption).foregroundStyle(.secondary)
                    if let error = model.backupError { Text(error).font(.caption).foregroundStyle(.orange) }
                    if model.backup?.smartPowerNapWasOn == true, model.smartPowerNapOff {
                        Text("Smart Power Nap was on then. Use Restore, under While asleep, to turn it back on.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button("Go Back to Backup…") { model.review(changes) }.disabled(changes.isEmpty)
            }
            HStack(spacing: 10) {
                SettingIcon("list.bullet", .gray)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Changes")
                    Text("Every change to your sleep settings, and whether Wake Trace or something else made it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Show Changes…") { model.isShowingChanges = true }
            }
        }
    }

    private func backupText(_ count: Int) -> String {
        guard let date = model.backup?.date else { return "Not made yet." }
        return "Made \(date.formatted(date: .abbreviated, time: .shortened)) and never overwritten. "
            + (count == 0 ? "Your settings match it." : count == 1 ? "1 setting is different now." : "\(count) settings are different now.")
    }

    private var thisApp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wake Trace").font(.headline)
            HStack(spacing: 10) {
                SettingIcon("menubar.rectangle", .indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open at login")
                    Text("Starts in the menu bar without opening this window.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let problem = model.loginItem.problem { Text(problem).font(.caption).foregroundStyle(.orange) }
                }
                Spacer()
                if model.loginItem.needsApproval {
                    Button("Allow in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                } else {
                    Toggle("Open at login", isOn: Binding { model.loginItem.isOn } set: { model.loginItem.set($0) })
                        .toggleStyle(.switch).labelsHidden()
                }
            }
            HStack(spacing: 10) {
                SettingIcon("arrow.down", .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(UpdateChecker.currentVersion)")
                    Text("Asks GitHub only when you choose this, then offers to install a newer version.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Check for Updates…") { UpdateChecker.check() }
            }
            HStack(spacing: 10) {
                SettingIcon("trash.fill", .gray)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remove Wake Trace")
                    Text("Puts your original settings back first, then moves the app to the Trash.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Remove…") { model.isRemoving = true }
            }
        }
    }

    private var bar: some View {
        HStack {
            let count = model.pendingChanges.count
            if count > 0 {
                Text(count == 1 ? "1 change not made yet" : "\(count) changes not made yet")
                Spacer()
                Button("Discard") { model.pending = [:] }
                Button("Review Changes…") { model.isReviewing = true }.buttonStyle(.borderedProminent)
            } else {
                let undo = model.undoChanges
                Text(undo.isEmpty ? "Wake Trace hasn't changed anything on this Mac."
                     : undo.count == 1 ? "1 setting changed by Wake Trace" : "\(undo.count) settings changed by Wake Trace")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Undo All…") { model.review(undo) }.disabled(undo.isEmpty)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

extension PowerProfile {
    var title: String {
        switch source {
        case "AC Power": "Plugged in"
        case "Battery Power": "On battery"
        default: source
        }
    }
}

private struct SettingName: View {
    let key: String

    var body: some View {
        let info = SettingInfo.describe(key)
        HStack(spacing: 10) {
            SettingIcon(info.icon, .setting(key))
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                Text(info.help).font(.caption).foregroundStyle(.secondary)
            }
        }
        .help(key)
    }
}

/// A white symbol on a coloured tile, as in System Settings.
private struct SettingIcon: View {
    private let image: Image
    private let colour: Color

    init(_ symbol: String, _ colour: Color) { self.init(Image(systemName: symbol), colour) }

    init(_ image: Image, _ colour: Color) {
        self.image = image
        self.colour = colour
    }

    var body: some View {
        image.renderingMode(.template).resizable().scaledToFit()
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .frame(width: 15, height: 15)
            .frame(width: 26, height: 26)
            .background(colour.gradient, in: .rect(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

private extension Color {
    /// One colour per kind of setting: sleep, screen, network, power, storage.
    static func setting(_ key: String) -> Color {
        switch key {
        case "sleep", "standby", "standbydelayhigh", "standbydelaylow", "powernap", "lidwake": .indigo
        case "displaysleep", "lessbright", "halfdim", "disablesleep": .orange
        case "womp", "tcpkeepalive", "networkoversleep", "proximitywake": .blue
        case "acwake", "autorestart", "lowpowermode", "powermode", "highstandbythreshold": .green
        default: .gray
        }
    }
}

/// Shows the value and collects a wanted one. It doesn't change the Mac.
private struct SettingControl: View {
    let model: AppModel
    let id: SettingID

    private static let minutes = [0, 1, 2, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180]
    private var current: String { model.settings.value(id) ?? "" }
    private var label: String { "\(SettingInfo.describe(id.key).name), \(id.scope.title)" }
    private var wanted: Binding<String> {
        Binding { model.pending[id] ?? current } set: { model.want(id, $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            control.labelsHidden().accessibilityLabel(label)
            if model.pending[id] != nil {
                Text("Currently \(display(current))").font(.caption).foregroundStyle(.orange)
            } else if let undo = model.undoChanges.first(where: { $0.id == id }) {
                Button("Undo to \(display(undo.to))") { model.want(id, undo.to) }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .frame(width: 130, alignment: .leading)
    }

    @ViewBuilder private var control: some View {
        switch EditableSettings.control(for: id.key) {
        case .onOff where current == "0" || current == "1":
            Toggle(label, isOn: Binding { wanted.wrappedValue == "1" } set: { wanted.wrappedValue = $0 ? "1" : "0" })
                .toggleStyle(.switch)
        case .minutes:
            picker(Set(Self.minutes + [Int(current), Int(wanted.wrappedValue)].compactMap { $0 }).sorted().map(String.init))
        case .choice(let values):
            picker(values.contains(current) ? values : values + [current])
        default:
            Text(display(current))
        }
    }

    private func picker(_ values: [String]) -> some View {
        Picker(label, selection: wanted) {
            ForEach(values, id: \.self) { Text(display($0)).tag($0) }
        }
    }

    private func display(_ value: String) -> String { SettingInfo.display(PowerSetting(key: id.key, value: value)) }
}

private struct WhileAsleepView: View {
    @Bindable var model: AppModel

    /// The same columns as the settings above.
    private var scopes: [SettingScope] {
        let found = model.settings.profiles.map(\.source).sorted().compactMap(SettingScope.init)
        return found.isEmpty ? [.mains, .battery] : found
    }
    private var width: CGFloat { CGFloat(scopes.count * 154 - 24) }

    var body: some View {
        @Bindable var actions = model.sleepActions
        VStack(alignment: .leading, spacing: 10) {
            Text("While asleep (experimental)").font(.headline)
            row(SettingIcon("powersleep", .indigo), "Smart Power Nap",
                "Can wake the Mac about once an hour. The off switch is unofficial, needs a restart, and a macOS update may undo it.") {
                Button(model.smartPowerNapOff ? "Restore…" : "Turn Off…") { model.isChangingSmartNap = true }
            }
            HStack(spacing: 24) {
                Spacer()
                ForEach(scopes, id: \.self) { scope in
                    Text(PowerProfile(source: scope.rawValue, settings: []).title + (scope.rawValue == model.powerSource ? " (now)" : ""))
                        .frame(width: 130, alignment: .leading)
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            row(SettingIcon("wifi", .blue), "Turn Wi-Fi off during sleep",
                actions.hasWifi ? "Stops network wakes. Find My and wake over Wi-Fi won't work while asleep." : "No Wi-Fi was found on this Mac.") {
                toggles("Turn Wi-Fi off during sleep", $actions.wifiOff).disabled(!actions.hasWifi)
            }
            if !model.scopesNeedingWifiOff.isEmpty {
                Label("Power Nap (wake for maintenance) is off \(model.scopesNeedingWifiOff.map(\.title).formatted()). On some Apple Silicon Macs that causes constant waking unless Wi-Fi is off during sleep too.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout)
            }
            row(SettingIcon(Image(nsImage: NSImage(named: NSImage.bluetoothTemplateName) ?? NSImage()), .blue), "Turn Bluetooth off during sleep",
                actions.hasBluetooth
                    ? "Stops headphones and other devices waking the Mac. A Bluetooth keyboard or mouse can't wake it either, so use the lid or power button."
                    : "This version of macOS doesn't offer a way to do this.") {
                toggles("Turn Bluetooth off during sleep", $actions.bluetoothOff).disabled(!actions.hasBluetooth)
            }
            row(SettingIcon("externaldrive.fill", .gray), "Disconnect external drives during sleep",
                "Unmounts them before sleep and reconnects them after. A drive that is in use is left alone.") {
                Toggle("Disconnect external drives during sleep", isOn: $actions.drivesOff)
            }
            Text("Wi-Fi, Bluetooth and drives come back when the Mac wakes fully. The choice depends on the power in use as the Mac goes to sleep. This only works while Wake Trace is running. You can close this window: it stays in the menu bar.")
                .font(.caption).foregroundStyle(.secondary)
            if let problem = actions.problem ?? model.smartNapMessage {
                Label(problem, systemImage: "info.circle")
            }
        }
        .confirmationDialog(model.smartPowerNapOff ? "Restore Smart Power Nap?" : "Turn off Smart Power Nap?",
                            isPresented: $model.isChangingSmartNap) {
            Button(model.smartPowerNapOff ? "Restore" : "Turn Off") { model.toggleSmartPowerNap() }
        } message: {
            Text(model.smartPowerNapOff
                 ? "This removes the override, so macOS makes its own choice again after a restart."
                 : "This adds an override to \(SmartPowerNap.file). Apple doesn't document it. It takes effect after a restart, and you can restore it here.")
        }
    }

    private func toggles(_ title: String, _ choice: Binding<SourceChoice>) -> some View {
        HStack(spacing: 24) {
            ForEach(scopes, id: \.self) { scope in
                Toggle("\(title), \(scope.title)", isOn: Binding { choice.wrappedValue[scope] } set: { choice.wrappedValue[scope] = $0 })
                    .frame(width: 130, alignment: .leading)
            }
        }
    }

    private func row(_ icon: SettingIcon, _ title: String, _ help: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(help).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control().toggleStyle(.switch).labelsHidden().frame(width: width, alignment: .leading).padding(.leading, 14)
        }
    }
}

/// Things macOS lets only the user change.
private struct SystemSettingsLinks: View {
    private static let links = [
        ("Battery", "battery.100percent", "com.apple.Battery-Settings.extension"),
        ("Notifications", "bell.badge", "com.apple.Notifications-Settings.extension"),
        ("Siri", "mic", "com.apple.Siri-Settings.extension"),
        ("Location Services", "location", "com.apple.settings.PrivacySecurity.extension?Privacy_LocationServices"),
        ("Login Items", "list.bullet", "com.apple.LoginItems-Settings.extension"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Only in System Settings").font(.headline)
            Text("macOS doesn't let apps switch these. They can also affect sleep.").foregroundStyle(.secondary)
            HStack {
                ForEach(Self.links, id: \.0) { name, icon, address in
                    Button(name, systemImage: icon) {
                        if let url = URL(string: "x-apple.systempreferences:" + address) { NSWorkspace.shared.open(url) }
                    }
                }
            }
        }
    }
}

/// Shows exactly what will happen before the password prompt, and what happened after it.
struct ReviewSheet: View {
    let model: AppModel
    @State private var changes: [SettingChange]
    @State private var isWorking = false
    @State private var result: String?
    @State private var isDone = false
    @State private var alsoWifi = true
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel) {
        self.model = model
        _changes = State(initialValue: model.pendingChanges)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isDone ? "Changes" : "Review changes").font(.title3.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(changes, id: \.id) { change in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(SettingInfo.describe(change.id.key).name), \(change.id.scope.title)")
                            Text("\(display(change, change.from)) → \(display(change, change.to))").font(.headline)
                            if let warning = change.warning {
                                Label(warning, systemImage: "exclamationmark.triangle").font(.callout)
                            }
                            // Only before the change: afterwards the ledger already holds the new value.
                            if !isWorking, !isDone, let item = model.ledger.undoable.first(where: { $0.id == change.id }), item.lastSet != change.from {
                                Label("Something else has changed this since Wake Trace set it to \(display(change, item.lastSet)).",
                                      systemImage: "info.circle").font(.callout)
                            }
                        }
                    }
                    if !wifiScopes(changes).isEmpty, !isDone {
                        VStack(alignment: .leading, spacing: 3) {
                            Toggle("Also turn Wi-Fi off during sleep \(wifiScopes(changes).map(\.title).formatted()) (recommended with Power Nap off)", isOn: $alsoWifi)
                            Text("Find My and wake over Wi-Fi won't work while asleep. Wake Trace must be running, so turn on Open at login too.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .disabled(isWorking)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let arguments = try? SettingCommand.arguments(for: changes), !isDone {
                Text("Command: pmset \(arguments.joined(separator: " "))")
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let result { Text(result) }
            HStack {
                if !isDone { Text("macOS will ask for your password.").font(.callout).foregroundStyle(.secondary) }
                Spacer()
                if isDone {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Make Changes") { apply() }.keyboardShortcut(.defaultAction).disabled(isWorking || changes.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 520, height: 400)
        .interactiveDismissDisabled(isWorking)
        #if SCREENSHOTS
        .task { if UserDefaults.standard.bool(forKey: "testApply") { apply() } }
        #endif
    }

    /// Where Power Nap is being turned off but Wi-Fi would stay on.
    private func wifiScopes(_ changes: [SettingChange]) -> [SettingScope] {
        guard model.sleepActions.hasWifi else { return [] }
        return changes.filter(\.turnsPowerNapOff).map(\.id.scope).filter { !model.sleepActions.wifiOff[$0] }
    }

    private func display(_ change: SettingChange, _ value: String) -> String {
        SettingInfo.display(PowerSetting(key: change.id.key, value: value))
    }

    private func apply() {
        isWorking = true
        result = nil
        Task {
            do {
                let addWifi = alsoWifi
                if let failed = try await model.apply(changes) {
                    isDone = true
                    // Only if Power Nap really is off now.
                    let scopes = addWifi ? wifiScopes(changes.filter { change in !failed.contains { $0.id == change.id } }) : []
                    for scope in scopes { model.sleepActions.wifiOff[scope] = true }
                    result = failed.isEmpty ? "Done. macOS now reports the new values."
                        : "macOS didn't keep: " + failed.map { SettingInfo.describe($0.id.key).name }.joined(separator: ", ")
                            + ". This Mac may not support changing it."
                    if !scopes.isEmpty { result? += " Wi-Fi will now turn off during sleep \(scopes.map(\.title).formatted())." }
                } else {
                    result = "Cancelled. Nothing was changed."
                }
            } catch {
                result = error.localizedDescription
            }
            isWorking = false
        }
    }
}
