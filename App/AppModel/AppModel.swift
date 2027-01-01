import AVFoundation
import AppKit
import Carbon
import MorseAgentWaiting
import MorseAudio
import MorseContext
import MorseCore
import MorseDictation
import MorseKeys
import MorseModels
import MorseSearch
import MorseShell
import MorseSpeech
import Observation

/// Connects the features to macOS, the shared pill, settings and history.
@MainActor
@Observable
final class AppModel {
    let diagnostics: Diagnostics
    var phase = Pill.Phase.loading {
        didSet {
            if phase != .problem { currentProblem = nil }
            if phase != .idle {
                setupReminder?.cancel()
                setupReminder = nil
                clearCopyPreview()
            }
            dictation.phaseChanged(to: phase)
            showPill()
        }
    }
    /// What went wrong, while `phase` is `.problem`: shown in the pill with its fix.
    var currentProblem: Problem?
    @ObservationIgnored var copyPreview: String?
    @ObservationIgnored var copiedRevision = false
    @ObservationIgnored var copyExpiry: Task<Void, Never>?
    /// The front app's name ("" if unknown) while Secure Keyboard Entry hides keys: the pill shows a lock.
    var blockedBy: String?
    /// Shows Settings in the main window. Set by the menu bar label, which can open windows.
    @ObservationIgnored var openSettings: (SettingsView.Section?) -> Void = { _ in }
    /// Opens the main window where it was left. Set the same way; `AppDelegate` calls it on reopen.
    @ObservationIgnored var openMain: () -> Void = {}
    /// The leftovers of cut features are being removed in this run (`removeLeftovers`).
    @ObservationIgnored var removingLeftovers = false
    var status = "Getting ready…"
    let history: HistoryStore
    var recent: RecentDictations { history.recent }
    var totals: DailyTotals { history.totals }
    var suggestedSpelling: FollowUp.Spelling?
    var keepHistory: Bool {
        get { history.keepHistory }
        set {
            guard newValue != history.keepHistory else { return }
            diagnostics.clear(persist: newValue)
            history.keepHistory = newValue
        }
    }

    /// The menu bar mark: idle, listening, working or a problem, each a template image in `Assets.xcassets`.
    var mark: Mark {
        switch phase {
        case .idle: .idle
        case .listening: .listening
        case .loading, .working: .working
        case .problem: .problem
        }
    }

    /// Keep the saved shortcut even when Dictation is off. Existing installs start enabled.
    var dictationEnabled = !AppDefaults.shared.bool(forKey: "dictationDisabled") {
        didSet {
            guard dictationEnabled != oldValue else { return }
            AppDefaults.shared.set(!dictationEnabled, forKey: "dictationDisabled")
            dictationAvailabilityChanged()
        }
    }

    /// Preferences key for the dictation keys.
    static let keysKey = "dictateKeys"

    /// The dictation keys. Saved, and used straight away when changed.
    var keys: KeyBindings {
        didSet {
            guard keys != oldValue else { return }
            keys.save(to: AppDefaults.shared, key: Self.keysKey)
            keysChanged(from: oldValue, to: keys)
        }
    }

    /// Opens the search window. Saved, and used straight away when changed. Nil is off.
    var searchKey: Shortcut? {
        didSet {
            guard searchKey != oldValue else { return }
            Shortcut.saveSearch(searchKey, in: AppDefaults.shared)
            useSearchKey()
        }
    }

    var meetingKeys: MeetingKeys {
        didSet {
            guard meetingKeys != oldValue else { return }
            meetingKeys.save(to: AppDefaults.shared)
            useMeetingKeys()
        }
    }

    let speechModels = SpeechModels(defaults: AppDefaults.shared, loader: SpeechEngines.loader)
    // Snapshots copy preferences, but must never resolve user account IDs to a real email or credential.
    let providers: ProviderSettings
    let library: LocalLibrary
    let appEmbeddings = AppEmbeddings()
    let localFiles: LocalFiles
    let fileWindow = FileSearchWindow()
    var cleanup: CleanupSettings { providers.cleanup }
    var accounts: ProviderAccounts { providers.accounts }
    let keyMonitor = KeyMonitor()
    /// The pill at the bottom of the screen: what Morse is doing, where you're looking.
    let pill = PillPanel()
    /// The panel beside System Settings while a permission is asked for.
    let privacyHelper = PrivacyHelper()
    /// Feeds the pill's voice level while listening.
    var levels: Task<Void, Never>?
    /// The dictation keys' hold-and-tap state machine.
    var trigger = Trigger(.oneKey(lone: false))
    var timer: Task<Void, Never>?
    /// `timer` is the one that listens for quiet.
    var awaitsQuiet = false
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    let dictation: DictationSession
    let meetings: MeetingDesk
    #if DEBUG || LIVE_TEST
        /// `just live-test` only: a recording to play in place of the mic on the next listen.
        var liveTestAudio = LiveTestAudio(environment: ProcessInfo.processInfo.environment)
    #endif
    let log = Log.make("app")
    /// Coding-agent sessions that told Morse they're done or need you. Memory only.
    var agentsWaiting = Waiting()
    @ObservationIgnored var agentListener: SignalListener?
    /// Settings → Coding agents: the hooks that send those signals.
    let agentHooks = AgentHookSetup(files: AgentHookFiles(helper: AgentHookFiles.helper()))
    @ObservationIgnored var agentExpiry: Task<Void, Never>?
    /// Notices an agent's app coming forward on its own, to clear what it shows.
    @ObservationIgnored var agentActivation: NSObjectProtocol?
    /// The front app's focused-window changes, while a session waits in it.
    @ObservationIgnored var agentWindowWatch: FocusedWindowWatch?

