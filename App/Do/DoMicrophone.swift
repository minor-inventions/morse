import Foundation
import MorseAudio
import MorseCore
import MorseDo
import MorseShell
import MorseSpeech

/// The mic for one spoken task: on only while the key is held. The words show as they're
/// said (the take so far, transcribed every `partialEvery`), and the whole take is
/// transcribed again when the key goes up. Start and stop run in order on dictation's audio
/// queue, a release while the mic is warming up included.
@MainActor
final class DoMicrophone {
    enum Event {
        /// The words so far.
        case partial(String)
        case finished(Result<String, any Error>)
        /// The take went past `PushToTalk.longest`: the mic is off.
        case tooLong
    }

    static let partialEvery: Duration = .milliseconds(800)

    private var capture: (recorder: Recorder, queue: DispatchQueue)?
    private var deadline: Task<Void, Never>?
    private var partials: Task<Void, Never>?
    /// The whole take's transcription, after the key went up: cancelled with the take.
    private var final: Task<Void, Never>?
    private var engine: (any SpeechToText)?
    private var words: AssistantWords.Lookup?
    private var report: (@MainActor (Event) -> Void)?
    private var generation = UUID()

    var recording: Bool { capture != nil }

    func loudness(lastSeconds: Double) -> Float { capture?.recorder.loudness(lastSeconds: lastSeconds) ?? 0 }

    func start(
        pressed: ContinuousClock.Instant, queue: DispatchQueue, engine: any SpeechToText,
        source: any AudioSource = Microphone(),
        apps: @escaping @Sendable () async -> [String],
        report: @escaping @MainActor (Event) -> Void
    ) {
        cancel()
        let id = generation
        let recorder = Recorder()
        capture = (recorder, queue)
        self.engine = engine
        self.report = report
        let words = AssistantWords.lookUp(user: AppDefaults.dictionary, speech: engine, apps: apps)
        self.words = words
        let asked = mach_absolute_time()
        queue.async { [weak self] in
            do { try recorder.start(from: source, asked: asked) } catch {
                Task { @MainActor [weak self] in
                    guard let self, generation == id else { return }
                    cancel()
                    report(.finished(.failure(SpokenTask.Problem.interrupted)))
                }
            }
        }
        // A partial transcription can stall, even when macOS loses the key-up.
        deadline = Task { [weak self] in
            try? await Task.sleep(until: pressed + .seconds(PushToTalk.longest), clock: .continuous)
            guard let self, !Task.isCancelled, generation == id, recording else { return }
            cancel()
            report(.tooLong)
        }
        partials = Task { [weak self] in
            var heard = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.partialEvery)
                guard let self, !Task.isCancelled, generation == id else { return }
                let samples = recorder.recent(seconds: PushToTalk.longest + 1)
                if samples.count > SpokenTask.maximumSamples {
                    cancel()
                    report(.tooLong)
                    return
                }
                guard samples.count >= heard + Audio.shortest, Audio.loudness(samples) >= Audio.silence else {
                    continue
                }
                heard = samples.count
                guard let text = try? await engine.transcribe(samples), generation == id, !Task.isCancelled else {
                    continue
                }
                report(.partial(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
    }

    /// The key went up: the whole take to the speech model.
    func finish() {
        guard let (recorder, queue) = capture, let engine, let words, let report else { return }
        let id = generation
        stopListening()
        capture = nil
        queue.async { [weak self] in
            // The mic is closed when the audio arrives; this take's audio engine is freed after.
            recorder.stopRecording { audio in
                Task { @MainActor [weak self] in
                    guard let self, generation == id else { return }
                    final = Task { [weak self] in
                        await self?.transcribe(audio, engine: engine, words: words, report: report, id: id)
                    }
                }
            }
        }
    }

    private func transcribe(
        _ audio: (samples: [Float], interrupted: Bool), engine: any SpeechToText,
        words: AssistantWords.Lookup, report: @MainActor (Event) -> Void, id: UUID
    ) async {
        let result: Result<String, any Error>
        do {
            result = .success(
                try await SpokenTask.text(audio.samples, interrupted: audio.interrupted) {
                    try await AssistantWords.transcribe($0, with: engine, words: words)
                })
        } catch {
            result = .failure(error)
        }
        guard generation == id, !Task.isCancelled else { return }
        final = nil
        report(.finished(result))
    }

    private func stopListening() {
        deadline?.cancel()
        deadline = nil
        partials?.cancel()
        partials = nil
    }

    func cancel() {
        generation = UUID()
        stopListening()
        // An earlier take's transcription is cancelled too, so its words are dropped; the
        // speech model may still finish the work it started.
        final?.cancel()
        final = nil
        if let (recorder, queue) = capture {
            queue.async { _ = recorder.stop() }
        }
        capture = nil
    }
}
