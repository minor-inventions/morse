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
import MorseSpeech
import Observation

/// Hold the dictation key and talk, or tap it to talk hands-free:
/// record → transcribe → paste.
@MainActor
@Observable
final class AppModel {
    enum Phase { case loading, idle, listening, working, problem }

    private(set) var phase = Phase.loading {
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
    private var cleaningWith: String?
    private var slowCleanup: Task<Void, Never>?
    /// Fast cleanups (most under a second) never name anyone; a slow one says who it waits
    /// on, so it doesn't look stuck.
    static let slowCleanupAfter: Duration = .milliseconds(1500)

    /// What went wrong, while `phase` is `.problem`: shown in the pill with its fix.
    private(set) var currentProblem: Problem?
    /// The front app's name while it has Secure Keyboard Entry on ("" if unknown):
    /// macOS then hides key presses from Morse, so the pill shows a lock.
    private var blockedBy: String?
    /// Opens Morse Settings. Set by the menu bar label, which can open windows.
    @ObservationIgnored var openSettings: () -> Void = {}
    private(set) var status = "Getting ready…"
    private(set) var lastText: String?
    /// Home and the popover: the last week of what you said, read back at launch
    /// (docs/adr/0013-local-history.md).
    private(set) var recent = RecentDictations()
    /// Where history is kept. A snapshot run gets a throwaway file, never the real one.
    private let history: HistoryFile =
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
    /// At key-down: secure input was on, or the focused field was a password field.
    /// Then nothing from this dictation is listed or kept.
    private var secureInput = false
    private var passwordField = false
    /// The app in front when the key went down: where the text is going.
    private var frontName = ""
    private var frontBundleID: String?

    /// The menu bar mark: idle, listening, working, or something's wrong
    /// (decision record 11). Each is a template image in `Assets.xcassets`.
    var mark: Mark {
        switch phase {
        case .idle: .idle
        case .listening: .listening
        case .loading, .working: .working
        case .problem: .problem
        }
    }

    /// Preferences key for the dictation keys.
    static let keysKey = "dictateKeys"

    /// The dictation keys. Saved, and used straight away when changed.
    var keys: KeyBindings {
        didSet {
            guard keys != oldValue else { return }
            keys.save(to: AppDefaults.shared, key: Self.keysKey)
            useKeys()
            // Choosing a lone modifier: it's only heard with Accessibility. macOS
            // shows nothing if it's already allowed. Never asked at launch, nor for
            // the snapshot run's made-up keys.
            if keys.needsAccessibility && !oldValue.needsAccessibility && !AppDefaults.snapshotting {
                _ = Inserter.isAllowed(prompt: true)
            }
            // The old key's problem goes; the new keys are checked afresh.
            if case .keyNeedsAccessibility = currentProblem { dismissProblem() }
            keyAccess.reset()
            checkKeyAccess()
        }
    }

    /// Preferences key for the paste-last key.
    static let pasteLastKeyKey = "pasteLastKey"

    /// Pastes the last dictation again, for when it landed in the wrong place.
    /// Nil when the user turned it off. Saved, and used straight away when changed.
    var pasteLastKey: Shortcut? {
        didSet {
            guard pasteLastKey != oldValue else { return }
            pasteLastKey.save(to: AppDefaults.shared, key: Self.pasteLastKeyKey)
            usePasteLastKey()
        }
    }

    let speechModels = SpeechModels(defaults: AppDefaults.shared, loader: ParakeetSpeech.loader)
    /// Settings → Cleanup: when it's on, every dictation is cleaned up by the
    /// user's chosen model before it's pasted.
    let cleanup = CleanupSettings(defaults: AppDefaults.shared)
    let keyMonitor = KeyMonitor()
    /// The pill at the bottom of the screen: what Morse is doing, where you're looking.
    private let pill = PillPanel()
    /// Feeds the pill's voice level while listening.
    private var levels: Task<Void, Never>?
    private var trigger: Trigger
    private var timer: Task<Void, Never>?
    private let recorder = Recorder()
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    private let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    /// Counts mic starts, so a late failure from an earlier one is ignored.
    private var take = 0
    /// Times key release → paste for the dictation being finished.
    private var trace = Trace()
    #if DEBUG || LIVE_TEST
        /// `just live-test` only: a recording to play in place of the mic on the next listen.
        private var liveTestFeed: (url: URL, gain: Float)?
    #endif
    /// Built from the current choices at transcribe time, so a model switch or
    /// the Cleanup switch applies to the next dictation. The cleanup key is
    /// read from the Keychain only when cleanup is on.
    private func pipeline() -> Pipeline? {
        speechModels.engine.map {
            Pipeline(speech: $0, starter: .starter, words: WordSources.user(), cleanup: cleanup.forDictation)
        }
    }
    private let log = Log.make("app")
    /// Finds the project Claude Code is working on in the terminal in front.
    private let projectLookup = ProjectLookup()
    /// What was in front when the key went down, with its project's words,
    /// looked up while the user talks.
    private var context: Task<Context, Never>?
    /// What kind of place was in front, known at once: if the project's words
    /// aren't ready in time, rules still run in a terminal.
    private var place = Place.prose
    /// How long key release → paste may wait for the project's words.
    private static let longestContextWait: Duration = .milliseconds(100)

    init() {
        keys = KeyBindings.load(from: AppDefaults.shared, key: Self.keysKey, default: .dictate)
        keepHistory = AppDefaults.shared.object(forKey: Self.historyKey) as? Bool ?? true
        pasteLastKey = Shortcut.load(from: AppDefaults.shared, key: Self.pasteLastKeyKey, default: .optionShiftV)
        trigger = Trigger(.oneKey(lone: false))
        if keepHistory { recent = history.load() }
        keyMonitor.onEvent = { [weak self] event in self?.handle(event) }
        keyMonitor.onPasteLast = { [weak self] in self?.pasteLast() }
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

    #if DEBUG || LIVE_TEST
        /// `just live-test` launches Morse with MORSE_LIVE_TEST=1 and, before each
        /// dictation, names a recording to play in place of the mic ("path|gain"), so
        /// everything from `Recorder.stop()` to the paste runs without anyone talking.
        /// Debug builds (and `just live-test-release`'s) only, and only when launched that way.
        private func watchLiveTest() {
            guard ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1" else { return }
            log.notice("live test: recordings may stand in for the mic")
            DistributedNotificationCenter.default().addObserver(
                forName: .init("fyi.savi.morse.live-test.feed"), object: nil, queue: .main
            ) { [weak self] note in
                guard let parts = (note.object as? String)?.split(separator: "|"), let path = parts.first else {
                    return
                }
                let gain = parts.count > 1 ? Float(parts[1]) ?? 1 : 1
                MainActor.assumeIsolated { self?.liveTestFeed = (URL(fileURLWithPath: String(path)), gain) }
            }
        }
    #endif

    /// Nothing to report: ready, with no message about the last dictation.
    var isReady: Bool { phase == .idle && status == "Ready. \(howTo)" }

    /// What to do, in a few words, for the popover.
    var howTo: String {
        let active = keys.active
        if let one = active[.main] {
            return "Hold \(one.label) and talk, or tap it to talk hands-free."
        }
        let hold = active[.hold].map { "Hold \($0.label) and talk" }
        let tap = active[.tap].map { "tap \($0.label) to talk hands-free" }
        let both = [hold, tap].compactMap(\.self).joined(separator: ", or ")
        return both.isEmpty ? "Set a dictation key in Settings." : both.prefix(1).uppercased() + both.dropFirst() + "."
    }

    private func useKeys() {
        cancel()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        trigger = Trigger(keys.layout)
        keyMonitor.use(keys)
        usePasteLastKey()
        if phase == .idle { status = "Ready. \(howTo)" }
        showPill()  // The hint names the key.
    }

    /// The same key as dictation would do both: dictation wins.
    private func usePasteLastKey() {
        keyMonitor.usePasteLast(keys.active.values.contains { $0 == pasteLastKey } ? nil : pasteLastKey)
    }

    private func prepare() async {
        // Nothing is asked for here: the microphone on the first dictation, Accessibility
        // on the first paste (or when a lone-modifier key is set).
        // So there's a word list to open and edit. Read on every dictation.
        try? WordFile.standard.createIfMissing()

        await speechModels.start()
        if speechModels.engine != nil {
            phase = .idle
            status = "Ready. \(howTo)"
            checkKeyAccess()
        } else {
            fail(.modelFailed, detail: speechModels.failure)
        }
    }

    /// A key event or time passing: let the trigger decide, then do what it says.
    private func handle(_ event: Trigger.Event) {
        let handsFree = trigger.isHandsFree
        let commands = trigger.handle(event, at: ProcessInfo.processInfo.systemUptime)
        if event != .sound(loud: true) && event != .sound(loud: false) {
            let line = "\(event) → \(commands)"
            log.debug("key \(line, privacy: .public)")
        }
        for command in commands {
            switch command {
            case .listen: listen()
            case .finish: finish(trimQuiet: handsFree)
            case .discard: cancel()
            }
        }
        if phase == .listening {
            status = trigger.isHandsFree ? "Listening hands-free. Tap again to finish, Esc to cancel." : "Listening…"
        }
        keyMonitor.catchEscape(trigger.isListening)
        schedule()
        // Hands-free starts and stops while the phase stays "listening".
        showPill()
    }

    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening (from audio already being recorded; nothing is kept).
    private func showPill() {
        let shown: Pill.Phase =
            switch phase {
            case .loading: .loading
            case .idle: .idle
            case .listening: .listening
            case .working: .working
            case .problem: .problem
            }
        pill.key = (keys.active[.tap] ?? keys.active[.main])?.label ?? ""
        pill.show(
            Pill(
                shown, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
                blockedBy: blockedBy, cleaningWith: cleaningWith))
        if phase == .listening, levels == nil {
            let recorder = recorder
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    pill.level(Pill.level(recorder.loudness(lastSeconds: 0.05)))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        } else if phase != .listening {
            levels?.cancel()
            levels = nil
        }
    }

    /// Whether the lone dictation key can be heard, as last told to the user.
    private var keyAccess = KeyAccess()

    /// A lone-modifier key without Accessibility is never heard, and macOS gives no sign,
    /// so the pill says so, with Allow… (no dialog). Checked at launch, when the keys
    /// change and once a second; it only speaks when the answer changes, so ✕ sticks.
    private func checkKeyAccess() {
        guard phase == .idle || phase == .problem else { return }
        let lone = keys.loneKey
        let allowed = lone == nil || Inserter.isAllowed(prompt: false)
        // Not over another problem: it's said once that one is dealt with.
        if !allowed && phase != .idle { return }
        switch keyAccess.check(needed: lone != nil, allowed: allowed) {
        case .lost:
            fail(.keyNeedsAccessibility(lone?.label ?? ""))
        case .granted:
            keyMonitor.rewatch()
            if case .keyNeedsAccessibility = currentProblem { dismissProblem() }
        case nil:
            break
        }
    }

    /// Preferences key: macOS's own Accessibility dialog has been shown for pasting.
    static let askedForAccessibilityKey = "askedForAccessibility"

    /// The first paste without Accessibility shows macOS's dialog, once ever. After
    /// that the pill's Allow… opens the page, without a dialog on every dictation.
    private func askForAccessibilityOnce() {
        guard !AppDefaults.shared.bool(forKey: Self.askedForAccessibilityKey) else { return }
        AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
        _ = Inserter.isAllowed(prompt: true)
    }

    /// Preferences key: set once the first dictation lands, and the first-run hint goes.
    static let hasDictatedKey = "hasDictated"
    private var hasDictated = AppDefaults.shared.bool(forKey: AppModel.hasDictatedKey)

    /// Preferences key: the setup screen has opened once, so it never opens by itself again.
    static let setupShownKey = "setupShown"
    /// The Morse window shows the setup screen in place of Home and the settings.
    var setupOpen = false

    /// At launch: someone who has never dictated, and never seen setup, gets it once.
    func startSetupAtLaunch() -> Bool {
        guard !AppDefaults.snapshotting else { return false }
        let shown = AppDefaults.shared.bool(forKey: Self.setupShownKey)
        guard Setup.opensAtLaunch(hasDictated: hasDictated, shown: shown) else { return false }
        AppDefaults.shared.set(true, forKey: Self.setupShownKey)
        setupOpen = true
        log.notice("first launch: showing setup")
        return true
    }

    /// The microphone as the setup screen shows it.
    var micAccess: Setup.Mic {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    /// Setup's Allow: macOS's microphone dialog, only from this button.
    func askForMic() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Setup's Open System Settings. The first time, macOS's own dialog: it also puts
    /// Morse in the Accessibility list, so there's a switch to turn on. After that, the page.
    func openAccessibility() {
        if !AppDefaults.shared.bool(forKey: Self.askedForAccessibilityKey) {
            AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
            if !Inserter.isAllowed(prompt: true) { return }
        }
        NSWorkspace.shared.open(Problem.Fix.systemSettings("Privacy_Accessibility").url!)
    }

    /// The microphone page, when it was turned off.
    func openMicSettings() {
        NSWorkspace.shared.open(Problem.Fix.systemSettings("Privacy_Microphone").url!)
    }

    /// The key to hold, as Home's empty line names it: "⌥Space".
    var holdKey: String? { (keys.active[.hold] ?? keys.active[.main])?.label }

    /// The key to hold, for the first-run hint ("Hold ⌥Space and talk"); nil once the
    /// first dictation lands. The hold key, where hovering the line names the tap key.
    private var hint: String? {
        guard !hasDictated else { return nil }
        return holdKey
    }

    /// The first dictation landed (pasted or copied): the hint goes for good.
    private func dictated() {
        guard !hasDictated else { return }
        hasDictated = true
        AppDefaults.shared.set(true, forKey: Self.hasDictatedKey)
    }

    /// The first-time download, for the pill: nil when the model is already on the Mac.
    private var download: Pill.Download? {
        switch speechModels.loading?.stage {
        case .downloading: .downloading(speechModels.loading?.progress ?? 0)
        case .preparing: .preparing
        case .opening, nil: nil
        }
    }

    /// Shows download progress in the pill as it changes.
    private func watchDownload() {
        withObservationTracking {
            _ = speechModels.loading
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.showPill()
                self?.watchDownload()
            }
        }
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: act as if a key was pressed.
        func simulate(_ event: Trigger.Event) { handle(event) }

        /// For `MORSE_SNAPSHOTS`: show a pill state with a made-up level, and the panel to capture.
        func snapshotPill(_ shown: Pill, level: Double) -> NSWindow {
            pill.show(shown)
            for step in 0..<7 { pill.level(level * [0.3, 0.7, 1, 0.75, 0.45, 0.8, 0.4][step]) }
            return pill.window
        }

        /// For `MORSE_SNAPSHOTS`: back to showing what Morse is really doing.
        func snapshotPillDone() { showPill() }
        func snapshotHover(_ on: Bool) { pill.hover(on) }
    #endif

    /// Wakes the trigger at its deadline, and once a second while hands-free
    /// to tell it whether anyone's talking.
    private func schedule() {
        timer?.cancel()
        timer = nil
        guard trigger.deadline != nil else { return }
        let handsFree = trigger.isHandsFree
        let wait = handsFree ? 1.0 : max(0, trigger.deadline! - ProcessInfo.processInfo.systemUptime)
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            handle(handsFree ? .sound(loud: recorder.loudness(lastSeconds: 1) > Audio.quiet) : .tick)
        }
    }

    private func listen() {
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            return trigger.reset()
        }
        guard phase == .idle || phase == .problem else { return trigger.reset() }
        guard micAllowed() else { return trigger.reset() }
        phase = .listening
        lookUpContext()
        take += 1
        let take = take
        let recorder = recorder
        var source: (any AudioSource)?
        #if DEBUG || LIVE_TEST
            if let feed = liveTestFeed {
                liveTestFeed = nil
                source = try? PlayedAudio(contentsOf: feed.url, gain: feed.gain)
            }
        #endif
        let played = source
        audio.async { [weak self] in
            do {
                try recorder.start(from: played)
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.micFailed(message, take: take) }
            }
        }
    }

