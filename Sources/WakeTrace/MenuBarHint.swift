import SwiftUI

/// Says once, the first time the window is closed, that the app is still running.
@MainActor
enum MenuBarHint {
    private static let key = "toldAboutMenuBar"
    private static var window: NSWindow?
    fileprivate static let width: CGFloat = 320

    static func showOnce() {
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let new = NSWindow(contentViewController: NSHostingController(rootView: HintView(dismiss: hide)))
        // No close button, so it doesn't count as the main window.
        new.styleMask = [.titled]
        new.title = "Wake Trace"
        new.isReleasedWhenClosed = false
        new.level = .floating
        // Top right, near the icon it talks about. The window has no width of its own until it is shown.
        if let screen = NSScreen.main?.visibleFrame {
            new.setFrameTopLeftPoint(NSPoint(x: screen.maxX - width - 16, y: screen.maxY - 12))
        }
        window = new
        // Without taking the keyboard from the app the user has gone to.
        new.orderFrontRegardless()
    }

    /// Also when the window opens again, because it is then no longer true.
    static func hide() {
        window?.orderOut(nil)
        window = nil
    }
}

private struct HintView: View {
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wake Trace is still running").font(.headline)
            Text("Click \(Image(systemName: "moon.zzz")) in the menu bar to open it again. To stop it, choose Quit there.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("OK", action: dismiss).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: MenuBarHint.width, alignment: .leading)
    }
}
