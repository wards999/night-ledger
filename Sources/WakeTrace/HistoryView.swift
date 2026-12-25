import SwiftUI
import SleepCore

struct HistoryView: View {
    let model: AppModel
    @AppStorage("historyView") private var layout = Layout.events
    /// Limits the events to one week or month, chosen from the summary.
    @State private var period: Period?
    @State private var show = Show.all
    @State private var category: CauseCategory?
    @State private var search = ""
    @State private var selection: SleepEvent.ID?

    enum Layout: String, CaseIterable, Identifiable {
        case events = "Events", weeks = "Weeks", months = "Months"
        var id: String { rawValue }
        var length: Calendar.Component? { [.weeks: .weekOfYear, .months: .month][self] }

        func title(_ span: DateInterval) -> String {
            self == .months ? span.start.formatted(.dateTime.month(.wide).year())
                : (span.start..<span.end.addingTimeInterval(-1)).formatted(date: .abbreviated, time: .omitted)
        }
    }

    struct Period {
        let title: String
        let summary: PeriodSummary
    }

    enum Show: String, CaseIterable, Identifiable {
        case all = "Everything", background = "Background wakes", full = "Full wakes", sleeps = "Sleep"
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
        return newestFirst.filter { period?.summary.contains($0.date) ?? true }.filter(matches)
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
            Group {
                if let length = layout.length { summary(by: length) } else { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .navigationTitle("History")
        .navigationSubtitle(model.source.label)
        .searchable(text: $search, prompt: "Search causes")
        .onChange(of: model.source) { (selection, period) = (nil, nil) }
        // The summary can't be searched, so show what was found.
        .onChange(of: search) { if !search.isEmpty { layout = .events } }
        #if SCREENSHOTS
        .onChange(of: model.nights.count, initial: true) {
            guard UserDefaults.standard.bool(forKey: "showPeriod"), let length = layout.length,
                  let row = PeriodSummary.list(events: model.history.events, nights: model.nights, by: length).last else { return }
            showEvents(in: row)
        }
        #endif
        .onChange(of: layout) { if layout != .events { (selection, period) = (nil, nil) } }
    }

    private func summary(by length: Calendar.Component) -> some View {
        let rows = PeriodSummary.list(events: model.history.events, nights: model.nights, by: length)
        return LogStateView(model: model, isEmpty: rows.isEmpty,
                            emptyText: "The log had no sleep history in it. Try again after the Mac has slept, or open the example.") {
            Table(rows) {
                TableColumn(length == .month ? "Month" : "Week") { Text(layout.title($0.span)) }
                    .width(min: 150, ideal: 180)
                TableColumn("Time asleep") { Text(ReportWriter.duration($0.secondsAsleep)) }
                    .width(min: 75, ideal: 85)
                TableColumn("Background wakes") { Text("\($0.backgroundWakes)") }
                    .width(min: 110, ideal: 115)
                TableColumn("Full wakes") { Text("\($0.fullWakes)") }
                    .width(min: 65, ideal: 70)
                TableColumn("Battery") { Text(Self.battery($0)) }
                    .width(min: 85, ideal: 95)
                TableColumn("Most common cause") { Text(Self.mainCause($0)).help(Self.mainCause($0)) }
                    .width(min: 130, ideal: 200)
                TableColumn("") { row in
                    Button("Show Events") { showEvents(in: row) }.buttonStyle(.link)
                }
                .width(min: 85, ideal: 90)
            }
        }
    }

    private func showEvents(in row: PeriodSummary) {
        let title = layout.title(row.span)
        (show, category, search) = (.all, nil, "")
        layout = .events
        period = Period(title: title, summary: row)
    }

    private static func battery(_ row: PeriodSummary) -> String {
        row.percentPerHour.map { "\($0.formatted(.number.precision(.fractionLength(1))))% an hour" } ?? "–"
    }

    private static func mainCause(_ row: PeriodSummary) -> String {
        row.causes.first.map { "\($0.wakes)× \($0.cause.title)" } ?? "–"
    }

    private var content: some View {
        VStack(spacing: 0) {
            LogStateView(model: model, isEmpty: events.isEmpty,
                         emptyText: model.history.events.isEmpty
                            ? "The log had no sleep history in it. Try again after the Mac has slept, or open the example."
                            : "Nothing matches. Change the filters or clear the search.") {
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
            Picker("View", selection: $layout) {
                ForEach(Layout.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if layout == .events {
                Picker("Show", selection: $show) {
                    ForEach(Show.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Cause", selection: $category) {
                    Text("Any cause").tag(CauseCategory?.none)
                    ForEach(CauseCategory.allCases) { Text($0.rawValue).tag(CauseCategory?.some($0)) }
                }
                if let period {
                    Button { self.period = nil } label: { Label(period.title, systemImage: "xmark.circle.fill") }
                        .help("Show events from every date")
                }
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
            TableColumn("Event") { Text($0.title) }.width(min: 125, ideal: 135)
            TableColumn("Cause") { Text($0.cause.title) }.width(min: 160, ideal: 215)
            TableColumn("Type") { Text($0.cause.category.rawValue) }.width(min: 80, ideal: 125)
            TableColumn("Then") { Text(Self.duration(of: $0)) }.width(min: 100, ideal: 115)
            TableColumn("Battery") { event in
                Text(event.charge.map { "\($0)%" + (event.powerSource == "AC" ? " (mains)" : "") } ?? "–")
            }
            .width(min: 80, ideal: 100)
        }
    }

    private var footer: some View {
        HStack {
            Text(layout == .events ? counts : "Battery is the loss during sleep of an hour or more. Weeks and months may be incomplete at either end.")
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

    private var counts: String {
        let events = model.history.events.filter { period?.summary.contains($0.date) ?? true }
        func count(_ kind: EventKind) -> Int { events.filter { $0.kind == kind }.count }
        return "\(count(.sleep)) sleeps · \(count(.darkWake)) background wakes · \(count(.fullWake)) full wakes"
    }

    /// How long it stayed that way: "asleep 1h 28m" or "awake 45s".
    private static func duration(of event: SleepEvent) -> String {
        guard let seconds = event.duration else { return "–" }
        let state = event.kind == .sleep ? "asleep " : event.isWake ? "awake " : ""
        return state + Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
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
