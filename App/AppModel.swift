import AVFoundation
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
import MorseKeys
import MorseModels
import MorsePipeline
import MorseSpeech
import Observation

/// Hold a key and talk, or tap it to talk hands-free:
/// record → transcribe → (clean up) → paste.
/// Two actions, each with its own keys: dictate, and clean up.
@MainActor
@Observable
final class AppModel {
    enum Phase { case loading, idle, listening, working, problem }

    private(set) var phase = Phase.loading
    private(set) var status = "Getting ready…"
    private(set) var lastText: String?

    /// The menu bar mark: idle, listening, working, or something's wrong.
    var mark: String {
        switch phase {
        case .idle: "·–"
        case .listening: "●"
        case .loading, .working: "…"
        case .problem: "·!"
        }
    }

    /// The keys for plain dictation. Saved, and used straight away when changed.
    var dictateKeys: KeyBindings {
        didSet { saveKeys(dictateKeys, oldValue, for: .dictate) }
    }

    /// The keys for a cleaned-up version. Saved, and used straight away when changed.
    var cleanupKeys: KeyBindings {
        didSet { saveKeys(cleanupKeys, oldValue, for: .clean) }
    }

    let speechModels = SpeechModels(loader: ParakeetSpeech.loader)
    let cleanup = CleanupSettings()
    let keyMonitor = KeyMonitor()
    private var triggers: [Mode: Trigger] = [:]
    /// The action listening or working now.
    private var mode = Mode.dictate
    private var timer: Task<Void, Never>?
    private let recorder = Recorder()
    /// Starting the mic can take a few hundred ms. Doing it here, in order,
    /// keeps the main thread free to time key presses.
    private let audio = DispatchQueue(label: "fyi.savi.morse.audio")
    /// Counts mic starts, so a late failure from an earlier one is ignored.
    private var take = 0
    private var released = ContinuousClock.now
    private let log = Log.make("app")

    /// Built from the current choices at transcribe time, so a model switch
    /// applies to the next dictation. The cleanup key is read from the
    /// Keychain only when the cleanup shortcut was used.
    private func pipeline(for mode: Mode) -> Pipeline? {
        speechModels.engine.map {
            Pipeline(
                speech: $0, words: WordSources.standard,
                cleanup: mode == .clean ? cleanup.makeCleanup() : nil)
        }
    }

    init() {
        dictateKeys = KeyBindings.load(from: .standard, key: Self.defaultsKey(.dictate), default: .dictate)
        cleanupKeys = KeyBindings.load(from: .standard, key: Self.defaultsKey(.clean), default: .cleanup)
        keyMonitor.onEvent = { [weak self] mode, event in self?.handle(event, for: mode) }
        useKeys()
        Task { await prepare() }
    }

    /// Preferences key for an action's keys.
    static func defaultsKey(_ mode: Mode) -> String {
        switch mode {
        case .dictate: "dictateKeys"
        case .clean: "cleanupKeys"
        }
    }

    func keys(for mode: Mode) -> KeyBindings {
        switch mode {
        case .dictate: dictateKeys
        case .clean: cleanupKeys
        }
    }

    /// What to do, in a few words, for the popover.
    var howTo: String {
        let active = dictateKeys.active
        var text: String
        if let one = active[.main] {
            text = "Hold \(one.label) and talk, or tap it to talk hands-free."
        } else {
            let hold = active[.hold].map { "Hold \($0.label) and talk" }
            let tap = active[.tap].map { "tap \($0.label) to talk hands-free" }
            let both = [hold, tap].compactMap(\.self).joined(separator: ", or ")
            text =
                both.isEmpty ? "Set a dictation key in Settings." : both.prefix(1).uppercased() + both.dropFirst() + "."
        }
        if let clean = cleanupKeys.label {
            text += " \(clean) cleans it up."
        }
        return text
    }

    private func saveKeys(_ keys: KeyBindings, _ old: KeyBindings, for mode: Mode) {
        guard keys != old else { return }
        keys.save(to: .standard, key: Self.defaultsKey(mode))
        useKeys()
    }

    private func useKeys() {
        cancel()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        triggers = [.dictate: Trigger(dictateKeys.layout), .clean: Trigger(cleanupKeys.layout)]
        keyMonitor.use([.dictate: dictateKeys, .clean: cleanupKeys])
        if phase == .idle { status = "Ready. \(howTo)" }
    }

    private func prepare() async {
        // Ask for both permissions up front: Morse is useless without them.
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        _ = Inserter.isAllowed(prompt: true)
        // So there's a word list to open and edit. Read on every dictation.
        try? WordFile.standard.createIfMissing()

        await speechModels.start()
        if speechModels.engine != nil {
            phase = .idle
            status = "Ready. \(howTo)"
        } else {
            fail(speechModels.failure ?? "Couldn't load the speech model.")
        }
    }

    /// Any trigger that's listening (only one can be at a time).
    private var listening: Mode? { triggers.first { $0.value.isListening }?.key }

    /// A key event (for one action, or nil for Esc) or time passing: let that
    /// action's trigger decide, then do what it says.
    private func handle(_ event: Trigger.Event, for target: Mode?) {
        guard let target = target ?? listening, var trigger = triggers[target] else { return }
        let handsFree = trigger.isHandsFree
        let commands = trigger.handle(event, at: ProcessInfo.processInfo.systemUptime)
        triggers[target] = trigger
        if event != .sound(loud: true) && event != .sound(loud: false) {
            let line = "\(target) \(event) → \(commands)"
            log.debug("key \(line, privacy: .public)")
        }
        for command in commands {
            switch command {
            case .listen: listen(target)
            case .finish: finish(target, trimQuiet: handsFree)
            case .discard: cancel(target)
            }
        }
        if phase == .listening, let trigger = triggers[mode] {
            status = trigger.isHandsFree ? "Listening hands-free. Tap again to finish, Esc to cancel." : "Listening…"
        }
        keyMonitor.catchEscape(listening != nil)
        schedule()
    }

