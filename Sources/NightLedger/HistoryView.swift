import SwiftUI
import SleepCore
import UniformTypeIdentifiers

struct HistoryView: View {
    let model: AppModel
    @State private var show = Show.all
    @State private var category: CauseCategory?
    @State private var search = ""
    @State private var selection: SleepEvent.ID?
    @State private var isChoosingFile = false

    enum Show: String, CaseIterable, Identifiable {
        case all = "Everything", background = "Background wakes", full = "Full wakes", sleeps = "Sleeps"
        var id: String { rawValue }

        func includes(_ event: SleepEvent) -> Bool {
            switch self {
            case .all: true
            case .background: event.kind == .darkWake
            case .full: event.kind == .fullWake
            case .sleeps: event.kind == .sleep
            }
        }
    }

    /// Newest first.
    private var events: [SleepEvent] {
        let newestFirst: [SleepEvent] = model.history.events.reversed()
        return newestFirst.filter(matches)
    }

    private func matches(_ event: SleepEvent) -> Bool {
        guard show.includes(event) else { return false }
        if let category, event.cause.category != category { return false }
        if search.isEmpty { return true }
        let searched: [String?] = [event.cause.title, event.rawCause, event.request?.process, event.request?.info]
        return searched.compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .navigationTitle("History")
        .navigationSubtitle(model.source.label)
        .searchable(text: $search, prompt: "Search causes")
        .toolbar {
            Menu("Open", systemImage: "folder") {
                Button("This Mac") { model.loadThisMac() }
                Button("Saved Log…") { isChoosingFile = true }
                Button("Example Data") { model.loadExample() }
            }
            .help("Choose which sleep log to show")
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.plainText, .log, .text]) { result in
            switch result {
            case .success(let url): model.open(url)
            case .failure(let error): model.fileFailed(error)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            model.open(url)
            return true
        }
        .onChange(of: model.source) { selection = nil }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if let error = model.historyError {
                ContentUnavailableView("Couldn't read the sleep log", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if model.isLoading && model.history.events.isEmpty {
                ProgressView("Reading the sleep log…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if events.isEmpty {
                ContentUnavailableView(
                    model.history.events.isEmpty ? "No sleep or wake events found" : "Nothing matches",
                    systemImage: "moon.zzz",
                    description: Text(model.history.events.isEmpty
                        ? "The log had no sleep history in it. Try again after the Mac has slept, or open the example."
                        : "Change the filters or clear the search."))
            } else {
                table
                if let id = selection, let event = events.first(where: { $0.id == id }) {
                    Divider()
                    EventDetail(event: event)
                }
            }
        }
    }

    private var controls: some View {
        HStack {
            Picker("Show", selection: $show) {
                ForEach(Show.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Cause", selection: $category) {
                Text("Any cause").tag(CauseCategory?.none)
                ForEach(CauseCategory.allCases) { Text($0.rawValue).tag(CauseCategory?.some($0)) }
            }
            Spacer()
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
    }

    private var table: some View {
        Table(events, selection: $selection) {
            TableColumn("Time") { Text($0.date.formatted(date: .abbreviated, time: .standard)) }
                .width(min: 180, ideal: 205)
            TableColumn("Event") { Text($0.kind.title) }.width(min: 110, ideal: 120)
            TableColumn("Cause") { Text($0.cause.title) }.width(min: 160, ideal: 215)
            TableColumn("Type") { Text($0.cause.category.rawValue) }.width(min: 80, ideal: 125)
            TableColumn("Lasted") { Text(Self.duration($0.duration)) }.width(min: 60, ideal: 70)
            TableColumn("Battery") { event in
                Text(event.charge.map { "\($0)%" + (event.powerSource == "AC" ? " (mains)" : "") } ?? "–")
            }
            .width(min: 80, ideal: 100)
        }
    }

    private var footer: some View {
        HStack {
            Text("\(model.history.count(.sleep)) sleeps · \(model.history.count(.darkWake)) background wakes · \(model.history.count(.fullWake)) full wakes")
            Spacer()
            if !model.history.unrecognised.isEmpty {
                Label("\(model.history.unrecognised.count) lines not understood", systemImage: "exclamationmark.triangle")
                    .help(model.history.unrecognised.prefix(5).joined(separator: "\n"))
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    static func duration(_ seconds: Int?) -> String {
        guard let seconds else { return "–" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }
}

private struct EventDetail: View {
    let event: SleepEvent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(event.cause.title).font(.headline)
                Text(event.cause.explanation)
                if let request = event.request {
                    Text("Booked by \(request.process) (\(request.request))" + (request.info.map { ": \($0)" } ?? ""))
                }
                Text("What macOS recorded").font(.caption).foregroundStyle(.secondary)
                Text(event.rawMessage + (event.wakeDetails.map { "\n" + $0 } ?? ""))
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .frame(height: 150)
    }
}
