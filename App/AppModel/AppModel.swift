import AVFoundation
import AppKit
import Carbon
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
import MorseKeys
import MorseModels
import MorsePipeline
import MorseShell
import MorseSpeech
import MorseVoice
import Observation

/// Hold the dictation key and talk, or tap it to talk hands-free:
/// record → transcribe → paste.
///
/// Split by concern across `App/AppModel/`: this file holds the state, and each
/// `AppModel+*.swift` extension one job. Members the extensions use are internal, not
/// private, because Swift can't share private members across files. Views should still
/// only read `phase`, `status`, `currentProblem` and `recent`.
@MainActor
@Observable
final class AppModel {
    enum Phase { case loading, idle, listening, working, problem }

    var phase = Phase.loading {
        didSet {
            if phase != .problem { currentProblem = nil }
            if phase != .working {
                slowCleanup?.cancel()
                slowCleanup = nil
                cleaningWith = nil
            }
            showPill()
        }
    }
    /// Who cleanup is waiting on, once it has taken longer than `slowCleanupAfter`.
    var cleaningWith: String?
    var slowCleanup: Task<Void, Never>?
    /// Fast cleanups (most under a second) never name anyone; a slow one says who it waits
    /// on, so it doesn't look stuck.
    static let slowCleanupAfter: Duration = .milliseconds(1500)

    /// What went wrong, while `phase` is `.problem`: shown in the pill with its fix.
    var currentProblem: Problem?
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
    @ObservationIgnored var historyExpiry: Task<Void, Never>?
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
    /// Preferences key for the history switch.
    static let historyKey = "keepHistory"
    /// History retention is independent of the Dictation and Assistant switches.
    /// Turning retention off deletes the file. New entries stay listed until Morse quits.
    var keepHistory: Bool {
        didSet {
            guard keepHistory != oldValue else { return }
            AppDefaults.shared.set(keepHistory, forKey: Self.historyKey)
            if keepHistory {
                saveHistory()
                saveTotals()
            } else {
                syncHistoryFiles()
            }
        }
    }
    /// At key-down and through the last effect.
    var privacy = TakePrivacy(front: nil)
    /// The app in front when the key went down: where the text is going.
    var frontName = ""
    var frontBundleID: String?
    var frontApp: FrontApp? { privacy.front }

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
    var cleanup: CleanupSettings { providers.cleanup }
    var assistant: AssistantSettings { providers.assistant }
    let keyMonitor = KeyMonitor()
    /// The do-it key: Morse does what you say on your Mac.
    let doing = DoCoordinator()
    /// The pill at the bottom of the screen: what Morse is doing, where you're looking.
    let pill = PillPanel()
    /// The pill is open into the card, to write a request (`AppModel+Chat.swift`).
    var chatOpen = false
    /// The mic’s destination, fixed before a click elsewhere or a run finishing can change it.
    var chatTake: Chat.Draft.Destination?
    /// A request sent from the card is running: the chat stays up above the pill.
    var chatFollowsRun = false
    /// The panel beside System Settings while a permission is asked for.
    let privacyHelper = PrivacyHelper()
    /// Feeds the pill's voice level while listening.
    var levels: Task<Void, Never>?
    /// The dictation keys' hold-and-tap state machine.
    var trigger = Trigger(.oneKey(lone: false))
    var timer: Task<Void, Never>?
    let recorder = Recorder()
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    /// Register a released take before closing the mic.
    @ObservationIgnored var takes = TakeQueue<Recording>()
    var take: Int { takes.lastID }
    #if DEBUG || LIVE_TEST
        /// `just live-test` only: a recording to play in place of the mic on the next listen.
        var liveTestFeed: (url: URL, gain: Float)?
    #endif
    /// Context preparation uses no cleanup provider.
    func pipeline() -> Pipeline? {
        speechModels.engine.map { pipeline(speech: $0) }
    }

    func pipeline(speech: any SpeechToText, job: ReleasedTake? = nil) -> Pipeline {
        Pipeline(
            speech: speech, starter: .starter,
            words: AppDefaults.dictionary,
            cleanup: job.flatMap(cleanupForTake))
    }
    let log = Log.make("app")
    /// Finds the project Claude Code is working on in the terminal in front.
    let projectLookup = ProjectLookup()
    /// The recording's context and matcher, prepared while the user talks.
    var preparedContext: Task<PreparedContext, Never>?
    /// What kind of place was in front, known at once: if the project's words
    /// aren't ready in time, rules still run in a terminal.
    var place = Place.prose
    /// How long key release → paste may wait for the project's words.
    static let longestContextWait: Duration = .milliseconds(100)

