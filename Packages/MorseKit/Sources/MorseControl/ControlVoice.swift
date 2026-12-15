import Foundation
import MorseCore

/// The same local speech model as dictation, without cleanup, history, clipboard
/// or an assistant route. Spoken and typed requests follow the same rules.
public enum ControlVoice {
    public static func transcript(
        _ samples: [Float], interrupted: Bool,
        transcribe: @Sendable ([Float]) async throws -> String
    ) async throws -> String {
        try Task.checkCancellation()
        guard !interrupted else { throw ControlIssue.interrupted }
        guard samples.count >= Audio.shortest, Audio.loudness(samples) >= Audio.silence else {
            throw ControlIssue.noSpeech
        }
        let result = try await transcribe(Audio.trimmingQuietEnd(samples))
        try Task.checkCancellation()
        let heard = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty else { throw ControlIssue.noSpeech }
        return heard
    }
}