    #if DEBUG
        /// For `MORSE_SNAPSHOTS`: act as if a key was pressed.
        func simulate(_ event: Trigger.Event, for mode: Mode? = .dictate) { handle(event, for: mode) }
    #endif

    /// Wakes a trigger at its deadline, and once a second while hands-free
    /// to tell it whether anyone's talking.
    private func schedule() {
        timer?.cancel()
        timer = nil
        let waiting = triggers.compactMap { mode, trigger in trigger.deadline.map { (mode, trigger, $0) } }
        guard let (target, trigger, deadline) = waiting.min(by: { $0.2 < $1.2 }) else { return }
        let handsFree = trigger.isHandsFree
        let wait = handsFree ? 1.0 : max(0, deadline - ProcessInfo.processInfo.systemUptime)
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            handle(handsFree ? .sound(loud: recorder.loudness(lastSeconds: 1) > Audio.quiet) : .tick, for: target)
        }
    }

    private func listen(_ mode: Mode) {
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            triggers[mode]?.reset()
            return
        }
        // One thing at a time: a press of the other action's key while busy does nothing.
        guard phase == .idle || phase == .problem else {
            triggers[mode]?.reset()
            return
        }
        self.mode = mode
        phase = .listening
        take += 1
        let take = take
        let recorder = recorder
        audio.async { [weak self] in
            do {
                try recorder.start()
            } catch {
                let message = "Couldn't start the microphone: \(error.localizedDescription)"
                Task { @MainActor in self?.micFailed(message, take: take) }
            }
        }
    }

    private func micFailed(_ message: String, take: Int) {
        guard take == self.take, phase == .listening || phase == .working else { return }
        triggers[mode]?.reset()
        keyMonitor.catchEscape(false)
        timer?.cancel()
        fail(message)
    }

    /// Esc, or the key used for a shortcut like ⌥e: throw the audio away.
    /// With no action given, cancels whatever is listening.
    private func cancel(_ which: Mode? = nil) {
        guard phase == .listening, which == nil || which == mode else { return }
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        triggers[mode]?.reset()
        phase = .idle
        status = "Cancelled. \(howTo)"
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    private func finish(_ which: Mode, trimQuiet: Bool) {
        guard phase == .listening, which == mode else { return }
        released = .now
        phase = .working
        let recorder = recorder
        audio.async { [weak self] in
            let heard = recorder.stop()
            let samples = trimQuiet ? Audio.trimmingQuietEnd(heard) : heard
            Task { @MainActor in await self?.transcribe(samples) }
        }
    }

    private func transcribe(_ samples: [Float]) async {
        // Not working any more if the mic failed to start: keep that message.
        guard phase == .working, let pipeline = pipeline(for: mode) else { return }
        do {
            let result = try await pipeline.run(samples, context: Context(), mode: mode)
            switch result.outcome {
            case .skip(.micBlocked):
                fail(
                    "Morse got no sound from the microphone. Allow it in System Settings → Privacy & Security → Microphone."
                )
            case .skip(.silence):
                phase = .idle
                status = "Didn't hear anything. \(howTo)"
            case .skip(.noWords):
                phase = .idle
                status = "Didn't catch any words."
            case .paste(let text):
                await paste(
                    text, seconds: Double(samples.count) / Double(Audio.sampleRate), took: result.took ?? .zero,
                    cleanup: result.cleanup, by: pipeline.cleanup?.name)
            }
        } catch {
            fail("Couldn't transcribe: \(error.localizedDescription)")
        }
    }

    private func paste(
        _ text: String, seconds: Double, took: Duration, cleanup report: CleanupReport?, by model: String?
    )
        async
    {
        lastText = text
        var summary = String(format: "%.1fs of speech, %d ms to transcribe", seconds, took.milliseconds)
        var problem: String?
        switch report {
        case .cleaned(let cleanTook):
            summary += ", \(cleanTook.milliseconds) ms to clean up with \(model ?? "your model")"
            log.info(
                "cleaned up by \(self.cleanup.provider?.rawValue ?? "?", privacy: .public) \(model ?? "?", privacy: .public) in \(cleanTook.milliseconds) ms"
            )
        case .failed(let error):
            if error.needsAttention {
                problem = error.message(provider: cleanup.destination)
            } else {
                summary = error.message(provider: cleanup.destination)
            }
            log.error(
                "cleanup by \(self.cleanup.provider?.rawValue ?? "none", privacy: .public) failed: \(String(describing: error), privacy: .public)"
            )
        case nil: break
        }
        if Inserter.isAllowed(prompt: false) {
            await Inserter.paste(text)
            if let problem {
                fail(problem)
            } else {
                phase = .idle
                status = summary
            }
        } else {
            Inserter.copy(text)
            fail(
                "Copied, not pasted. Allow Morse in System Settings → Privacy & Security → Accessibility to paste for you."
            )
        }
        log.info(
            "transcribed \(seconds, format: .fixed(precision: 1))s in \(took.milliseconds) ms; key release to paste \(self.released.duration(to: .now).milliseconds) ms"
        )
    }

    private func fail(_ message: String) {
        phase = .problem
        status = message
        log.error("\(message, privacy: .public)")
    }
}

extension KeyBindings {
    /// The shortcut to name in a sentence: the one key, or the hold key.
    @MainActor var label: String? {
        (active[.main] ?? active[.hold] ?? active[.tap])?.label
    }
}
