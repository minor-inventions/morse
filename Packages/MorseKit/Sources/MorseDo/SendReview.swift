import Foundation
import MorseContext

/// A local, transient review. The token belongs to this presentation, even if two messages are identical.
public struct SendReview: Equatable, Sendable {
    public let id = UUID()
    public let draft: Draft
    public static let lifetime: Duration = .seconds(60)

    public struct Draft: Equatable, Sendable {
        public var app: String
        public var account: String
        public var recipients: String
        public var cc = ""
        public var bcc = ""
        public var subject: String?
        public var body: String
        public var attachments: String
        var window: CuaWindowRef
        var button: AppControl

        public var summary: String {
            var lines = ["From  " + account, "To  " + recipients]
            if !cc.isEmpty { lines.append("Cc  " + cc) }
            if !bcc.isEmpty { lines.append("Bcc  " + bcc) }
            if let subject { lines.append("Subject  " + subject) }
            lines.append("Attachments  " + attachments)
            return lines.joined(separator: "\n") + "\n\n" + body
        }
    }

    /// Only locally authored outcomes may be repeated in the CLI summary.
    public static func report(_ summary: String?) -> String {
        [SendResult.manual, .changed, .sent, .unwritten].first { $0.summary == summary }?.summary ?? "done."
    }

    public static func approves(_ words: String) -> Bool {
        let answer = words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["send it", "send this message"].contains(
            answer.last == "." || answer.last == "!" ? String(answer.dropLast()) : answer)
    }

    #if DEBUG
        static var example: SendReview {
            SendReview(
                draft: Draft(
                    app: "Mail", account: "alex@example.com", recipients: "priya@example.com",
                    subject: "Lunch", body: "I’ll be there at 1.", attachments: "None",
                    window: .init(pid: 1, id: 1, bounds: .zero),
                    button: .init(number: 1, role: "button", label: "Send", value: nil, frame: .zero)))
        }
    #endif
}

/// The only delivery primitive. Never post a key or a coordinate after waiting for a person.
protocol DraftDestination: Sendable {
    func draft(for command: AgentCommand, on sight: Sight) async -> SendReview.Draft?
    func submit(_ draft: SendReview.Draft, on sight: Sight) throws -> SendResult
}

enum SendResult: Error, Equatable {
    case manual, changed, sent, unknown, unwritten

    var summary: String {
        switch self {
        case .unwritten: "I couldn’t verify the edit. Check the draft before sending."
        case .manual: "I couldn’t verify the draft. Review and send it yourself."
        case .changed: "The draft or destination changed. Review and send it yourself."
        case .sent: "Message sent."
        case .unknown: "I couldn’t verify whether it sent. Check before sending again."
        }
    }
}

extension GatedExecutor {
    func send(_ command: AgentCommand, on sight: Sight) async throws -> Never {
        try Self.stillWanted()
        guard let destination = inner as? any DraftDestination else { throw SendResult.manual }
        let captured = await destination.draft(for: command, on: sight)
        try Self.stillWanted()
        guard let draft = captured else { throw SendResult.manual }
        let review = SendReview(draft: draft)
        var question = Confirmation(target: "Send", source: "rules", place: draft.button.frame, app: draft.app)
        question.review = review
        let deadline = ContinuousClock.now + SendReview.lifetime
        LiveTrace.current?.delivery("review")
        try await countdown(question)
        LiveTrace.current?.delivery("approved")
        let current = await destination.draft(for: command, on: sight)
        try Self.stillWanted()
        guard current == draft, ContinuousClock.now < deadline else { throw SendResult.changed }
        guard RunReplies.current?.finishIfEmpty() != false else { throw StepRefusal("the user changed the request") }
        // No StepRefusal from the delivery can reach the planner, including a lost acknowledgment.
        try Task.checkCancellation()
        let result: SendResult
        do {
            result = try destination.submit(draft, on: sight)
        } catch {
            throw SendResult.unknown
        }
        throw result
    }
}
