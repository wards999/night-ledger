import SwiftUI
import SleepCore

extension DrainRating {
    var color: Color {
        switch self {
        case .low: .green
        case .medium: .orange
        case .high: .red
        }
    }
}

extension Night {
    var title: String { start.formatted(.dateTime.weekday(.abbreviated).day().month().year()) }

    var timeRange: String {
        let from = start.formatted(date: .omitted, time: .shortened)
        return "\(from) to \(end?.formatted(date: .omitted, time: .shortened) ?? "not recorded")"
    }
}

/// Shared by every page that depends on which log is open.
struct LogStateView<Content: View>: View {
    let model: AppModel
    let isEmpty: Bool
    let emptyText: String
    @ViewBuilder let content: Content

    var body: some View {
        if let error = model.historyError {
            ContentUnavailableView("Couldn't read the sleep log", systemImage: "exclamationmark.triangle",
                                   description: Text(error))
        } else if model.isLoading && model.history.events.isEmpty {
            ProgressView("Reading the sleep log…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isEmpty {
            ContentUnavailableView("Nothing to show yet", systemImage: "moon.zzz", description: Text(emptyText))
        } else {
            content
        }
    }
}

struct NightsView: View {
    @Bindable var model: AppModel
    @State private var selection: Night.ID?
    @State private var report: ReportRequest?

    /// Newest first.
    private var nights: [Night] { model.visibleNights.reversed() }
    private var selected: Night? { nights.first { $0.id == selection } ?? nights.first }
    private var hiddenCount: Int { model.nights.count - model.visibleNights.count }

