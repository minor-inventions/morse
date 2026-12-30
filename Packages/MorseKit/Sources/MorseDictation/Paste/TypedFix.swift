import Foundation

extension FollowUp {
    /// The name or term the user corrected by hand after a paste, from what was pasted and what stands there
    /// now. Nil unless that's the only change and it looks like the same word spelled right, never a
    /// change of mind. After Hex's `correction_watch.blood` (MIT).
    public static func typedFix(pasted: String, now: String) -> Spelling? {
        let (old, new) = (words(pasted), words(now))
        let same = zip(old, new).prefix { $0.core == $1.core }.count
        guard same < old.count else { return nil }
        for (was, became) in [(1, 1), (1, 2), (2, 1), (2, 2)] {
            guard same + was <= old.count, same + became <= new.count else { continue }
            let (rest, after) = (old[(same + was)...], new[(same + became)...])
            // At the end of the paste the user may still be typing, unless nothing follows.
            guard rest.isEmpty ? after.isEmpty : rest.map(\.core) == after.prefix(rest.count).map(\.core),
                same + rest.count >= 2
            else { continue }
            let heard = old[same..<same + was].map(\.core).joined(separator: " ")
            let written = new[same..<same + became].map(\.core).joined(separator: " ")
            let opensSentence = same == 0 || new[same - 1].endsSentence
            guard heard.count <= 40, written.count <= 40, isTerm(written, opensSentence: opensSentence),
                soundsAlike(heard, written)
            else { return nil }
            return Spelling(heard: heard, written: written)
        }
        return nil
    }

    private struct Word {
        let core: String
        let endsSentence: Bool
    }

    private static func words(_ text: String) -> [Word] {
        text.split(whereSeparator: \.isNewline).flatMap { line in
            var words = line.split(whereSeparator: \.isWhitespace).compactMap { piece -> Word? in
                func inWord(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
                guard let first = piece.firstIndex(where: inWord), let last = piece.lastIndex(where: inWord) else {
                    return nil
                }
                return Word(
                    core: String(piece[first...last]),
                    endsSentence: piece[piece.index(after: last)...].contains { ".!?:".contains($0) })
            }
            // A new line opens a sentence too.
            if let last = words.popLast() { words.append(Word(core: last.core, endsSentence: true)) }
            return words
        }
    }

    /// Ordinary words are left alone: a capital that isn't just the sentence's, or a letter beside a digit or
    /// symbol, is what makes a name.
    private static func isTerm(_ text: String, opensSentence: Bool) -> Bool {
        guard text.contains(where: \.isLetter) else { return false }
        return text.split(separator: " ").enumerated().contains { index, word in
            if word.dropFirst().contains(where: \.isUppercase) { return true }
            if word.contains(where: { $0.isNumber || "._".contains($0) }) { return true }
            return word.first?.isUppercase == true && !(index == 0 && opensSentence)
        }
    }

    private static func soundsAlike(_ heard: String, _ written: String) -> Bool {
        // Words added or taken away around the same one.
        for (long, short) in [(heard, written), (written, heard)]
        where long.lowercased().hasSuffix(" " + short.lowercased())
            || long.lowercased().hasPrefix(short.lowercased() + " ")
        {
            return false
        }
        // "Johns" to "John's": grammar, not a name.
        let endings = [heard, written].map(withoutEnding)
        if endings.contains(where: \.had), endings[0].base == endings[1].base { return false }
        let compound = isCompound(heard) || isCompound(written)
        // "eggs" to "Eggs" and "can" to "CAN" say nothing about a name. "live kit" to "LiveKit" does.
        if heard.lowercased() == written.lowercased(), !isCompound(written) || written.contains(" ") { return false }
        func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let (a, b) = (plain(heard), plain(written))
        // "3pm" to "4pm", "Friday" to "Monday": another meaning, not another spelling.
        guard a.filter(\.isNumber) == b.filter(\.isNumber), dates.isDisjoint(with: [a, b]) else { return false }
        let (x, y) = (NameSound(a), NameSound(b))
        if x == y { return true }
        // A longer name leaves room for one vowel heard wrong: "blood hacks" is Blood Hex. In a short one it's
        // another person, "Tim" and "Tom", and in code another thing, "getData" and "getDate".
        return compound && !hasInnerCapital(heard) && x.consonants == y.consonants && x.consonants.count >= 4
            && x.vowels.count == y.vowels.count && zip(x.vowels, y.vowels).count { $0 != $1 } == 1
    }

    private static func withoutEnding(_ text: String) -> (base: String, had: Bool) {
        let text = text.lowercased().replacing("’", with: "'")
        let had = ["'", "'s", "'m", "'re", "'ll", "'ve", "'d", "'t"].contains(where: text.hasSuffix)
        let letters = text.filter { $0 != "'" }
        return (String(letters.reversed().drop { $0 == "s" }.reversed()), had)
    }

    private static func hasInnerCapital(_ text: String) -> Bool {
        zip(text, text.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
    }

    /// Two words, or two run together: "Blood Hex", "AppModel".
    private static func isCompound(_ text: String) -> Bool {
        text.contains(" ") || hasInnerCapital(text)
    }

    private static let dates: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march",
        "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]
}
