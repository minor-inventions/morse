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
        /// When the attempt failed. An edit can fail long after its drawing was made.
        let failed: Date

        public init(entry: Int, generation: Int, kind: Kind, failed: Date = .now) {
            self.failed = failed
            self.entry = entry
            self.generation = generation
            self.kind = kind
        }

        /// The entry the card shows this on, while it still can. A failed edit belongs to its drawing, even
        /// when questions about the drawing came after it. The others go once something newer is saved.
        public func target(
            in history: [RecentDictations.Entry], generation: Int, now: Date = .now
        ) -> RecentDictations.Entry? {
            let item: RecentDictations.Entry?
            if case .edit = kind {
                item = Chat.drawing(in: history, now: now)?.entry
            } else {
                item = history.first(where: \.isAssistant)
            }
            return item.flatMap { matches($0, generation: generation, now: now) ? $0 : nil }
        }

        /// Check Sent only opens Mail. The others send words to the model, so they stay with the one they were for.
        public func matches(_ item: RecentDictations.Entry, generation: Int, now: Date = .now) -> Bool {
            guard entry == item.id, kind == .sent || self.generation == generation else { return false }
            if case .edit(let revision, _) = kind {
                return item.visual?.flow.revision == revision
                    && now.timeIntervalSince(failed) <= Chat.followUpWindow
            }
            guard Chat.answerable(item, now: now) else { return false }
            switch kind {
            case .edit: return false
            case .reply:
                return item.interruption == .stopped && item.steps?.isEmpty != false
                    && item.corrections == nil && item.answer?.isEmpty == false && item.visual == nil
            case .sent: return item.interruption != nil
            }
        }

        public static func mailSend(_ countdown: AgentSession.Countdown) -> Bool {
            if let review = countdown.review { return review.draft.app == "Mail" }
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
