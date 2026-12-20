import ActivityKit
import AppIntents
import MorseCompanion

struct MorseActivity: ActivityAttributes {
    let folds: Bool

    /// Each text is one short line for the Dynamic Island and Lock Screen.
    enum ContentState: Codable, Hashable, Sendable {
        case listening(VoiceLevels)
        case processing, thinking, stopped
        case working(String), done(String), review(String)

        var levels: VoiceLevels {
            if case .listening(let levels) = self { return levels }
            return VoiceLevels()
        }

        var ended: Bool {
            switch self {
            case .done, .review, .stopped: true
            default: false
            }
        }
    }
}

/// The Stop button in the Dynamic Island. iOS runs it in the app, which sets what it does.
struct StopMorse: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Morse"
    static let isDiscoverable = false
    @MainActor static var action: (() -> Void)?

    @MainActor func perform() async throws -> some IntentResult {
        Self.action?()
        return .result()
    }
}
