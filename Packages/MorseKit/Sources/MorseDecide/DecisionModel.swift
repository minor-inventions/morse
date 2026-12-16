import Foundation
import MorseModels

/// The decision model the user picks in Settings → Assistant → Computer use. None by default: the
/// rules answer alone, and what they're unsure of goes to the user.
public enum DecisionModel: String, CaseIterable, Sendable {
    case off
    case openAI
    /// Perplexity's open Decider Flash, downloaded and run on this Mac (`LocalDecider`).
    case local

    /// Where the pick is saved in preferences.
    public static let key = "decisionModel"

    public var name: String {
        switch self {
        case .off: "None"
        case .openAI: "OpenAI"
        case .local: "On this Mac"
        }
    }

    /// The provider whose saved key this uses, shared with cleanup and the assistant.
    public var provider: CleanupProvider? {
        switch self {
        case .off, .local: nil
        case .openAI: .openAI
        }
    }

    /// The memory On this Mac needs: Decider Flash holds about 9 GB while loaded and peaks
    /// near 18 GB reading a picture, so a smaller Mac would swap.
    public static let localMemory: UInt64 = 24 << 30

    /// The choices to offer on a Mac with `memory` bytes: On this Mac only where it fits, or
    /// when it's already picked, so it can be changed.
    public static func offered(
        memory: UInt64 = ProcessInfo.processInfo.physicalMemory, picked: Self
    ) -> [Self] {
        allCases.filter { $0 != .local || memory >= localMemory || picked == .local }
    }

    public static func saved(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .off
    }

    /// The model to ask, or nil when none is picked, its key isn't saved or, on this Mac,
    /// it isn't downloaded.
    public func decider(
        keys: any KeyStore, transport: DecisionsTransport = DecisionsTransport(),
        local: (any LocalDecisionEngine)? = nil
    ) -> (any Decider)? {
        switch self {
        case .off: return nil
        case .local:
            guard let local, local.isInstalled else { return nil }
            return LocalDecider(engine: local)
        case .openAI:
            guard let account = provider?.keyAccount, let key = keys.key(for: account), !key.isEmpty else { return nil }
            return OpenAIDecisions(key: key, transport: transport)
        }
    }
}
