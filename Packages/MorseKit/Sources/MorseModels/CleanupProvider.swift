import Foundation

/// Compatibility name for the original cleanup API and its saved identifiers.
public typealias CleanupProvider = ProviderPreset

/// A provider preset. The shipped cleanup IDs also identify credentials and models.
public struct ProviderPreset: Identifiable, Hashable, Sendable {
    public enum API: Sendable { case anthropicMessages, openAIChat }

    /// Saved in preferences. Never change one that has shipped.
    public let id: String
    public let name: String
    public let api: API
    public enum Catalog: Sendable { case openAI, anthropic, openRouter }
    public let catalog: Catalog?
    /// Where requests go (shown, and used for the Keychain item of
    /// OpenAI-style servers). For an editable address, what the field starts
    /// with. Anthropic's adapter has its endpoint built in.
    public let address: URL?
    /// Local runners and "Other" let the user change the address; cloud
    /// presets don't, so a key for one can't be sent somewhere else.
    public let editableAddress: Bool
    /// One line under the picker: what happens to your words, or what to set up.
    public let note: String?
    /// Always request ZDR and pin routes using the public retention list.
    public var zeroRetention: Bool { catalog == .openRouter }
    /// Suggestions shown in Settings. None is a default: the user picks.
    public let models: [CleanupModel]
    /// Placeholder for the model field, where the user types a model.
    public let modelPrompt: String

    public static let anthropic = CleanupProvider(
        id: "anthropic", name: "Anthropic", api: .anthropicMessages,
        address: URL(string: "https://api.anthropic.com/v1"),
        catalog: .anthropic, models: [.claudeHaiku, .claudeSonnet, .claudeOpus])
    public static let openAI = CleanupProvider(
        id: "openai", name: "OpenAI", address: URL(string: "https://api.openai.com/v1"),
        catalog: .openAI, models: [.gptLuna, .gptTerra])
    public static let openRouter = CleanupProvider(
        id: "openrouter", name: "OpenRouter", address: URL(string: "https://openrouter.ai/api/v1"),
        note:
            "Morse requests zero data retention and limits routing to providers listed without Safety Retention. Check your OpenRouter privacy and logging settings.",
        catalog: .openRouter,
        modelPrompt: "e.g. openai/gpt-oss-20b, from openrouter.ai/models")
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

    /// The models offered for a meeting's notes, set up for writing a page rather than a quick edit.
    public var summaryModels: [CleanupModel] {
        if self == .openAI { return [.gptTerraNotes] }
        if self == .anthropic { return [.claudeSonnetNotes] }
        return models
    }

    /// The one Morse recommends. Nil where nothing was tested on meetings.
    public var recommendedSummary: CleanupModel? { self == .openAI || self == .anthropic ? summaryModels.first : nil }

    public func summaryModel(_ id: String) -> CleanupModel? {
        summaryModels.first { $0.id == id }
    }

    /// A model of either task, for its name.
    public func anyModel(_ id: String) -> CleanupModel? { model(id) ?? summaryModel(id) }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(
        id: String, name: String, api: API = .openAIChat, address: URL?, editableAddress: Bool = false,
        note: String? = nil, catalog: Catalog? = nil, models: [CleanupModel] = [],
        modelPrompt: String = "Model name"
    ) {
        self.id = id
        self.name = name
        self.api = api
        self.address = address
        self.editableAddress = editableAddress
        self.note = note
        self.catalog = catalog
        self.models = models
        self.modelPrompt = modelPrompt
    }
}

extension CleanupProvider {
    /// The Keychain item holding this preset's key. Nil for a server the user can move (Ollama,
    /// LM Studio, Other): its item follows the saved address (`CleanupSettings`).
    public var keyAccount: String? {
        editableAddress ? nil : CleanupSettings.account(for: api, server: address)
    }
}
