import Foundation
import MorseModels

/// Preferences keep the original "off" and "openAI" IDs. The model at a
/// catalog-backed provider has a separate slot from Assistant and Cleanup.
public struct DecisionModel: RawRepresentable, CaseIterable, Hashable, Sendable {
    public static let key = "decisionModel"
    public static let routerKey = "decisionOpenRouterModel"
    public let provider: CleanupProvider?
    public var rawValue: String { provider?.decisions?.rawValue ?? "off" }
    public var name: String { provider?.name ?? "None" }

    public static let off = Self(provider: nil)
    public static let openAI = Self(provider: .openAI)
    public static let openRouter = Self(provider: .openRouter)
    public static let allCases = [off] + CleanupProvider.all.filter { $0.decisions != nil }.map { Self(provider: $0) }

    private init(provider: CleanupProvider?) { self.provider = provider }

    public init?(rawValue: String) {
        guard let match = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = match
    }

    public static func saved(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .off
    }

    @MainActor
    public static func savedDecider(in defaults: UserDefaults, providers: ProviderSettings) -> (any Decider)? {
        let connections = providers.assistant.providers
        return saved(in: defaults).decider(
            keys: connections.keys, model: defaults.string(forKey: Self.routerKey) ?? "",
            transport: DecisionsTransport(providers: connections))
    }

    public func decider(keys: any KeyStore, model: String = "", transport: DecisionsTransport = DecisionsTransport())
        -> (any Decider)?
    {
        guard let provider, let account = provider.keyAccount, let key = keys.key(for: account), !key.isEmpty else {
            return nil
        }
        switch provider.decisions {
        case nil: return nil
        case .openAI: return OpenAIDecisions(key: key, transport: transport)
        case .openRouter:
            guard !model.isEmpty else { return nil }
            return OpenRouterDecisions(model: model, key: key, transport: transport)
        }
    }
}
