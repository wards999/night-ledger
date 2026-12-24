import SwiftUI
import SleepCore

extension HealthCheck.Level {
    var icon: String {
        switch self {
        case .unknown: "hourglass"
        case .normal: "checkmark.circle.fill"
        case .look: "eye.circle.fill"
        case .wrong: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .unknown: .gray
        case .normal: .green
        case .look: .orange
        case .wrong: .red
        }
    }
}

/// The verdict, with a way to the night that explains it.
struct HealthBanner: View {
    let health: HealthCheck
    /// For the menu bar panel, which is narrow.
    var isNarrow = false
    let show: (SleepCard.ID) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: health.level.icon).font(.title3).foregroundStyle(health.level.color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(health.level.rawValue).font(.headline)
                // Not fixedSize: in the main window that makes the page taller than the window.
                Text(health.detail).font(.callout).foregroundStyle(.secondary)
                if isNarrow { button.padding(.top, 4) }
            }
            Spacer(minLength: 0)
            if !isNarrow { button }
        }
    }

    @ViewBuilder private var button: some View {
        if let card = health.card { Button("Show Details") { show(card) } }
    }
}
