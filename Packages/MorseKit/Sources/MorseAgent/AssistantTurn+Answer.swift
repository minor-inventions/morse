import Foundation
import MorseModels

extension AssistantTurn {
    /// How it went. `text` is the whole answer as spoken, without marks (for history), never logged.
    public struct Answer: Sendable, Equatable {
        public var text = ""
        /// From `start` to the model's first words, and to the first sentence queued to play.
        public var firstText: Duration?
        public var firstAudio: Duration?
        public var sentences = 0
        /// Every instruction started playing and the voice and output reported no failure.
        public internal(set) var delivered = false
        /// Marks sent to be drawn, and marks dropped: malformed, not found surely enough,
        /// or found after their sentence was over. Counts only, for the logs.
        public var marks = 0
        public var droppedMarks = 0
        /// The model failed; what's in `text` was still spoken, then the error.
        public var error: AssistantError?
        /// Stopped by the user before the end.
        public var stopped = false
        /// What the user heard, for the conversation: the sentences that started
        /// playing, marks left out. Never logged.
        public var heard = ""
        /// The brain answered only `[[pass]]`: what it heard wasn't for it.
        public var passed = false

        public init() {}
    }

    /// Whether the brain answered only `[[pass]]`: it was told to, when what it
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
