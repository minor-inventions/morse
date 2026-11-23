import Foundation
import Observation

/// What the user picked for cleanup in Settings: provider, model, server
/// address, and whether a key is saved. Choices go in preferences; keys go in
/// the Keychain only.
@MainActor
@Observable
public final class CleanupSettings {
    public var provider: CleanupProvider {
        didSet { defaults.set(provider.rawValue, forKey: Keys.provider) }
    }
    /// The Anthropic model's id.
    public var anthropicModel: String {
        didSet { defaults.set(anthropicModel, forKey: Keys.anthropicModel) }
    }
    /// Any model the OpenAI-compatible server knows, typed or picked.
    public var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: Keys.openAIModel) }
    }
    /// The OpenAI-compatible server, e.g. `http://localhost:11434/v1` for Ollama.
    public var baseURL: String {
        didSet { defaults.set(baseURL, forKey: Keys.baseURL) }
    }
    /// Providers with a key in the Keychain, so Settings can say so without reading it.
    public private(set) var keyed: Set<CleanupProvider> = []

    private enum Keys {
        static let provider = "cleanupProvider"
        static let anthropicModel = "cleanupAnthropicModel"
        static let openAIModel = "cleanupOpenAIModel"
        static let baseURL = "cleanupBaseURL"
    }

    private let defaults: UserDefaults
    private let keys: any KeyStore

    public init(defaults: UserDefaults = .standard, keys: any KeyStore = Keychain()) {
        self.defaults = defaults
        self.keys = keys
        provider = defaults.string(forKey: Keys.provider).flatMap(CleanupProvider.init(rawValue:)) ?? .anthropic
        anthropicModel = defaults.string(forKey: Keys.anthropicModel) ?? CleanupModel.claudeHaiku.id
        openAIModel = defaults.string(forKey: Keys.openAIModel) ?? CleanupModel.gptLuna.id
        baseURL = defaults.string(forKey: Keys.baseURL) ?? OpenAICompatibleCleanup.openAI.absoluteString
        keyed = Set(CleanupProvider.allCases.filter { keys.contains($0.rawValue) })
    }

    public func hasKey(for provider: CleanupProvider) -> Bool { keyed.contains(provider) }

    /// Saves `key` in the Keychain, trimmed of the spaces and newlines a paste brings along.
    public func setKey(_ key: String, for provider: CleanupProvider) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return try removeKey(for: provider) }
        try keys.setKey(key, for: provider.rawValue)
        keyed.insert(provider)
    }

    public func removeKey(for provider: CleanupProvider) throws {
        try keys.setKey(nil, for: provider.rawValue)
        keyed.remove(provider)
    }

    /// Whether the chosen server needs a key. Servers on this Mac (Ollama) don't.
    public var needsKey: Bool {
        provider == .anthropic || !Self.isLocal(URL(string: baseURL))
    }

    /// The display name of who the text goes to, for the popover and Settings.
    public var destination: String {
        switch provider {
        case .anthropic: return "Anthropic"
        case .openAICompatible:
            guard let host = URL(string: baseURL)?.host() else { return "the server" }
            if host == "api.openai.com" { return "OpenAI" }
            return Self.isLocal(URL(string: baseURL)) ? "the server on this Mac" : host
        }
    }

    /// The cleanup engine for the current choices, reading the key from the
    /// Keychain. Nil when a key is needed and there isn't one.
    public func makeCleanup() -> (any Cleanup)? {
        let key = keys.key(for: provider.rawValue)
        guard key != nil || !needsKey else { return nil }
        switch provider {
        case .anthropic:
            let model = CleanupModel(id: anthropicModel) ?? .claudeHaiku
            return AnthropicCleanup(model: model, key: key ?? "")
        case .openAICompatible:
            guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespaces)), url.host() != nil else {
                return nil
            }
            let model = openAIModel.trimmingCharacters(in: .whitespaces)
            return OpenAICompatibleCleanup(
                baseURL: url, model: model.isEmpty ? CleanupModel.gptLuna.id : model, key: key)
        }
    }

    static func isLocal(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local")
    }
}
