import Foundation
import MorseCore

/// A speech-to-text model. Every engine (local or cloud) fits behind this,
/// so users can pick their own.
public protocol SpeechToText: Sendable {
    /// Shown in the UI and logs, e.g. "Parakeet (Bark 3 Clean)".
    var name: String { get }
    /// 16 kHz mono samples in, cleaned text out.
    func transcribe(_ samples: [Float]) async throws -> String
    /// The same, listening harder for the words in `words`. Engines that can't
    /// be steered ignore the list; the pipeline still spells the words after.
    func transcribe(_ samples: [Float], words: WordList) async throws -> String
}

extension SpeechToText {
    public func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        try await transcribe(samples)
    }
}