    var body: some View {
        VStack(spacing: 0) {
            LogStateView(model: model, isEmpty: nights.isEmpty,
                         emptyText: hiddenCount > 0
                            ? "Only sleeps under an hour were found. Turn on short sleeps to see them."
                            : "Nights appear here once this Mac has slept. You can also open the example from the folder menu.") {
                HStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(nights) { night in
                                Button { selection = night.id } label: {
                                    NightCard(night: night, isSelected: night.id == selected?.id)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 310)
                    Divider()
                    if let selected {
                        NightDetail(night: selected, advice: model.advice(for: selected)) { model.review([$0]) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Toggle("Show sleeps under an hour", isOn: $model.showsShortSleeps)
                Spacer()
                if let warning = model.archiveWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                } else {
                    Text("\(nights.count) shown" + (hiddenCount > 0 ? ", \(hiddenCount) short hidden" : ""))
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .navigationTitle("Nights")
        .navigationSubtitle(model.source.label)
        .toolbar {
            Menu("Report", systemImage: "square.and.arrow.up") {
                Button("This Night…") { selected.map { report = ReportRequest(nights: [$0]) } }
                Button("All Nights Shown…") { report = ReportRequest(nights: nights) }
            }
            .disabled(nights.isEmpty)
            .help("Copy or save a report")
        }
        .sheet(item: $report) { ReportSheet(nights: $0.nights, advice: model.advice) }
        .onChange(of: model.source) { selection = nil }
    }
}

private struct NightCard: View {
    let night: Night
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(night.title).font(.headline)
                Spacer()
                RatingBadge(night: night)
            }
            Label(night.timeRange, systemImage: night.isLidClose ? "laptopcomputer" : "moon")
                .foregroundStyle(.secondary)
                .help(night.isLidClose ? "Slept because the lid was closed" : "Slept with the lid open, or without a lid")
            BatteryBar(night: night)
            Text(NightText.battery(night))
            HStack {
                Text(NightText.wakes(night.backgroundWakes.count))
                if let top = night.causes.first { Text((night.causes.count > 1 ? "· mostly " : "· ") + top.cause.title).lineLimit(1) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.4)),
                    in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

enum NightText {
    static func battery(_ night: Night) -> String {
        // The rating has its own badge on screen.
        var text = ReportWriter.battery(night)
        if let rating = night.rating { text = text.replacingOccurrences(of: " (\(rating.rawValue))", with: "") }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    static func wakes(_ count: Int) -> String {
        count == 0 ? "No background wakes" : count == 1 ? "1 background wake" : "\(count) background wakes"
    }
}

private struct RatingBadge: View {
    let night: Night

    var body: some View {
        if let rating = night.rating {
            Text("\(rating.rawValue) drain")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(rating.color.opacity(0.2), in: .capsule)
                .help(DrainRating.explanation)
        }
    }
}

/// Battery left on waking, with the part lost overnight picked out.
private struct BatteryBar: View {
    let night: Night

    var body: some View {
        if case .drained(let from, let to) = night.battery {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill((night.rating?.color ?? .gray).opacity(0.7))
                        .frame(width: space.size.width * Double(from) / 100)
                    Capsule().fill(Color(nsColor: .systemGray))
                        .frame(width: space.size.width * Double(to) / 100)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
    }
}

private struct NightDetail: View {
    let night: Night
    let advice: [Suggestion]
    let fix: (SettingChange) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(night.title).font(.title2.weight(.semibold))
                        RatingBadge(night: night)
                    }
                    Text(night.timeRange + (night.hours.map { " (\(ReportWriter.duration(Int($0 * 3600))))" } ?? ""))
                    Text(NightText.battery(night))
                    Text("\(NightText.wakes(night.backgroundWakes.count)), awake for \(ReportWriter.duration(night.secondsAwake)) in total")
                }

                if !night.causes.isEmpty {
                    group("What woke it") {
                        ForEach(night.causes) { tally in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tally.cause.title)
                                    Text(tally.cause.explanation).font(.caption).foregroundStyle(.secondary)
                                    if !tally.bookedBy.isEmpty {
                                        Text("Booked by \(tally.bookedBy.sorted().joined(separator: ", "))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text("\(tally.wakes)×").monospacedDigit()
                            }
                        }
                    }
                }
                if !advice.isEmpty {
                    group("Settings to check") {
                        ForEach(advice) { suggestion in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.title)
                                Text(suggestion.detail).font(.callout).foregroundStyle(.secondary)
                                if let change = suggestion.fix {
                                    Button("Turn Off…") { fix(change) }
                                }
                            }
                        }
                    }
                }
                if !night.backgroundWakes.isEmpty {
                    group("Each wake") {
                        ForEach(night.backgroundWakes) { wake in
                            HStack {
                                Text(wake.date.formatted(date: .omitted, time: .standard)).monospacedDigit()
                                    .frame(width: 95, alignment: .leading)
                                Text(wake.cause.title)
                                Spacer()
                                Text(wake.duration.map(ReportWriter.duration) ?? "–").foregroundStyle(.secondary)
                                Text(wake.charge.map { "\($0)%" } ?? "–").frame(width: 48, alignment: .trailing)
                            }
                            .help(wake.rawMessage)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .id(night.id)
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}

struct RepeatsView: View {
    let model: AppModel
    @State private var period = Period.month

    enum Period: String, CaseIterable, Identifiable {
        case week = "Last 7 days", month = "Last 30 days", all = "All history"
        var id: String { rawValue }
        var days: Int? { [.week: 7, .month: 30][self] }
    }

    /// Counted back from the newest night, so older saved logs work too.
    private var nights: [Night] {
        guard let days = period.days, let newest = model.visibleNights.last?.start else { return model.visibleNights }
        return model.visibleNights.filter { $0.start > newest.addingTimeInterval(-Double(days) * 86_400) }
    }

    var body: some View {
        let nights = nights
        let causes = RepeatCause.find(in: nights)
        VStack(spacing: 0) {
            HStack {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
                Spacer()
                Text(nights.count == 1 ? "1 night" : "\(nights.count) nights").foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            LogStateView(model: model, isEmpty: causes.isEmpty,
                         emptyText: "No background wakes were found in this period.") {
                List(causes) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.tally.cause.title).font(.headline)
                                if item.isRepeatOffender {
                                    Text("Repeat offender")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(.orange.opacity(0.2), in: .capsule)
                                        .help("Seen on at least three nights, and on at least half of them.")
                                }
                            }
                            Text(item.tally.cause.explanation).foregroundStyle(.secondary)
                            if !item.tally.bookedBy.isEmpty {
                                Text("Booked by \(item.tally.bookedBy.sorted().joined(separator: ", "))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(item.nightsSeen) of \(item.nightsTotal) nights")
                            Text("\(item.tally.wakes) \(item.tally.wakes == 1 ? "wake" : "wakes"), \(ReportWriter.duration(item.tally.secondsAwake)) awake")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Repeat causes")
        .navigationSubtitle(model.source.label)
    }
}
