import Foundation
import MorseCore
import MorseText

/// A speech-to-text model. Every engine (local or cloud) fits behind this,
/// so users can pick their own.
public protocol SpeechToText: Sendable {
    /// Shown in the UI and logs, e.g. "Parakeet Ultra".
    var name: String { get }
    /// 16 kHz mono samples in, cleaned text out.
    func transcribe(_ samples: [Float]) async throws -> String
    /// The same, listening harder for the words in `words`. Engines that can't
    /// be steered ignore the list; the pipeline still spells the words after.
    func transcribe(_ samples: [Float], words: WordList) async throws -> String
    /// Gets ready to listen for `words`, so the next `transcribe` with the
    /// same list starts straight away. Called while the user is still talking.
    func prepare(words: WordList) async
    /// Rules that turn the way this engine writes into the way Morse writes, run on
    /// everything it hears before any other text stage, in every place. Parakeet's way is
    /// Morse's, so it has none; Cohere writes "2 minutes" where Morse writes "two minutes".
    var style: TextRules { get }
    /// The language it was told to listen for, as a two-letter code. Nil when it hears several.
    var language: String? { get }
}

extension SpeechToText {
    public var style: TextRules { .none }
    public var language: String? { nil }

    public func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        try await transcribe(samples)
    }

    public func prepare(words: WordList) async {}
}

/// One progress report while a model loads.
public struct LoadStep: Equatable, Sendable {
    /// 0...1 for the whole load.
    public var fraction: Double
    /// Whether files are being downloaded right now (as opposed to read from the Mac
    /// or made ready to run).
    public var downloading: Bool
    /// Whether this comes from the last model of the load. A load can fetch two
    /// (the speech model, then the word checker): between them it's still downloading.
    public var last: Bool

    public init(fraction: Double, downloading: Bool, last: Bool = true) {
        self.fraction = fraction
        self.downloading = downloading
        self.last = last
    }
}
