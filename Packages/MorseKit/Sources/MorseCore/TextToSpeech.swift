/// Turns a sentence into audio (docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md).
/// The other half of `SpeechToText`: a voice is an engine behind this protocol, so the
/// app never imports one directly. Apple's voice lives in `MorseVoice`; Kokoro, which
/// runs on FluidAudio, in `MorseSpeech`; cloud voices the user picks with their own key
/// (Fish Audio), in `MorseModels` (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md).
public protocol TextToSpeech: Sendable {
    /// For logs and Settings: "Kokoro", "Apple", "Fish Audio".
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

/// The voices that run on this Mac, for the user to pick between (ADR 0034). Kokoro is the
/// default until a blind listen says otherwise. Saved by raw value: never rename one.
public enum LocalVoice: String, CaseIterable, Sendable {
    case kokoro
    case phonon

    public var name: String {
        switch self {
        case .kokoro: "Kokoro"
        case .phonon: "Phonon"
        }
    }
}

/// Why a voice couldn't speak. A voice that fails mid-answer hands over to the voice on
/// this Mac (`FallbackVoice`), which says one of these in a few words. Never holds the
/// key, the text or the server's own message.
public enum VoiceError: Error, Sendable, Equatable {
    /// The provider turned the key down (401, 403).
    case badKey
    /// The account is out of credit (402).
    case noCredit
    /// Too many requests, or the provider is overloaded (429, 503).
    case busy
    /// No internet connection, or the provider didn't answer.
    case offline
    /// The audio stopped before the sentence ended, or wasn't audio.
    case cutOff
    /// Any other error from the server, with its HTTP status.
    case server(Int)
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
