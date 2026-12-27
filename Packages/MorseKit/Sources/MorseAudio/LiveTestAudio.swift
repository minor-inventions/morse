import AVFoundation

/// One pending recording shared by dictation and Do. A nil source selects hardware.
public struct LiveTestAudio {
    private let requiresRecording: Bool
    private var pending: String?

    public init(environment: [String: String]) {
        requiresRecording =
            environment["MORSE_LIVE_TEST"] == "1"
            && (environment["MORSE_LIVE_SPEAKERS"] != "1" || environment["MORSE_LIVE_TRACE"] != nil)
    }

    public mutating func receive(_ feed: String?) {
        pending = feed ?? ""
    }

    public mutating func take() throws -> PlayedAudio? {
        guard let pending else {
            if requiresRecording { throw MissingRecording() }
            return nil
        }
        self.pending = nil
        let parts = pending.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, let gain = Float(parts[1]), gain.isFinite else {
            throw MissingRecording()
        }
        return try PlayedAudio(contentsOf: URL(fileURLWithPath: String(parts[0])), gain: gain)
    }

    /// Dictation reports errors through Recorder.start, so carry the failure to that call.
    public mutating func dictationSource() -> (any AudioSource)? {
        do {
            return try take()
        } catch {
            return FailedRecording(error)
        }
    }

    private struct MissingRecording: LocalizedError {
        var errorDescription: String? { "This test has no recording to play." }
    }

    private final class FailedRecording: AudioSource {
        let error: any Error

        init(_ error: any Error) { self.error = error }

        func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
            throw error
        }

        func stop() {}
    }
}
