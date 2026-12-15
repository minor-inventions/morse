import AVFoundation
import AppKit
import Carbon
import MorseAgent
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
import MorseKeys
import MorseModels
import MorseOverlay
import MorsePipeline
import MorseSpeech
import MorseVoice
import MorseWake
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
    /// `looking`: the assistant has a question and waits for the model's first words;
    /// `answering`: it's speaking (`AppModel+Assistant.swift`).
    enum Phase { case loading, idle, listening, working, problem, looking, answering }

    var phase = Phase.loading {
        didSet {
            if oldValue == .listening, phase != .listening { askPointer.cancel() }
            if phase == .idle || phase == .problem { discardLook() }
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
    @ObservationIgnored var openCodingReview: (String) -> Void = { _ in }
    var codingReviews: [UUID: CodingReview] = [:]
    @ObservationIgnored var guidance = GuidanceSession()
    var status = "Getting ready…"
    /// Home and the popover: the last week of what you said, read back at launch
    /// (docs/adr/0013-local-history.md).
    var historyClearFailures = 0
    var recent = RecentDictations()
    /// Where history is kept. A snapshot run gets a throwaway file, never the real one.
    let history: HistoryFile =
        AppDefaults.snapshotting
        ? HistoryFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("morse-snapshot-history.json"))
        : .standard
    /// Preferences key for the history switch.
    static let historyKey = "keepHistory"
    /// Home's switch: keep the last week on this Mac. On by default. Off deletes the file;
    /// this run's dictations stay listed until Morse quits.
    var keepHistory: Bool {
        didSet {
            guard keepHistory != oldValue else { return }
            AppDefaults.shared.set(keepHistory, forKey: Self.historyKey)
            if keepHistory { saveHistory() } else { clearHistoryFile() }
        }
    }
    /// At key-down and through the last effect, even after a switch to Ask.
    var privacy = TakePrivacy(front: nil)
    /// The app in front when the key went down: where the text is going.
    var frontName = ""
    var frontBundleID: String?
    var frontApp: FrontApp? { privacy.front }

    /// The menu bar mark: idle, listening, working, or something's wrong
    /// (ADR 0072). Each is a template image in `Assets.xcassets`.
    var mark: Mark {
        if control.visible {
            if control.display.listening { return .listening }
            if control.display.busy { return .working }
        }
        return switch phase {
        case .idle: .idle
        case .listening: .listening
        case .loading, .working, .looking, .answering: .working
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
            keysChanged(from: oldValue, to: keys, for: .dictate)
        }
    }

    /// Preferences key for the assistant's keys
    /// (docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md).
    static let askKeysKey = "askKeys"

    /// The assistant's keys: ⌥⇧Space unless changed. Saved, and used straight away when
    /// changed; heard only while an assistant model is picked.
    var askKeys: KeyBindings {
        didSet {
            guard askKeys != oldValue else { return }
            askKeys.save(to: AppDefaults.shared, key: Self.askKeysKey)
            keysChanged(from: oldValue, to: askKeys, for: .ask)
        }
    }

    let speechModels = SpeechModels(defaults: AppDefaults.shared, loader: SpeechEngines.loader)
    // Snapshots copy preferences, but must never resolve user account IDs to a real email or credential.
    let providers: ProviderSettings
    let library: LocalLibrary
    var cleanup: CleanupSettings { providers.cleanup }
    var assistant: AssistantSettings { providers.assistant }
    let keyMonitor = KeyMonitor()
    let control = ControlCoordinator()
    /// The pill at the bottom of the screen: what Morse is doing, where you're looking.
    let pill = PillPanel()
    /// Feeds the pill's voice level while listening or speaking.
    var levels: Task<Void, Never>?
    /// Each action's own hold-and-tap state machine. The keys of one never reach the other's.
    var dictateTrigger: Trigger
    var askTrigger: Trigger
    /// Whose trigger runs the take under way (or the last one).
    var taking = Action.dictate
    /// The trigger of the take under way.
    var trigger: Trigger {
        get { taking == .ask ? askTrigger : dictateTrigger }
        set { if taking == .ask { askTrigger = newValue } else { dictateTrigger = newValue } }
    }
    var timer: Task<Void, Never>?
    let recorder = Recorder()
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    /// Local trial only. Register a released take before closing the mic.
    @ObservationIgnored var takes = TakeQueue<Recording>(
        overlap: ProcessInfo.processInfo.environment["MORSE_OVERLAP"] == "1")
    var take: Int { takes.lastID }
    var clipboardReady: ContinuousClock.Instant?
    @ObservationIgnored var trialTask: Task<Void, Never>?
    @ObservationIgnored var paused: PauseDictation?
    var switched = false
    #if DEBUG || LIVE_TEST
        /// `just live-test` only: a recording to play in place of the mic on the next listen.
        var liveTestFeed: (url: URL, gain: Float)?
    #endif
    /// Context preparation, pause trials and assistant lookups use no cleanup provider.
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
    /// The same context's words for listening over an answer.
    var answerContext: Task<Context, Never>?
    /// What kind of place was in front, known at once: if the project's words
    /// aren't ready in time, rules still run in a terminal.
    var place = Place.prose
    /// How long key release → paste may wait for the project's words.
    static let longestContextWait: Duration = .milliseconds(100)

    /// Settings → Shortcuts → Assistant: say the wake word to ask. Off by default (ADR 0018), and
    /// listening only while a model is picked (ADR 0037). Listening keeps the mic open, so it
    /// only starts once the mic is allowed.
    var wakeWord: Bool {
        didSet {
            guard wakeWord != oldValue else { return }
            AppDefaults.shared.set(wakeWord, forKey: Self.wakeKey)
            useWakeWord(asking: true)
        }
    }
    /// The setting shows only with the test switch on (`AppModel+Wake.swift`).
    let wakeTesting = AppDefaults.shared.bool(forKey: AppModel.wakeTestingKey)
    /// Listens for the wake word while the setting is on: owns the mic then.
    var wakeListener: WakeListener?
    /// How this request started, which decides dictation or a question (ADR 0037).
    var start = Route.Start.dictationKey
    /// When the last request's recording ended: where "end of question → first audio" starts.
    var released = ContinuousClock.now
    /// The look at the front window for this question (ADR 0025), started at key-down for
    /// the assistant key, after routing for the wake word.
    let askPointer = AskPointer()
    var screen: Task<ScreenReader.Observation?, Never>?
    /// The active answer or local notice. Its speaker identifies callbacks from this playback.
    var activeAnswer: (speaker: Speaker, task: Task<Void, Never>)?
    var speaker: Speaker? { activeAnswer?.speaker }
    /// Where the assistant's marks are drawn (ADR 0028): no window until the first mark,
    /// and the marks of the answer being spoken.
    let overlay = OverlayCanvas()
    var marks: MarkStage?
    /// Where a new picture is drawn (ADR 0036): no window until the first piece, and the
    /// board of the answer being spoken.
    let boardOverlay = OverlayBoard()
    var board: BoardStage?
    /// Where a strong cloud brain's page is shown (ADR 0036), and the one being written.
    let pageOverlay = OverlayPage()
    var page: PageStage?
    /// The voice on this Mac the user picked (Kokoro or Phonon, ADR 0027, 0034) once it's
    /// loaded, and which one it is; Apple's voice until then.
    var localVoice: (voice: any TextToSpeech, pick: LocalVoice)?
    var loadingVoice: Task<Void, Never>?
    let appleVoice = AppleVoice()

    /// The wake that's about to start a dictation, and the one that started this one
    /// (nil when the key did).
    var pendingWake: Wake?
    var woke: Wake?
    /// When a dictation the wake word started is over (`DictationEnd`), and the loop feeding it.
    var dictationEnd: DictationEnd?
    var ending: Task<Void, Never>?
    /// Hears whether a woken question is finished (Smart Turn, ADR 0035); loaded with the
    /// wake word. Nil: woken turns end on today's 2 s rule.
    var turnDetector: SmartTurn?
    /// The recording and pause being judged, with its transcript for a quiet finish.
    var ahead: AheadTranscript?
    /// The look at the screen and the brain's connection were started early for this turn.
    var preparedToAnswer = false
    /// This assistant turn's stages, for the one timing line (ADR 0035).
    var turn: TurnTimeline?
    /// A question sent in pause `pause`, before the turn's end was sure (ADR 0035): used if
    /// the final question is the same, dropped if the user talks on.
    var speculation:
        (
            pause: Int, question: String, focus: ScreenGesture.Focus?,
            early: Task<(answer: EarlyAnswer, look: ScreenReader.Observation?)?, Never>
        )?
    /// The assistant's conversation (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md):
    /// earlier questions and what was heard of their answers, in memory only, never logged.
    var conversation: Conversation?
    /// The follow-up window after an answer: speech in it is the next question.
    var followUp: Task<Void, Never>?
    /// The window is open with the mic listening: the pill shows it.
    var waitingForMore = false
    /// Host time the follow-up's speech began, for `wakeSource()` to record from.
    var pendingFollowUp: UInt64?
    /// The last two sentences Morse started saying, for `SelfWake`. Never logged.
    var playing: [String] = []
    /// The echo canceller for the length of a conversation, as the wake listener's mic and
    /// the voice's way out: Apple's (ADR 0040) or the on-Mac model (ADR 0044).
    var canceller: (any ConversationAudio)?
    /// Where this conversation's speakers find the canceller once it's chosen.
    var cancellerSlot: CancellerSlot?
    /// The on-Mac echo canceller, loading or loaded, once per run (ADR 0044).
    var loadingEchoModel: Task<LocalVqeCanceller?, Never>?
    /// The model failed mid-conversation once: Apple's canceller until Morse restarts.
    var echoModelFailed = false
    /// Watches the canceller's mic for silence (`watchCanceller`).
    var cancellerWatch: Task<Void, Never>?
    /// The canceller's mic went silent once: not used again until Morse restarts.
    var cancellerSilent = false
    /// What barge-in did in this conversation, logged when it ends.
    var bargeInCount = BargeInCount()
    /// Done once the canceller has started or failed to; answers wait for it before they play.
    var cancellerReady: Task<Bool, Never>?
    /// Listening for the user talking over an answer, with headphones on.
    var bargeIn: Task<Void, Never>?

    init() {
        let text = DownloadedText()
        library = LocalLibrary(text: text)
        providers = ProviderSettings(defaults: AppDefaults.shared, keys: AppDefaults.providerKeys, localText: text)
        let dictation = KeyBindings.load(from: AppDefaults.shared, key: Self.keysKey, default: .dictate)
        keys = dictation
        askKeys = Self.loadAskKeys(dictation: dictation)
        keepHistory = AppDefaults.shared.object(forKey: Self.historyKey) as? Bool ?? true
        wakeWord = AppDefaults.shared.bool(forKey: Self.wakeKey)
        dictateTrigger = Trigger(.oneKey(lone: false))
        askTrigger = Trigger(.oneKey(lone: false))
        if keepHistory { recent = history.load() }
        keyMonitor.onEvent = { [weak self] event, action in self?.handle(event, for: action) }
        control.model = self
        keyMonitor.onControl = { [weak self] down in self?.control.key(down: down) }
        assistant.onSelectionChange = { [weak self] activationChanged in
            self?.control.close()
            self?.assistantSelectionChanged()
            if activationChanged { self?.useAssistant() }
        }
        useKeys()
        Task { await prepare() }
        pill.onClick = { [weak self] in self?.handle(.click) }
        pill.onFix = { [weak self] in self?.fixProblem() }
        pill.onDismiss = { [weak self] in self?.dismissProblem() }
        watchSecureInput()
        watchDownload()
        #if DEBUG || LIVE_TEST
            watchLiveTest()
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
            useWakeWord(asking: false)
            useAssistant()
        } else {
            fail(speechModels.failedCheck ? .modelDidntMatch : .modelFailed, detail: speechModels.failure)
        }
    }

    /// Whether the lone dictation key can be heard, as last told to the user.
    var keyAccess = KeyAccess()

    /// Preferences key: set once the first dictation lands, and the first-run hint goes.
    static let hasDictatedKey = "hasDictated"
    var hasDictated = AppDefaults.shared.bool(forKey: AppModel.hasDictatedKey)

    /// Preferences key: the setup screen has opened once, so it never opens by itself again.
    static let setupShownKey = "setupShown"
    /// The Morse window shows the setup screen in place of Home and the settings.
    var setupOpen = false

    #if DEBUG
        /// Snapshots only: a dictation to show, and words already picked to fix.
        @ObservationIgnored var snapshotPick: (from: Int, to: Int, typed: String)?
        /// Snapshots only: dictations to show on Home, and which row is selected.
        @ObservationIgnored var snapshotHomeSelection: Int?
        @ObservationIgnored var snapshotHomeAppID: String?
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
