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
        didSet { defaults.set(provider?.id, forKey: Keys.provider) }
    }
    /// The model picked or typed for each provider, by provider id, so
    /// switching provider and back keeps each one's choice.
    private var models: [String: String] {
        didSet { defaults.set(models, forKey: Keys.models) }
    }
    /// The address typed for each provider whose address can change.
    private var addresses: [String: String] {
        didSet { defaults.set(addresses, forKey: Keys.addresses) }
    }
    /// Bumped when a key is saved or removed, so views asking `hasKey` update.
    private var revisions: [String: Int] = [:]

    /// A queued take must keep its original credential even after a switch away and back.
    public var credentialRevision: Int { account.flatMap { revisions[$0] } ?? 0 }

    func credentialChanged(_ account: String) { revisions[account, default: 0] += 1 }

    private enum Keys {
        static let enabled = "cleanupEnabled"
        static let provider = "cleanupProvider"
        static let models = "cleanupModels"
        static let addresses = "cleanupAddresses"
        // Before the presets: one Anthropic model, and one OpenAI-compatible server.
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
        models = defaults.dictionary(forKey: Keys.models) as? [String: String] ?? [:]
        addresses = defaults.dictionary(forKey: Keys.addresses) as? [String: String] ?? [:]
        provider = defaults.string(forKey: Keys.provider).flatMap(CleanupProvider.init(id:))
        migrate()
    }

    /// Carries choices from before the presets over: an OpenAI-compatible
    /// server that matches a preset becomes that preset, and keys stay where
    /// they are (they're saved per server, which hasn't changed).
    private func migrate() {
        if models[CleanupProvider.anthropic.id] == nil, let old = defaults.string(forKey: Keys.anthropicModel) {
            models[CleanupProvider.anthropic.id] = old
        }
        let oldServer = defaults.string(forKey: Keys.baseURL) ?? ""
        let oldModel = defaults.string(forKey: Keys.openAIModel) ?? ""
        guard !oldServer.isEmpty || !oldModel.isEmpty else { return }
        let preset = Self.preset(for: oldServer)
        if models[preset.id] == nil, !oldModel.isEmpty { models[preset.id] = oldModel }
        if preset.editableAddress, addresses[preset.id] == nil, !oldServer.isEmpty { addresses[preset.id] = oldServer }
        if provider == .other { provider = preset }
        defaults.removeObject(forKey: Keys.openAIModel)
        defaults.removeObject(forKey: Keys.baseURL)
    }

    /// The preset whose address matches `address` (host and port), else "Other".
    static func preset(for address: String) -> CleanupProvider {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)), let host = url.host() else {
            return .other
        }
        return CleanupProvider.all.first { preset in
            guard let known = preset.address, preset.api == .openAIChat else { return false }
            return known.host() == host && known.port == url.port
        } ?? .other
    }

    /// The model for the current provider: picked from its list, or typed.
    public var model: String {
        get { provider.map { model(for: $0) } ?? "" }
        set { if let provider { models[provider.id] = newValue } }
    }

    /// The address for the current provider. Fixed for cloud presets; for
    /// local runners it starts at their usual address and can be changed.
    public var address: String {
        get { provider.map { address(for: $0) } ?? "" }
        set {
            guard let provider, provider.editableAddress else { return }
            addresses[provider.id] = newValue
        }
    }

    public func model(for provider: CleanupProvider) -> String { models[provider.id] ?? "" }

    public func address(for provider: CleanupProvider) -> String {
        if provider.editableAddress, let typed = addresses[provider.id] { return typed }
        return provider.address?.absoluteString ?? ""
    }

    public func setAddress(_ address: String, for provider: CleanupProvider) {
        guard provider.editableAddress, let url = Self.server(at: address) else { return }
        addresses[provider.id] = url.absoluteString
    }

    /// The Keychain item for the current choice: one for Anthropic, one per
    /// server for the rest, so a key only goes where it was saved for.
    var account: String? { provider.flatMap { Self.account(for: $0.api, server: server) } }

    /// The Keychain item for a provider's key: one for Anthropic, one per server for the
    /// rest. The assistant reads the same items (docs/adr/0026-the-assistant-s-model-is-a-provider-the-user-pic.md),
    /// so a key is saved once.
    nonisolated static func account(for api: CleanupProvider.API, server: URL?) -> String? {
        switch api {
        case .anthropicMessages: "anthropic"
        case .openAIChat: server.map { "openai-compatible:\($0.host() ?? "")" }
        }
    }

    /// Whether a key is saved for the current provider and server. Doesn't read it.
    public var hasKey: Bool {
        _ = revisions
        return account.map(keys.contains) ?? false
    }

    /// Saves `key` for the current provider and server, trimmed of the spaces
    /// and newlines a paste brings along. A blank key does nothing, so leaving
    /// an empty field never deletes a saved one; `removeKey()` does that.
    public func setKey(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let account, !key.isEmpty else { return }
        try keys.setKey(key, for: account)
        credentialChanged(account)
    }

    public func removeKey() throws {
        guard let account else { return }
        try keys.setKey(nil, for: account)
        credentialChanged(account)
    }

    /// The server, if the address is usable: https, or plain http only to this Mac.
    var server: URL? { Self.server(at: address) }

    public static func server(at address: String) -> URL? {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: text), url.host()?.isEmpty == false else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url
        case "http": return Self.isThisMac(url) ? url : nil
        default: return nil
        }
    }

    /// Whether the chosen server needs a key. Servers on this Mac (Ollama, LM Studio) don't.
    public var needsKey: Bool {
        provider?.api != .openAIChat || !Self.isThisMac(server)
    }

    /// Who the text goes to, for the popover and Settings.
    public var destination: String {
        guard let provider else { return "nobody" }
        guard provider.editableAddress else { return provider.name }
        guard let server, let host = server.host() else { return "the server" }
        if Self.isThisMac(server) { return "the server on this Mac" }
        let known = Self.preset(for: server.absoluteString)
        return known == .other ? host : known.name
    }

    /// Who the text goes to, as the pill names a slow cleanup: the preset's name, or
    /// the server's host when it's no preset. Nil when there's nothing usable.
    /// Without "(this Mac)": the pill is about who, not where.
    public var shownName: String? {
        guard let provider else { return nil }
        func short(_ preset: CleanupProvider) -> String {
            String(preset.name.split(separator: " (").first ?? Substring(preset.name))
        }
        guard provider.editableAddress else { return short(provider) }
        guard let server, let host = server.host() else { return nil }
        if provider != .other { return short(provider) }
        let known = Self.preset(for: server.absoluteString)
        return known == .other ? host : short(known)
    }

    /// What the next dictation cleans up with: nil when the switch is off, so
    /// nothing is read from the Keychain and nothing is sent.
    public var forDictation: (any Cleanup)? {
        enabled ? makeCleanup() : nil
    }

    /// The cleanup engine for the current choices, reading the key from the
    /// Keychain. When something's missing, an `Unavailable` that says what.
    public func makeCleanup() -> any Cleanup {
        guard let provider else { return Unavailable(.noKey) }
        let model = model.trimmingCharacters(in: .whitespaces)
        switch provider.api {
        case .anthropicMessages:
            guard let model = provider.model(model) else { return Unavailable(.noModel) }
            guard let key = account.flatMap(keys.key) else { return Unavailable(.noKey) }
            return AnthropicCleanup(model: model, key: key)
        case .openAIChat:
            guard let server else { return Unavailable(.badAddress) }
            guard !model.isEmpty else { return Unavailable(.noModel) }
            let key = account.flatMap(keys.key)
            guard key != nil || !needsKey else { return Unavailable(.noKey) }
            return OpenAICompatibleCleanup(provider: provider, baseURL: server, model: model, key: key)
        }
    }

    /// Loopback only. A `.local` name or a LAN address is another machine.
    nonisolated static func isThisMac(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }
}
