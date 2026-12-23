import AppKit
import SleepCore

/// Asks GitHub whether there is a newer release. Runs only when the user chooses it, and
/// never downloads or installs anything itself.
@MainActor
enum UpdateChecker {
    private static var isChecking = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                show(try await ask())
            } catch {
                alert("Couldn't check for updates", error.localizedDescription, offersPage: true)
            }
        }
    }

    private static func ask() async throws -> UpdateResult {
        guard let current = AppVersion(currentVersion) else {
            throw MacReader.ReadError(errorDescription: "This copy doesn't know its own version.")
        }
        var request = URLRequest(url: Updates.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw MacReader.ReadError(errorDescription: status == 403 || status == 429
                ? "GitHub is limiting requests from your connection. Try again in an hour."
                : "GitHub replied with an error (\(status)).")
        }
        do {
            return try Updates.evaluate(data, current: current)
        } catch {
            throw MacReader.ReadError(errorDescription: "GitHub's reply couldn't be understood.")
        }
    }

    private static func show(_ result: UpdateResult) {
        switch result {
        case .available(let version, let isTest):
            alert("Night Ledger \(version) is available",
                  "You have version \(currentVersion)." + (isTest ? " The new one is marked as a test release." : ""),
                  offersPage: true)
        case .upToDate:
            alert("You're up to date", "Night Ledger \(currentVersion) is the newest version.", offersPage: false)
        case .noReleases:
            alert("No releases yet", "You have version \(currentVersion). Nothing has been published to compare it with.",
                  offersPage: false)
        }
    }

    private static func alert(_ title: String, _ text: String, offersPage: Bool) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: offersPage ? "Open Download Page" : "OK")
        if offersPage { alert.addButton(withTitle: "Not Now") }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn, offersPage {
            NSWorkspace.shared.open(Updates.page)
        }
    }
}
