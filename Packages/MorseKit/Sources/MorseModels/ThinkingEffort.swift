/// An explicit override for the assistant's next task. No override uses the
/// planner default for the selected provider and model.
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

extension Planners {
    /// Of 2,804 replies without extra thinking, 99% had a first step within 16 s. More thinking says nothing for longer.
    static func patience(for effort: ThinkingEffort?) -> Duration {
        switch effort {
        case .medium, .high, .xhigh, .max: .seconds(120)
        default: .seconds(20)
        }
    }
}
