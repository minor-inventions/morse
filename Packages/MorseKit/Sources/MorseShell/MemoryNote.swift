import Foundation

extension Chat {
    /// Under the answer that changed or used memory: what, and a way back. Kept only while it's
    /// the newest answer.
    public struct MemoryNote: Equatable, Sendable {
        public let entry: Int
        public let change: AboutYou.Change
        public let recalled: Int
        public var undone = false

        public init(entry: Int, change: AboutYou.Change, recalled: Int = 0) {
            self.entry = entry
            self.change = change
            self.recalled = recalled
        }

        public var line: String {
            var parts: [String] = []
            if recalled > 0 { parts.append(recalled == 1 ? "Used 1 earlier chat" : "Used \(recalled) earlier chats") }
            if undone {
                parts.append("Undone")
            } else {
                if !change.added.isEmpty {
                    parts.append("Remembered: " + change.added.map(\.text).joined(separator: "; "))
                }
                // A replaced fact is one change to the user, not two.
                if change.added.isEmpty, !change.removed.isEmpty {
                    parts.append("Forgot: " + change.removed.map(\.text).joined(separator: "; "))
                }
            }
            return parts.joined(separator: " · ")
        }
    }

    /// Whether the conversation has ended by itself: nothing said for `threadGap`.
    public static func isOver(
        _ history: [RecentDictations.Entry], since start: Date, now: Date = .now
    ) -> Bool {
        now.timeIntervalSince(history.first(where: \.isAssistant)?.date ?? start) > threadGap
    }
}
