import AVFoundation
import KeyboardShortcuts
import MorseAudio
import MorseContext
import MorseCore
import MorseInsert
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

    let speechModels = SpeechModels(loader: ParakeetSpeech.loader)
    private let recorder = Recorder()
    /// Read at transcribe time, so a model switch applies to the next dictation.
    private var speech: (any SpeechToText)? { speechModels.engine }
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

        await speechModels.start()
        if speechModels.engine != nil {
            phase = .idle
            status = "Ready. Hold ⌥Space, talk, let go."
        } else {
            fail(speechModels.failure ?? "Couldn't load the speech model.")
        }
    }

    private func press() {
        guard speech != nil else {
            status = "Still getting ready. Try again in a moment."
            return
        }
        guard phase == .idle || phase == .problem else { return }
        do {
            try recorder.start()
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
        let level = Audio.loudness(samples)
        if level == 0 {
            return fail(
                "Morse got no sound from the microphone. Allow it in System Settings → Privacy & Security → Microphone."
            )
        }
        guard level >= Audio.silence, samples.count >= Audio.shortest else {
            phase = .idle
            status = "Didn't hear anything. Hold ⌥Space the whole time you talk."
            return
        }
        guard let speech else { return }

        let started = ContinuousClock.now
        do {
            let text = try await speech.transcribe(samples)
            let took = started.duration(to: .now)
            guard !text.isEmpty else {
                phase = .idle
                status = "Didn't catch any words."
                return
            }
            lastText = text
            let seconds = Double(samples.count) / Double(Audio.sampleRate)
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
        } catch {
            fail("Couldn't transcribe: \(error.localizedDescription)")
        }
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
