import SwiftUI
import SleepCore

/// Sleep Manager lives in the menu bar. It has a Dock icon only while its window is open.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the app, because only SwiftUI can open its windows.
    var openWindow: () -> Void = {}

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            // Once the window has gone.
            DispatchQueue.main.async { self?.leaveDockIfNoWindow() }
        }
        // Nobody asked to see it when macOS starts it at login.
        if !LoginItem.startedThisCopy { DispatchQueue.main.async { self.showWindow() } }
        #if SCREENSHOTS
        if UserDefaults.standard.bool(forKey: "testClose") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                NSApp.windows.filter { $0.styleMask.contains(.closable) }.forEach { $0.performClose(nil) }
            }
        }
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again brings the window back, even if the menu bar item is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func showWindow() {
        NSApp.setActivationPolicy(.regular)
        openWindow()
        NSApp.activate()
    }

    private func leaveDockIfNoWindow() {
        // Only the main window can be closed. The Updates message has no close button.
        let isOpen = NSApp.windows.contains { $0.styleMask.contains(.closable) && ($0.isVisible || $0.isMiniaturized) }
        if !isOpen { NSApp.setActivationPolicy(.accessory) }
    }
}

@main
struct SleepManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let _ = delegate.openWindow = { openWindow(id: "main") }
        Window("Sleep Manager", id: "main") {
            MainView(model: model)
        }
        .defaultSize(width: 1080, height: 680)
        .defaultLaunchBehavior(.suppressed) // AppDelegate decides.
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { UpdateChecker.check() }
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { model.refresh() }.keyboardShortcut("r")
            }
        }

        MenuBarExtra("Sleep Manager", systemImage: "moon.zzz") {
            MenuContent(model: model, open: delegate.showWindow)
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    let open: () -> Void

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
        Button("Open Sleep Manager", action: open)
        Button("Check Again") { model.refresh() }
        Button("Check for Updates…") { UpdateChecker.check() }
        Divider()
        Button("Quit Sleep Manager") { NSApp.terminate(nil) }
    }
}
