import Foundation
import MorseModels
import MorseOverlay
import Synchronization

extension AssistantTurn {
    /// Think and Speak share this state for the duration of a turn.
    final class AnswerState: Sendable {
        private let value = Mutex(Answer())

        func withLock<Result>(_ update: (inout Answer) -> Result) -> Result {
            value.withLock { update(&$0) }
        }
    }

    /// How it went. `text` is the whole answer as spoken, without marks (for history), never logged.
    public struct Answer: Sendable, Equatable {
        public var text = ""
        /// From `start` to the model's first words, and to the first sentence queued to play.
        public var firstText: Duration?
        public var firstAudio: Duration?
        public var sentences = 0
        /// Marks sent to be drawn, and marks dropped: malformed, not found surely enough,
        /// or found after their sentence was over. Counts only, for the logs.
        public var marks = 0
        public var droppedMarks = 0
        /// Board pieces put up, and board tags dropped (malformed, not fitting the board, or
        /// in an answer that pointed with marks first). Counts only.
        public var boardPieces = 0
        public var droppedBoard = 0
        /// The canvas opened, and how much page it was given.
        public var canvas = false
        public var pageCharacters = 0
        /// Tools the brain called that ran, and ones that didn't (ADR 0043). Counts only.
        public var actions = 0
        public var refusedActions = 0
        /// The model failed; what's in `text` was still spoken, then the error.
        public var error: AssistantError?
        /// Stopped by the user before the end.
        public var stopped = false
        /// What the user heard, for the conversation (ADR 0040): the sentences that started
        /// playing, each with the board and canvas tags written before it; marks and the
        /// page's HTML left out. Never logged.
        public var heard = ""
        /// The brain answered only `[[pass]]`: what it heard wasn't for it.
        public var passed = false
        /// The board as this answer left it, for the next answer to add to.
        public var board: Visual.Builder?

        public init() {}
    }

    /// What the conversation's last answer left up (ADR 0040).
    public struct Carried: Sendable, Equatable {
        /// The board that's up, which this answer's pieces add to.
        public var board: Visual.Builder?
        /// A page is up: this answer's `[[step n]]` may light it.
        public var page: Bool
        /// A conversation holds the pictures: stopping this answer leaves them up.
        public var keep: Bool

        public init(board: Visual.Builder? = nil, page: Bool = false, keep: Bool = false) {
            self.board = board
            self.page = page
            self.keep = keep
        }
    }

    /// Whether the brain answered only `[[pass]]` (ADR 0040): it was told to, when what it
    /// heard wasn't for it. Holds only the first few characters.
    struct Raw {
        private var start = ""
        private var more = false

        mutating func add(_ piece: String) {
            guard !more else { return }
            start += piece
            if start.trimmingCharacters(in: .whitespacesAndNewlines).count > Self.tag.count { more = true }
        }

        var passed: Bool { !more && start.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == Self.tag }

        static let tag = "[[pass]]"
    }
}
