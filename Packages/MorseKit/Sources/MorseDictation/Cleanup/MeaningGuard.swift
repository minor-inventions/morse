import Foundation
import MorseSpeech

/// Checks that cleanup kept what the user meant. Losing a "don't", a digit
/// or `--dry-run` is worse than an um left in, so the original text wins.
///
/// The rules:
/// - **Numbers.** Compared by value, so "3" and "three", "1st" and "first",
///   "twenty five" and "25", "3,000" and "3000" all match. A reply may never
///   bring in a number that wasn't said. It may drop one only when the speaker
///   corrected themselves (`CleanupGate` found a correction: "at 3, no, at 4"
///   becomes "at 4"), since dropping the first number is the point.
/// - **Negations.** Counted: not, no, never, nothing, nobody, none, neither,
///   nor, nowhere, cannot, without and every "n't". "Do not" → "don't" is a swap, so
///   it's fine; a reply with more negations than were said is never fine, and
///   one with fewer only after a correction ("don't, scratch that, do deploy"),
///   where the "no" or "don't" taken back is meant to go. "No no no" counts once,
///   so a repeat can be cut.
/// - **Code.** In code places, keep the same tokens in order, including
///   repeats, even when the speech model spelled them right on its own.
///   A direct self-correction can replace a token with the next one.
public enum MeaningGuard {
    /// What a reply changed. Names only, so they can be logged.
    public enum Change: String, Sendable, Equatable {
        case numbers
        case negation
        case code
    }

    /// What `cleaned` changed about the meaning of `said`, or nil if it kept it.
    public static func change(from said: String, to cleaned: String, in place: Place = .prose) -> Change? {
        let corrected = CleanupGate.signals(in: said).contains(.correction)
        let saidNumbers = numbers(in: said)
        let cleanedNumbers = numbers(in: cleaned)
        if !cleanedNumbers.isSubset(of: saidNumbers) { return .numbers }
        if !corrected, cleanedNumbers != saidNumbers { return .numbers }
        let saidNots = negations(in: said)
        let cleanedNots = negations(in: cleaned)
        if cleanedNots > saidNots { return .negation }
        if cleanedNots < saidNots {
            guard corrected, keptNegations(from: said, to: cleaned, dropped: saidNots - cleanedNots) else {
                return .negation
            }
        }
        if saidNots > 0, !keptWithout(from: said, to: cleaned, corrected: corrected) { return .negation }
        if Place.code.contains(place), !keptCode(from: said, to: cleaned, corrected: corrected) { return .code }
        return nil
    }

    /// "With" and "without" must stay in order even if the negation count is unchanged.
    /// "Without logs, no, with logs" takes back "without". A date correction doesn't.
    private static func keptWithout(from said: String, to cleaned: String, corrected: Bool) -> Bool {
        let words = tokens(said)
        guard words.contains("without") else { return true }
        func polarity(_ word: String) -> Bool { word == "with" || word == "without" }
        let after = tokens(cleaned).filter(polarity)
        if words.filter(polarity) == after { return true }

        var expected: [String] = []
        for (index, word) in words.enumerated() where polarity(word) {
            let prefix = words[..<index]
            if prefix.last == word { continue }
            if corrected, !expected.isEmpty,
                corrections.contains(prefix.last ?? "")
                    || corrections.contains(prefix.suffix(2).joined(separator: " "))
            {
                expected.removeLast()
            }
            expected.append(word)
        }
        return expected == after
    }

    /// A correction elsewhere in the sentence mustn't excuse a lost flag. Allow
    /// just the name taken back in "Old.swift, no, New.swift" to disappear.
    static func keptCode(from said: String, to cleaned: String, corrected: Bool) -> Bool {
        let (before, forbidden) = codeTokens(in: said)
        let (after, stillForbidden) = codeTokens(in: cleaned)
        guard forbidden == stillForbidden else { return false }
        if before == after { return true }
        guard corrected, after.count < before.count else { return false }

        var expected: [Substring] = []
        for token in before {
            if let previous = expected.last, previous.hasPrefix("-") == token.hasPrefix("-"),
                isCorrection(said[previous.endIndex..<token.startIndex], before: token)
            {
                expected.removeLast()
            }
            expected.append(token)
        }
        return expected == after
    }

