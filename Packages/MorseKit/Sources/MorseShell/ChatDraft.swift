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
            fileprivate let destination: Destination
            public let skipsCleanup: Bool
        }

        /// Capture the destination before recognition starts. Dictating more into an
        /// existing draft cannot move it to a different task.
        public func recording(during run: UUID?) -> Recording {
            let target = text.isEmpty ? Destination(run: run) : destination
            return Recording(destination: target, skipsCleanup: run != nil || target != .newRequest || late)
        }

        public private(set) var text = ""
        public private(set) var destination = Destination.newRequest
        public private(set) var late = false

        public init() {}

        public mutating func edit(_ value: String, during run: UUID?) {
            if value.isEmpty {
                self = Draft()
                return
            }
            if text.isEmpty { destination = Destination(run: run) }
            text = value
        }

        /// A recording keeps the destination it had when the mic opened, even if the
        /// card lost focus before transcription finished.
        public mutating func append(_ words: String, from recording: Recording) {
            let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else { return }
            let before = text.trimmingCharacters(in: .whitespaces)
            // A previous recording can already have filled the draft while this one waited.
            if before.isEmpty || destination == .newRequest { destination = recording.destination }
            text = before.isEmpty ? words : before + " " + words
        }

        /// After the notice, another deliberate send can start a new task.
        public mutating func tooLate() {
            destination = .newRequest
            late = true
        }
    }
}