    /// The voice on this Mac the user picked (Kokoro) once it's
    /// loaded, and which one it is; Apple's voice until then.
    var localVoice: (voice: any TextToSpeech, pick: LocalVoice)?
    var loadingVoice: Task<Void, Never>?
    let appleVoice = AppleVoice()

    init() {
        let testing = AppDefaults.snapshotting || ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1"
        let text = DownloadedText.app(removesReplaced: !testing)
        library = LocalLibrary(text: text)
        providers = ProviderSettings(defaults: AppDefaults.shared, keys: AppDefaults.providerKeys, localText: text)
        keys = KeyBindings.load(from: AppDefaults.shared, key: Self.keysKey, default: .dictate)
        keepHistory = AppDefaults.shared.object(forKey: Self.historyKey) as? Bool ?? true
        if keepHistory {
            recent = history.load { historyUpdateFailures += 1 }
            loadTotals()
        } else if !testing {
            // The switch survives a failed deletion. Retry without reading any history.
            syncHistoryFiles()
        }
        scheduleHistoryExpiry()
        keyMonitor.onEvent = { [weak self] event, action in self?.handle(event, for: action) }
        doing.model = self
        keyMonitor.onControl = { [weak self] down in self?.doing.key(down: down) }
        keyMonitor.keepsEscape = { [weak self] in self?.doing.holdsEscape ?? false }
        assistant.onSelectionChange = { [weak self] _ in
            self?.doing.settingsChanged()
            self?.loadVoice()
        }
        useKeys()
        Task { await prepare() }
        pill.onClick = { [weak self] in self?.pillClicked() }
        pill.onSend = { [weak self] text in self?.sendChat(text) }
        pill.onAnswer = { [weak self] text in self?.answerChat(text) }
        pill.onClose = { [weak self] in self?.closeChat() }
        pill.onClearChat = { [weak self] in self?.clearChat() }
        pill.onDictate = { [weak self] in self?.handle(.click) }
        pill.onFix = { [weak self] in self?.fixProblem() }
        pill.onDismiss = { [weak self] in self?.dismissProblem() }
        pill.onCancel = { [weak self] in self?.doing.cancelCountdown() }
        pill.onNow = { [weak self] in self?.doing.goNow() }
        watchSecureInput()
        watchDownload()
        #if DEBUG || LIVE_TEST
            watchLiveTest()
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
        if speechModels.engine != nil {
            // Read by `just live-test` for the scoreboard's cold start (docs/quality/scoreboard.md).
            let sinceLaunch = Launch.milliseconds().map { "\($0) ms" } ?? "unknown"
            log.info(
                "ready to dictate: \(sinceLaunch, privacy: .public) after launch, model opened in \(loading.duration(to: .now).milliseconds) ms"
            )
            phase = .idle
            status = "Ready. \(howTo)"
            checkKeyAccess()
            loadVoice()
            if !AppDefaults.snapshotting { warmCleanup() }
            // Snapshot and live-test runs leave the Mac's models as they found them.
            if !AppDefaults.snapshotting, ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] != "1" {
                library.replaceDownloadedText(inUse: providers.usesDownloadedText, defaults: AppDefaults.shared)
            }
        } else {
            fail(speechModels.failedCheck ? .modelDidntMatch : .modelFailed, detail: speechModels.failure)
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
    var setupOpen = false

    #if DEBUG
        /// Snapshots only: a dictation to show, and words already picked to fix.
        @ObservationIgnored var snapshotPick: (from: Int, to: Int, typed: String)?
        /// Sample dictations and the selected row for snapshots.
        @ObservationIgnored var snapshotHomeSelection: Int?
        @ObservationIgnored var snapshotHomeAppID: String?
        /// Snapshots only: the Insights page's day under the pointer (board frame P1).
        var snapshotInsightsDay: Date?
        /// Snapshots only: the popover row to start on, and whether it shows as copied
        /// or opens to fix a word.
        @ObservationIgnored var snapshotPopoverRow: (index: Int, copied: Bool, fixing: Bool)?
        /// Snapshots only: the setup screen's state, and what's on its try-it page.
        var snapshotSetup: Setup?
        var snapshotTried: String?
        /// Snapshots only: the speech model download the setup screen waits on.
        var snapshotDownload: Pill.Download?
    #endif
}
