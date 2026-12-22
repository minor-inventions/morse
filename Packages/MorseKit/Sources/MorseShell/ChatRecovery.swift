import Foundation
import MorseDo
import MorseModels

extension Chat {
    /// Only the current session can offer recovery. Never infer permission to replay a saved command.
    public struct Recovery: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case reply
            case edit(UUID, String)
            case sent
        }
        public let id = UUID()
        public let entry: Int
        public let generation: Int
        public let kind: Kind

        public init(entry: Int, generation: Int, kind: Kind) {
            self.entry = entry
            self.generation = generation
            self.kind = kind
        }

        public func matches(_ item: RecentDictations.Entry, generation: Int, now: Date = .now) -> Bool {
            guard entry == item.id, self.generation == generation, Chat.answerable(item, now: now) else { return false }
            switch kind {
            case .edit(let revision, _): return item.visual?.flow.revision == revision
            case .reply:
                return item.interruption == .stopped && item.steps?.isEmpty != false
                    && item.corrections == nil && item.answer?.isEmpty == false && item.visual == nil
            case .sent: return item.interruption != nil
            }
        }

        public static func mailSend(_ countdown: AgentSession.Countdown) -> Bool {
            guard countdown.app == "Mail" else { return false }
            return ["send", "send message"].contains(countdown.target.lowercased())
        }

        /// Plain text in and out. No agent loop, screen, command parser, or executor.
        public func continuation(_ item: RecentDictations.Entry, generation: Int, planner: any Planner) async -> String?
        {
            guard kind == .reply, matches(item, generation: generation), let partial = item.answer,
                planner.task(item.text, withHistory: item.text + " context") == item.text + " context",
                !Task.isCancelled
            else { return nil }
            let turn = PlannerTurn(
                instructions: """
                    Continue the interrupted answer in the same language, without repeating the existing text.
                    Return only the additional prose. You cannot perform actions or see the screen.
                    Never claim to have completed an action.
                    """,
                text: "Question: \(item.text)\nPartial answer: \(partial)", frame: nil)
            var tail = ""
            do {
                for try await piece in planner.plan(turn) {
                    guard !Task.isCancelled, piece.utf8.count <= 16384 - tail.utf8.count else { return nil }
                    tail += piece
                }
            } catch { return nil }
            tail = tail.trimmingCharacters(in: .whitespacesAndNewlines)
            return tail.isEmpty || Task.isCancelled ? nil : tail
        }
    }

    public struct RevisionDraft: Equatable, Sendable {
        public let recovery: Recovery
        public let saved: Draft
        public init?(_ recovery: Recovery, editor: inout Draft) {
            guard case .edit(_, let request) = recovery.kind else { return nil }
            self.recovery = recovery
            saved = editor
            editor = Draft()
            editor.edit(request, during: nil)
        }
    }
}
