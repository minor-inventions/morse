import Foundation

/// Follows a local model's reply as it's written and says when `CleanupGate.keepsLocalContent`
/// is certain to refuse it, whatever comes next, so nobody waits for the rest of it.
///
/// The gate compares words, and accepts only what was said or, after a correction, the start of
/// what came before it followed by everything after it. So a reply is lost once the words it has
/// settled on start none of those. A word is settled when nothing written later can change how the
/// gate reads it (`At.isSettled`): the word being written never is, nor is one that could still
/// turn out to be a filler or the first half of a repeat.
struct ReplyWatch {
    private let said: [String]
    private let corrections: [CleanupGate.Correction]
    private var settled: [String] = []
    /// The reply from its last settled word on. That word is only there for the next one to look back at.
    private var unread: String
    private var hasSettled = false

    /// `reply` is what's written so far.
    init(said text: String, reply: String = "") {
        unread = reply
        let words = Word.split(text)
        said = CleanupGate.content(words)
        let retraction = CleanupGate.retractionCue(in: text).flatMap { CleanupGate.retraction(in: words, at: $0) }
        corrections = [retraction, CleanupGate.substitution(in: words)].compactMap { $0 }
            .map { CleanupGate.Correction(in: words, at: $0) }
    }

    /// Whether the reply is certain to be refused once `piece` is added to it.
    mutating func isLost(adding piece: String) -> Bool {
        unread += piece
        // The gate sees the reply without the space around it.
        if !hasSettled {
            unread = String(unread.unicodeScalars.drop(while: CharacterSet.whitespacesAndNewlines.contains))
        }
        let words = Word.split(unread).dropLast()
        let start = hasSettled ? 1 : 0
        let before = settled.count
        let next = CleanupGate.read(Array(words), from: start, into: &settled, while: \.isSettled)
        guard next > start else { return false }
        unread = String(unread[words[next - 1].start...])
        hasSettled = true
        return settled.count > before && !canBeAccepted
    }

    private var canBeAccepted: Bool {
        if said.starts(with: settled) { return true }
        return corrections.contains { correction in
            let shared = zip(settled, correction.before).prefix { $0 == $1 }.count
            return (0...shared).contains { kept in
                correction.replacements.contains { $0.starts(with: settled.dropFirst(kept)) }
            }
        }
    }
}
