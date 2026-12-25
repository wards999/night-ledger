import AppKit
import Observation
import SleepCore

enum Section: String, CaseIterable, Identifiable {
    case nights = "Sleep"
    case battery = "Battery"
    case repeats = "Repeat causes"
    case history = "History"
    case awake = "Awake now"
    case settings = "Settings"
    case schedule = "Scheduled"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .nights: "moon.zzz"
        case .battery: "battery.75percent"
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
    private(set) var awakePeriods: [AwakePeriod] = []
    private(set) var instantWakes: [InstantWakes] = []
    /// Nights over a year old, oldest first. Only while the window is open.
    private(set) var olderNights: [OldNight] = []
    /// What is normal for this Mac, for each night that has earlier ones to compare with.
    private(set) var usual: [Int: Usual] = [:]
    /// Nil if the saved one couldn't be read. It is then left alone, not overwritten.
    private(set) var diary = try? HistoryStore.readDiary()
    private(set) var backup = HistoryStore.readBackup()
    private(set) var backupError: String?
    var isShowingChanges = false
    var showsShortSleeps = false
    /// Nil shows the newest.
    var selectedCard: SleepCard.ID?
    private(set) var archiveWarning: String?
    private(set) var source = HistorySource.thisMac
    private(set) var isLoading = false
    private(set) var historyError: String?

    private(set) var blockers: [Blocker] = []
    private(set) var blockersError: String?
    private(set) var settings = SettingsSnapshot()
    private(set) var schedule: [ScheduledEvent] = []
    private(set) var settingsError: String?

    /// Values the user has chosen but not yet applied.
    var pending: [SettingID: String] = [:]
    var isReviewing = false
    var showsAdvanced = false
    private(set) var ledger = ChangeLedger()
    private(set) var ledgerError: String?
    let sleepActions = SleepActions()
    let loginItem = LoginItem()
    private(set) var scheduleMessage: String?
    private(set) var quitMessage: String?
    private(set) var smartPowerNapOff = false
    private(set) var smartNapMessage: String?
    var isChangingSmartNap = false
    var isRemoving = false
    /// Another app may have turned it off, and then it isn't ours to put back.
    var turnedSmartNapOff = UserDefaults.standard.bool(forKey: "turnedSmartNapOff") {
        didSet { UserDefaults.standard.set(turnedSmartNapOff, forKey: "turnedSmartNapOff") }
    }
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
        #if SCREENSHOTS
        if let log = options.string(forKey: "log") { open(URL(filePath: log)) } else if options.bool(forKey: "example") { loadExample() } else { loadThisMac() }
        #else
        if options.bool(forKey: "example") { loadExample() } else { loadThisMac() }
        #endif

