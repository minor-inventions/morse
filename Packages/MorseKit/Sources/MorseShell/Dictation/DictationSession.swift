import Foundation
import MorseAudio
import MorseContext
import MorseCore
import MorseDictation
import MorseModels
import MorseSpeech
import MorseText

/// Effects owned by the app. No view, key monitor or app defaults in a take.
@MainActor
public protocol DictationHost: AnyObject {
    var phase: Pill.Phase { get set }
    var howTo: String { get }
    func micAllowed() -> Bool
    func dictationSource() -> (any AudioSource)?
    func resetDictationKeys()
    func showPill()
    func fail(_ problem: Problem, detail: String?)
    var suggestedSpelling: FollowUp.Spelling? { get }
    func suggestSpelling(_ spelling: FollowUp.Spelling?)
    func showCopied(_ text: String, revision: Bool)
    func showResult(problem: Problem?, status: String, landed: Bool)
    func askForAccessibilityOnce()
    func dictated()
    func listDictation(_ text: String, front: FrontApp?)
    func countDictation(_ count: DailyTotals.Dictation)
    var keepHistory: Bool { get }
    func saveDictation()
}

/// One dictation at a time. Freeze the cleanup choice on release.
@MainActor
public final class DictationSession {
    public weak var diagnostics: Diagnostics?
    public weak var host: (any DictationHost)?
    public var quiet: QuietSound?
    let audio: DispatchQueue
    let recorder = Recorder()
    let speechModels: SpeechModels
    let providers: ProviderSettings
    let words: UserWords
    var cleanup: CleanupSettings { providers.cleanup }
    let log = Log.make("app")
    let projectLookup = ProjectLookup()
    var takes = TakeQueue<Recording>()
    var startingField: FocusedField.Identity?
    var privacy = TakePrivacy(front: nil)
    var previous: Previous?
    var expiry: Task<Void, Never>?
    var typedFix: Task<Void, Never>?
    var practiceTake: SetupDraft?
    private var readingLabels: Task<Void, Never>?
    private(set) var windowLabels: WordList = .empty
    var preparedContext: Task<PreparedContext, Never>? {
        didSet {
            if preparedContext == nil {
                readingLabels?.cancel()
                readingLabels = nil
                windowLabels = .empty
            }
        }
    }
    static let longestContextWait: Duration = .milliseconds(100)
    static let slowCleanupAfter: Duration = .milliseconds(1500)
    var slowCleanup: Task<Void, Never>?
    var listsAhead: Task<Void, Never>?
    public internal(set) var cleaningWith: String?

    public init(audio: DispatchQueue, speechModels: SpeechModels, providers: ProviderSettings, words: UserWords) {
        self.audio = audio
        self.speechModels = speechModels
        self.providers = providers
        self.words = words
    }

    var processingTask: Task<Void, Never>?
    public var activeTake: Int? { takes.isEmpty ? nil : takes.lastID }

    /// Only the take shown when the user clicked. A late click must never touch a new recording.
    public func discard(_ id: Int) {
        guard activeTake == id else { return }
        if takes.recording == id { return cancel() }
        guard host?.phase == .working, takes.remove(id) else { return }
        processingTask?.cancel()
        processingTask = nil
        clearCleanupNotice()
        showResult(status: "Cancelled. \(howTo)")
    }

    public var busy: Bool { !takes.isEmpty }

    public func loudness(lastSeconds: Double) -> Float {
        recorder.loudness(lastSeconds: lastSeconds)
    }

    public func phaseChanged(to phase: Pill.Phase) {
        if phase != .working { clearCleanupNotice() }
        // Normal release hands the take to transcription before leaving listening.
        if phase != .listening { cancel() }
    }

    func clearCleanupNotice() {
        slowCleanup?.cancel()
        slowCleanup = nil
        cleaningWith = nil
    }

    func pipeline(speech: any SpeechToText, job: ReleasedTake? = nil) -> Pipeline {
        Pipeline(speech: speech, starter: .starter, words: words, cleanup: job.flatMap(cleanupForTake))
    }

    public func listen(front: FrontApp?, practice: SetupDraft? = nil) -> Bool {
        guard let host, let take = takes.begin() else { return false }
        guard host.micAllowed() else {
            diagnostics?.signal(.dictation, .microphone, .blocked)
            takes.remove(take)
            return false
        }
        let asked = recorder.ask()
        practiceTake = practice
        host.phase = .listening
        quiet?.begin()
        lookUpContext(front)
        if !privacy.secret && cleanup.enabled && cleanup.source == .onDevice {
            Task { await cleanup.prewarmLocal() }
        }
        let recorder = recorder
        let played = host.dictationSource()
        audio.async { [weak self] in
            do {
                try recorder.start(from: played, asked: asked)
                Task { @MainActor in await self?.watchForMicStall(take: take) }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async { self?.micFailed(message, take: take) }
            }
        }
        typedFix?.cancel()
        loadListsAhead(for: take)
        return true
    }

