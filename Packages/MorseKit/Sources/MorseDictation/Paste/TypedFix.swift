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
        text.split(whereSeparator: \.isWhitespace).compactMap { piece in
            func inWord(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
            guard let first = piece.firstIndex(where: inWord), let last = piece.lastIndex(where: inWord) else {
                return nil
            }
            return Word(
                core: String(piece[first...last]),
                endsSentence: piece[piece.index(after: last)...].contains { ".!?:".contains($0) })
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
        func plain(_ text: String) -> [Character] { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let (a, b) = (plain(heard), plain(written))
        // "3pm" to "4pm", "Friday" to "Monday": another meaning, not another spelling.
        if a != b, a.filter({ !$0.isNumber }) == b.filter({ !$0.isNumber }) { return false }
        guard dates.isDisjoint(with: [String(a), String(b)]) else { return false }
        return distance(a, b) <= max(1, max(a.count, b.count) / 2)
    }

    private static let dates: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march",
        "april", "may", "june", "july", "august", "september", "october", "november", "december",
    ]

    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let next = x == y ? corner : min(corner, row[j], row[j + 1]) + 1
                (corner, row[j + 1]) = (row[j + 1], next)
            }
        }
        return row[b.count]
    }
}
