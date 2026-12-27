import AVFoundation
import AppKit
import Carbon
import MorseAgentWaiting
import MorseAudio
import MorseContext
import MorseCore
import MorseDictation
import MorseDo
import MorseKeys
import MorseModels
import MorseSearch
import MorseShell
import MorseSpeech
import Observation

/// Connects the two feature hosts to macOS, the shared pill, settings and history.
@MainActor
@Observable
final class AppModel {
    let diagnostics: VisualDiagnostics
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
    /// The front app's name while it has Secure Keyboard Entry on ("" if unknown):
    /// macOS then hides key presses from Morse, so the pill shows a lock.
    var blockedBy: String?
    /// Shows Settings in the main window. Set by the menu bar label, which can open windows.
    @ObservationIgnored var openSettings: (SettingsView.Section?) -> Void = { _ in }
    /// Opens the main window where it was left. Set the same way; opening Morse again
    /// from Finder, Spotlight or the Dock calls it (`AppDelegate`).
    @ObservationIgnored var openMain: () -> Void = {}
    /// The leftovers of cut features are being removed in this run (`removeLeftovers`).
    @ObservationIgnored var removingLeftovers = false
    var status = "Getting ready…"
    /// Dictation and the popover share a week of history, read back at launch.
    var historyUpdateFailures = 0
    let historyWriter = HistoryWriter()
    @ObservationIgnored var historyExpiry: Task<Void, Never>?
    var suggestedSpelling: FollowUp.Spelling?
    var recent = RecentDictations() {
        didSet { scheduleHistoryExpiry() }
    }
    /// Where history is kept. A snapshot run gets a throwaway file, never the real one.
    let history: HistoryFile =
        AppDefaults.snapshotting
        ? HistoryFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("morse-snapshot-history.json"))
        : .standard
    /// How much was dictated each day, past history's week: counts only, kept and cleared
    /// with history (`TotalsFile`).
    var totals = DailyTotals() {
        didSet { rebuildInsights() }
    }
    /// Built from `totals` when they change, so the popover opens without counting.
    private(set) var insights: InsightsSummary?
    private(set) var insightsBuilt = Date.distantPast
    func rebuildInsights() {
        insights = InsightsSummary(totals)
        insightsBuilt = .now
    }
    let totalsFile: TotalsFile =
        AppDefaults.snapshotting
        ? TotalsFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("morse-snapshot-totals.json"))
        : .standard
    /// What the assistant knows about the user (`AppModel+Memory`).
    var aboutYou = AboutYou()
    let aboutYouFile: AboutYouFile =
        AppDefaults.snapshotting
        ? AboutYouFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("morse-snapshot-about.json"))
        : .standard
    var rememberAboutYou = AppDefaults.shared.object(forKey: AppModel.rememberKey) as? Bool ?? true {
        didSet { AppDefaults.shared.set(rememberAboutYou, forKey: Self.rememberKey) }
    }
    var memoryNote: Chat.MemoryNote?
    @ObservationIgnored var privateSince = Date.now
    /// Preferences key for the history switch.
    static let historyKey = "keepHistory"
    /// History retention is independent of the Dictation and Assistant switches.
    /// Turning retention off deletes the file. New entries stay listed until Morse quits.
    var keepHistory: Bool {
        didSet {
            guard keepHistory != oldValue else { return }
            doing.visualPacing.clear()
            diagnostics.clear(persist: keepHistory)
            AppDefaults.shared.set(keepHistory, forKey: Self.historyKey)
            if keepHistory {
                saveHistory()
                saveTotals()
            } else {
                aboutYou = AboutYou()
                memoryNote = nil
                syncHistoryFiles()
            }
        }
    }
    /// The menu bar mark: idle, listening, working, or something's wrong.
    /// Each is a template image in `Assets.xcassets`.
    var mark: Mark {
        switch doing.session.phase {
        case .listening: return .listening
        case .thinking, .acting, .confirming: return .working
        default: break
        }
        return switch phase {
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

    let speechModels = SpeechModels(defaults: AppDefaults.shared, loader: SpeechEngines.loader)
    // Snapshots copy preferences, but must never resolve user account IDs to a real email or credential.
    let providers: ProviderSettings
    let library: LocalLibrary
    private let intentModel: DownloadedText
    var intentEngine: (any LocalTextEngine)? {
        intentModel.isInstalled && !intentModel.needsReplacing ? intentModel : nil
    }
    let appEmbeddings = AppEmbeddings()
    let localFiles: LocalFiles
    let fileWindow = FileSearchWindow()
    var cleanup: CleanupSettings { providers.cleanup }
    var assistant: AssistantSettings { providers.assistant }
    let keyMonitor = KeyMonitor()
    /// The do-it key: Morse does what you say on your Mac.
    let doing = DoCoordinator()
    /// The pill at the bottom of the screen: what Morse is doing, where you're looking.
    let pill = PillPanel()
    /// The pill is open into the card, to write a request (`AppModel+Chat.swift`).
    var chatOpen = false
    /// A request sent from the card is running: the chat stays up above the pill.
    var chatFollowsRun = false
    /// The panel beside System Settings while a permission is asked for.
    let privacyHelper = PrivacyHelper()
    /// Feeds the pill's voice level while listening.
    var levels: Task<Void, Never>?
    /// The dictation keys' hold-and-tap state machine.
    var trigger = Trigger(.oneKey(lone: false))
    var timer: Task<Void, Never>?
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    let dictation: DictationSession
    #if DEBUG || LIVE_TEST
        /// `just live-test` only: a recording to play in place of the mic on the next listen.
        var liveTestFeed: (url: URL, gain: Float)?
        /// `just do-suite` only: a made-up app's task, which must never reach a real one.
        var liveTestAlone = false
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
        let text = DownloadedText.app(removesReplaced: !testing && AppDefaults.launch.acceptsInput)
        intentModel = text
        let active = !testing && AppDefaults.launch.acceptsInput
        let searchDirectory =
            active
            ? AppIdentity.current.folder.appending(path: "File Search")
            : FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        localFiles = LocalFiles(directory: searchDirectory)
        let appIndex = AppIndex(onRemoval: { [localFiles] in localFiles.useEncoder(nil) }) {
            [appEmbeddings, localFiles] progress in
            let apps = await MacWorkspace().installedApps()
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
        library = LocalLibrary(text: text, appIndex: active ? appIndex : nil)
        providers = ProviderSettings(defaults: AppDefaults.shared, keys: AppDefaults.providerKeys, localText: text)
        dictation = DictationSession(
            audio: audio, speechModels: speechModels, providers: providers, words: AppDefaults.dictionary)
        keys = KeyBindings.load(from: AppDefaults.shared, key: Self.keysKey, default: .dictate)
        let retain = AppDefaults.shared.object(forKey: Self.historyKey) as? Bool ?? true
        keepHistory = retain
        diagnostics = VisualDiagnostics(
            file: active ? AppIdentity.current.folder.appendingPathComponent("visual-diagnostics.json") : nil,
            persist: retain)
        if AppDefaults.startupCheck { return }
        if keepHistory {
            recent = history.load(chatAge: Self.savedChatAge) { historyUpdateFailures += 1 }
            aboutYou = aboutYouFile.load()
            loadTotals()
        } else if !testing {
            // Saving can come back on later, and must follow the same limit.
            recent.chatAge = Self.savedChatAge
            // The switch survives a failed deletion. Retry without reading any history.
            syncHistoryFiles()
        }
        scheduleHistoryExpiry()
        keyMonitor.onEvent = { [weak self] event, action in self?.handle(event, for: action) }
        dictation.host = self
        dictation.diagnostics = diagnostics
        observeModelLoads()
        doing.model = self
        library.searchEnabled = localFiles.enabled
        localFiles.onEnabledChange = { [weak self] enabled in
            self?.library.searchEnabled = enabled
            if !enabled { self?.fileWindow.close() }
        }
        if active { localFiles.startWatching() }
        if active { listenForAgents() }
        localFiles.refreshIfIdle()
        Task { await library.refresh() }
        keyMonitor.onControl = { [weak self] down in self?.doing.key(down: down) }
        keyMonitor.keepsEscape = { [weak self] in self?.doing.holdsEscape ?? false }
        assistant.onSelectionChange = { [weak self] activationChanged in
            self?.doing.settingsChanged()
            if activationChanged {
                self?.doing.useKey()
                self?.showPill()
            }
        }
        useKeys()
        if AppDefaults.launch != .companion {
            Task { await prepare() }
        } else {
            phase = .idle
            status = AppDefaults.companionStatus
        }
        pill.onClick = { [weak self] in self?.pillClicked() }
        doing.canvas.model = self
        pill.model.canvas = doing.canvas
        pill.model.recover = { [weak self] recovery in self?.recover(recovery) }
        pill.onSend = { [weak self] text in self?.sendChat(text) }
        pill.onAnswer = { [weak self] text in self?.answerChat(text) }
        pill.onClose = { [weak self] in self?.closeChat() }
        pill.onClearChat = { [weak self] in self?.clearChat() }
        pill.model.togglePrivate = { [weak self] in self?.togglePrivateChat() }
        pill.model.undoMemory = { [weak self] note in self?.undoMemory(note) }
        pill.model.discardTake = { [weak self] id in self?.dictation.discard(id) }
        pill.model.finishTake = { [weak self] id in
            guard let self, self.phase == .listening, self.dictation.activeTake == id else { return }
            let trim = self.trigger.isHandsFree
            self.resetDictationKeys()
            self.dictation.finish(trimQuiet: trim)
        }
        pill.onDictate = { [weak self] in self?.handle(.click) }
        pill.onFix = { [weak self] in self?.fixProblem() }
        pill.onDismiss = { [weak self] in self?.dismissProblem() }
        pill.model.stopTask = { [weak self] id in self?.doing.stopFromChat(id) }
        pill.onCancel = { [weak self] in self?.doing.cancelCountdown() }
        pill.model.decideSend = { [weak self] id, sending in
            guard let self, doing.session.pendingReview?.id == id else { return }
            if !sending { return doing.session.escape() }
            guard doing.takesRequests, pill.draft.text.isEmpty else { return }
            doing.session.approve(id)
        }
        pill.onNow = { [weak self] in self?.doing.goNow() }
        if AppDefaults.launch.acceptsInput { watchSecureInput() }
        watchDownload()
        #if DEBUG || LIVE_TEST
            if AppDefaults.launch.acceptsInput { watchLiveTest() }
        #endif
        #if DEBUG
            if AppDefaults.launch.acceptsInput, let path = ProcessInfo.processInfo.environment["MORSE_VISUAL_EVAL"] {
                Task { await evaluateVisuals(in: URL(fileURLWithPath: path)) }
            }
            if AppDefaults.launch.acceptsInput, let path = ProcessInfo.processInfo.environment["MORSE_LOOK_EVAL"] {
                let folder = URL(fileURLWithPath: path)
                if let script = ProcessInfo.processInfo.environment["MORSE_LOOK_LIVE"] {
                    Task { await evaluateLiveLooks(script, into: folder) }
                } else if let set = ProcessInfo.processInfo.environment["MORSE_TALK_SET"] {
                    Task { await evaluateConversation(URL(fileURLWithPath: set), into: folder) }
                } else if let set = ProcessInfo.processInfo.environment["MORSE_MEMORY_SET"] {
                    Task { await evaluateMemory(URL(fileURLWithPath: set), into: folder) }
                } else if let set = ProcessInfo.processInfo.environment["MORSE_REQUEST_SET"] {
                    Task { await evaluateRequests(URL(fileURLWithPath: set), into: folder) }
                } else if let set = ProcessInfo.processInfo.environment["MORSE_LOOK_SET"] {
                    Task { await evaluateLooks(URL(fileURLWithPath: set), into: folder) }
                }
            }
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
    var setupAccess = Setup(mode: .computer)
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
        var snapshotTried: String?
        /// Snapshots only: the speech model download the setup screen waits on.
        var snapshotDownload: Pill.Download?
    #endif
}
