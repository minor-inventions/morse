import MorseText
import NaturalLanguage

/// The "um" rule, for English only: "um" is a word in German and Portuguese, and "er" in Dutch.
public enum EnglishHesitations {
    /// `text` without its "um"s, or nil when there's nothing to take out or it isn't English.
    /// `overall` is the language of everything around it.
    public static func removed(from text: String, overall: @autoclosure () -> NLLanguage?) -> String? {
        let without = Hesitations.removed(from: text)
        guard without != text else { return nil }
        // A few words are little to tell a language by, so they go with the rest, unless they're clearly
        // another: "Treffen wir uns um acht?" in an English meeting. Judged without the "um", which
        // is itself a word elsewhere.
        let long = text.split(separator: " ").count >= 8
        let english =
            long
            ? (language(of: text) ?? overall()) == .english
            : overall() == .english && !isClearlyForeign(without)
        return english ? without : nil
    }

    public static func language(of text: String) -> NLLanguage? {
        NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(5_000)))
    }

    private static func isClearlyForeign(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first else { return false }
        return best.key != .english && best.value >= 0.8
    }
}
