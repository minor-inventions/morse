import MorseContext
import MorseCore
import MorseModels

extension ControlPlanner {
    /// Reuse only the selected provider's transport. An Ask never grants desktop
    /// access, and a Control suggestion has no native model tools or conversation.
    public init(
        name: String, assistant: any Assistant, picture: Bool = false,
        allowed: @escaping @Sendable @MainActor () -> Bool = { true }
    ) {
        self.init(name: name, picture: picture, allowed: allowed) { input, screen in
            try await Self.reply(to: input, with: assistant, screen: screen)
        }
    }

    static func reply(to input: String, with assistant: any Assistant, screen: Screen? = nil) async throws -> String {
        var question = Question(text: input)
        question.screen = screen
        question.controlInstructions = instructions
        var output = ""
        for try await delta in assistant.answer(question) {
            try Task.checkCancellation()
            guard output.utf8.count + delta.utf8.count <= 8192 else { throw ControlIssue.provider }
            output += delta
        }
        return output
    }
}
