import SwiftUI
import SleepCore
import UniformTypeIdentifiers

struct MainView: View {
    @Bindable var model: AppModel
    @State private var isChoosingFile = false

    var body: some View {
        NavigationSplitView {
            List(selection: $model.section) {
                ForEach(Section.allCases) { section in
                    Label(section.rawValue, systemImage: section.icon).tag(section)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Close to Menu Bar", systemImage: "menubar.arrow.up.rectangle") { AppDelegate.closeToMenuBar() }
                    .buttonStyle(.borderless)
                    .help("Closes this window. Wake Trace keeps running in the menu bar.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
        } detail: {
            switch model.section ?? .nights {
            case .nights: NightsView(model: model)
            case .battery: BatteryView(model: model)
            case .repeats: RepeatsView(model: model)
            case .history: HistoryView(model: model)
            case .awake: AwakeView(model: model)
            case .settings: SettingsView(model: model)
            case .schedule: ScheduleView(model: model)
            }
        }
        .frame(minWidth: 860, minHeight: 480)
        #if SCREENSHOTS
        .onAppear { if UserDefaults.standard.bool(forKey: "dark") { NSApp.appearance = NSAppearance(named: .darkAqua) } }
        #endif
        .toolbar {
            Menu("Open", systemImage: "folder") {
                Button("This Mac") { model.loadThisMac() }
                Button("Saved Log…") { isChoosingFile = true }
                Button("Example Data") { model.loadExample() }
                Divider()
                Button("Show Saved History in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([HistoryStore.file])
                }
                .disabled(!FileManager.default.fileExists(atPath: HistoryStore.file.path))
            }
            .help("Choose which sleep log to show")
            Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() }
                .help("Read this Mac again")
        }
        .sheet(isPresented: $model.isReviewing) { ReviewSheet(model: model) }
        .sheet(isPresented: $model.isShowingChanges) { ChangesSheet(model: model) }
        .sheet(isPresented: $model.isRemoving) { RemoveSheet(model: model) }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.plainText, .log, .text]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error): model.fileFailed(error)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            open(url)
            return true
        }
    }

    /// Opens a saved log, moving to a page that shows it.
    private func open(_ url: URL) {
        if ![.nights, .repeats, .history].contains(model.section) { model.section = .nights }
        model.open(url)
    }
}

struct AwakeView: View {
    let model: AppModel

    var body: some View {
        List {
            if let error = model.blockersError {
                Label(error, systemImage: "exclamationmark.triangle")
            }
            if let message = model.quitMessage { Label(message, systemImage: "info.circle") }
            SwiftUI.Section("Settings that stop sleep") {
                if let error = model.settingsError {
                    Label(error, systemImage: "exclamationmark.triangle")
                } else if model.sleepStoppers.isEmpty {
                    Text("No sleep setting is stopping this Mac sleeping.").foregroundStyle(.secondary)
                }
                ForEach(model.sleepStoppers) { stopper in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(stopper.title, systemImage: "exclamationmark.triangle").font(.headline)
                            Text(stopper.detail)
                        }
                        Spacer()
                        Button(stopper.fix.to == "0" ? "Allow Sleep…" : "Set to \(stopper.fix.to) Minutes…") { model.review([stopper.fix]) }
                    }
                    .padding(.vertical, 4)
                }
            }
            group(.system, empty: "No app is keeping this Mac awake.")
            group(.display, empty: "No app is keeping the screen on.")
        }
        .navigationTitle("Awake now")
        .onAppear { model.refreshStatus() }
    }

    private func group(_ effect: Blocker.Effect, empty: String) -> some View {
        SwiftUI.Section(effect.rawValue) {
            let items = model.blockers.filter { $0.effect == effect }
            if items.isEmpty && model.blockersError == nil {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(items) { blocker in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(blocker.isInternetSharing ? "Internet Sharing" : blocker.process).font(.headline)
                        Spacer()
                        if let since = blocker.since {
                            Text("since \(since.formatted(date: .abbreviated, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(blocker.explanation)
                    if blocker.isInternetSharing {
                        Button("Open Sharing Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Sharing-Settings.extension") { NSWorkspace.shared.open(url) }
                        }
                    }
                    if let app = MacReader.quittableApp(blocker) {
                        Button("Quit \(app.localizedName ?? blocker.process)") { model.quit(app) }
                    }
                    Text("\(blocker.type) · process \(blocker.pid) · \(blocker.reason)")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct ScheduleView: View {
    let model: AppModel
    @State private var asking: Cancellation?

    private struct Cancellation {
        let title: String
        let command: String
        let gone: ([ScheduledEvent]) -> Bool
    }

    var body: some View {
        List {
            if let error = model.settingsError {
                Label(error, systemImage: "exclamationmark.triangle")
            }
            if let message = model.scheduleMessage { Label(message, systemImage: "info.circle") }
            group("One-off", model.schedule.filter { !$0.repeats }, cancelAll: Cancellation(
                title: "Cancel every one-off event?", command: ScheduledEvent.cancelAllCommand,
                gone: { $0.allSatisfy(\.repeats) }))
            group("Repeating", model.schedule.filter(\.repeats), cancelAll: Cancellation(
                title: "Cancel all repeating events, including any repeating sleep or shutdown?",
                command: ScheduledEvent.cancelRepeatingCommand, gone: { !$0.contains(where: \.repeats) }))
        }
        .navigationTitle("Scheduled")
        .onAppear { model.refreshStatus() }
        .confirmationDialog(asking?.title ?? "", isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } },
                            presenting: asking) { item in
            Button("Cancel Schedule", role: .destructive) { model.cancelWakes(item.command, gone: item.gone) }
            Button("Keep", role: .cancel) {}
        } message: { _ in
            Text("Wake Trace can't undo this. An alarm or reminder that relies on it may not wake the Mac. macOS and apps can book new events later.")
        }
    }

    /// "Today at 19:44", in the Mac's own date order.
    private static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private func group(_ title: String, _ events: [ScheduledEvent], cancelAll: Cancellation) -> some View {
        SwiftUI.Section(title) {
            if events.isEmpty { Text("Nothing scheduled.").foregroundStyle(.secondary) }
            ForEach(events) { event in
                HStack {
                    let about = event.description()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(about.title).font(.headline)
                        Text(((about.date.map { [Self.dates.string(from: $0)] } ?? []) + about.notes).joined(separator: " · "))
                        Text(event.text).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                    Spacer()
                    if let command = event.cancelCommand {
                        Button("Cancel…") {
                            asking = Cancellation(title: "Cancel this event?", command: command,
                                                  gone: { !$0.contains { $0.text == event.text } })
                        }
                    }
                }
            }
            if !events.isEmpty { Button("Cancel All \(title)…") { asking = cancelAll } }
        }
    }
}
