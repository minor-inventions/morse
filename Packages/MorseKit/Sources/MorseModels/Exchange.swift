import Foundation

/// One earlier question and answer of the same spoken conversation
/// (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md): sent to the brain
/// before the new question, held in memory only, never logged.
public struct Exchange: Sendable, Equatable {
    /// What the user asked, with the screen when it was sent with this question as the newest.
    public var question: String
    /// What the user heard of the answer, board tags kept, "(interrupted)" when cut off.
    public var answer: String

    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

extension AssistantPrompt {
    /// What the brain is told about a conversation (ADR 0040): earlier turns, speech that
    /// wasn't for it, and never saying the wake phrase, which would stop Morse's own answer.
    public static let conversation = """
        Earlier messages are the same spoken conversation: the user may follow up on what you \
        said or drew, and an answer marked (interrupted) was cut off where the user stopped \
        hearing it. When a board from an earlier answer is still up, add to it with the same \
        ids, or open a new board to replace it. If the user's words plainly aren't meant for \
        you, such as talking to someone else or reading aloud, reply with only [[pass]] and \
        Morse will stay quiet. Never say the name the user wakes you with, or a greeting to \
        it: call it the wake phrase.
        """

    /// The system prompt for this question: `instructions`, then the conversation's rules.
    public static func prompt(_ question: Question) -> String {
        question.controlInstructions ?? (instructions(question) + "\n\n" + conversation)
    }

    /// The user's message: `message`, or one line in place of a screen sent last turn.
    public static func said(_ question: Question) -> String {
        if question.controlInstructions != nil { return question.text }
        guard question.screenUnchanged, question.screen != nil else { return message(question) }
        return "(The screen hasn't changed since the last question.)\n\n\(question.text)"
    }

    /// The picture to send, unless it went with the last question.
    public static func picture(_ question: Question) -> Data? {
        question.screenUnchanged ? nil : question.screen?.sentPicture
    }

    /// The tool round as the brain's calls and their results, in Chat Completions' shape
    /// (an assistant message with `tool_calls`, then one `tool` message per call).
    public static func toolMessages(_ question: Question) -> [[String: Any]] {
        guard let round = question.round, !round.calls.isEmpty else { return [] }
        var assistant: [String: Any] = [
            "role": "assistant",
            "tool_calls": round.calls.map {
                ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]]
            },
        ]
        assistant["content"] = round.text.isEmpty ? NSNull() : round.text
        return [assistant]
            + zip(round.calls, round.results).map { call, result in
                ["role": "tool", "tool_call_id": call.id, "content": result]
            }
    }

    /// The earlier exchanges as alternating user and assistant messages, with plain text.
    public static func history(_ question: Question) -> [[String: Any]] {
        question.history.flatMap { exchange in
            [["role": "user", "content": exchange.question], ["role": "assistant", "content": exchange.answer]]
        }
    }
}