        showsAdvanced = options.bool(forKey: "advanced")
        if options.bool(forKey: "checkUpdates") { Task { UpdateChecker.check() } } // Once the app has started.

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // A Mac that never slept sends no wake, so also look when its screen comes on after an hour.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screenOff = Date()
                self?.lookAtSettings()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookAtSettings() }
        }
        sleepActions.changed = { [weak self] in
            guard let self else { return }
            note(settings, at: Date())
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenCameOn() }
        }
    }

    /// Finds changes made elsewhere, such as in System Settings, before the Mac sleeps with them.
    private func lookAtSettings() {
        let date = Date()
        Task {
            if let now = await Task.detached(operation: { try? SettingsChanger.snapshot() }).value { note(now, at: date) }
        }
    }

    private func note(_ settings: SettingsSnapshot, at date: Date) {
        // Not while removing the app: its files may be on their way to the Trash.
        guard !isRemoving, !settings.profiles.isEmpty else { return }
        backUp(settings, at: date)
        guard var diary else { return }
        let scopes = settings.profiles.compactMap { SettingScope(rawValue: $0.source) }
        var now = settings.watched.merging(sleepActions.watched(scopes)) { $1 }
        now[SettingID(.wholeMac, "smartpowernap")] = smartPowerNapOff ? "0" : "1"
        diary.look(now, at: date)
        self.diary = diary
        // Losing a note isn't worth interrupting anyone for.
        try? HistoryStore.write(diary)
    }

    private func backUp(_ settings: SettingsSnapshot, at date: Date) {
        // Without the record of earlier changes, the values now may not be the originals.
        guard ledgerError == nil else { return }
        let original = backup ?? SettingsBackup(of: settings, smartPowerNapOn: !smartPowerNapOff, ledger: ledger, date: date)
        do {
            try HistoryStore.save(original)
            backup = original
            backupError = nil
        } catch {
            backupError = "The backup couldn't be saved: \(error.localizedDescription)"
        }
    }

    var backupChanges: [SettingChange] { backup?.changes(from: settings) ?? [] }

    var changeEntries: [ChangeEntry] {
        ChangeEntry.list(diary: diary, ledger: ledger, smartNapChanges: Self.smartNapChanges)
    }
    private static var smartNapChanges: [Date] {
        get { (UserDefaults.standard.array(forKey: "smartNapChanges") as? [Date]) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "smartNapChanges") }
    }

    /// The setting changes made before each card, for this Mac's own log or the example.
    func changes(before cards: [SleepCard]) -> [SleepCard.ID: [SettingsDiary.Note]] {
        switch source {
        case .thisMac: diary?.changes(before: cards) ?? [:]
        case .example: ExampleLog.diary.changes(before: cards)
        case .file: [:]
        }
    }

    private var screenOff: Date?
    private var lastRead = Date.distantPast

    private func screenCameOn() {
        guard let off = screenOff, -off.timeIntervalSinceNow >= AwakePeriod.shortest else { return }
        screenOff = nil
        Task {
            // Gives macOS time to write its log, and skips this if waking has just read it.
            try? await Task.sleep(for: .seconds(5))
            if -lastRead.timeIntervalSinceNow > 60 { refresh() }
        }
    }

    var visibleNights: [Night] { showsShortSleeps ? nights : nights.filter { !$0.isShort } }

    /// Oldest first.
    var cards: [SleepCard] { SleepCard.all(nights: visibleNights, awake: awakePeriods, instant: instantWakes) }

    /// Nil until a log has been read.
    var health: HealthCheck? {
        guard historyError == nil, !(isLoading && history.events.isEmpty) else { return nil }
        return HealthCheck.check(nights: nights, awake: awakePeriods, instant: instantWakes,
                                 ignoringAwake: source == .thisMac && neverSleepsByItself)
    }

    func show(_ card: SleepCard.ID) {
        section = .nights
        selectedCard = card
    }

    /// Current settings are only quoted for this Mac's own log.
    func advice(for night: Night) -> [Suggestion] {
        let used = night.events[0].powerSource == "AC" ? "AC Power" : "Battery Power"
        let profile = source == .thisMac ? settings.profiles.first { $0.source == used } : nil
        return Advice.suggestions(for: night, profile: profile)
    }

    /// Settings that stop the Mac sleeping by itself on the current power source.
    var sleepStoppers: [SleepStopper] { SleepStopper.find(in: settings, source: powerSource) }
    var neverSleepsByItself: Bool { !sleepStoppers.isEmpty }

    /// Power sources with Power Nap off but Wi-Fi left on during sleep.
    var scopesNeedingWifiOff: [SettingScope] {
        guard sleepActions.hasWifi else { return [] }
        return settings.profiles.filter { $0.value("powernap") == "0" }
            .compactMap { SettingScope(rawValue: $0.source) }.filter { !sleepActions.wifiOff[$0] }
    }

    var pendingChanges: [SettingChange] {
        pending.compactMap { id, value in
            guard let now = settings.value(id), now != value else { return nil }
            return SettingChange(id, from: now, to: value)
        }
        .sorted { ($0.id.key, $0.id.scope.rawValue) < ($1.id.key, $1.id.scope.rawValue) }
    }

    var undoChanges: [SettingChange] { ledger.undoChanges(from: settings) }

    func want(_ id: SettingID, _ value: String) {
        pending[id] = value == settings.value(id) ? nil : value
    }

    /// Goes straight to the review sheet with these changes and no others.
    func review(_ changes: [SettingChange]) {
        pending = Dictionary(uniqueKeysWithValues: changes.map { ($0.id, $0.to) })
        isReviewing = true
    }

    /// Returns the changes macOS didn't keep, or nil if the user cancelled.
    func apply(_ changes: [SettingChange]) async throws -> [SettingChange]? {
        defer { refreshStatus() }
        let failed = try await SettingsChanger.apply(changes)
        if failed != nil { pending = [:] }
        return failed
    }

    /// `gone` checks the fresh list, because macOS can report success without cancelling.
    func cancelWakes(_ command: String, gone: @escaping ([ScheduledEvent]) -> Bool) {
        do {
            guard try SettingsChanger.runAsAdministrator(command, prompt: "Wake Trace wants to cancel scheduled wakes.") else { return }
        } catch {
            scheduleMessage = error.localizedDescription
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            let now = await Task.detached { try? SettingsParser.parseSchedule(MacReader.pmset(["-g", "sched"])) }.value
            if let now { schedule = now }
            scheduleMessage = now.map(gone) == true ? "Cancelled."
                : "Something is still scheduled. macOS or an app may have booked it again."
        }
    }

    /// Asks the app to quit in the normal way, so it can still ask about unsaved work.
    func quit(_ app: NSRunningApplication) {
        let name = app.localizedName ?? "The app"
        quitMessage = nil
        app.terminate()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if !app.isTerminated { quitMessage = "\(name) is still open. It may be asking you something." }
            refreshStatus()
        }
    }

    func toggleSmartPowerNap() {
        let wantOff = !smartPowerNapOff
        do {
            guard try SettingsChanger.runAsAdministrator(
                wantOff ? SmartPowerNap.turnOffCommand : SmartPowerNap.restoreCommand,
                prompt: "Wake Trace wants to change Smart Power Nap.") else { return }
            Self.smartNapChanges.append(Date())
            refreshStatus()
            if smartPowerNapOff == wantOff { turnedSmartNapOff = wantOff }
            smartNapMessage = smartPowerNapOff == wantOff
                ? "Smart Power Nap will change when you restart the Mac." : "macOS didn't keep the Smart Power Nap change."
        } catch {
            smartNapMessage = error.localizedDescription
        }
    }

    func refresh() {
        refreshStatus()
        if source == .thisMac { loadThisMac() }
    }

    func loadThisMac() { loadThisMac(asksMacOS: true) }

    private func loadThisMac(asksMacOS: Bool) {
        let scope = HistoryStore.Scope(everything: isWindowOpen, asksMacOS: asksMacOS)
        load(.thisMac) { try HistoryStore.read(scope) }
    }

    private var isWindowOpen = false

    /// The menu bar needs only recent nights, so the rest is held only while the window is open.
    func windowChanged(isOpen: Bool) {
        isWindowOpen = isOpen
        // Closing only lets go of older nights, so what is saved will do.
        if source == .thisMac { loadThisMac(asksMacOS: isOpen) }
    }

    func loadExample() {
        load(.example) { LogReading(entries: LogParser.parse(ExampleLog.text).entries) }
    }

    func open(_ url: URL) {
        load(.file(url.lastPathComponent)) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let log = LogParser.parse(String(decoding: try Data(contentsOf: url), as: UTF8.self))
            return LogReading(entries: log.entries, unrecognised: log.unrecognised)
        }
    }

    func fileFailed(_ error: Error) { historyError = error.localizedDescription }

    private func load(_ newSource: HistorySource, read: @escaping @Sendable () throws -> LogReading) {
        loadNumber += 1
        let number = loadNumber
        isLoading = true
        historyError = nil
        if source != newSource { (history, nights, awakePeriods, instantWakes, usual, olderNights) = (SleepHistory(), [], [], [], [:], []) }
        source = newSource
        if newSource == .thisMac { lastRead = Date() }
        Task {
            let result = await Task.detached {
                Result {
                    let log = try read()
                    let history = HistoryBuilder.build(from: ParsedLog(entries: log.entries, unrecognised: log.unrecognised))
                    let nights = NightBuilder.nights(in: history)
                    return (history, nights, AwakeBuilder.periods(in: log.entries), InstantWakes.find(in: nights),
                            Usual.find(in: nights), log.older, log.warning)
                }
            }.value
            Memory.giveBack() // The log can be large.
            guard number == loadNumber else { return }
            isLoading = false
            switch result {
            case .success(let loaded): (history, nights, awakePeriods, instantWakes, usual, olderNights, archiveWarning) = loaded
            case .failure(let error): historyError = error.localizedDescription
            }
        }
    }

    func refreshStatus() {
        let date = Date()
        powerSource = MacReader.currentPowerSource()
        smartPowerNapOff = SmartPowerNap.isTurnedOff(FileManager.default.contents(atPath: SmartPowerNap.file))
        do {
            ledger = try SettingsChanger.readLedger()
            ledgerError = nil
        } catch {
            ledgerError = error.localizedDescription
        }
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
                    (try SettingsChanger.snapshot(),
                     SettingsParser.parseSchedule(try MacReader.pmset(["-g", "sched"])))
                }
            }.value
            switch result {
            case .success(let (settings, schedule)):
                self.settings = settings
                self.schedule = schedule
                settingsError = nil
                note(settings, at: date)
                #if SCREENSHOTS
                addTestPowerNap()
                if UserDefaults.standard.bool(forKey: "testRemove") { isRemoving = true }
                openTestReview()
                if UserDefaults.standard.bool(forKey: "testChanges") { isShowingChanges = true }
                if UserDefaults.standard.bool(forKey: "testGoBack"), !didOpenTestReview, !backupChanges.isEmpty {
                    didOpenTestReview = true
                    review(backupChanges)
                }
                #endif
            case .failure(let error):
                settingsError = error.localizedDescription
            }
        }
    }

    #if SCREENSHOTS
    /// Build machines only: opens the review sheet with two real changes.
    private var didOpenTestReview = false
    /// Virtual machines have no Power Nap or Wi-Fi, so pretend: `-testNap 0` or `-testNap 1`.
    private func addTestPowerNap() {
        guard let value = UserDefaults.standard.string(forKey: "testNap") else { return }
        if !settings.profiles.contains(where: { $0.source == "Battery Power" }), let first = settings.profiles.first {
            settings.profiles.append(PowerProfile(source: "Battery Power", settings: first.settings))
        }
        for index in settings.profiles.indices {
            settings.profiles[index].settings.append(PowerSetting(key: "powernap", value: value))
        }
    }
    private func openTestReview() {
        guard UserDefaults.standard.bool(forKey: "testReview"), !didOpenTestReview,
              let scope = settings.profiles.first.flatMap({ SettingScope(rawValue: $0.source) }) else { return }
        didOpenTestReview = true
        want(SettingID(scope, "sleep"), "45")
        want(SettingID(scope, "displaysleep"), "15")
        if UserDefaults.standard.bool(forKey: "testNap") { pending = [SettingID(scope, "powernap"): "0"] }
        isReviewing = true
    }
    #endif
}
