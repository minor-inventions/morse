import Foundation

/// Morse waking itself (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md,
/// research §3.1): over speakers, its own voice saying the wake phrase woke it in 2–3 of 8
/// answers, which now stops the answer (ADR 0037). A wake heard while the sentence playing,
/// or the one before it (the detector hears a moment late), says the phrase's last word is
/// Morse's own and is ignored. The prompt asks the brain never to say it.
public enum SelfWake {
    /// The score a wake needs while Morse plays through speakers with the canceller on:
    /// stopped all 20 self-wakes in the bench and kept 39–40 of 48 real ones (research §3.1).
    public static let whilePlaying: Float = 0.8

    /// `playing`: the sentences started so far, newest last. `phrase`: the wake phrase's words.
    public static func isOwn(playing: [String], phrase: [String]) -> Bool {
        guard let last = phrase.last?.lowercased() else { return false }
        return playing.suffix(2).contains { sentence in
            sentence.lowercased().split(whereSeparator: { !$0.isLetter }).contains { $0 == last }
        }
    }
}
