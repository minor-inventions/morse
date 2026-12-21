import Foundation
import MorseVisuals

/// Size the encoded payload once, never re-encode diagrams on the dictation path.
public struct VisualAttachment: Codable, Sendable, Equatable {
    private struct Payload: Codable, Sendable, Equatable {
        let flow: Flow
        let provider: String
        let model: String
        let parent: UUID?
    }
    private let payload: Payload
    let byteCount: Int
    var parentRevision: UUID? { payload.parent }
    public var flow: Flow { payload.flow }
    public var provider: String { payload.provider }
    public var model: String { payload.model }

    public init(flow: Flow, provider: String, model: String, parent: UUID? = nil) {
        self.init(Payload(flow: flow, provider: provider, model: model, parent: parent))
    }

    private init(_ value: Payload) {
        payload = value
        byteCount = (try? JSONEncoder().encode(value).count) ?? .max
    }

    public init(from decoder: Decoder) throws {
        try self.init(Payload(from: decoder))
    }

    public func encode(to encoder: Encoder) throws { try payload.encode(to: encoder) }

    /// Check again at commit because a newer answer may have won while streaming.
    public func commit(_ request: String, into history: inout RecentDictations, at date: Date = .now) -> Bool {
        if let parent = payload.parent {
            guard let last = history.entries.first(where: \.isAssistant),
                last.visual?.flow.revision == parent, Chat.answerable(last, now: date)
            else { return false }
        }
        history.add(request, app: "Morse", at: date, answer: flow.summary, steps: [], visual: self)
        return true
    }
}

// A corrupt or newer attachment must not discard other history entries.
extension KeyedDecodingContainer {
    func decodeIfPresent(_ type: VisualAttachment.Type, forKey key: Key) throws -> VisualAttachment? {
        try? decode(type, forKey: key)
    }
}
