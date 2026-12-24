import SwiftUI
import SleepCore

/// The window's contents exist only while it is open, so the app stays small in the menu bar.
@Observable
final class WindowState {
    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            changed(isOpen)
            if !isOpen { Memory.giveBack() }
        }
    }
    @ObservationIgnored var changed: (Bool) -> Void = { _ in }
}

enum Memory {
    /// Freed memory stays with an app unless it offers it back to macOS.
    static func giveBack() {
        // Once SwiftUI has let go of what it was showing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { _ = malloc_zone_pressure_relief(nil, 0) }
    }
}

private struct WindowContent: View {
    let model: AppModel
    let window: WindowState

    var body: some View {
        if window.isOpen { MainView(model: model) } else { Color.clear.frame(minWidth: 860, minHeight: 480) }
    }
}

/// Wake Trace lives in the menu bar. It has a Dock icon only while its window is open.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the app, because only SwiftUI can open its windows.
    var openWindow: () -> Void = {}
    let window = WindowState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            // Once the window has gone.
            DispatchQueue.main.async { self?.leaveDockIfNoWindow() }
        }
        // Nobody asked to see it when macOS starts it at login.
        if LoginItem.startedThisCopy { NSApp.setActivationPolicy(.accessory) } else { showWindow() }
        #if SCREENSHOTS
        if UserDefaults.standard.bool(forKey: "testPanel") {
            // Clicks the menu bar icon, as the user would.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                let items = NSApp.windows.filter { $0.className.contains("StatusBarWindow") }
                    .compactMap { $0.value(forKey: "statusItem") as? NSStatusItem }
                items.first?.button?.performClick(nil)
                FileHandle.standardError.write(Data("Menu bar icons: \(items.count)\n".utf8))
            }
        }
        if UserDefaults.standard.bool(forKey: "testClose") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { Self.closeToMenuBar() }
        }
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again brings the window back, even if the menu bar item is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    /// The same as the window's red button.
    static func closeToMenuBar() {
        NSApp.windows.filter { $0.styleMask.contains(.closable) }.forEach { $0.performClose(nil) }
    }

    func showWindow() {
        MainActor.assumeIsolated { MenuBarHint.hide() }
        window.isOpen = true
        NSApp.setActivationPolicy(.regular)
        // macOS needs a moment to accept the change, or the window opens behind other apps.
        DispatchQueue.main.async {
            self.openWindow()
            NSApp.activate()
        }
    }

    /// Asks macOS to open the app again, which leads to `showWindow`. macOS brings an app it opens
    /// to the front, but can ignore a menu bar app that asks for that itself.
    func expand() {
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init()) { [weak self] _, error in
            if error != nil { DispatchQueue.main.async { self?.showWindow() } }
        }
    }

    private func leaveDockIfNoWindow() {
        // Only the main window can be closed. The messages have no close button.
        let isOpen = NSApp.windows.contains { $0.styleMask.contains(.closable) && ($0.isVisible || $0.isMiniaturized) }
        if !isOpen {
            NSApp.setActivationPolicy(.accessory)
            let wasOpen = window.isOpen
            window.isOpen = false
            if wasOpen { MainActor.assumeIsolated { MenuBarHint.showOnce() } }
        }
    }
}

@main
enum Main {
    @MainActor static func main() {
        if !HistoryStore.runAsHelperIfAsked() { WakeTraceApp.main() }
    }
}

struct WakeTraceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let _ = delegate.openWindow = { openWindow(id: "main") }
        let _ = delegate.window.changed = { [model] isOpen in
            // Not during the change itself, which can be part of drawing the window.
            DispatchQueue.main.async { model.windowChanged(isOpen: isOpen) }
        }
        Window("Wake Trace", id: "main") {
            WindowContent(model: model, window: delegate.window)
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

        MenuBarExtra("Wake Trace", systemImage: "moon.zzz") {
            MenuPanel(model: model, open: delegate.expand)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Drops down from the menu bar icon: a summary, and a button to expand it to the main window.
private struct MenuPanel: View {
    let model: AppModel
    let open: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var blockers: [String] {
        Array(Set(model.blockers.filter { $0.effect == .system }.map(\.process))).sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Wake Trace").font(.headline)
                Spacer()
                Button("Check Again", systemImage: "arrow.clockwise") { model.refresh() }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Read this Mac again")
            }
            if let health = model.health {
                HealthBanner(health: health, isNarrow: true) {
                    model.show($0)
                    expand()
                }
                .fixedSize(horizontal: false, vertical: true)
                Divider()
            }
            if let period = model.awakePeriods.last, period.end > model.visibleNights.last?.start ?? .distantPast {
                row("exclamationmark.triangle", "Didn't sleep",
                    ["\(period.title), \(period.timeRange)", period.keptAwakeBy])
            }
            if let night = model.visibleNights.last {
                row("moon.zzz", model.source == .thisMac ? "Last sleep" : "Last sleep (\(model.source.label))",
                    [night.timeRange, NightText.battery(night), NightText.wakes(night.backgroundWakes.count)])
            } else {
                row("moon.zzz", "Last sleep", [model.isLoading ? "Reading the sleep log…" : "None recorded yet"])
            }
            if let wake = model.history.events.last(where: \.isWake) {
                row("sun.max", "Last wake", [wake.date.formatted(date: .abbreviated, time: .shortened), wake.cause.title])
            }
            row("cup.and.saucer", "Awake now", awakeLines)
            Button(action: expand) {
                Label("Open Wake Trace", systemImage: "arrow.up.left.and.arrow.down.right").frame(maxWidth: .infinity)
            }
            .controlSize(.large).buttonStyle(.borderedProminent)
            Divider()
            HStack {
                Button("Check for Updates…") {
                    dismiss()
                    UpdateChecker.check()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            model.refresh()
            #if SCREENSHOTS
            if UserDefaults.standard.bool(forKey: "testExpand") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { expand() }
            }
            #endif
        }
    }

    private func expand() {
        dismiss()
        open()
    }

    private var awakeLines: [String] {
        var lines = model.blockersError != nil ? ["Couldn't check what is keeping the Mac awake"]
            : blockers.isEmpty ? ["No app is keeping this Mac awake"]
            : ["Kept awake by " + blockers.formatted()]
        if model.neverSleepsByItself { lines.append("Set never to sleep by itself") }
        return lines
    }

    private func row(_ icon: String, _ title: String, _ lines: [String]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.indigo).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                ForEach(lines, id: \.self) { Text($0).foregroundStyle(.secondary) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
