/// Turns a sentence into audio, on this Mac (docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md).
/// The other half of `SpeechToText`: a voice is an engine behind this protocol, so the
/// app never imports one directly. Apple's voice lives in `MorseVoice`; Kokoro, which
/// runs on FluidAudio, in `MorseSpeech`.
public protocol TextToSpeech: Sendable {
    /// For logs and Settings: "Kokoro", "Apple".
    var name: String { get }
    /// One sentence's audio, mono. Throws if the voice can't speak now.
    func speak(_ sentence: String) async throws -> SpokenAudio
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