    /// Whether the mic may record. The first time, macOS asks: that press doesn't
    /// record, and the pill says to try again once it's allowed.
    private func micAllowed() -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            // Already asking: macOS's dialog is still up.
            guard currentProblem != .askedForMic else { return false }
            fail(.askedForMic)
            Task { [weak self] in
                let allowed = await AVCaptureDevice.requestAccess(for: .audio)
                guard let self, currentProblem == .askedForMic else { return }
                if allowed { dismissProblem() } else { fail(.micNotAllowed) }
            }
            return false
        default:
            fail(.micNotAllowed)
            return false
        }
    }

    /// Reads the app in front now, then finds its project's words and gets
    /// the speech model ready for them while the user talks, so neither the
    /// scan nor the word checker's setup lands between key release and paste.
    private func lookUpContext() {
        let front = FrontApp.current()
        place = Place(front)
        frontName = front?.name ?? ""
        frontBundleID = front?.bundleID
        secureInput = IsSecureEventInputEnabled()
        passwordField = FocusedField.isPassword()
        let pipeline = pipeline()
        let lookup = projectLookup
        let log = log
        context = Task.detached {
            let started = ContinuousClock.now
            let context = await Context.lookUp(front, with: lookup)
            // Also when there's no project: switching back from a terminal changes the list.
            await pipeline?.prepare(context)
            if !context.words.entries.isEmpty {
                // Counts and times only: never which project or which names.
                log.info(
                    "project words: \(context.words.entries.count, privacy: .public) ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms"
                )
            }
            return context
        }
    }

    private func micFailed(_ message: String, take: Int) {
        guard take == self.take, phase == .listening || phase == .working else { return }
        trigger.reset()
        keyMonitor.catchEscape(false)
        timer?.cancel()
        fail(.micWontStart, detail: message)
    }

    /// Esc, or the dictation key used for a shortcut like ⌥e: throw the audio away.
    private func cancel() {
        guard phase == .listening else { return }
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        trigger.reset()
        phase = .idle
        status = "Cancelled. \(howTo)"
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    private func finish(trimQuiet: Bool) {
        guard phase == .listening else { return }
        let trace = Trace()
        self.trace = trace
        phase = .working
        let recorder = recorder
        audio.async { [weak self] in
            let heard = recorder.stop(trace: trace)
            let samples = trimQuiet ? trace.measure("trim") { Audio.trimmingQuietEnd(heard) } : heard
            let hop = ContinuousClock.now
            Task { @MainActor in
                trace.add("to main", from: hop)
                await self?.transcribe(samples, cut: heard.count - samples.count)
            }
        }
    }

    /// Cleanup has started: if it's still going after `slowCleanupAfter`, the pill names
    /// who it's waiting on. A backup request (#55) changes nothing here.
    private func cleaningStarted() {
        guard phase == .working else { return }
        let name = cleanup.shownName
        slowCleanup?.cancel()
        slowCleanup = Task { [weak self] in
            try? await Task.sleep(for: Self.slowCleanupAfter)
            guard let self, !Task.isCancelled, phase == .working, let name else { return }
            cleaningWith = name
            showPill()
        }
    }

    /// `cut`: samples trimmed off the end as quiet, for the log.
    private func transcribe(_ samples: [Float], cut: Int) async {
        let trace = trace
        // Not working any more if the mic failed to start: keep that message.
        guard phase == .working, let pipeline = pipeline() else { return }
        do {
            // Usually ready long before the key comes up. After a quick tap it
            // may not be: paste on time without the project's words.
            var context = Context(place: place)
            if let lookup = self.context {
                let ready = await trace.measure("context") {
                    await Context.ready(lookup, within: Self.longestContextWait)
                }
                if let ready { context = ready } else { log.info("project words weren't ready; pasted without them") }
            }
            if cut > 0 { log.info("cut \(cut * 1000 / Audio.sampleRate) ms of quiet off the end") }
            let result = try await pipeline.run(
                samples, context: context, mode: Mode(cleanup), trace: trace,
                cleaningStarted: { [weak self] in Task { @MainActor in self?.cleaningStarted() } })
            switch result.outcome {
            case .skip(.micBlocked):
                fail(.noSound)
            case .skip(.silence):
                phase = .idle
                status = "Didn't hear anything. \(howTo)"
            case .skip(.noWords):
                phase = .idle
                status = "Didn't catch any words."
            case .paste(let text):
                await paste(
                    text, seconds: Double(samples.count) / Double(Audio.sampleRate), took: result.took ?? .zero,
                    cleanup: result.cleanup, by: pipeline.cleanup?.name, backupSent: result.cleanupBackupSent,
                    signals: result.cleanupSignals)
            }
        } catch {
            fail(.transcribeFailed, detail: error.localizedDescription)
        }
    }

    private func paste(
        _ text: String, seconds: Double, took: Duration, cleanup report: CleanupReport?, by model: String?,
        backupSent: Bool, signals: Set<CleanupGate.Signal>
    )
        async
    {
        lastText = text
        // What the popover says after: nothing new, unless cleanup was skipped. The
        // timings are in the log line below.
        var summary = "Ready. \(howTo)"
        var problem: String?
        switch report {
        case .cleaned(let cleanTook, let run):
            // Times and names only: when the model started writing, and
            // whether a backup request went out (docs/adr/0009-fast-cleanup.md).
            let firstText = run.firstText.map { "\($0.milliseconds)" } ?? "-"
            let why = signals.sorted().map(\.rawValue).joined(separator: ", ")
            log.info(
                "cleaned up by \(self.cleanup.provider?.id ?? "?", privacy: .public) \(model ?? "?", privacy: .public) in \(cleanTook.milliseconds) ms, first text \(firstText, privacy: .public) ms, backup \(String(describing: run.backup), privacy: .public), sent for \(why, privacy: .public)"
            )
        case .notNeeded:
            summary += ", nothing to clean up"
            // The gate's decision, as a name: the text itself is never logged.
            log.info("cleanup skipped: nothing to clean, nothing sent")
        case .failed(let error):
            // The plain text is pasted either way; say why it wasn't cleaned up.
            if error.needsAttention {
                problem = error.message(provider: cleanup.destination)
            } else {
                summary = error.message(provider: cleanup.destination)
            }
            log.error(
                "cleanup by \(self.cleanup.provider?.id ?? "none", privacy: .public) failed: \(String(describing: error), privacy: .public), backup \(backupSent ? "sent" : "not sent", privacy: .public)"
            )
        case nil: break
        }
        if Inserter.isAllowed(prompt: false) {
            trace.measure("paste") { Inserter.paste(text) }
            trace.finish()
            if let problem {
                fail(.cleanup(problem))
            } else {
                phase = .idle
                status = summary
            }
        } else {
            Inserter.copy(text)
            askForAccessibilityOnce()
            fail(.pasteNotAllowed)
        }
        dictated()  // After the paste, so it adds nothing before it.
        let secure = secureInput || IsSecureEventInputEnabled()
        if !secure && !passwordField { recent.add(text, app: frontName, bundleID: frontBundleID) }
        if HistoryRule.mayKeep(historyOn: keepHistory, secureInput: secure, passwordField: passwordField) {
            saveHistory()
        }
        // Names and milliseconds only. "release→paste" ends when ⌘V is sent.
        log.info(
            "\(seconds, format: .fixed(precision: 1))s of speech; \(self.trace.summary, privacy: .public)")
    }

    /// Home's "Clear History": empties the list and deletes the file.
    func clearHistory() {
        recent = RecentDictations()
        lastText = nil
        clearHistoryFile()
    }

    /// Writes the list as it is now. A few milliseconds, after the paste.
    private func saveHistory() {
        do {
            try history.save(recent)
        } catch {
            log.error("couldn't save history: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func clearHistoryFile() {
        do {
            try history.clear()
            log.info("history cleared")
        } catch {
            log.error("couldn't clear history: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The paste-last key: the last dictation again, from memory (`lastText`), for
    /// when it landed in the wrong window. Not while listening or working.
    private func pasteLast() {
        guard phase != .listening, phase != .working, let text = lastText else { return NSSound.beep() }
        if Inserter.isAllowed(prompt: false) {
            Inserter.paste(text)
            log.info("pasted the last dictation again")
        } else {
            Inserter.copy(text)
            askForAccessibilityOnce()
            fail(.pasteNotAllowed)
        }
    }

    /// Click-to-fix in the popover: next time `heard` is said, write `written`.
    /// Only what the user typed is saved, and only to `learned.txt`.
    func learn(heard: String, written: String) -> Bool {
        do {
            try LearnedWords.standard.learn(heard: heard, written: written)
            log.info("learned a fix")
            return true
        } catch {
            log.error("couldn't save a fix: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    #if DEBUG
        /// Snapshots only: a dictation to show, and words already picked to fix.
        @ObservationIgnored var snapshotPick: (from: Int, to: Int, typed: String)?
        func showForSnapshot(_ text: String?) { lastText = text }
        /// Snapshots only: dictations to show on Home, and which row is selected.
        @ObservationIgnored var snapshotHomeSelection: Int?
        /// Snapshots only: the popover row to start on, and whether it shows as copied
        /// or opens to fix a word.
        @ObservationIgnored var snapshotPopoverRow: (index: Int, copied: Bool, fixing: Bool)?
        /// Snapshots only: the setup screen's state, and what's on its try-it page.
        var snapshotSetup: Setup?
        var snapshotTried: String?
        func showForSnapshot(recent: RecentDictations) { self.recent = recent }
    #endif

    /// Something stopped a dictation: say so in the pill and the popover. `detail`
    /// (an error's own words) goes to the log only.
    private func fail(_ problem: Problem, detail: String? = nil) {
        currentProblem = problem
        phase = .problem
        status = problem.message
        // `detail` is an error's own description (never what the user said), public
        // so the log says why. Callers must keep it that way.
        log.error("\(problem.message, privacy: .public) \(detail ?? "", privacy: .public)")
        showPill()
    }

    /// Checks once a second whether secure input is on (a yes/no flag from macOS; it
    /// needs no permission and says nothing about what's typed), for the pill's lock,
    /// and whether a lone dictation key can still be heard.
    private func watchSecureInput() {
        // AppModel lives as long as the app, so this loop does too.
        Task { [weak self] in
            while let self {
                // Only while idle: during a dictation the pill shows that instead.
                guard phase == .idle || phase == .problem || phase == .loading else {
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                let blocked = IsSecureEventInputEnabled()
                let now = blocked ? (NSWorkspace.shared.frontmostApplication?.localizedName ?? "") : nil
                if now != blockedBy {
                    log.notice("dictation key blocked by secure input: \(now != nil, privacy: .public)")
                    blockedBy = now
                    showPill()
                }
                checkKeyAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The fix button, in the pill or the popover: open the page that fixes it, and
    /// clear the problem.
    func fixProblem() {
        guard let fix = currentProblem?.fix?.action else { return }
        switch fix {
        case .systemSettings:
            if let url = fix.url { NSWorkspace.shared.open(url) }
        case .morseSettings(let section):
            // MorseCore names the section; an unknown name opens the first one.
            let known = SettingsView.Section(rawValue: section) ?? .shortcuts
            AppDefaults.shared.set(known.rawValue, forKey: "settingsSection")
            openSettings()
        }
        dismissProblem()
    }

    /// The pill's ✕: back to ready. The menu bar and popover clear too.
    private func dismissProblem() {
        guard phase == .problem else { return }
        if speechModels.engine == nil {
            // Nothing to dictate with yet: say so, rather than "Ready".
            phase = .loading
            status = "No speech model loaded. Pick one in Settings → Speech."
        } else {
            phase = .idle
            status = "Ready. \(howTo)"
        }
    }
}