    init() {
        let testing = AppDefaults.snapshotting || ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1"
        let text = DownloadedText()
        let active = !testing && AppDefaults.launch.acceptsInput
        let searchDirectory =
            active
            ? AppIdentity.current.folder.appending(path: "File Search")
            : FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        localFiles = LocalFiles(directory: searchDirectory)
        let appIndex = AppIndex(onRemoval: { [localFiles] in localFiles.useEncoder(nil) }) {
            [appEmbeddings, localFiles] progress in
            let apps = await AppInventory.installed()
            try Task.checkCancellation()
            try await appEmbeddings.prepare(descriptions: apps.map(\.searchText), progress: progress)
            try Task.checkCancellation()
            await localFiles.useEncoder(
                FileEncoder(
                    revision: AppEmbeddings.revision,
                    documents: { try await appEmbeddings.documentVectors($0) },
                    query: { try await appEmbeddings.queryVector($0) },
                    image: { try await appEmbeddings.imageVector($0.pixels) },
                    audio: { try await appEmbeddings.audioVector($0) }))
        }
        let cleaner = OpenWhispr()
        library = LocalLibrary(text: text, cleaner: cleaner, appIndex: active ? appIndex : nil)
        providers = ProviderSettings(
            defaults: AppDefaults.shared, keys: AppDefaults.providerKeys, cleaner: cleaner, localText: text)
        dictation = DictationSession(
            audio: audio, speechModels: speechModels, providers: providers, words: AppDefaults.dictionary)
        meetings = MeetingDesk(speech: speechModels, library: library, providers: providers)
        let savedKeys = KeyBindings.load(from: AppDefaults.shared, key: Self.keysKey, default: .dictate)
        keys = savedKeys
        let search = Shortcut.savedSearch(in: AppDefaults.shared)
        searchKey = search
        var taken = Set(savedKeys.active.values)
        if let search { taken.insert(search) }
        meetingKeys = MeetingKeys.load(from: AppDefaults.shared).available(excluding: taken)
        history = HistoryStore(
            defaults: AppDefaults.shared,
            folder: AppDefaults.snapshotting
                ? FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                : AppIdentity.current.folder, automaticallyPrunes: !AppDefaults.snapshotting)
        diagnostics = Diagnostics(
            file: active ? AppIdentity.current.folder.appendingPathComponent("visual-diagnostics.json") : nil,
            persist: history.keepHistory)
        if AppDefaults.startupCheck { return }
        if keepHistory || !testing { history.load() }
        keyMonitor.onEvent = { [weak self] event, action in self?.handle(event, for: action) }
        dictation.host = self
        dictation.diagnostics = diagnostics
        observeModelLoads()
        library.searchEnabled = localFiles.enabled
        localFiles.onEnabledChange = { [weak self] enabled in
            self?.library.searchEnabled = enabled
        }
        localFiles.onEncoderChange = { [weak self] ready in self?.searchMeetings(byMeaning: ready) }
        if active { localFiles.startWatching() }
        if active { dictation.quiet = QuietSound(defaults: AppDefaults.shared) }
        if active { listenForAgents() }
        localFiles.refreshIfIdle()
        Task { await library.refresh() }
        keyMonitor.onSearch = { [weak self] in self?.showSearch() }
        keyMonitor.onHighlight = { [weak self] in self?.meetings.highlight() }
        keyMonitor.onQuickNote = { [weak self] in self?.meetings.quickNote() }
        useKeys()
        if AppDefaults.launch != .companion {
            Task { await prepare() }
        } else {
            phase = .idle
            status = AppDefaults.companionStatus
        }
        pill.onClick = { [weak self] in self?.pillClicked() }
        pill.model.discardTake = { [weak self] id in self?.dictation.discard(id) }
        pill.model.finishTake = { [weak self] id in
            guard let self, self.phase == .listening, self.dictation.activeTake == id else { return }
            let trim = self.trigger.isHandsFree
            self.resetDictationKeys()
            self.dictation.finish(trimQuiet: trim)
        }
        pill.onFix = { [weak self] in self?.fixProblem() }
        pill.onDismiss = { [weak self] in self?.dismissProblem() }
        meetings.show(in: self)
        if AppDefaults.launch.acceptsInput { watchSecureInput() }
        watchDownload()
        #if DEBUG || LIVE_TEST
            if AppDefaults.launch.acceptsInput { watchLiveTest() }
        #endif
        #if DEBUG
            testReopen()
            watchPillStage()
        #endif
    }

