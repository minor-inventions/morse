import MorseCore
import MorseSpeech

extension SpeechModels {
    struct NothingLoaded: Error {}

    /// What writes up a meeting: dictation's model if it's good at them, else Parakeet Ultra if it's on
    /// this Mac, loaded only for as long as the caller holds it, else dictation's model all the same.
    /// Throws while no speech model is ready.
    public func forMeeting(
        ultraReady: Bool,
        load: @Sendable (SpeechModel) async throws -> any SpeechToText = {
            // The word checker is for word lists, which meetings don't use.
            try await SpeechEngines.load($0, boosting: false)
        }
    ) async throws -> any SpeechToText {
        if active?.handlesMeetings != true, ultraReady {
            do {
                return try await load(.ultra)
            } catch {
                Log.make("meetings").error(
                    "Parakeet Ultra didn't load: \(error.localizedDescription, privacy: .public)")
            }
        }
        guard let engine else { throw NothingLoaded() }
        return engine
    }
}
