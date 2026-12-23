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
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
        } detail: {
            switch model.section ?? .nights {
            case .nights: NightsView(model: model)
            case .repeats: RepeatsView(model: model)
            case .history: HistoryView(model: model)
            case .awake: AwakeView(model: model)
            case .settings: SettingsView(model: model)
            case .schedule: ScheduleView(model: model)
            }
        }
        .frame(minWidth: 860, minHeight: 480)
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
            if model.neverSleepsByItself {
                Label("This Mac is set never to sleep by itself on \(model.powerSource ?? "this power source").",
                      systemImage: "exclamationmark.triangle")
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
                        Text(blocker.process).font(.headline)
                        Spacer()
                        if let since = blocker.since {
                            Text("since \(since.formatted(date: .abbreviated, time: .shortened))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(blocker.explanation)
                    Text("\(blocker.type) · process \(blocker.pid) · \(blocker.reason)")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct SettingsView: View {
    let model: AppModel

    /// Every setting on any power source: familiar ones first, then the rest.
    private var keys: [String] {
        Set(model.profiles.flatMap { $0.settings.map(\.key) }).sorted {
            let known = (SettingInfo.isKnown($0), SettingInfo.isKnown($1))
            if known.0 != known.1 { return known.0 }
            return SettingInfo.describe($0).name.localizedCompare(SettingInfo.describe($1).name) == .orderedAscending
        }
    }
    private var profiles: [PowerProfile] { model.profiles.sorted { $0.source < $1.source } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = model.settingsError {
                    Label(error, systemImage: "exclamationmark.triangle")
                }
                if model.sleepDisabled {
                    Label("Sleep is switched off completely on this Mac.", systemImage: "exclamationmark.triangle")
                }
                Text("These are the settings macOS reports. This version only shows them.")
                    .foregroundStyle(.secondary)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 28, verticalSpacing: 12) {
                    GridRow {
                        Text("Setting")
                        ForEach(profiles) { profile in
                            Text(profile.source == model.powerSource ? "\(profile.source) (in use)" : profile.source)
                        }
                    }
                    .font(.headline)
                    Divider()
                    ForEach(keys, id: \.self) { key in
                        let info = SettingInfo.describe(key)
                        GridRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(info.name)
                                Text(info.help).font(.caption).foregroundStyle(.secondary)
                            }
                            .help(key)
                            ForEach(profiles) { profile in
                                Text(profile.settings.first { $0.key == key }.map(SettingInfo.display) ?? "Not reported")
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Settings")
        .onAppear { model.refreshStatus() }
    }
}

struct ScheduleView: View {
    let model: AppModel

    var body: some View {
        List {
            if let error = model.settingsError {
                Label(error, systemImage: "exclamationmark.triangle")
            }
            group("One-off", model.schedule.filter { !$0.repeats })
            group("Repeating", model.schedule.filter(\.repeats))
        }
        .navigationTitle("Scheduled")
        .onAppear { model.refreshStatus() }
    }

    private func group(_ title: String, _ events: [ScheduledEvent]) -> some View {
        SwiftUI.Section(title) {
            if events.isEmpty { Text("Nothing scheduled.").foregroundStyle(.secondary) }
            ForEach(events) { Text($0.text).textSelection(.enabled) }
        }
    }
}
