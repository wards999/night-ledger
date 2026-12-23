import AppKit
import Observation
import SleepCore

enum Section: String, CaseIterable, Identifiable {
    case nights = "Nights"
    case repeats = "Repeat causes"
    case history = "History"
    case awake = "Awake now"
    case settings = "Settings"
    case schedule = "Scheduled"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .nights: "moon.zzz"
        case .repeats: "repeat"
        case .history: "list.bullet"
        case .awake: "cup.and.saucer"
        case .settings: "slider.horizontal.3"
        case .schedule: "calendar.badge.clock"
        }
    }
}

enum HistorySource: Equatable {
    case thisMac, example, file(String)

    var label: String {
        switch self {
        case .thisMac: "This Mac"
        case .example: "Example data"
        case .file(let name): name
        }
    }
}

@MainActor @Observable
final class AppModel {
    var section: Section? = .nights
    private(set) var history = SleepHistory()
    /// Oldest first.
    private(set) var nights: [Night] = []
    var showsShortSleeps = false
    private(set) var archiveWarning: String?
    private(set) var source = HistorySource.thisMac
    private(set) var isLoading = false
    private(set) var historyError: String?

    private(set) var blockers: [Blocker] = []
    private(set) var blockersError: String?
    private(set) var profiles: [PowerProfile] = []
    private(set) var schedule: [ScheduledEvent] = []
    private(set) var settingsError: String?
    private(set) var sleepDisabled = false
    private(set) var powerSource: String?

    /// Each load gets a number so a slow one can't overwrite a newer choice.
    private var loadNumber = 0

    init() {
        // For screenshots: `-section settings -example YES`. Written as defaults because
        // macOS treats loose arguments as files to open, which stops the window appearing.
        let options = UserDefaults.standard
        if let name = options.string(forKey: "section") {
            section = Section.allCases.first { $0.rawValue.lowercased().hasPrefix(name.lowercased()) } ?? .nights
        }
        refreshStatus()
        if options.bool(forKey: "example") { loadExample() } else { loadThisMac() }

        if options.bool(forKey: "checkUpdates") { UpdateChecker.check() }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    var visibleNights: [Night] { showsShortSleeps ? nights : nights.filter { !$0.isShort } }

    /// Current settings are only quoted for this Mac's own log.
    func advice(for night: Night) -> [Suggestion] {
        let used = night.events[0].powerSource == "AC" ? "AC Power" : "Battery Power"
        let profile = source == .thisMac ? profiles.first { $0.source == used } : nil
        return Advice.suggestions(for: night, profile: profile)
    }

    /// The current power source won't let the Mac sleep by itself.
    var neverSleepsByItself: Bool {
        sleepDisabled || profiles.first { $0.source == powerSource }?.value("sleep") == "0"
    }

    func refresh() {
        refreshStatus()
        if source == .thisMac { loadThisMac() }
    }

    func loadThisMac() {
        load(.thisMac) { try HistoryStore.update() }
    }

    func loadExample() {
        load(.example) { (LogParser.parse(ExampleLog.text), nil) }
    }

    func open(_ url: URL) {
        load(.file(url.lastPathComponent)) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return (LogParser.parse(String(decoding: try Data(contentsOf: url), as: UTF8.self)), nil)
        }
    }

    func fileFailed(_ error: Error) { historyError = error.localizedDescription }

    private func load(_ newSource: HistorySource, read: @escaping @Sendable () throws -> (log: ParsedLog, warning: String?)) {
        loadNumber += 1
        let number = loadNumber
        isLoading = true
        historyError = nil
        if source != newSource { (history, nights) = (SleepHistory(), []) }
        source = newSource
        Task {
            let result = await Task.detached {
                Result {
                    let (log, warning) = try read()
                    let history = HistoryBuilder.build(from: log)
                    return (history, NightBuilder.nights(in: history), warning)
                }
            }.value
            guard number == loadNumber else { return }
            isLoading = false
            switch result {
            case .success(let loaded): (history, nights, archiveWarning) = loaded
            case .failure(let error): historyError = error.localizedDescription
            }
        }
    }

    func refreshStatus() {
        powerSource = MacReader.currentPowerSource()
        do {
            blockers = try MacReader.blockers()
            blockersError = nil
        } catch {
            blockers = []
            blockersError = error.localizedDescription
        }
        Task {
            let result = await Task.detached {
                Result {
                    (SettingsParser.parseProfiles(try MacReader.pmset(["-g", "custom"])),
                     SettingsParser.sleepDisabled(in: try MacReader.pmset(["-g"])),
                     SettingsParser.parseSchedule(try MacReader.pmset(["-g", "sched"])))
                }
            }.value
            switch result {
            case .success(let (profiles, disabled, schedule)):
                self.profiles = profiles
                self.sleepDisabled = disabled
                self.schedule = schedule
                settingsError = nil
            case .failure(let error):
                settingsError = error.localizedDescription
            }
        }
    }
}
