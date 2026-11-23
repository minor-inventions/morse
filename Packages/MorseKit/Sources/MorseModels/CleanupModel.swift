import Foundation

/// Who runs the cleanup model.
public enum CleanupProvider: String, CaseIterable, Identifiable, Sendable {
    case anthropic
    /// OpenAI itself, or anything that speaks its API: OpenRouter, Ollama on this Mac.
    case openAICompatible

    public var id: Self { self }

    public var name: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAICompatible: "OpenAI-compatible"
        }
    }
}

/// A cleanup model offered in Settings. The list is data: adding a model is a
/// new entry here, not a change to the UI or the providers.
public struct CleanupModel: Identifiable, Hashable, Sendable {
    /// The provider's model id, sent in each request and saved in preferences.
    public let id: String
    public let name: String
    public let provider: CleanupProvider
    /// One line on what it's like, shown under the name.
    public let purpose: String
    /// Anthropic: `output_config.effort`. Low keeps cleanup fast.
    let effort: String?
    /// Anthropic: `thinking.type`, to turn thinking off where the model allows it.
    let thinking: String?
    /// OpenAI: `reasoning_effort`. Only sent for OpenAI's own models.
    let reasoningEffort: String?

    public static let claudeHaiku = CleanupModel(
        id: "claude-haiku-5-5", name: "Claude Haiku 5.5", provider: .anthropic,
        purpose: "Fastest. Plenty for cleanup.", effort: "low", thinking: "disabled")
    public static let claudeSonnet = CleanupModel(
        id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", provider: .anthropic,
        purpose: "Slower, more careful with long rambles.", effort: "low", thinking: "between_tools")
    public static let claudeOpus = CleanupModel(
        id: "claude-opus-5-5", name: "Claude Opus 5.5", provider: .anthropic,
        purpose: "Slowest. Rarely worth it for cleanup.", effort: "low")
    public static let gptLuna = CleanupModel(
        id: "gpt-6-luna", name: "GPT-6 Luna", provider: .openAICompatible,
        purpose: "OpenAI's fastest.", reasoningEffort: "none")
    public static let gptTerra = CleanupModel(
        id: "gpt-6.1-terra", name: "GPT-6.1 Terra", provider: .openAICompatible,
        purpose: "OpenAI, more careful.", reasoningEffort: "none")

    public static let all: [CleanupModel] = [.claudeHaiku, .claudeSonnet, .claudeOpus, .gptLuna, .gptTerra]

    /// The suggested models for `provider`; the first is the default.
    public static func suggested(for provider: CleanupProvider) -> [CleanupModel] {
        all.filter { $0.provider == provider }
    }

    /// The listed model with this id, if any.
    public init?(id: String) {
        guard let model = Self.all.first(where: { $0.id == id }) else { return nil }
        self = model
    }

    private init(
        id: String, name: String, provider: CleanupProvider, purpose: String, effort: String? = nil,
        thinking: String? = nil, reasoningEffort: String? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.purpose = purpose
        self.effort = effort
        self.thinking = thinking
        self.reasoningEffort = reasoningEffort
    }
}
