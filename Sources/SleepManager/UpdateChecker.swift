import AppKit
import CryptoKit
import SleepCore

/// Updates when asked, as Vault and Glance do: Check for Updates makes one request to GitHub, and
/// Update Now downloads the new version, checks it, puts it in place of this one and reopens it.
@MainActor
enum UpdateChecker {
    private struct Problem: LocalizedError { let errorDescription: String? }

    private static var isBusy = false
    private static var panel: NSPanel?
    private static var panelText: NSTextField?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func check() {
        guard !isBusy else { return }
        isBusy = true
        note("Check asked for")
        Task {
            note("Check started")
            defer { isBusy = false }
            do {
                try await act(on: ask())
            } catch {
                await alert("Couldn't check for updates", error.localizedDescription, offersPage: true)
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

    private static func act(on result: UpdateResult) async {
        switch result {
        case .available(let update):
            var agreed = isTestingInstall
            if !agreed {
                agreed = await alert(
                    "Sleep Manager \(update.version) is available",
                    "You have version \(currentVersion)." + (update.isTest ? " The new one is marked as a test release." : "")
                        + " Update Now downloads it from GitHub, checks it, replaces this copy and reopens the app.",
                buttons: ["Update Now", "Later"])
            }
            if agreed { await install(update) }
        case .upToDate:
            await alert("You're up to date", "Sleep Manager \(currentVersion) is the newest version.")
        case .noReleases:
            await alert("No releases yet", "You have version \(currentVersion). Nothing has been published to compare it with.")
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

    private static func install(_ update: AvailableUpdate) async {
        let app = Bundle.main.bundleURL
        // Also false when macOS runs a new download from a read-only place until it is moved.
        guard app.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            await alert("Sleep Manager can't replace itself here",
                  "Move Sleep Manager to your Applications folder and try again, or install the new version by hand.",
                  offersPage: true)
            return
        }
        showProgress("Downloading version \(update.version)…")
        defer { panel?.orderOut(nil) }
        do {
            let old = try await Task.detached { try await replace(app, with: update) }.value
            await reopen(app, deleting: old)
        } catch {
            await alert("Version \(update.version) wasn't installed",
                  error.localizedDescription + " You still have version \(currentVersion).", offersPage: true)
        }
    }

    /// Returns where the old copy went. If anything fails, the running copy is left in place.
    nonisolated private static func replace(_ app: URL, with update: AvailableUpdate) async throws -> URL {
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: "SleepManager-update-\(UUID().uuidString)", directoryHint: .isDirectory)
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
        let new = folder.appending(path: ".SleepManager-new.app", directoryHint: .isDirectory)
        let old = folder.appending(path: ".SleepManager-old.app", directoryHint: .isDirectory)
        try? files.removeItem(at: new)
        try? files.removeItem(at: old)
        let copied = run("/usr/bin/ditto", mount.appending(path: "Sleep Manager.app").path, new.path)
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

    /// A small shell waits for this copy to quit, deletes it and opens the new one.
    private static func reopen(_ app: URL, deleting old: URL) async {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; /bin/rm -rf "$2"; /usr/bin/open "$3""#,
                           "sh", String(ProcessInfo.processInfo.processIdentifier), old.path, app.path]
        do {
            try shell.run()
        } catch {
            await alert("The new version is installed", "Quit Sleep Manager and open it again to use it.")
            return
        }
        // An open sheet would otherwise stop the app quitting.
        NSApp.windows.forEach { $0.preventsApplicationTerminationWhenModal = false }
        NSApp.terminate(nil)
    }

    // MARK: - Messages

    private static func alert(_ title: String, _ text: String, offersPage: Bool = false) async {
        let first = await alert(title, text, buttons: offersPage ? ["Open Download Page", "Not Now"] : ["OK"])
        if first, offersPage {
            NSWorkspace.shared.open(Updates.page)
        }
    }

    /// True if the first button was chosen. Opened from the run loop, not directly from a task:
    /// a task holds up the main queue until it returns, and the message can then stay undrawn.
    private static func alert(_ title: String, _ text: String, buttons: [String]) async -> Bool {
        panel?.orderOut(nil)
        note("\(title): \(text)")
        return await withCheckedContinuation { answer in
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    let alert = NSAlert()
                    alert.messageText = title
                    alert.informativeText = text
                    buttons.forEach { alert.addButton(withTitle: $0) }
                    NSApp.activate()
                    DispatchQueue.main.async { note("Message on screen: \(alert.window.isVisible)") }
                    answer.resume(returning: alert.runModal() == .alertFirstButtonReturn)
                }
            }
        }
    }

    /// Lets the build machines' tests see each step.
    private static func note(_ text: String) {
        #if SCREENSHOTS
        FileHandle.standardError.write(Data("\(Date().formatted(.iso8601)) \(text)\n".utf8))
        #endif
    }

    private static func showProgress(_ text: String) {
        note(text)
        if panel == nil {
            let label = NSTextField(labelWithString: text)
            label.frame = NSRect(x: 56, y: 22, width: 300, height: 20)
            let spinner = NSProgressIndicator(frame: NSRect(x: 20, y: 22, width: 20, height: 20))
            spinner.style = .spinning
            spinner.startAnimation(nil)
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 64),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Updating Sleep Manager"
            window.contentView?.addSubview(spinner)
            window.contentView?.addSubview(label)
            window.isFloatingPanel = true
            window.center()
            panel = window
            panelText = label
        }
        panelText?.stringValue = text
        panel?.orderFront(nil)
    }
}
