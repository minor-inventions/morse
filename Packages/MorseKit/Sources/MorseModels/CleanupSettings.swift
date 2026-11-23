import Foundation
import Observation

/// What the user picked for cleanup in Settings: whether it's on, provider,
/// model, server address, and whether a key is saved. Off, with nothing
/// picked, out of the box.
/// Choices go in preferences; keys go in the Keychain only.
@MainActor
@Observable
public final class CleanupSettings {
    /// "Clean up what I say": when on, every dictation is cleaned up before it's pasted.
    public var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Keys.enabled) }
    }
    /// Nil until the user picks one.
    public var provider: CleanupProvider? {
        didSet { defaults.set(provider?.rawValue, forKey: Keys.provider) }
    }
    /// The Anthropic model's id, once picked.
    public var anthropicModel: String? {
        didSet { defaults.set(anthropicModel, forKey: Keys.anthropicModel) }
    }
    /// Any model the OpenAI-compatible server knows.
    public var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: Keys.openAIModel) }
    }
    /// The OpenAI-compatible server, e.g. `http://localhost:11434/v1` for Ollama.
    public var baseURL: String {
        didSet { defaults.set(baseURL, forKey: Keys.baseURL) }
    }
    /// Bumped when a key is saved or removed, so views asking `hasKey` update.
    private var keysChanged = 0

    private enum Keys {
        static let enabled = "cleanupEnabled"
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
        enabled = defaults.bool(forKey: Keys.enabled)
        provider = defaults.string(forKey: Keys.provider).flatMap(CleanupProvider.init(rawValue:))
        anthropicModel = defaults.string(forKey: Keys.anthropicModel)
        openAIModel = defaults.string(forKey: Keys.openAIModel) ?? ""
        baseURL = defaults.string(forKey: Keys.baseURL) ?? ""
    }

    /// The Keychain item for the current choice: one for Anthropic, one per
    /// server for OpenAI-compatible, so a key only goes where it was saved for.
    private var account: String? {
        switch provider {
        case nil: nil
        case .anthropic: "anthropic"
        case .openAICompatible: server.map { "openai-compatible:\($0.host() ?? "")" }
        }
    }

    /// Whether a key is saved for the current provider and server. Doesn't read it.
    public var hasKey: Bool {
        _ = keysChanged
        return account.map(keys.contains) ?? false
    }

    /// Saves `key` for the current provider and server, trimmed of the spaces
    /// and newlines a paste brings along. A blank key does nothing, so leaving
    /// an empty field never deletes a saved one; `removeKey()` does that.
    public func setKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account, !key.isEmpty else { return }
        try keys.setKey(key, for: account)
        keysChanged += 1
    }

    public func removeKey() throws {
        guard let account else { return }
        try keys.setKey(nil, for: account)
        keysChanged += 1
    }

    /// The OpenAI-compatible server, if the address is usable: https, or
    /// plain http only to this Mac.
    var server: URL? {
        let text = baseURL.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: text), url.host()?.isEmpty == false else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url
        case "http": return Self.isThisMac(url) ? url : nil
        default: return nil
        }
    }

    /// Whether the chosen server needs a key. Servers on this Mac (Ollama) don't.
    public var needsKey: Bool {
        provider != .openAICompatible || !Self.isThisMac(server)
    }

    /// Who the text goes to, for the popover and Settings.
    public var destination: String {
        switch provider {
        case nil: return "nobody"
        case .anthropic: return "Anthropic"
        case .openAICompatible:
            guard let server, let host = server.host() else { return "the server" }
            if host == "api.openai.com" { return "OpenAI" }
            return Self.isThisMac(server) ? "the server on this Mac" : host
        }
    }

    /// What the next dictation cleans up with: nil when the switch is off, so
    /// nothing is read from the Keychain and nothing is sent.
    public var forDictation: (any Cleanup)? {
        enabled ? makeCleanup() : nil
    }

    /// The cleanup engine for the current choices, reading the key from the
    /// Keychain. When something's missing, an `Unavailable` that says what.
    public func makeCleanup() -> any Cleanup {
        switch provider {
        case nil:
            return Unavailable(.noKey)
        case .anthropic:
            guard let model = anthropicModel.flatMap(CleanupModel.init(id:)) else { return Unavailable(.noModel) }
            guard let key = account.flatMap(keys.key) else { return Unavailable(.noKey) }
            return AnthropicCleanup(model: model, key: key)
        case .openAICompatible:
            guard let server else { return Unavailable(.badAddress) }
            let model = openAIModel.trimmingCharacters(in: .whitespaces)
            guard !model.isEmpty else { return Unavailable(.noModel) }
            let key = account.flatMap(keys.key)
            guard key != nil || !needsKey else { return Unavailable(.noKey) }
            return OpenAICompatibleCleanup(baseURL: server, model: model, key: key)
        }
    }

    /// Loopback only. A `.local` name or a LAN address is another machine.
    static func isThisMac(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }
}
