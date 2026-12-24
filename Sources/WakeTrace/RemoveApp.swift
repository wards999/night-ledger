import AppKit
import SwiftUI
import SleepCore

extension AppModel {
    /// Settings this app changed that this Mac no longer reports, so they can't be put back.
    var unreachableUndo: [ChangeLedger.Undoable] { ledger.undoable.filter { settings.value($0.id) == nil } }

    /// Puts back everything this app changed, then moves it to the Trash and quits.
    /// Returns what went wrong, and then the app stays. Nil means it is on its way out.
    func removeApp(restoringSmartNap: Bool, deletingHistory: Bool) async -> String? {
        do {
            guard ledgerError == nil else { throw ChangeError(ledgerError ?? "") }
            guard let failed = try await SettingsChanger.restore(undoChanges, smartPowerNap: restoringSmartNap) else {
                refreshStatus()
                return "Cancelled. Nothing was changed or removed."
            }
            refreshStatus()
            guard failed.isEmpty else {
                throw ChangeError("macOS didn't put back: "
                                  + failed.map { SettingInfo.describe($0.id.key).name }.joined(separator: ", ") + ".")
            }
            guard !restoringSmartNap || !smartPowerNapOff else { throw ChangeError("Smart Power Nap couldn't be restored.") }
            if restoringSmartNap { turnedSmartNapOff = false }
        } catch {
            return "\(error.localizedDescription) Wake Trace is still installed."
        }

        sleepActions.turnEverythingOff()
        if let problem = sleepActions.radioProblem { return "\(problem) Wake Trace is still installed." }
        if loginItem.isOn || loginItem.needsApproval { loginItem.set(false) }
        if let problem = loginItem.problem {
            return "Your settings are back, but Open at login couldn't be turned off: \(problem)"
        }

        let files = FileManager.default
        do {
            try files.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
        } catch {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            return "Everything is back as it was, but macOS didn't let Wake Trace move itself. Quit it, then drag it to the Trash."
        }
        // Last, because it holds the record of what to put back.
        if deletingHistory {
            try? files.trashItem(at: HistoryStore.folder, resultingItemURL: nil)
            if let name = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: name) }
        }
        #if SCREENSHOTS
        FileHandle.standardError.write(Data("Removed. Login item: \(loginItem.isOn)\n".utf8))
        #endif
        // An open sheet would otherwise stop the app quitting.
        NSApp.windows.forEach { $0.preventsApplicationTerminationWhenModal = false }
        NSApp.terminate(nil)
        return nil
    }
}

/// Lists what will be put back before the app is removed.
struct RemoveSheet: View {
    let model: AppModel
    @State private var restoresSmartNap: Bool
    @State private var deletesHistory = false
    @State private var isWorking = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel) {
        self.model = model
        _restoresSmartNap = State(initialValue: model.turnedSmartNapOff)
    }

    var body: some View {
        let changes = model.undoChanges
        let actions = model.sleepActions
        VStack(alignment: .leading, spacing: 14) {
            Text("Remove Wake Trace").font(.title3.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("This puts back what Wake Trace changed, then moves it to the Trash.")
                    if changes.isEmpty {
                        Label("Your sleep settings are already as they were.", systemImage: "checkmark.circle")
                    }
                    ForEach(changes, id: \.id) { change in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(SettingInfo.describe(change.id.key).name), \(change.id.scope.title)")
                            Text("\(display(change, change.from)) → \(display(change, change.to))").font(.headline)
                        }
                    }
                    if !model.unreachableUndo.isEmpty {
                        Label("This Mac no longer lists: "
                              + model.unreachableUndo.map { SettingInfo.describe($0.id.key).name }.joined(separator: ", ")
                              + ". These can't be put back.", systemImage: "exclamationmark.triangle")
                    }
                    if model.smartPowerNapOff {
                        Toggle("Restore Smart Power Nap", isOn: $restoresSmartNap)
                        Text(model.turnedSmartNapOff ? "Wake Trace turned it off. It comes back after a restart."
                             : "It is off, but Wake Trace has no record of doing that. Another app may have, or an older version of this one.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if actions.wifiOff.isAny || actions.bluetoothOff.isAny || actions.drivesOff {
                        Label("Wi-Fi, Bluetooth and drives will be left alone during sleep.", systemImage: "checkmark.circle")
                    }
                    if model.loginItem.isOn { Label("Open at login will be turned off.", systemImage: "checkmark.circle") }
                    Divider()
                    Toggle("Also delete my saved sleep history", isOn: $deletesHistory)
                    Text("Scheduled wakes you cancelled can't be put back. Whatever booked them may do so again.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(isWorking)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle") }
            HStack {
                if !changes.isEmpty || restoresSmartNap {
                    Text("macOS will ask for your password.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).disabled(isWorking)
                Button("Restore and Remove", role: .destructive) { remove() }.disabled(isWorking)
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
        .interactiveDismissDisabled(isWorking)
        #if SCREENSHOTS
        .task {
            guard UserDefaults.standard.bool(forKey: "testRemove") else { return }
            try? await Task.sleep(for: .seconds(6)) // Long enough for a picture.
            remove()
        }
        #endif
    }

    private func display(_ change: SettingChange, _ value: String) -> String {
        SettingInfo.display(PowerSetting(key: change.id.key, value: value))
    }

    private func remove() {
        isWorking = true
        problem = nil
        Task {
            problem = await model.removeApp(restoringSmartNap: restoresSmartNap && model.smartPowerNapOff,
                                            deletingHistory: deletesHistory)
            isWorking = false
            #if SCREENSHOTS
            FileHandle.standardError.write(Data("\(problem ?? "Quitting")\n".utf8))
            #endif
        }
    }
}
