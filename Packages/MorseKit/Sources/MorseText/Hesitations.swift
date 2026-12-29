import Foundation

/// Takes "um"s and stuttered little words out of what a model wrote word for word. False starts stay:
/// a rule can't tell them from what someone meant.
public enum Hesitations {
    /// `text` must be English: "um" is a word in German, and "er" in Dutch.
    public static func removed(from text: String) -> String {
        var kept: [Substring] = []
        var startsSentence = false
        for word in text.split(whereSeparator: \.isWhitespace) {
            if isSound(word) {
                startsSentence = startsSentence || word.first?.isUppercase == true
                // "We should, um." still ends there.
                if let end = word.last, ".?!".contains(end), let last = kept.last, !endsSentence(last) {
                    kept[kept.count - 1] = bare(last) + String(end)
                }
                continue
            }
            kept.append(startsSentence ? word.prefix(1).uppercased() + word.dropFirst() : word)
            startsSentence = false
            for length in [1, 2] where stutters(kept, length) {
                let again = kept.suffix(length)
                kept.removeLast(length)
                // The first time keeps its capital, the second what follows it.
                kept[kept.count - 1] = bare(kept[kept.count - 1]) + again.last!.drop { !",.?!;:".contains($0) }
            }
        }
        return kept.joined(separator: " ")
    }

    /// Whether the last `length` words say the ones before them again.
    private static func stutters(_ words: [Substring], _ length: Int) -> Bool {
        guard words.count >= length * 2 else { return false }
        let (again, before) = (words.suffix(length), words.dropLast(length).suffix(length))
        return !before.contains(where: endsSentence)
            && zip(again, before).allSatisfy { plain($0) == plain($1) && little.contains(plain($0)) }
    }

    /// "um", "uhh", "hmm". Not "uh-huh" or "mm-hmm", which are answers, or "ER".
    private static func isSound(_ word: Substring) -> Bool {
        let letters = word.trimmingCharacters(in: .punctuationCharacters)
        guard letters.count < 2 || letters != letters.uppercased() else { return false }
        return letters.lowercased().wholeMatch(of: /u+m+|u+h+m*|e+rm+|er|h+m+/) != nil
    }

    private static func endsSentence(_ word: Substring) -> Bool { word.last.map { ".?!;:".contains($0) } ?? false }

    private static func bare(_ word: Substring) -> Substring {
        var word = word
        while let last = word.last, ",.?!;:".contains(last) { word.removeLast() }
        return word
    }

    private static func plain(_ word: Substring) -> String {
        bare(word).lowercased().replacing("\u{2019}", with: "'")
    }

    /// Words nobody says twice on purpose. Not "that", "this", "had", "very", "no" or a number.
    private static let little: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "because", "but", "by", "can", "could", "do", "for", "from", "he",
        "how", "i", "i'll", "i'm", "i've", "if", "in", "it", "it's", "my", "of", "on", "or", "our", "she", "should",
        "so", "the", "their", "they", "they're", "to", "was", "we", "we'll", "we're", "were", "what",
        "when", "where", "who", "will", "with", "would", "you", "you're", "your",
    ]
}
