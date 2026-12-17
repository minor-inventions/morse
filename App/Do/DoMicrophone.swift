import Foundation
import MorseAudio
import MorseCore
import MorseDo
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
        /// The take went past `longest` with the key still down: the mic is off, and nothing runs.
        case tooLong
    }

    static let partialEvery: Duration = .milliseconds(800)
    /// A take that goes past this is dropped, never carried out cut short.
    static let longest = 30.0

    private var capture: (recorder: Recorder, queue: DispatchQueue)?
    private var partials: Task<Void, Never>?
    private var engine: (any SpeechToText)?
    private var report: (@MainActor (Event) -> Void)?
    private var generation = UUID()

    var recording: Bool { capture != nil }

    func start(
        queue: DispatchQueue, engine: any SpeechToText, source: any AudioSource = Microphone(),
        report: @escaping @MainActor (Event) -> Void
    ) {
        cancel()
        let id = generation
        let recorder = Recorder()
        capture = (recorder, queue)
        self.engine = engine
        self.report = report
        queue.async { [weak self] in
            do { try recorder.start(from: source) } catch {
                Task { @MainActor [weak self] in
                    guard let self, generation == id else { return }
                    cancel()
                    report(.finished(.failure(SpokenTask.Problem.interrupted)))
                }
            }
        }
        partials = Task { [weak self] in
            var heard = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.partialEvery)
                guard let self, !Task.isCancelled, generation == id else { return }
                let samples = recorder.recent(seconds: Self.longest + 1)
                if samples.count > Int(Double(Audio.sampleRate) * Self.longest) {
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
        guard let (recorder, queue) = capture, let engine, let report else { return }
        let id = generation
        partials?.cancel()
        capture = nil
        queue.async { [weak self] in
            let audio = recorder.stopRecording()
            Task { @MainActor [weak self] in
                guard let self, generation == id else { return }
                let result: Result<String, any Error>
                do {
                    result = .success(
                        try await SpokenTask.text(audio.samples, interrupted: audio.interrupted) {
                            try await engine.transcribe($0)
                        })
                } catch {
                    result = .failure(error)
                }
                guard generation == id else { return }
                report(.finished(result))
            }
        }
    }

    func cancel() {
        generation = UUID()
        partials?.cancel()
        partials = nil
        if let (recorder, queue) = capture {
            queue.async { _ = recorder.stop() }
        }
        capture = nil
    }
}
