import Foundation

/// A cleanup model suggested in Settings, under its provider. The list is
/// data: adding a model is a new entry in `CleanupProvider`, not a change to
/// the UI or the adapters.
public struct CleanupModel: Identifiable, Hashable, Sendable {
    /// The provider's model id, sent in each request and saved in preferences.
    public let id: String
    public let name: String
    /// One line on what it's like, shown under the name.
    public let purpose: String
    /// Anthropic: `output_config.effort`. Low keeps cleanup fast.
    let effort: String?
    /// Anthropic: `thinking.type`, to turn thinking off where the model allows it.
    let thinking: String?
    /// Chat Completions: `reasoning_effort`, the lowest the model accepts.
    /// Only sent for a listed model, since other servers may refuse it.
    public let reasoningEffort: String?
    /// Thinks before every reply and doesn't stream the thinking, so how long
    /// it takes to start says nothing about a stuck request: no backups.
    package let hiddenThinking: Bool

    public static let claudeHaiku = CleanupModel(
        id: "claude-haiku-5-5", name: "Claude Haiku 5.5", purpose: "Fastest, lowest cost.", effort: "low",
        thinking: "disabled")
    public static let claudeSonnet = CleanupModel(
        id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", purpose: "Slower, more careful.", effort: "low",
        thinking: "between_tools")
    public static let claudeOpus = CleanupModel(
        id: "claude-opus-5-5", name: "Claude Opus 5.5", purpose: "Slowest, most careful, highest cost.",
        effort: "low")
    public static let gptLuna = CleanupModel(
        id: "gpt-6-luna", name: "GPT-6 Luna", purpose: "Fastest, lowest cost.", reasoningEffort: "none")
    public static let gptTerra = CleanupModel(
        id: "gpt-6.1-terra", name: "GPT-6.1 Terra", purpose: "Slower, more careful.", reasoningEffort: "none")
    /// For a meeting's notes. A little thinking, where cleanup has none.
    static let gptTerraNotes = CleanupModel(
        id: "gpt-6.1-terra", name: "GPT-6.1 Terra", purpose: "Recommended for meeting summaries.",
        reasoningEffort: "low")
    /// It can't turn thinking off, so its thinking counts toward the reply's limit.
    static let claudeSonnetNotes = CleanupModel(
        id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6", purpose: "Recommended for meeting summaries.",
        effort: "low", thinking: "adaptive")
    /// Gemini 3 can't stop thinking; "minimal" is as low as it goes.
    public static let geminiFlashLite = CleanupModel(
        id: "gemini-3.5-flash-lite", name: "Gemini 3.5 Flash-Lite",
        purpose: "Fastest, lowest cost. Always thinks a little, so slower than most.", reasoningEffort: "minimal",
        hiddenThinking: true)
    public static let gptOSS20B = CleanupModel(
        id: "openai/gpt-oss-20b", name: "gpt-oss 20B", purpose: "Very fast, lowest cost.", reasoningEffort: "low")

    init(
        id: String, name: String, purpose: String, effort: String? = nil, thinking: String? = nil,
        reasoningEffort: String? = nil, hiddenThinking: Bool = false
    ) {
        self.id = id
        self.name = name
        self.purpose = purpose
        self.effort = effort
        self.thinking = thinking
        self.reasoningEffort = reasoningEffort
        self.hiddenThinking = hiddenThinking
    }
}
