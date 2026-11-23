import Foundation

/// A speech-to-text model. Every engine (local or cloud) fits behind this,
/// so users can pick their own.
public protocol SpeechToText: Sendable {
    /// Shown in the UI and logs, e.g. "Parakeet (Bark 3 Clean)".
    var name: String { get }
    /// 16 kHz mono samples in, cleaned text out.
    func transcribe(_ samples: [Float]) async throws -> String
}
