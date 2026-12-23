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

    /// Only consecutive assistant edits from the same provider belong to this drawing.
    /// No additional storage. A cleared or pruned parent ends the chain.
    func ancestors(in history: [RecentDictations.Entry]) -> [VisualAttachment] {
        var result: [VisualAttachment] = []
        var expected = parentRevision
        var seen: Set<UUID> = [flow.revision]
        guard expected != nil else { return [] }
        // Skip text replies above this drawing, but never skip a gap between revisions.
        let exchanges = history.lazy.filter(\.isAssistant)
        for entry in exchanges.drop(while: { $0.visual == nil }).dropFirst() {
            guard let previous = entry.visual, previous.flow.revision == expected,
                previous.provider == provider, previous.model == model,
                seen.insert(previous.flow.revision).inserted
            else { break }
            result.append(previous)
            expected = previous.parentRevision
            if expected == nil || result.count == 7 { break }
        }
        return result.reversed()
    }

    /// Check again at commit because a newer answer may have won while streaming.
    public func commit(
        _ request: String, into history: inout RecentDictations, requestRoute: RequestRoute? = nil, at date: Date = .now
    ) -> Bool {
        if let parent = payload.parent {
            guard let last = history.entries.first(where: \.isAssistant),
                last.visual?.flow.revision == parent, Chat.answerable(last, now: date)
            else { return false }
        }
        history.add(
            request, app: "Morse", at: date, answer: flow.summary, steps: [], visual: self, requestRoute: requestRoute)
        return true
    }
}

// A corrupt or newer attachment must not discard other history entries.
extension KeyedDecodingContainer {
    func decodeIfPresent(_ type: VisualAttachment.Type, forKey key: Key) throws -> VisualAttachment? {
        try? decode(type, forKey: key)
    }
}
