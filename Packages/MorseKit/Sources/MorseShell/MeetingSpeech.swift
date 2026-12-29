import MorseCore
import MorseSpeech

extension SpeechModel {
    /// Keeps up with people talking over each other. Parakeet Clean loses whole sentences then
    /// (`just meeting-eval`).
    public var handlesMeetings: Bool { self == .cohereNano || ultraMode != nil }
}

extension SpeechModels {
    struct NothingLoaded: Error {}

    /// What writes up a meeting: dictation's model if it's good at them, else Parakeet Ultra if it's on
    /// this Mac, loaded only for as long as the caller holds it, else dictation's model all the same.
    /// Never downloads one. `ultraFailed` is called when it's there but won't load.
    /// Throws while no speech model is ready.
    public func forMeeting(
        ultraReady: Bool,
        load: @Sendable (SpeechModel) async throws -> any SpeechToText = {
            try await ParakeetSpeech.loadInstalled($0)
        },
        ultraFailed: @MainActor () async -> Void = {}
    ) async throws -> any SpeechToText {
        if active?.handlesMeetings != true, ultraReady {
            do {
                return try await load(.multilingual)
            } catch {
                Log.make("meetings").error(
                    "Parakeet Ultra didn't load: \(error.localizedDescription, privacy: .public)")
                await ultraFailed()
            }
        }
        guard let engine else { throw NothingLoaded() }
        return engine
    }
}
