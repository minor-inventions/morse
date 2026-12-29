import MorseDictation
import MorseModels

extension ProviderSettings {
    /// What writes a meeting's notes: always a model on this Mac. Gemma when it's downloaded, since it
    /// holds more of a call at once, else Apple Intelligence.
    public var meetingEngine: (any LocalTextEngine)? {
        cleanup.engine(for: .downloaded) ?? cleanup.engine(for: .apple)
    }
}
