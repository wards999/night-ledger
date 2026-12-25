import AppKit
import CryptoKit
import SleepCore
import SwiftUI

/// Updates when asked, as Vault and Glance do: Check for Updates makes one request to GitHub, and
/// Update Now downloads the new version, checks it, puts it in place of this one and reopens it.
@MainActor
enum UpdateChecker {
    private struct Problem: LocalizedError { let errorDescription: String? }

    private static var isBusy = false
    private static let status = UpdateStatus()
    private static var window: NSWindow?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func check() {
        guard !isBusy else {
            window?.makeKeyAndOrderFront(nil)
            return
        }
        isBusy = true
        showProgress("Checking for updates…")
        Task {
            defer { isBusy = false }
            do {
                show(try await ask())
            } catch {
                show("Couldn't check for updates", error.localizedDescription, offersPage: true)
            }
        }
    }

    private static func ask() async throws -> UpdateResult {
        guard let current = AppVersion(currentVersion) else {
            throw Problem(errorDescription: "This copy doesn't know its own version.")
        }
        var feed = Updates.feed
        var source = Updates.downloads
        #if SCREENSHOTS
        // Build machines try a whole update using a release list on their own disk.
        if let test = UserDefaults.standard.string(forKey: "updateFeed"), let url = URL(string: test) {
            feed = url
            source = "file:///"
        }
        #endif
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        note("Release list received")
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw Problem(errorDescription: status == 403 || status == 429
                ? "GitHub is limiting requests from your connection. Try again in an hour."
                : "GitHub replied with an error (\(status)).")
        }
        do {
            return try Updates.evaluate(data, current: current, downloads: source)
        } catch {
            throw Problem(errorDescription: "GitHub's reply couldn't be understood.")
        }
    }

    private static func show(_ result: UpdateResult) {
        switch result {
        case .available(let update):
            show("Wake Trace \(update.version) is available",
                 "You have version \(currentVersion)." + (update.isTest ? " The new one is marked as a test release." : "")
                     + " Update Now downloads it from GitHub, checks it, replaces this copy and reopens the app.",
                 action: "Update Now", dismiss: "Later") { install(update) }
            if isTestingInstall { install(update) }
        case .upToDate:
            show("You're up to date", "Wake Trace \(currentVersion) is the newest version.")
        case .noReleases:
            show("No releases yet", "You have version \(currentVersion). Nothing has been published to compare it with.")
        }
    }

    private static var isTestingInstall: Bool {
        #if SCREENSHOTS
        return UserDefaults.standard.bool(forKey: "testInstall")
        #else
        return false
        #endif
    }

    // MARK: - Installing

    private static func install(_ update: AvailableUpdate) {
        let app = Bundle.main.bundleURL
        // Also false when macOS runs a new download from a read-only place until it is moved.
        guard app.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            show("Wake Trace can't replace itself here",
                 "Move Wake Trace to your Applications folder and try again, or install the new version by hand.",
                 offersPage: true)
            return
        }
        isBusy = true
        showProgress("Downloading version \(update.version)…")
        Task {
            defer { isBusy = false }
            do {
                let old = try await Task.detached { try await replace(app, with: update) }.value
                reopen(app, deleting: old)
            } catch {
                show("Version \(update.version) wasn't installed",
                     error.localizedDescription + " You still have version \(currentVersion).", offersPage: true)
            }
        }
    }

    /// Returns where the old copy went. If anything fails, the running copy is left in place.
    nonisolated private static func replace(_ app: URL, with update: AvailableUpdate) async throws -> URL {
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: "WakeTrace-update-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let (download, response) = try await URLSession(configuration: .ephemeral).download(from: update.url)
        defer { try? files.removeItem(at: download) }
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw Problem(errorDescription: "The download failed (\(status)).")
        }
        let image = work.appending(path: "update.dmg")
        try files.moveItem(at: download, to: image)

        await showProgress("Checking the download…")
        guard try sha256(of: image) == update.sha256 else {
            throw Problem(errorDescription: "The download didn't match the fingerprint GitHub published for it, so it was deleted.")
        }

        await showProgress("Installing version \(update.version)…")
        let mount = work.appending(path: "mount", directoryHint: .isDirectory)
        guard run("/usr/bin/hdiutil", "attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path) else {
            throw Problem(errorDescription: "The download couldn't be opened.")
        }
        // Beside the running copy, so the swap is a rename on the same disk.
        let folder = app.deletingLastPathComponent()
        let new = folder.appending(path: ".WakeTrace-new.app", directoryHint: .isDirectory)
        let old = folder.appending(path: ".WakeTrace-old.app", directoryHint: .isDirectory)
        try? files.removeItem(at: new)
        try? files.removeItem(at: old)
        let copied = run("/usr/bin/ditto", mount.appending(path: "Wake Trace.app").path, new.path)
        if !run("/usr/bin/hdiutil", "detach", mount.path) { _ = run("/usr/bin/hdiutil", "detach", "-force", mount.path) }
        do {
            guard copied else { throw Problem(errorDescription: "The new version couldn't be copied.") }
            let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
            guard run("/usr/bin/codesign", "--verify", "--deep", "--strict", new.path),
                  info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info?["CFBundleShortVersionString"] as? String == update.version else {
                throw Problem(errorDescription: "The download isn't a complete copy of version \(update.version).")
            }
            try files.moveItem(at: app, to: old)
            do {
                try files.moveItem(at: new, to: app)
            } catch {
                try files.moveItem(at: old, to: app)
                throw error
            }
        } catch {
            try? files.removeItem(at: new)
            throw error
        }
        return old
    }

    nonisolated private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func run(_ tool: String, _ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    /// A small shell waits for this copy to quit, deletes it and opens the new one. For a moment macOS
    /// can think the old copy is still open and start nothing, so it looks and tries again.
    private static func reopen(_ app: URL, deleting old: URL) {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", #"""
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            /bin/rm -rf "$2"
            for try in 1 2 3 4 5; do
              /usr/bin/open "$3"
              sleep 3
              /usr/bin/pgrep -x -U "$(id -u)" WakeTrace >/dev/null && break
            done
            """#,
                           "sh", String(ProcessInfo.processInfo.processIdentifier), old.path, app.path]
        do {
            try shell.run()
        } catch {
            show("The new version is installed", "Quit Wake Trace and open it again to use it.")
            return
        }
        // An open sheet would otherwise stop the app quitting.
        NSApp.windows.forEach { $0.preventsApplicationTerminationWhenModal = false }
        NSApp.terminate(nil)
    }

    // MARK: - Messages

    // Not NSAlert: it always loads the app's icon, which freezes the app if macOS's icon service is slow.
    private static func show(_ title: String, _ text: String, action: String? = nil, dismiss: String = "OK",
                             perform: @escaping () -> Void = {}) {
        note("\(title): \(text)")
        status.title = title
        status.text = text
        status.isWorking = false
        status.action = action
        status.dismissTitle = dismiss
        status.perform = perform
        status.dismiss = { window?.orderOut(nil) }
        open()
    }

    private static func show(_ title: String, _ text: String, offersPage: Bool) {
        show(title, text, action: "Open Download Page", dismiss: "Not Now") {
            window?.orderOut(nil)
            NSWorkspace.shared.open(Updates.page)
        }
    }

    private static func showProgress(_ title: String) {
        note(title)
        status.title = title
        status.text = ""
        status.isWorking = true
        open()
    }

    private static func open() {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: UpdateView(status: status)))
            new.styleMask = [.titled]
            new.title = "Updates"
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        if !status.isWorking { DispatchQueue.main.async { note("Message on screen: \(window?.isVisible == true)") } }
    }

    /// Lets the build machines' tests see each step.
    private static func note(_ text: String) {
        #if SCREENSHOTS
        FileHandle.standardError.write(Data("\(Date().formatted(.iso8601)) \(text)\n".utf8))
        #endif
    }
}

@MainActor @Observable
private final class UpdateStatus {
    var title = ""
    var text = ""
    var isWorking = false
    var action: String?
    var dismissTitle = "OK"
    @ObservationIgnored var perform: () -> Void = {}
    @ObservationIgnored var dismiss: () -> Void = {}
}

private struct UpdateView: View {
    let status: UpdateStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if status.isWorking { ProgressView().controlSize(.small) }
                Text(status.title).font(.headline)
            }
            if !status.isWorking {
                Text(status.text).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    if let action = status.action {
                        Button(status.dismissTitle) { status.dismiss() }.keyboardShortcut(.cancelAction)
                        Button(action) { status.perform() }.keyboardShortcut(.defaultAction)
                    } else {
                        Button(status.dismissTitle) { status.dismiss() }.keyboardShortcut(.defaultAction)
                    }
                }
                .padding(.top, 6)
            }
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
    }
}
