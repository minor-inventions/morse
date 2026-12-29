import Foundation

/// Takes "um"s and stutters like "the the" out of what a model wrote word for word. False starts and
/// other repeats stay: a rule can't tell them from what someone meant.
public enum Hesitations {
    /// `text` must be English: "um" is a word in German, and "er" in Dutch.
    public static func removed(from text: String) -> String {
        var kept: [Substring] = []
        var startsSentence = false
        for word in text.split(whereSeparator: \.isWhitespace) {
            if isSound(word) {
                startsSentence = startsSentence || word.first?.isUppercase == true
                // "We should, um." still ends there. "I was, um... thinking" goes on.
                if let end = word.last, ".?!".contains(end), !word.hasSuffix(".."), let last = kept.last,
                    !endsSentence(last)
                {
                    kept[kept.count - 1] = bare(last) + String(end)
                }
                continue
            }
            kept.append(startsSentence ? capitalized(word) : word)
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
            && zip(again, before).allSatisfy { plain($0) == plain($1) }
            && (unfinished.contains(plain(before.last!)) || before.last! == "a" && again.last!.first == "a")
    }

    /// "So", but "iPhone" as it is.
    private static func capitalized(_ word: Substring) -> Substring {
        word.contains(where: \.isUppercase) ? word : word.prefix(1).uppercased() + word.dropFirst()
    }

    /// "um", "uhh", "hmm". Not "uh-huh" or "mm-hmm", which are answers, or "ER".
    private static func isSound(_ word: Substring) -> Bool {
        // In quotes, someone is talking about the word itself.
        let letters = word.prefix(while: \.isLetter)
        guard word.dropFirst(letters.count).allSatisfy({ ",.?!;:\u{2026}-\u{2013}\u{2014}".contains($0) }) else {
            return false
        }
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

    /// Words that can't end a clause, so saying them again is a stutter. Most others can: "when I tried it,
    /// it worked", "we turn it on on Monday". So can "A" ("option A a week ago"), but not "a". Not "my":
    /// "my, my". Not "and": "again and again and again".
    private static let unfinished: Set<String> = ["the", "an", "our", "their", "your"]
}
