import MorseTextCore

/// The "um"s a model wrote word for word.
public enum Hesitations {
    /// `text` without "um"s, or a few small words said twice ("the the"). Other repeats and false starts stay.
    /// `text` must be English: "um" is a word in German, and "er" in Dutch.
    public static func removed(from text: String) -> String {
        var result = Core.with(text) { text, size in
            Core.result("hesitations", room: size + 16) { morse_text_without_hesitations(text, size, $0, $1) }
        }
        return result?.string() ?? text
    }

    /// "um", "uhh", "hmm" and "er". Not "mm" or "ah", which can be answers.
    public static func isSound(_ word: String) -> Bool {
        Core.with(word) { morse_text_is_hesitation($0, $1) } == 2
    }
}