    /// Reads the app in front now, then finds and indexes its project's words
    /// and warms the speech model while the user talks.
    func lookUpContext(_ front: FrontApp?) {
        let place = Place(front)
        privacy = TakePrivacy(front: front)
        let secureInputOn = SecureInput.isEnabled
        let start = FocusedField.destination(includeCursor: false)
        startingField = start.identity
        _ = privacy.check(
            current: FrontApp.current(), passwordField: start.focus == .password,
            secureInput: SecureInput.isSecret(front:))
        if privacy.secret || previous?.app != front { forgetPrevious() }
        // Kinds and flags only, for `just live-test --app` and bug reports: never the text.
        log.info(
            "front: \(front?.bundleID ?? "none", privacy: .public) as \(place.rawValue, privacy: .public), password field \(self.privacy.passwordField, privacy: .public), secure input \(secureInputOn, privacy: .public), held by this app \(self.privacy.secureInput, privacy: .public)"
        )
        prepareWords(front, source: start.source)
    }

    func prepareWords(_ front: FrontApp?, source: NearbyText.Source?) {
        let pipeline = speechModels.engine.map { self.pipeline(speech: $0) }
        let lookup = projectLookup
        let log = log
        let skip = privacy.secret || practiceTake != nil
        // Only the existing code name lookup needs the field before recognition.
        let code = Place.code.contains(Place(front))
        let nearby: (@Sendable () -> String?)? = skip || !code ? nil : { @Sendable in source?.read(in: front?.pid) }
        if !skip, let source {
            readWindow {
                let field = code ? "" : source.read(in: front?.pid) ?? ""
                let labels = source.readLabels(in: front?.pid) ?? ""
                return field + "\n" + labels
            }
        }
        preparedContext = Task.detached {
            let started = ContinuousClock.now
            let context = await Context.lookUp(front, with: lookup, nearby: nearby)
            guard !Task.isCancelled else { return PreparedContext(context) }
            // Also when there's no project: switching back from a terminal changes the list.
            let prepared = await pipeline?.prepare(context) ?? PreparedContext(context)
            if !context.words.entries.isEmpty {
                // Counts and times only: never which project or which names.
                log.info(
                    "context words: \(context.words.entries.count, privacy: .public) ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms"
                )
            }
            return prepared
        }
    }

    @discardableResult
    func readWindow(_ read: @escaping @Sendable () async -> String) -> Task<Void, Never> {
        let task = Task.detached { [weak self] in
            let text = await read()
            guard !Task.isCancelled else { return }
            await self?.storeLabels(WordList.window(text))
        }
        readingLabels = task
        return task
    }

    private func storeLabels(_ labels: WordList) {
        guard !Task.isCancelled else { return }
        windowLabels = labels
    }

    func micFailed(_ message: String, take: Int) {
        quiet?.end()
        if takes.recording == take {
            startingField = nil
            preparedContext?.cancel()
            preparedContext = nil
            host?.resetDictationKeys()
        } else {
            // The key already came up. This arrives on the same serial queue
            // as the stop callback, before an empty clip could reach speech.
            guard takes.awaitingAudio(take) else { return }
        }
        takes.remove(take)
        diagnostics?.signal(.dictation, .audio, .unavailable)
        host?.fail(.micWontStart, detail: message)
    }

