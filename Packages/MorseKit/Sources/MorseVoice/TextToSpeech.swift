/// Turns a sentence into audio.
/// The other half of `SpeechToText`: a voice is an engine behind this protocol, so the
/// app never imports one directly. Apple's voice lives in `MorseVoice`; Kokoro, which
/// runs on FluidAudio, in `MorseSpeech`.
public protocol TextToSpeech: Sendable {
    /// For logs and Settings: "Kokoro", "Apple".
    var name: String { get }
    /// One sentence's audio, mono. Throws if the voice can't speak now.
    func speak(_ sentence: String) async throws -> SpokenAudio
    /// The same sentence's audio in pieces, as the voice makes it, so the first can play
    /// before the last is made. A voice that makes a sentence at once yields one piece.
    /// Stopping is cancelling the task reading it: nothing more is made or fetched.
    func stream(_ sentence: String) -> AsyncThrowingStream<SpokenAudio, any Error>
}

extension TextToSpeech {
    public func stream(_ sentence: String) -> AsyncThrowingStream<SpokenAudio, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    continuation.yield(try await speak(sentence))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// The voices that run on this Mac. Saved by raw value: never rename one. A saved voice
/// that's gone (Phonon) reads back as Kokoro.
public enum LocalVoice: String, CaseIterable, Sendable {
    case kokoro

    public var name: String {
        switch self {
        case .kokoro: "Kokoro"
        }
    }
}

/// A sentence's audio: mono samples at `sampleRate`.
public struct SpokenAudio: Sendable, Equatable {
    public var samples: [Float]
    public var sampleRate: Double

    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    public var seconds: Double { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
}