    private static let corrections: Set<String> = [
        "no", "sorry", "actually", "i mean", "i meant", "scratch that", "or rather", "make that",
    ]

    /// “No --force” can forbid a flag. Require a verb for “no, use --release”.
    private static func isCorrection(_ gap: Substring, before token: Substring) -> Bool {
        var words = gap.lowercased().split { !$0.isLetter && !$0.isNumber }
        if token.hasPrefix("-"), words == ["no"] { return false }
        if let last = words.last, ["use", "open", "edit", "set", "run", "try"].contains(last) {
            words.removeLast()
        }
        return corrections.contains(words.joined(separator: " "))
    }

    /// Keep punctuation inside names, but leave off quotes, commas and sentence endings.
    private static func codeTokens(in text: String) -> (tokens: [Substring], forbidden: [Substring]) {
        // Keep subscripts attached to the name. Surrounding brackets stay punctuation.
        let words = text.matches(of: #/[\w./~@=$-]+(?:\[[\w-]+\])*/#)
        var forbidden: [Substring] = []
        let tokens: [Substring] = words.indices.compactMap { index in
            var token = words[index].output
            // "go test ./..." can itself be followed by a full stop.
            while token.last == ".", !token.hasSuffix("/..."), !token.hasSuffix("/..") { token.removeLast() }
            if token.hasPrefix("-"), token.contains(where: { $0.isLetter || $0.isNumber }) {
                // Both flags can survive while “--dry-run. No --force” becomes “--dry-run --force”.
                if index > 0, words[index - 1].output.lowercased() == "no" { forbidden.append(token) }
                return token
            }
            if token == "--" || token.contains("/") || token.contains("[") { return token }
            // Of the code-initials spellings, CI/CD already has a slash. Keep PR without freezing UM or OK.
            if token == "PR" { return token }
            guard token.contains(where: \.isLetter) else { return nil }
            if token.hasPrefix("@") || token.hasPrefix("$") || token.contains("_") { return token }
            if token.contains(".") {
                return ["a.m", "p.m", "e.g", "i.e"].contains(token.lowercased()) ? nil : token
            }
            // tokenCount, AppModel and URLParser, but not an ordinary capital at the start of a sentence.
            if token.dropFirst().contains(where: \.isUppercase), token.contains(where: \.isLowercase) { return token }
            return nil
        }
        return (tokens, forbidden)
    }

    /// Every number in `text`, by value: digits, ordinals and number words.
    static func numbers(in text: String) -> Set<Decimal> {
        Set(orderedNumbers(in: text))
    }

    static func orderedNumbers(in text: String) -> [Decimal] {
        var found = [Decimal]()
        var spoken = SpokenNumber()
        for token in tokens(text) {
            if let value = spoken.add(token) {
                if let finished = value { found.append(finished) }
                continue
            }
            if let value = spoken.finish() { found.append(value) }
            found.append(contentsOf: written(token))
        }
        if let value = spoken.finish() { found.append(value) }
        return found
    }

    /// Only the "no" between the two alternatives is a cue. A new sentence needs
    /// an explicit pause ("Tuesday. No, Wednesday"), and "no to tea" is a refusal.
    static func correctionNo(in text: String, at range: Range<String.Index>) -> Bool {
        let before = text[..<range.lowerBound].reversed().drop(while: \.isWhitespace)
        let after = text[range.upperBound...].drop(while: \.isWhitespace)
        guard let prior = before.first, let next = after.first else { return false }
        if next != ",", ".!?".contains(prior) || after.prefix(while: \.isLetter).lowercased() == "to" { return false }
        return true
    }

    /// Only a contrast governing the actual alternative matters. An earlier
    /// "yes to coffee" doesn't govern "booked Monday, no, Tuesday".
    static func contrastsAnswer(prefix: ArraySlice<String>, old: String?) -> Bool {
        let answer = old == "to" ? prefix.last : (prefix.last == "to" ? prefix.dropLast().last : nil)
        return answer == "yes" || answer == "no"
    }

    /// Verify one replacement. Everything before the old words and from the new
    /// words onward must survive, including refusals in either direction.
    private static func keptNegations(from said: String, to cleaned: String, dropped: Int) -> Bool {
        if said.contains(#/(?i)\b(?:scratch that|never mind)\b/#),
            CleanupGate.keepsLocalContent(from: said, to: cleaned, requireRetraction: true)
        {
            return true
        }
        let cues = said.matches(
            of: #/(?i)\b(?:no(?:[,\s]+no)*(?:[,\s]+i mean(?:t)?)?|i mean(?:t)?|sorry|actually|or rather|make that)\b/#)
        let reply = CleanupGate.content(in: cleaned)
        // A refusal can follow the actual correction. Bound the number of
        // candidates so validation stays linear on a long dictation.
        return cues.suffix(4).contains { cue in
            verifiesReplacement(in: said, at: cue.range, reply: reply, dropped: dropped)
        }
    }

    private static func verifiesReplacement(
        in said: String, at cue: Range<String.Index>, reply: [String], dropped: Int
    ) -> Bool {
        let marker = said[cue].lowercased()
        let no = marker.hasPrefix("no")
        if no, !correctionNo(in: said, at: cue) { return false }
        let before = CleanupGate.content(in: String(said[..<cue.lowerBound]))
        var after = CleanupGate.content(in: String(said[cue.upperBound...]))[...]
        if after.first == "it's" { after = after.dropFirst() }
        if after.starts(with: ["make", "it"]) { after = after.dropFirst(2) }
        guard !after.isEmpty, !before.isEmpty, reply.suffix(after.count).elementsEqual(after) else { return false }
        let retained = reply.dropLast(after.count)
        for length in 1...min(4, before.count) {
            let prefix = before.dropLast(length)
            // Allow joining words like "read me" → "README" away from a refusal.
            guard
                prefix.elementsEqual(retained)
                    || (prefix.joined() == retained.joined() && negations(in: prefix.joined(separator: " ")) == 0)
            else { continue }
            let old = before.suffix(length)
            // A shorter alternative can take back several words, but cannot
            // reach across a pause into an earlier instruction.
            if length > 1, let pause = said[..<cue.lowerBound].matches(of: #/[,.!?]\s+(?=\S)/#).last,
                !prefix.starts(with: CleanupGate.content(in: String(said[..<pause.range.lowerBound])))
            {
                return false
            }
            if no, contrastsAnswer(prefix: prefix, old: old.first) { return false }
            let new = after.prefix(length)
            guard !old.elementsEqual(new) else { return false }
            if old.first == "without", new.first == "with", old.dropFirst().elementsEqual(new.dropFirst()) {
                return dropped == (no ? 2 : 1)
            }
            guard no, dropped == 1, negations(in: old.joined(separator: " ")) == 0 else { return false }
            // Without a pause, require matched alternatives, e.g. two amounts
            // or "the second paragraph no the third paragraph".
            let paused =
                said[..<cue.lowerBound].last(where: { !$0.isWhitespace }) == ","
                && (marker.contains("i mean") || said[cue.upperBound...].first(where: { !$0.isWhitespace }) == ",")
            if paused { return true }
            guard length <= after.count else { return false }
            if (length > 1 && old.last == new.last)
                || (!numbers(in: old.joined(separator: " ")).isEmpty
                    && !numbers(in: new.joined(separator: " ")).isEmpty)
            {
                return true
            }
            guard let edit = SpokenRepair.apply(said) else { return false }
            return CleanupGate.content(in: edit.text) == reply
        }
        return false
    }

    /// How many negations `text` has, a run of the same one counted once.
    static func negations(in text: String) -> Int {
        var count = 0
        var previous: String?
        for token in tokens(text) {
            let word = token.replacingOccurrences(of: "’", with: "'")
            let negative = negativeWords.contains(word) || word.hasSuffix("n't")
            if negative, word != previous { count += 1 }
            previous = negative ? word : nil
        }
        return count
    }

    static let negativeWords: Set<String> = [
        "not", "no", "never", "nothing", "nobody", "none", "neither", "nor", "nowhere", "cannot", "without",
    ]

    /// Lowercased words and numbers. Digits keep their "." and "," ("3.5",
    /// "3,000"); "3:00" keeps its ":" so "o'clock" times read as one number.
    private static func tokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        let characters = Array(text.lowercased())
        for (index, character) in characters.enumerated() {
            let insideNumber =
                [".", ",", ":"].contains(character) && current.last?.isNumber == true
                && index + 1 < characters.count && characters[index + 1].isNumber
            if character.isLetter || character.isNumber || character == "'" || character == "’" || insideNumber {
                current.append(character)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'’")) }.filter { !$0.isEmpty }
    }

    /// The numbers in a token written with digits: "3000", "3,000", "3.5", "1st",
    /// "10am". A time is said as its parts: "3:30" is 3 and 30, "3:00" just 3.
    private static func written(_ token: String) -> [Decimal] {
        var digits = token
        for suffix in ["st", "nd", "rd", "th", "am", "pm", "s"] where digits.hasSuffix(suffix) {
            digits.removeLast(suffix.count)
            break
        }
        if digits.contains(":") {
            let parts = digits.split(separator: ":").compactMap { Decimal(string: String($0)) }
            return parts.enumerated().filter { $0.offset == 0 || $0.element != 0 }.map(\.element)
        }
        digits = digits.replacingOccurrences(of: ",", with: "")
        guard let first = digits.first, first.isNumber, digits.allSatisfy({ $0.isNumber || $0 == "." }),
            let value = Decimal(string: digits)
        else { return [] }
        return [value]
    }

    static let units: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8,
        "ninth": 9, "tenth": 10, "eleventh": 11, "twelfth": 12,
    ]
    static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80,
        "ninety": 90, "twentieth": 20, "thirtieth": 30,
    ]
    static let scales: [String: Int] = [
        "hundred": 100, "hundredth": 100, "thousand": 1000, "thousandth": 1000, "million": 1_000_000,
        "billion": 1_000_000_000,
    ]
}

/// Number words read in a row: "twenty five" is 25, "three hundred" 300.
/// "Eighty eighty" is two numbers, 80 and 80: a ten after a ten starts a new one.
private struct SpokenNumber {
    private var total = 0
    private var current = 0
    private var started = false
    private var lastWasTen = false
    private var lastWasUnit = false

    /// Nil if `word` isn't part of a spoken number. Otherwise `.some`, holding
    /// a number that `word` ended by starting the next one, if it did.
    mutating func add(_ word: String) -> Decimal?? {
        if let unit = MeaningGuard.units[word] {
            // "five six" is two numbers; "twenty five" is one.
            let ended = started && (lastWasUnit || (current % 100 != 0 && !lastWasTen)) ? finish() : nil
            current += unit
            started = true
            lastWasTen = false
            lastWasUnit = true
            return .some(ended)
        }
        if let ten = MeaningGuard.tens[word] {
            let ended = started && (lastWasTen || lastWasUnit || current % 100 != 0) ? finish() : nil
            current += ten
            started = true
            lastWasTen = true
            lastWasUnit = false
            return .some(ended)
        }
        if let scale = MeaningGuard.scales[word] {
            if !started { current = 1 }
            if scale == 100 {
                current *= scale
            } else {
                total += current * scale
                current = 0
            }
            started = true
            lastWasTen = false
            lastWasUnit = false
            return .some(nil)
        }
        return nil
    }

    /// The number read so far, if any, and starts again.
    mutating func finish() -> Decimal? {
        defer { self = SpokenNumber() }
        return started ? Decimal(total + current) : nil
    }
}
