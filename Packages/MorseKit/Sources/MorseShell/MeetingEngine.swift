import MorseDictation
import MorseModels

extension ProviderSettings {
    /// What writes a meeting's notes: always a model on this Mac. Gemma first when it's downloaded,
    /// since it holds more of a call at once, then Apple Intelligence.
    public var meetingEngines: [any LocalTextEngine] {
        [LocalTextModel.downloaded, .apple].compactMap { cleanup.engine(for: $0) }
    }
}