    /// Nothing to report: ready, with no message about the last dictation.
    var isReady: Bool { phase == .idle && status == "Ready. \(howTo)" }

    func prepare() async {
        // Nothing is asked for here: the microphone on the first dictation, Accessibility
        // on the first paste (or when a lone-modifier key is set).
        // So there's a word list to open and edit. Read on every dictation.
        try? AppDefaults.dictionary.words.createIfMissing()

        let loading = ContinuousClock.now
        await speechModels.start()
        // `observeModelLoads` has shown how the load ended.
        if speechModels.engine != nil {
            // Read by `just live-test` for the scoreboard's cold start (docs/quality/scoreboard.md).
            let sinceLaunch = Launch.milliseconds().map { "\($0) ms" } ?? "unknown"
            log.info(
                "ready to dictate: \(sinceLaunch, privacy: .public) after launch, model opened in \(loading.duration(to: .now).milliseconds) ms"
            )
            checkKeyAccess()
            if !AppDefaults.snapshotting { warmCleanup() }
            // Snapshot and live-test runs leave the Mac's models as they found them.
            if !AppDefaults.snapshotting, ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] != "1" {
                library.replaceDownloadedText(inUse: providers.usesDownloadedText, defaults: AppDefaults.shared)
                let old = await Leftovers.removeOldParakeet(active: speechModels.active, defaults: AppDefaults.shared)
                if old.removed > 0 {
                    log.notice("launch: removed Parakeet Clean and Verbatim, which Morse no longer has")
                }
            }
        }
    }

    /// The cleanup model on this Mac, when it's the one picked, loads now rather than on the
    /// first dictation, which would otherwise wait for it.
    private func warmCleanup() {
        Task {
            let started = ContinuousClock.now
            guard await cleanup.prewarmLocal() else { return }
            let sinceLaunch = Launch.milliseconds().map { "\($0) ms" } ?? "unknown"
            log.info(
                "cleanup model warm: \(sinceLaunch, privacy: .public) after launch, in \(started.duration(to: .now).milliseconds) ms"
            )
        }
    }

    /// Whether the lone dictation key can be heard, as last told to the user.
    var keyAccess = KeyAccess()

    /// Preferences key: set once the first dictation lands, and the first-run hint goes.
    static let hasDictatedKey = "hasDictated"
    var hasDictated = AppDefaults.shared.bool(forKey: AppModel.hasDictatedKey)

    /// Preferences key: the setup screen has opened once, so it never opens by itself again.
    static let setupShownKey = "setupShown"
    /// Setup temporarily replaces the sidebar and its pages in the Morse window.
    var setupReminder: Task<Void, Never>?
    var setupStart: SetupStart.Path?
    var setupAccess = Setup()
    var setupOpen = false {
        didSet { if !AppDefaults.snapshotting { showPill() } }
    }
    var setupDraft: SetupDraft?

    #if DEBUG
        /// Snapshots only: a dictation to show, and words already picked to fix.
        @ObservationIgnored var snapshotPick: (from: Int, to: Int, typed: String)?
        /// Sample dictations and the selected row for snapshots.
        @ObservationIgnored var snapshotHomeSelection: Int?
        @ObservationIgnored var snapshotHomeAppID: String?
        /// Snapshots only: the Insights page's day under the pointer (board frame P1).
        var snapshotInsightsDay: Date?
        /// Snapshots only: the popover row to start on, and whether to open Fix a Word.
        @ObservationIgnored var snapshotPopoverRow: (index: Int, fixing: Bool)?
        /// Snapshots only: the setup screen's state, and what's on its try-it page.
        var snapshotSetup: Setup.Page?
        var snapshotStart = ""
        var snapshotTried: String?
        /// Snapshots only: the speech model download the setup screen waits on.
        var snapshotDownload: Pill.Download?
    #endif
}
