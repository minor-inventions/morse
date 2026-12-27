import Foundation
import MorseCore

/// What the user asked for, from the take they held the key for.
public enum SpokenTask {
    struct TooLong: Error {}

    public static let maximumSamples = Int(Double(Audio.sampleRate) * PushToTalk.longest)

    public enum Problem: Error, Equatable, Sendable {
        /// The mic stopped mid-take.
        case interrupted
        case tooShort, quiet
        /// The speech model ran but returned no words.
        case nothingHeard
    }

    /// The take's words. The whole take goes to the speech model, never trimmed at a quiet
    /// end: letting go of the key is the end, so soft last words stay.
    public static func text(
        _ samples: [Float], interrupted: Bool, transcribe: @Sendable ([Float]) async throws -> String
    ) async throws -> String {
        try Task.checkCancellation()
        guard !interrupted else { throw Problem.interrupted }
        guard samples.count <= maximumSamples else { throw TooLong() }
        guard samples.count >= Audio.shortest else { throw Problem.tooShort }
        guard Audio.loudness(samples) >= Audio.silence else { throw Problem.quiet }
        let heard = try await transcribe(samples).trimmingCharacters(in: .whitespacesAndNewlines)
        try Task.checkCancellation()
        guard !heard.isEmpty else { throw Problem.nothingHeard }
        return heard
    }
}
