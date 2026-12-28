import Foundation
import MorseDo

/// A state check grants no authority to edit. The ordinary question gate can
/// allow search typing and uncertain clicks, so restrict its input further.
public struct SettingReview: CommandExecutor {
    private let executor: any CommandExecutor

    public init(_ executor: any CommandExecutor) {
        self.executor = executor
    }

    public var isLive: Bool { executor.isLive }
    public var reachesBehind: Bool { executor.reachesBehind }
    public let answersOnly = true

    // Match a complete instruction about a digital setting. Free-form labels
    // could be physical objects, account references or compound instructions.
    public static func matches(_ text: String) -> Bool {
        let words = IntentPrior.normalized(text)
        guard let match = words.wholeMatch(of: state) else { return false }
        return match.1.wholeMatch(of: authentication) != nil || settings.contains(String(match.1))
    }

    nonisolated(unsafe) private static let state =
        /make sure (?:that )?(?:the )?([a-z0-9 -]{1,64}) (?:is|are) (?:(?:turned )?(?:on|off)|enabled|disabled)[.!?]?/
    nonisolated(unsafe) private static let authentication =
        /(?:two|2|multi)[ -](?:step|factor) (?:sign[ -]in|verification|authentication|login)/
    private static let settings: Set<String> = [
        "automatic updates", "automatic backups", "firewall", "disk encryption", "dark mode",
        "push notifications", "email notifications", "2fa", "mfa",
    ]

    public static func question(_ request: String) -> String {
        """
        Check the current settings only. You may press a numbered settings section to inspect it. \
        Never change anything. Ask if the account or setting is unclear. Report the observed state \
        or say you cannot verify it.
        Request: \(request)
        """
    }

    public func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        switch command {
        case .done, .ask, .say, .wait: break
        case .pressControl(let number) where Self.section(number, on: observation): break
        default: throw StepRefusal("Only inspect the current settings. Ask if the setting is unclear.")
        }
        return try await executor.perform(command, on: observation)
    }

    private static func section(_ number: Int, on sight: Sight) -> Bool {
        guard !sight.partial,
            (sight.window ?? sight.app ?? "").lowercased().contains(/\b(?:settings|preferences)\b/),
            let control = sight.control(number), !control.secure,
            ["button", "tab", "link"].contains(control.role),
            let name = control.label?.lowercased(),
            [
                "security", "privacy", "privacy & security", "notifications", "appearance", "software update",
                "general",
            ].contains(name)
        else { return false }
        return !sight.controls.contains { $0.number != number && $0.label?.lowercased() == name }
    }
}
