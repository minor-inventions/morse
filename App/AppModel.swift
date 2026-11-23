import AVFoundation
import KeyboardShortcuts
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
import MorseModels
import MorsePipeline
import MorseSpeech
import Observation

/// Hold the hotkey, talk, let go: record → transcribe → (clean up) → paste.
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

    let speechModels = SpeechModels(loader: ParakeetSpeech.loader)
    let cleanup = CleanupSettings()
    private let recorder = Recorder()
    /// Which key is held: plain dictation, or cleaned up.
    private var mode = Mode.dictate
    private var released = ContinuousClock.now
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
    private let log = Log.make("app")

    init() {
        for (shortcut, mode) in [(KeyboardShortcuts.Name.dictate, Mode.dictate), (.cleanup, .clean)] {
            KeyboardShortcuts.onKeyDown(for: shortcut) { [weak self] in self?.press(mode) }
            KeyboardShortcuts.onKeyUp(for: shortcut) { [weak self] in self?.release(mode) }
        }
        Task { await prepare() }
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
            status = "Ready. Hold ⌥Space, talk, let go. ⌥⇧Space cleans it up."
        } else {
            fail(speechModels.failure ?? "Couldn't load the speech model.")
        }
    }

    private func press(_ mode: Mode) {
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            return
        }
        guard phase == .idle || phase == .problem else { return }
        do {
            try recorder.start()
            self.mode = mode
            phase = .listening
        } catch {
            fail("Couldn't start the microphone: \(error.localizedDescription)")
        }
    }

    /// Only the shortcut that started the recording can stop it.
    private func release(_ mode: Mode) {
        guard phase == .listening, mode == self.mode else { return }
        let samples = recorder.stop()
        released = .now
        phase = .working
        Task { await finish(samples) }
    }

    private func finish(_ samples: [Float]) async {
        guard let pipeline = pipeline(for: mode) else { return }
        do {
            let result = try await pipeline.run(samples, context: Context(), mode: mode)
            switch result.outcome {
            case .skip(.micBlocked):
                fail(
                    "Morse got no sound from the microphone. Allow it in System Settings → Privacy & Security → Microphone."
                )
            case .skip(.silence):
                phase = .idle
                status = "Didn't hear anything. Hold ⌥Space the whole time you talk."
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
