import Foundation
import MorseAudio
import MorseControl
import MorseCore
import MorseSpeech

/// One recorder per request. Start and stop are enqueued in order on the
/// same queue as dictation, including a release while the mic is warming up.
@MainActor
final class ControlMicrophone {
    enum Event {
        case working
        case heard(String)
        case error(ControlIssue)
    }

    private var capture: (Recorder, DispatchQueue)?
    private var meter: Task<Void, Never>?
    private var transcription: Task<Void, Never>?
    private var finishTake: (() -> Void)?
    private var generation = UUID()
    var recording: Bool { capture != nil }

    func start(
        queue: DispatchQueue, engine: any SpeechToText, display: ControlDisplay, source: any AudioSource,
        report: @escaping @MainActor @Sendable (Event) -> Void
    ) {
        cancel()
        let id = generation
        let recorder = Recorder()
        capture = (recorder, queue)
        queue.async { [weak self] in
            do { try recorder.start(from: source) } catch {
                Task { @MainActor [weak self] in
                    guard let self, generation == id else { return }
                    cancel()
                    report(.error(.speech))
                }
            }
        }
        let start = ContinuousClock.now
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, generation == id else { return }
                display.level(Pill.level(recorder.loudness(lastSeconds: 0.05)))
                let elapsed = start.duration(to: .now)
                if elapsed > .seconds(3), recorder.isStalled {
                    cancel()
                    report(.error(.interrupted))
                    return
                }
                if elapsed >= .seconds(30) {
                    finish()
                    return
                }
            }
        }
        finishTake = { [weak self] in
            guard let self, generation == id else { return }
            meter?.cancel()
            capture = nil
            report(.working)
            queue.async { [weak self] in
                let audio = recorder.stopRecording()
                Task { @MainActor [weak self] in
                    guard let self, generation == id else { return }
                    transcription = Task { [weak self] in
                        do {
                            let text = try await ControlVoice.transcript(
                                audio.samples, interrupted: audio.interrupted
                            ) { try await engine.transcribe($0) }
                            guard self?.generation == id else { return }
                            report(.heard(text))
                        } catch {
                            guard self?.generation == id else { return }
                            report(.error(error as? ControlIssue ?? .speech))
                        }
                    }
                }
            }
        }
    }

    func finish() {
        let end = finishTake
        finishTake = nil
        end?()
    }

    func cancel() {
        generation = UUID()
        finishTake = nil
        meter?.cancel()
        transcription?.cancel()
        if let (recorder, queue) = capture {
            queue.async { _ = recorder.stop() }
        }
        capture = nil
    }
}
