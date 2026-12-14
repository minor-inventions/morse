import Foundation
import MorseCore

extension AssistantSettings {
    /// The voices to pick from. Each cloud one needs the user's own key; the next ones
    /// (ElevenLabs, OpenAI, Cartesia) go here as cases, each with an adapter and an ADR row.
    public enum Voice: String, CaseIterable, Sendable {
        /// The voice on this Mac the user picked (`localVoice`), Apple's while it downloads. Nothing leaves.
        case mac
        /// Fish Audio: each sentence's text goes to Fish Audio to be spoken.
        case fishAudio

        public var name: String {
            switch self {
            case .mac: "On this Mac"
            case .fishAudio: "Fish Audio"
            }
        }

        /// The Keychain item for its key, beside the cleanup and assistant keys.
        var account: String? {
            switch self {
            case .mac: nil
            case .fishAudio: "fish-audio"
            }
        }
    }

    /// Whether a key is saved for the picked cloud voice. Doesn't read it.
    public var hasVoiceKey: Bool {
        _ = keysChanged
        return voice.account.map(keys.contains) ?? false
    }

    /// Saves a key for the picked cloud voice. Blank does nothing.
    public func setVoiceKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account = voice.account, !key.isEmpty else { return }
        try keys.setKey(key, for: account)
        keysChanged += 1
    }

    public func removeVoiceKey() throws {
        guard let account = voice.account else { return }
        try keys.setKey(nil, for: account)
        keysChanged += 1
    }
}
