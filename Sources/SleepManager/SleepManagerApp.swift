import SwiftUI
import SleepCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window leaves the menu bar item running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct SleepManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Sleep Manager", id: "main") {
            MainView(model: model)
        }
        .defaultSize(width: 1080, height: 680)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { UpdateChecker.check() }
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { model.refresh() }.keyboardShortcut("r")
            }
        }

        MenuBarExtra("Sleep Manager", systemImage: "moon.zzz") {
            MenuContent(model: model)
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    private var blockers: [Blocker] { model.blockers.filter { $0.effect == .system } }

    var body: some View {
        if model.blockersError != nil {
            Text("Couldn't check what is keeping the Mac awake")
        } else if blockers.isEmpty {
            Text("No app is keeping this Mac awake")
        } else {
            Text("Keeping this Mac awake:")
            ForEach(Array(Set(blockers.map(\.process))).sorted(), id: \.self) { Text($0) }
        }
        if model.neverSleepsByItself { Text("Set never to sleep by itself") }
        if model.source == .thisMac, let wake = model.history.events.last(where: \.isWake) {
            Divider()
            Text("Last wake: \(wake.date.formatted(date: .abbreviated, time: .shortened))")
            Text(wake.cause.title)
        }
        if model.source == .thisMac, let night = model.visibleNights.last {
            Divider()
            Text("Last sleep: \(night.timeRange)")
            Text(NightText.battery(night))
            Text(NightText.wakes(night.backgroundWakes.count))
        }
        Divider()
        Button("Open Sleep Manager") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Check Again") { model.refresh() }
        Button("Check for Updates…") { UpdateChecker.check() }
        Divider()
        Button("Quit Sleep Manager") { NSApp.terminate(nil) }
    }
}
