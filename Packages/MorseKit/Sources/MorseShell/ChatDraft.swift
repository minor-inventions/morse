import Foundation

extension Chat {
    /// The destination belongs to the first words in a draft. A task ending while the
    /// user types or the speech model works must never silently start a new request.
    public struct Draft: Equatable, Sendable {
        public enum Destination: Equatable, Sendable {
            case newRequest
            case reply(UUID)

            public init(run: UUID?) {
                self = run.map(Self.reply) ?? .newRequest
            }
        }

        public struct Recording: Sendable {
            fileprivate let draftID: UUID
            fileprivate let destination: Destination
            public let skipsCleanup: Bool
        }

        /// Capture the destination before recognition starts. Dictating more into an
        /// existing draft cannot move it to a different task.
        public func recording(during run: UUID?) -> Recording {
            let target = isBlank ? Destination(run: run) : destination
            return Recording(
                draftID: id, destination: target, skipsCleanup: run != nil || target != .newRequest || late)
        }

        // Clearing a chat replaces the draft. A late recording belongs to the discarded one.
        private let id = UUID()
        public private(set) var text = ""
        public private(set) var destination = Destination.newRequest
        public private(set) var late = false

        public init() {}

        private var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

        public mutating func edit(_ value: String, during run: UUID?) {
            // Keep the user's formatting, but only words bind a draft to a task.
            if value.allSatisfy(\.isWhitespace) {
                destination = .newRequest
                late = false
            } else if isBlank {
                destination = Destination(run: run)
            }
            text = value
        }

        /// A recording keeps the destination it had when the mic opened, even if the
        /// card lost focus before transcription finished.
        public mutating func append(_ words: String, from recording: Recording) {
            guard recording.draftID == id else { return }
            let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return }
            // A previous recording can already have filled the draft while this one waited.
            if isBlank || destination == .newRequest { destination = recording.destination }
            if let last = text.last, !last.isWhitespace { text.append(" ") }
            text += words
        }

        /// After the notice, another deliberate send can start a new task.
        public mutating func tooLate() {
            destination = .newRequest
            late = true
        }
    }
}
