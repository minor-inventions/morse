import CryptoKit
import Foundation

/// Stored alongside an assistant turn, under exactly the same retention policy.
/// This records the routing decision, not whether the task succeeded.
public struct RequestRoute: Codable, Equatable, Sendable {
    public let route: String
    public let context: String
    public let source: String
    /// The route taken first, when a text answer turned into a look at the screen.
    public let before: String?

    public init(
        _ intent: AssistantIntent, context: AssistantIntent.Context, fromChat: Bool, before: AssistantIntent? = nil
    ) {
        route = intent.rawValue
        self.before = before?.rawValue
        self.context =
            switch context {
            case .fresh: "fresh"
            case .conversation: "conversation"
            case .drawing: "drawing"
            case .expired: "expired"
            }
        source = fromChat ? "chat" : "shortcut"
    }

    public init(_ intent: VisualRoute, context: VisualRoute.Context, fromChat: Bool) {
        route = intent.rawValue
        self.context =
            switch context {
            case .fresh: "fresh"
            case .drawing: "drawing"
            case .ambiguous: "expired"
            }
        source = fromChat ? "chat" : "shortcut"
        before = nil
    }
}

/// Explicit allowlist. Never serialize a history entry or a planner turn here.
public struct RequestExport: Encodable, Sendable {
    public enum Feedback: String, CaseIterable, Encodable, Sendable {
        case unrated = "Unrated"
        case worked = "Worked"
        case answer = "Wanted an answer"
        case review = "Wanted a screen review"
        case action = "Wanted a Mac action"
        case visual = "Wanted a visual in chat"
        case edit = "Wanted a drawing edit"
        case followUp = "Wanted a follow-up"
        case clarify = "Should have asked first"
        case unnecessary = "Asked unnecessarily"
        case other = "Other issue"
    }

    public struct Item: Identifiable, Encodable, Sendable {
        public let id: String
        public let request: String
        public let decision: RequestRoute?
        public var feedback: Feedback = .unrated

        fileprivate init(_ entry: RecentDictations.Entry) {
            // Stable across overlapping exports. Keep exact times and history
            // sequence numbers out of the file. No device identifier is needed.
            let key = "\(entry.id):\(entry.date.timeIntervalSinceReferenceDate.bitPattern):\(entry.text)"
            id = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
            request = entry.text
            decision = entry.requestRoute
        }
    }

    public let format = "morse-requests-v1"
    public let requests: [Item]

    public static func available(in recent: RecentDictations, now: Date = .now) -> [Item] {
        var current = recent
        current.prune(now: now)
        // Nothing from a private chat leaves it.
        guard !current.isPrivate else { return [] }
        return current.entries.filter { $0.isAssistant && !$0.preview.isEmpty }.map(Item.init)
    }

    public init?(_ items: [Item], selected: Set<String>) {
        requests = items.filter { selected.contains($0.id) }
        if requests.isEmpty { return nil }
    }

    public var fileName: String { "Morse-requests-\(UUID().uuidString.prefix(8)).json" }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public func save(to url: URL) throws {
        try PrivateFile.write(data(), to: url)
    }
}
