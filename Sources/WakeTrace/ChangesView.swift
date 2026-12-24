import SwiftUI
import SleepCore

extension SettingsDiary.Note {
    var when: String {
        func shown(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }
        // A long gap means Wake Trace wasn't running when it changed.
        return date.timeIntervalSince(since) < 86_400 ? shown(date) : "Between \(shown(since)) and \(shown(date))"
    }
}

/// Every setting change Wake Trace knows of, newest first.
struct ChangesSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let entries = model.changeEntries
        VStack(alignment: .leading, spacing: 14) {
            Text("Setting changes").font(.title3.weight(.semibold))
            Text("Changes made elsewhere are noticed when the Mac sleeps or wakes, or when you open Wake Trace.")
                .foregroundStyle(.secondary)
            if entries.isEmpty {
                ContentUnavailableView("No changes yet", systemImage: "slider.horizontal.3")
            } else {
                List(entries) { entry in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.note.text)
                            Text(entry.note.when).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if entry.madeHere { Badge("Wake Trace", .indigo) } else { Badge("Something else", .orange) }
                    }
                    .padding(.vertical, 2)
                    .textSelection(.enabled)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600, height: 440)
    }
}
