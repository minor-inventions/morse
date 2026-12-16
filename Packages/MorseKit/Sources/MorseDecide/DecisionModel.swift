import Foundation
import MorseModels

/// The decision model the user picks (its Settings row is hidden until the agent uses it). None by default: the rules answer
/// alone, and what they're unsure of goes to the user.
public enum DecisionModel: String, CaseIterable, Sendable {
    case off
    case openAI

    /// Where the pick is saved in preferences.
    public static let key = "decisionModel"

    public var name: String {
        switch self {
        case .off: "None"
        case .openAI: "OpenAI"
        }
    }

    /// The provider whose saved key this uses, shared with cleanup and the assistant.
    public var provider: CleanupProvider? {
        switch self {
        case .off: nil
        case .openAI: .openAI
        }
    }

    public static func saved(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .off
    }

    /// The model to ask, or nil when none is picked or its key isn't saved.
    public func decider(keys: any KeyStore, transport: DecisionsTransport = DecisionsTransport()) -> (any Decider)? {
        guard let account = provider?.keyAccount, let key = keys.key(for: account), !key.isEmpty else { return nil }
        switch self {
        case .off: return nil
        case .openAI: return OpenAIDecisions(key: key, transport: transport)
        }
    }
}
