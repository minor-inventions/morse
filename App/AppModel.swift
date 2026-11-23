import AVFoundation
import KeyboardShortcuts
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
import MorsePipeline
import MorseSpeech
import Observation

/// Hold the hotkey, talk, let go: record → transcribe → paste.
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

    private let recorder = Recorder()
    private var pipeline: Pipeline?
    private var context = Context()
    private let log = Log.make("app")

    init() {
        KeyboardShortcuts.onKeyDown(for: .dictate) { [weak self] in self?.press() }
        KeyboardShortcuts.onKeyUp(for: .dictate) { [weak self] in self?.release() }
        Task { await prepare() }
    }

    private func prepare() async {
        // Ask for both permissions up front: Morse is useless without them.
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        _ = Inserter.isAllowed(prompt: true)

        do {
            let speech = try await ParakeetSpeech.load { [weak self] fraction in
                Task { @MainActor in
                    self?.status = "Downloading the speech model: \(Int(fraction * 100))%"
                }
            }
            pipeline = Pipeline(speech: speech)
            phase = .idle
            status = "Ready. Hold ⌥Space, talk, let go."
        } catch {
            fail("Couldn't load the speech model: \(error.localizedDescription)")
        }
    }

    private func press() {
        guard pipeline != nil else {
            status = "Still getting ready. Try again in a moment."
            return
        }
        guard phase == .idle || phase == .problem else { return }
        do {
            try recorder.start()
            context = Context(frontApp: FrontApp.current())
            phase = .listening
        } catch {
            fail("Couldn't start the microphone: \(error.localizedDescription)")
        }
    }

    private func release() {
        guard phase == .listening else { return }
        let samples = recorder.stop()
        phase = .working
        Task { await finish(samples) }
    }

    private func finish(_ samples: [Float]) async {
        guard let pipeline else { return }
        do {
            let result = try await pipeline.run(samples, context: context, mode: .dictate)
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
                await paste(text, seconds: Double(samples.count) / Double(Audio.sampleRate), took: result.took ?? .zero)
            }
        } catch {
            fail("Couldn't transcribe: \(error.localizedDescription)")
        }
    }

    private func paste(_ text: String, seconds: Double, took: Duration) async {
        lastText = text
        let summary = String(format: "%.1fs of speech, %d ms to transcribe", seconds, took.milliseconds)
        if Inserter.isAllowed(prompt: false) {
            await Inserter.paste(text)
            phase = .idle
            status = summary
        } else {
            Inserter.copy(text)
            fail(
                "Copied, not pasted. Allow Morse in System Settings → Privacy & Security → Accessibility to paste for you."
            )
        }
        log.info("transcribed \(seconds, format: .fixed(precision: 1))s in \(took.milliseconds) ms")
    }

    private func fail(_ message: String) {
        phase = .problem
        status = message
        log.error("\(message, privacy: .public)")
    }
}

extension Duration {
    var milliseconds: Int { Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000) }
}
