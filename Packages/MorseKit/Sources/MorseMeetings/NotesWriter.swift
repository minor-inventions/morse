import Foundation
import MorseModelCore
import MorseModels

/// Something that writes a meeting's notes. Meetings knows its name and how much it can read at once,
/// not whose it is or how it's reached.
public struct NotesWriter: Identifiable, Sendable {
    /// Takes instructions, text and about how many tokens to write.
    public typealias Ask = @Sendable (_ instructions: String, _ text: String, _ limit: Int) async throws -> String

    public let id: String
    /// Shown as "Written by …".
    public let name: String
    /// Characters of transcript one request carries.
    let section: Int
    let ask: Ask
    /// Says in a few words why it couldn't write, never with anything from the call. Nil for a model on this
    /// Mac: when one can't, the next one does and nobody needs telling.
    let excuse: (@Sendable (any Error) -> String)?

    /// A model on this Mac. Apple's holds about 4,000 tokens in all.
    public init(id: String, name: String, section: Int = 8_000, engine: any LocalTextEngine) {
        (self.id, self.name, self.section, excuse) = (id, name, section, nil)
        ask = { instructions, text, limit in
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

    /// A service the user chose. A reply it didn't finish is an error, never half a page of notes.
    public init(
        id: String, name: String, section: Int, excuse: @escaping @Sendable (any Error) -> String, ask: @escaping Ask
    ) {
        (self.id, self.name, self.section, self.excuse, self.ask) = (id, name, section, excuse, ask)
    }
}

private final class Reply: @unchecked Sendable {
    // @unchecked: `text` is touched only under `lock`.
    private let lock = NSLock()
    private var held = ""
    var text: String { lock.withLock { held } }
    func add(_ piece: String) { lock.withLock { held += piece } }
}
