/// An explicit override for the assistant's next task. No override keeps Morse's
/// existing request for each provider, including omission on ChatGPT plans.
public enum ThinkingEffort: String, CaseIterable, Sendable {
    case none, minimal, low, medium, high, xhigh, max

    public var title: String {
        switch self {
        case .none: "None"
        case .minimal: "Minimal"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra high"
        case .max: "Max"
        }
    }
}

extension ModelSelection {
    var effortKey: String { connection.slot + "/" + modelID }

    /// Unknown model IDs are still usable. Don't send them an unverified parameter.
    public var supportedEfforts: [ThinkingEffort] {
        switch connection.item.cloud {
        case .openAI, .chatGPT:
            switch modelID {
            case CleanupModel.gptLuna.id, CleanupModel.gptTerra.id:
                return ThinkingEffort.allCases.filter { $0 != .minimal }
            case "gpt-6.1-sol", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.3-astra":
                return [.low, .medium, .high, .xhigh, .max]
            default: return []
            }
        case .openRouter: return catalogEfforts
        case .claudeCLI, nil: return []
        case .anthropic:
            switch modelID {
            case CleanupModel.claudeHaiku.id, CleanupModel.claudeSonnet.id, CleanupModel.claudeOpus.id:
                return [.low, .medium, .high, .xhigh, .max]
            default: return []
            }
        }
    }
}
