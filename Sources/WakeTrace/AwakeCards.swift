import SwiftUI
import SleepCore

/// A small coloured label on a card.
struct Badge: View {
    private let text: String
    private let color: Color

    init(_ text: String, _ color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.2), in: .capsule)
    }
}

private func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month().year()) }
private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

extension AwakePeriod {
    var title: String { day(start) }
    var timeRange: String { "\(time(start)) to \(time(end))" }
    var keptAwakeBy: String {
        holders.first.map { "Kept awake by \($0.process)" + (holders.count > 1 ? " and \(holders.count - 1) more" : "") }
            ?? "No app was recorded keeping it awake"
    }
}

struct AwakeCard: View {
    let period: AwakePeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(period.title).font(.headline)
                Spacer()
                Badge("Didn't sleep", .red)
            }
            Label(period.timeRange, systemImage: "cup.and.saucer").foregroundStyle(.secondary)
            Text("Awake for \(ReportWriter.duration(period.seconds)) with the screen off")
            Text(period.keptAwakeBy).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct InstantCard: View {
    let wakes: InstantWakes

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day(wakes.start)).font(.headline)
                Spacer()
                Badge("Woke straight away", .orange)
            }
            Label(wakes.sleeps.count == 1 ? time(wakes.start) : "\(time(wakes.start)) to \(time(wakes.end))", systemImage: "bolt")
                .foregroundStyle(.secondary)
            Text(wakes.sleeps.count == 1 ? "Went to sleep once and didn't stay asleep" : "Tried to sleep \(wakes.sleeps.count) times")
            if let cause = wakes.causes.first?.cause.title {
                Text(cause).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct AwakeDetail: View {
    let period: AwakePeriod
    /// This Mac is set never to sleep by itself now, which may not have been so then.
    let neverSleeps: Bool
    let changes: [SettingsDiary.Note]
    let openSettings: () -> Void

    var body: some View {
        Page(title: period.title, badge: Badge("Didn't sleep", .red)) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(period.timeRange) (\(ReportWriter.duration(period.seconds)))")
                Text("The screen was off, but the Mac stayed awake.")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("What kept it awake").font(.headline)
                if period.holders.isEmpty {
                    Text("macOS recorded no app. A sleep setting or a connected device can be the reason.")
                }
                ForEach(period.holders) { holder in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(holder.process)
                            Text(holder.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ReportWriter.duration(holder.seconds)).monospacedDigit()
                    }
                }
                if !period.holders.isEmpty {
                    Text("Times are close, not exact: macOS records these about every 15 minutes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ChangesList(notes: changes)
            if neverSleeps {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings to check").font(.headline)
                    Text("This Mac is now set never to sleep by itself on this power source. That alone would keep it awake.")
                    Button("Open Settings") { openSettings() }
                }
            }
        }
        .id(period.id)
    }
}

struct InstantDetail: View {
    let wakes: InstantWakes
    let changes: [SettingsDiary.Note]

    var body: some View {
        Page(title: day(wakes.start), badge: Badge("Woke straight away", .orange)) {
            Text("The Mac went to sleep, then woke fully within a minute.")
            VStack(alignment: .leading, spacing: 8) {
                Text("What woke it").font(.headline)
                ForEach(wakes.causes) { tally in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tally.cause.title)
                            Text(tally.cause.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(tally.wakes)×").monospacedDigit()
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Each time").font(.headline)
                ForEach(wakes.sleeps) { sleep in
                    HStack {
                        Text(sleep.start.formatted(date: .omitted, time: .standard)).monospacedDigit()
                            .frame(width: 95, alignment: .leading)
                        Text(sleep.events.last?.cause.title ?? "")
                        Spacer()
                        Text("asleep \(ReportWriter.duration(Int(sleep.end?.timeIntervalSince(sleep.start) ?? 0)))")
                            .foregroundStyle(.secondary)
                    }
                    .help(sleep.events.last?.rawMessage ?? "")
                }
            }
            ChangesList(notes: changes)
            Text("If this keeps happening, unplug devices one at a time to find the one responsible.")
                .foregroundStyle(.secondary)
        }
        .id(wakes.id)
    }
}

/// Settings changed since the card before, so their effect can be judged.
struct ChangesList: View {
    let notes: [SettingsDiary.Note]

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Settings changed before this").font(.headline)
                ForEach(notes, id: \.change.id) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.text)
                        Text(when(note)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func when(_ note: SettingsDiary.Note) -> String {
        func shown(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }
        // A long gap means Wake Trace wasn't running when it changed.
        return note.date.timeIntervalSince(note.since) < 86_400 ? "Noticed \(shown(note.date))"
            : "Changed between \(shown(note.since)) and \(shown(note.date))"
    }
}

private struct Page<Content: View>: View {
    let title: String
    let badge: Badge
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(title).font(.title2.weight(.semibold))
                    badge
                }
                content
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
    }
}
