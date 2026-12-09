import Foundation
import MorseCore
import Synchronization

/// A cloud voice with this Mac's voice behind it, for one answer
/// (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md). When the cloud
/// voice fails (a bad key, no network, too many requests, a cut-off stream), this Mac's
/// voice says why in a few words and speaks the rest of the answer, starting with the
/// sentence that failed. It doesn't try the cloud again until the next answer.
public final class FallbackVoice: TextToSpeech {
    public let primary: any TextToSpeech
    public let fallback: any TextToSpeech
    private let failed = Mutex<VoiceError?>(nil)

    public init(_ primary: any TextToSpeech, else fallback: any TextToSpeech) {
        self.primary = primary
        self.fallback = fallback
    }

    /// For the logs: who spoke, and who took over.
    public var name: String {
        guard let failure else { return primary.name }
        return "\(fallback.name) (\(primary.name) failed: \(failure))"
    }

    /// Why the cloud voice stopped, if it did.
    public var failure: VoiceError? { failed.withLock { $0 } }

    public func speak(_ sentence: String) async throws -> SpokenAudio {
        var samples: [Float] = []
        var rate = 0.0
        for try await piece in stream(sentence) {
            // A hint and a sentence could differ in rate; keep the sentence's.
            if rate != piece.sampleRate { samples = [] }
            samples += piece.samples
            rate = piece.sampleRate
        }
        return SpokenAudio(samples: samples, sampleRate: rate)
    }

    public func stream(_ sentence: String) -> AsyncThrowingStream<SpokenAudio, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.speak(sentence) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func speak(_ sentence: String, yield: (SpokenAudio) -> Void) async throws {
        if failure == nil {
            do {
                for try await piece in primary.stream(sentence) { yield(piece) }
                return
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                let reason = error as? VoiceError ?? .offline
                failed.withLock { $0 = reason }
                // Said once, by the voice that takes over, then the sentence again in full.
                for try await piece in fallback.stream(Self.hint(reason, provider: primary.name)) { yield(piece) }
            }
        }
        for try await piece in fallback.stream(sentence) { yield(piece) }
    }

    /// What this Mac's voice says when it takes over: why, in a few words.
    public static func hint(_ reason: VoiceError, provider: String) -> String {
        let why =
            switch reason {
            case .badKey: "\(provider) didn't accept your key"
            case .noCredit: "your \(provider) account is out of credit"
            case .busy: "\(provider) is busy"
            case .offline: "\(provider) couldn't be reached"
            case .cutOff, .server: "\(provider) stopped working"
            }
        return why.prefix(1).uppercased() + why.dropFirst() + ", so here's this Mac's voice."
    }
}