    /// Esc, or the dictation key used for a shortcut like ⌥e: throw the audio away.
    public func cancel() {
        guard let id = takes.recording else { return }
        quiet?.end()
        takes.remove(id)
        startingField = nil
        stopListsAhead()
        preparedContext?.cancel()
        preparedContext = nil
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        host?.resetDictationKeys()
        if host?.phase == .listening { showResult(status: "Cancelled. \(howTo)") }
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    public func finish(trimQuiet: Bool, stalled: Bool = false) {
        guard let take = takes.recording else { return }
        guard let host, host.phase == .listening else { return cancel() }
        quiet?.end()
        let job = ReleasedTake(self)
        startingField = nil
        practiceTake = nil
        let trace = job.trace
        takes.release(take, stalled: stalled)
        preparedContext = nil
        host.phase = .working
        let recorder = recorder
        audio.async { [weak self] in
            let (heard, interrupted) = recorder.stopRecording(trace: trace)
            let broken = stalled || interrupted
            let samples = trimQuiet || broken ? trace.measure("trim") { Audio.trimmingQuietEnd(heard) } : heard
            let recording = Recording(take: job, samples: samples, levels: broken ? nil : TakeLevels(heard))
            let hop = ContinuousClock.now
            DispatchQueue.main.async {
                trace.add("to main", from: hop)
                self?.takes.supply(recording, for: take, hole: interrupted)
                self?.processNext()
            }
        }
        // Stop on the audio queue before waiting on Accessibility. The recording
        // can only return through the main queue after this privacy check.
        job.privacy.refresh()
    }

    /// Cleanup has started: if it's still going after `slowCleanupAfter`, the pill names
    /// who it's waiting on. A backup request (#55) changes nothing here.
    func cleaningStarted(_ job: ReleasedTake) {
        guard isCurrent(job), host?.phase == .working, job.matchesCleanup(cleanup) else { return }
        let name = cleanup.shownName
        slowCleanup?.cancel()
        slowCleanup = Task { [weak self] in
            try? await Task.sleep(for: Self.slowCleanupAfter)
            guard let self, isCurrent(job), host?.phase == .working, job.matchesCleanup(cleanup), let name else {
                return
            }
            cleaningWith = name
            host?.showPill()
        }
    }

    var howTo: String { host?.howTo ?? "" }

    func showResult(problem: Problem? = nil, status: String = "", landed: Bool = false) {
        host?.showResult(problem: problem, status: status, landed: landed)
    }

    func transcribe(_ recording: Recording) async {
        let job = recording.take
        let trace = job.trace
        let lookup = job.lookup
        guard isCurrent(job) else { return }
        do {
            // Usually ready long before the key comes up. After a quick tap it
            // may not be: paste on time without the project's words.
            var prepared = PreparedContext(Context(frontApp: job.front))
            if let lookup {
                let ready = await trace.measure("context") {
                    await Context.ready(lookup, within: Self.longestContextWait)
                }
                if let ready { prepared = ready } else { log.info("context words weren't ready; pasted without them") }
            }
            // A password, or anything said under the front app's secure input, never goes to a provider.
            guard isCurrent(job) else { return }
            guard let speech = speechModels.engine else {
                job.result = .unavailable
                return showResult(problem: .modelFailed)
            }
            job.speechID = speechModels.activeID ?? "other"
            let secret = job.privacy.refresh(field: false)
            prepared = job.spellingContext(prepared)
            let samples = recording.samples
            let pipeline = pipeline(speech: speech, job: job)
            let mode = Mode.next(cleanupOn: pipeline.cleanup != nil, secret: secret)
            let result = try await pipeline.run(
                samples, prepared: prepared, mode: mode, trace: trace,
                followUp: job.practice == nil && !secret && previous?.take == job.id - 1,
                allowInlineEdit: job.practice == nil && !secret,
                cleaningStarted: { [weak self] in Task { @MainActor in self?.cleaningStarted(job) } })
            guard isCurrent(job) else { return }
            switch result.outcome {
            case .skip(.micBlocked):
                job.result = .digitalSilence
                showResult(problem: .noSound)
            case .skip(let why):
                job.result =
                    recording.levels?.digitalSilence == true ? .digitalSilence : (why == .silence ? .silence : .noWords)
                logUnanswered(recording, silence: why == .silence)
                showResult(status: why == .silence ? "Didn't hear anything. \(howTo)" : "Didn't catch any words.")
            case .paste(let draft):
                if let practice = job.practice {
                    guard !job.privacy.refresh() else { return showResult(status: howTo) }
                    job.result = .completed
                    practice.text = draft
                    showResult(status: howTo, landed: true)
                    host?.dictated()
                    return
                }
                var text = draft
                var original = result.beforeCorrection
                var intent = result.intent
                if intent == .rememberSpelling { return rememberSpelling(job) }
                if intent == .undo {
                    guard let original = previous?.original else { return showResult(problem: .noEdit) }
                    intent = .revision(original)
                } else if let request = result.inlineRequest {
                    // Never replace an earlier take. Keep the full utterance if a rewrite fails.
                    text = draft + " " + request
                    if !job.privacy.refresh(),
                        let revised = try? await LocalRevision.revise(
                            draft, request: request, in: prepared.context.place, engine: cleanup.revisionEngine)
                    {
                        original = draft
                        text = revised
                    }
                    guard isCurrent(job) else { return }
                } else if let request = revisionRequest(intent, spoken: text) {
                    guard let revised = await revise(request, job: job) else {
                        if isCurrent(job) { showResult(problem: .editFailed) }
                        return
                    }
                    intent = .revision(revised)
                }
                paste(
                    text, samples: samples, changes: result.changes, job: job,
                    cleanup: !job.withheldCleanup && job.sameDestination(cleanup) ? result.cleanup : nil,
                    by: pipeline.cleanup?.name,
                    backupSent: result.cleanupBackupSent,
                    signals: result.cleanupSignals, intent: intent, original: original, spelling: result.spelling)
            }
        } catch {
            guard isCurrent(job) else { return }
            job.result = .failed
            showResult(problem: .transcribeFailed)
        }
    }

    /// A take that ended with nothing pasted: why, and how loud the recording was. A reason
    /// and levels only.
    func logUnanswered(_ recording: Recording, silence: Bool) {
        let why = Unanswered.reason(silence: silence, levels: recording.levels)
        let levels = recording.levels?.summary ?? "no levels"
        log.info(
            "dictation: nothing came of it (\(why.rawValue, privacy: .public)); \(levels, privacy: .public)"
        )
    }
}
