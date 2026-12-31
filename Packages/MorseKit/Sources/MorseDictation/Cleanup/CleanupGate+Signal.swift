extension CleanupGate {
    /// Why a dictation goes to the model. Names only, so they can be logged.
    public enum Signal: String, Sendable, CaseIterable, Comparable {
        /// "um", "uh", "you know", "like," and the like.
        case filler
        /// A word or two said twice in a row: "the the", "I think I think".
        case repeated
        /// The speaker fixing what they said: "Tuesday, no, Wednesday", "scratch that".
        case correction
        /// Spoken shortcuts cleanup writes out: "gonna", "wanna", "kinda".
        case casual
        /// Long enough that cleanup is likely to find something to tidy.
        case long

        public static func < (a: Signal, b: Signal) -> Bool {
            allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
        }
    }

    /// Dictations at least this long go to a provider's model whatever else is found.
    /// Long rambles are where cleanup earns its keep, and checks by word
    /// can't see a false start or a point made twice.
    public static let longWords = 40
}
