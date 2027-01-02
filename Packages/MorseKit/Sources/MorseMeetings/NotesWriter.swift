import Foundation
import MorseModelCore
import MorseModels

/// Something that writes a meeting's notes. Meetings knows what it's called and how much it can read at once,
/// not how it's reached.
public struct NotesWriter: Identifiable, Sendable {
    /// Whether the notes are still wanted. Asked right before anything is sent.
    public typealias Wanted = @MainActor @Sendable () -> Bool
    /// Takes instructions, text and about how many tokens to write.
    public typealias Ask =
        @Sendable (_ instructions: String, _ text: String, _ limit: Int, _ wanted: @escaping Wanted) async throws
        -> String

    public let id: String
    /// Shown as "Written by …".
    public let name: String
    /// Who gets the meeting's text. Nil when it stays on this Mac.
    public let provider: String?
    /// Characters of transcript one request carries.
    let section: Int
    /// What Settings would call it, to have it write every meeting. Nil for a model on this Mac.
    public let model: SummaryModel?
    package var includesHighlights = true
    let ask: Ask

    /// Tells apart two accounts with the same model.
    public var title: String { provider.map { name + " · " + $0 } ?? name }

    /// A model on this Mac. Apple's holds about 4,000 tokens in all.
    public init(id: String, name: String, section: Int = 8_000, engine: any LocalTextEngine) {
        self.init(id: id, name: name, provider: nil, section: section) { instructions, text, limit, _ in
            let reply = Reply()
            do {
                try await engine.generate(instructions: instructions, prompt: text, limit: limit) { reply.add($0) }
            } catch CleanupError.unusable {
                // Gemma throws when it reaches `limit`. The whole lines it wrote by then still count.
                guard let end = reply.text.lastIndex(of: "\n") else { throw CleanupError.unusable }
                return String(reply.text[..<end])
            }
            return reply.text
        }
    }

    /// With a `provider`, a reply it didn't finish must be an error, never half a page of notes.
    public init(
        id: String, name: String, provider: String?, section: Int, model: SummaryModel? = nil, ask: @escaping Ask
    ) {
        (self.id, self.name, self.provider, self.section, self.ask) = (id, name, provider, section, ask)
        self.model = model
    }
}

private final class Reply: @unchecked Sendable {
    // @unchecked: `text` is touched only under `lock`.
    private let lock = NSLock()
    private var held = ""
    var text: String { lock.withLock { held } }
    func add(_ piece: String) { lock.withLock { held += piece } }
}
