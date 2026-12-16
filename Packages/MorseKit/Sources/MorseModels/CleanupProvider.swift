import Foundation

/// Who runs the cleanup model, and how Morse reaches them. Each provider is a
/// data entry on one of two adapters (Anthropic Messages, or OpenAI's Chat
/// Completions), so adding one that speaks either API is a new entry in `all`.
/// Every entry is a provider the user picks, sent one dictation's text and nothing else
/// (ADR 0085).
public struct CleanupProvider: Identifiable, Hashable, Sendable {
    public enum API: Sendable { case anthropicMessages, openAIChat }

    /// Saved in preferences. Never change one that has shipped.
    public let id: String
    public let name: String
    public let api: API
    /// Where requests go (shown, and used for the Keychain item of
    /// OpenAI-style servers). For an editable address, what the field starts
    /// with. Anthropic's adapter has its endpoint built in.
    public let address: URL?
    /// Local runners and "Other" let the user change the address; cloud
    /// presets don't, so a key for one can't be sent somewhere else.
    public let editableAddress: Bool
    /// One line under the picker: what happens to your words, or what to set up.
    public let note: String?
    /// OpenRouter: `provider.zdr: true` on every request, so only providers
    /// that keep nothing serve it.
    public let zeroRetention: Bool
    /// Suggestions shown in Settings. None is a default: the user picks.
    public let models: [CleanupModel]
    /// Placeholder for the model field, where the user types a model.
    public let modelPrompt: String

    public static let anthropic = CleanupProvider(
        id: "anthropic", name: "Anthropic", api: .anthropicMessages,
        address: URL(string: "https://api.anthropic.com/v1"),
        models: [.claudeHaiku, .claudeSonnet, .claudeOpus])
    public static let openAI = CleanupProvider(
        id: "openai", name: "OpenAI", address: URL(string: "https://api.openai.com/v1"),
        models: [.gptLuna, .gptTerra])
    public static let openRouter = CleanupProvider(
        id: "openrouter", name: "OpenRouter", address: URL(string: "https://openrouter.ai/api/v1"),
        note:
            "Morse asks OpenRouter for zero data retention on every request, so only providers that don't keep your words get them. A model no such provider serves won't work.",
        zeroRetention: true, modelPrompt: "e.g. openai/gpt-oss-20b, from openrouter.ai/models")
    public static let gemini = CleanupProvider(
        id: "gemini", name: "Google Gemini",
        address: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai"),
        note: "Google uses what you send with a free-tier key to improve its products. With a paid key, it doesn't.",
        models: [.geminiFlashLite])
    public static let groq = CleanupProvider(
        id: "groq", name: "Groq", address: URL(string: "https://api.groq.com/openai/v1"), models: [.gptOSS20B])
    public static let ollama = CleanupProvider(
        id: "ollama", name: "Ollama", address: URL(string: "http://localhost:11434/v1"),
        editableAddress: true,
        note:
            "At its usual address it runs on this Mac, so your words don't leave it. Ollama must be running, with a model you've pulled.",
        modelPrompt: "A model you've pulled")
    public static let lmStudio = CleanupProvider(
        id: "lmstudio", name: "LM Studio", address: URL(string: "http://localhost:1234/v1"),
        editableAddress: true,
        note:
            "At its usual address it runs on this Mac, so your words don't leave it. Start LM Studio's server and load a model.",
        modelPrompt: "The model's name in LM Studio")
    /// Any other server that speaks OpenAI's API. Saved as "openAICompatible"
    /// because that's what it was called before the presets.
    public static let other = CleanupProvider(
        id: "openAICompatible", name: "Other (OpenAI-compatible)", address: nil, editableAddress: true,
        note: "Any server that speaks OpenAI's API. Addresses other than this Mac must start with https.")

    /// In the order Settings lists them.
    public static let all: [CleanupProvider] = [
        .anthropic, .openAI, .openRouter, .gemini, .groq, .ollama, .lmStudio, .other,
    ]

    /// The provider saved under `id`, if any.
    public init?(id: String) {
        guard let provider = Self.all.first(where: { $0.id == id }) else { return nil }
        self = provider
    }

    /// The suggested model with this id, if any.
    public func model(_ id: String) -> CleanupModel? {
        models.first { $0.id == id }
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(
        id: String, name: String, api: API = .openAIChat, address: URL?, editableAddress: Bool = false,
        note: String? = nil, zeroRetention: Bool = false, models: [CleanupModel] = [],
        modelPrompt: String = "Model name"
    ) {
        self.id = id
        self.name = name
        self.api = api
        self.address = address
        self.editableAddress = editableAddress
        self.note = note
        self.zeroRetention = zeroRetention
        self.models = models
        self.modelPrompt = modelPrompt
    }
}

extension CleanupProvider {
    /// The Keychain item holding this preset's key. Cleanup, the assistant and the decision
    /// model share it, so a key is saved once. Nil for a server the user can move (Ollama,
    /// LM Studio, Other): its item follows the saved address (`CleanupSettings`).
    public var keyAccount: String? {
        editableAddress ? nil : CleanupSettings.account(for: api, server: address)
    }
}
