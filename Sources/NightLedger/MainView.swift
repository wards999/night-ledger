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
        .sheet(isPresented: $model.isReviewing) { ReviewSheet(model: model) }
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
