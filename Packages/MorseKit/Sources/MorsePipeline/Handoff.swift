/// Another use of a take, decided by whoever started it, after it's transcribed and
/// before any text stage. Dictation knows only that a take may be handed off, never to
/// what: the app decides (`MorseShell`'s `Routing`).
public protocol Handoff: Sendable {
    /// The text to hand off, from what was heard with the spoken edges cut; nil keeps
    /// the take a dictation. An empty claim is skipped as no words.
    func claim(_ heard: String) -> String?
}
