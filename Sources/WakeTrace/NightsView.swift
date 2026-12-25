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
    @State private var report: ReportRequest?

    /// Newest first.
    private var cards: [SleepCard] { model.cards.reversed() }
    /// Short sleeps not already shown on a "Woke straight away" card.
    private var hiddenCount: Int {
        model.showsShortSleeps ? 0 : model.nights.filter { $0.isShort && !$0.wokeStraightAway }.count
    }

    var body: some View {
        let cards = cards
        let changes = model.changes(before: cards.reversed())
        let selected = cards.first { $0.id == model.selectedCard } ?? cards.first
        VStack(spacing: 0) {
            if let health = model.health {
                HealthBanner(health: health) { model.show($0) }.padding(12)
                Divider()
            }
            LogStateView(model: model, isEmpty: cards.isEmpty,
                         emptyText: hiddenCount > 0
                            ? "Only sleep under an hour was found. Turn on Show sleep under an hour to see it."
                            : "Sleep appears here once this Mac has slept. You can also open the example from the folder menu.") {
                HStack(spacing: 0) {
                    ScrollViewReader { list in ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(cards) { card in
                                Button { model.selectedCard = card.id } label: {
                                    CardLabel(card: card, isSelected: card.id == selected?.id, usual: model.usual,
                                              changes: changes[card.id]?.count ?? 0)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                        if !model.olderNights.isEmpty { OlderNights(nights: model.olderNights).padding(12) }
                    }
                    .onChange(of: model.selectedCard) { if let card = model.selectedCard { list.scrollTo(card) } }
                    }
                    .frame(width: 310)
                    Divider()
                    switch selected {
                    case .night(let night): NightDetail(night: night, advice: model.advice(for: night), usual: model.usual[night.id],
                                                         changes: changes[SleepCard.night(night).id] ?? []) { model.review([$0]) }
                    case .awake(let period): AwakeDetail(period: period, neverSleeps: model.source == .thisMac && model.neverSleepsByItself,
                                                           changes: changes[SleepCard.awake(period).id] ?? []) {
                        model.section = .settings
                    }
                    case .instant(let wakes): InstantDetail(wakes: wakes, changes: changes[SleepCard.instant(wakes).id] ?? [])
                    case nil: EmptyView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Toggle("Show sleep under an hour", isOn: $model.showsShortSleeps)
                Spacer()
                if let warning = model.archiveWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                } else {
                    Text("\(cards.count) shown" + (hiddenCount > 0 ? ", \(hiddenCount) short hidden" : ""))
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .navigationTitle("Sleep")
        .navigationSubtitle(model.source.label)
        .toolbar {
            Menu("Report", systemImage: "square.and.arrow.up") {
                Button("Selected Only…") { selected.map { report = ReportRequest(cards: [$0], changes: changes) } }
                Button("All Shown…") { report = ReportRequest(cards: cards, changes: changes) }
            }
            .disabled(cards.isEmpty)
            .help("Copy or save a report")
        }
        .sheet(item: $report) { ReportSheet(cards: $0.cards, usual: model.usual, changes: $0.changes, advice: model.advice) }
        .onChange(of: model.source) { model.selectedCard = nil }
        #if SCREENSHOTS
        .onChange(of: model.isLoading) {
            if let kind = UserDefaults.standard.string(forKey: "card") { model.selectedCard = cards.first { $0.id.hasPrefix(kind) }?.id }
        }
        #endif
    }
}

/// One line for each night over a year old.
private struct OlderNights: View {
    let nights: [OldNight]

    var body: some View {
        DisclosureGroup("Over a year ago (\(nights.count))") {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(nights.reversed()) { night in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(night.start.formatted(.dateTime.weekday(.abbreviated).day().month().year())
                             + ", \(night.start.formatted(date: .omitted, time: .shortened)) to \(night.end.formatted(date: .omitted, time: .shortened))")
                        Text(night.summary.prefix(1).uppercased() + night.summary.dropFirst()).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 8)
        }
    }
}

private struct CardLabel: View {
    let card: SleepCard
    let isSelected: Bool
    let usual: [Int: Usual]
    /// How many settings changed since the card before.
    let changes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch card {
            case .night(let night): NightCard(night: night, verdict: usual[night.id]?.verdict(on: night))
            case .awake(let period): AwakeCard(period: period)
            case .instant(let wakes): InstantCard(wakes: wakes)
            }
            if changes > 0 {
                Label(changes == 1 ? "1 setting changed before this" : "\(changes) settings changed before this", systemImage: "slider.horizontal.3")
                    .font(.callout).foregroundStyle(.blue)
            }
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

private struct NightCard: View {
    let night: Night
    let verdict: String?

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
            ForEach(night.warnings, id: \.self) {
                Label($0.rawValue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let verdict {
                Label(verdict, systemImage: verdict.hasPrefix("More") ? "arrow.up.right" : "arrow.down.right")
            }
            HStack {
                Text(NightText.wakes(night.backgroundWakes.count)).lineLimit(1).layoutPriority(1)
                if let top = night.causes.first { Text((night.causes.count > 1 ? "· mostly " : "· ") + top.cause.title).lineLimit(1) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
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
            Badge("\(rating.rawValue) drain", rating.color).help(DrainRating.explanation)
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
    let usual: Usual?
    let changes: [SettingsDiary.Note]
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

                if NightBatteryChart.canShow(night) { NightBatteryChart(night: night) }
                if !night.warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(night.warnings, id: \.self) {
                            Label($0.rawValue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                    }
                }
                ChangesList(notes: changes)
                if let usual {
                    group("Compared with usual") {
                        ForEach(usual.comparison(with: night), id: \.self) { Text($0) }
                        Text(usual.basis).font(.caption).foregroundStyle(.secondary)
                    }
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
                                    Button(change.to == "0" ? "Turn Off…" : "Turn On…") { fix(change) }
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
                                Text(wake.duration.map(ReportWriter.duration) ?? "–")
                                    .foregroundStyle((wake.duration ?? 0) >= Night.longWake ? Color.orange : Color.secondary)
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

}

private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title).font(.headline)
        content()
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
                Text(nights.count == 1 ? "1 sleep" : "\(nights.count) sleeps").foregroundStyle(.secondary)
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
                                    Badge("Repeat offender", .orange)
                                        .help("Seen in at least three sleeps, and in at least half of them.")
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
                            Text("\(item.nightsSeen) of \(item.nightsTotal) sleeps")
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
