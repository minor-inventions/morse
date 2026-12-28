import Foundation
import MorseSpeech

/// Checks that cleanup kept what the user meant. Losing a "don't", a digit
/// or `--dry-run` is worse than an um left in, so the original text wins.
///
/// The rules:
/// - **Numbers.** Compared in order by value, so "3" and "three", "1st" and "first",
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
/// - **Requests.** An unrelated "no" does not authorize dropping or
///   rewriting an instruction. Check the whole reply against the spoken
///   words or the independently verified correction.
/// - **Quotes.** A correction must preserve the words in each quoted passage.
/// - **Code.** In code places, keep the same tokens in order, including
///   repeats, even when the speech model spelled them right on its own.
///   A direct self-correction can replace a token with the next one.
public enum MeaningGuard {
    /// What a reply changed. Names only, so they can be logged.
    public enum Change: String, Sendable, Equatable {
        case numbers
        case negation
        case request
        case quotation
        case code
    }

    /// What `cleaned` changed about the meaning of `said`, or nil if it kept it.
    public static func change(from said: String, to cleaned: String, in place: Place = .prose) -> Change? {
        let signals = CleanupGate.signals(in: said)
        let corrected = signals.contains(.correction)
        guard let saidNumbers = orderedNumbers(in: said), let cleanedNumbers = orderedNumbers(in: cleaned)
        else { return .numbers }
        if saidNumbers != cleanedNumbers {
            // A repair can remove occurrences, never insert or reorder them.
            guard cleanedNumbers.count < saidNumbers.count, corrected || signals.contains(.repeated) else {
                return .numbers
            }
            var remaining = cleanedNumbers[...]
            for value in saidNumbers where remaining.first == value { remaining.removeFirst() }
            guard remaining.isEmpty else { return .numbers }
            // Only collapse repeated phrases or an actual correction. Two
            // separate quantities can have the same value.
            if Set(saidNumbers) == Set(cleanedNumbers) {
                guard CleanupGate.keepsLocalContent(from: said, to: cleaned) else { return .numbers }
            } else if !corrected {
                return .numbers
            }
        }
        let saidNots = negations(in: said)
        let cleanedNots = negations(in: cleaned)
        if cleanedNots > saidNots { return .negation }
        if cleanedNots < saidNots {
            guard corrected, keptNegations(from: said, to: cleaned, dropped: saidNots - cleanedNots) else {
                return .negation
            }
        } else if corrected, saidNots > 0, CleanupGate.removedRetraction(from: said, to: cleaned) {
            // Repeated "don't"s count once. Keeping one on the corrected action
            // can reverse the instruction without changing the count.
            guard CleanupGate.verifiesRetraction(from: said, to: cleaned) else { return .negation }
        } else if !SpokenRepair.keepsDirectRequest(from: said, to: cleaned) {
            return .request
        }
        if corrected, !keepsQuotes(from: said, to: cleaned) { return .quotation }
        if saidNots > 0, !keptWithout(from: said, to: cleaned, corrected: corrected) { return .negation }
        if Place.code.contains(place), !keptCode(from: said, to: cleaned, corrected: corrected) { return .code }
        // A dropped “no” already passed keptNegations, which verifies the replacement
        // and allows joined words like “read me” → “README” outside it.
        if saidNots == cleanedNots, saidNumbers != cleanedNumbers,
            !CleanupGate.keepsLocalContent(from: said, to: cleaned)
        {
            return .numbers
        }
        return nil
    }

    /// A cue outside quotes cannot take back part of a quotation or
    /// move the replacement into it. Compare each passage separately.
    static func keepsQuotes(from said: String, to reply: String) -> Bool {
        func words(_ quote: Substring) -> [String] {
            tokens(quote.replacingOccurrences(of: "’", with: "'"))
        }
        return quotations(in: said).map(words) == quotations(in: reply).map(words)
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

    /// For number-word recognition only. Edit validation must reject overflow via checkedNumbers.
    static func numbers(in text: String) -> Set<Decimal> {
        checkedNumbers(in: text) ?? []
    }

    static func checkedNumbers(in text: String) -> Set<Decimal>? {
        orderedNumbers(in: text).map { Set($0) }
    }

    /// Nil means a spoken value overflowed, so even matching edits cannot be verified.
    static func orderedNumbers(in text: String) -> [Decimal]? {
        try? parseNumbers(in: text)
    }

    private static func parseNumbers(in text: String) throws -> [Decimal] {
        var found = [Decimal]()
        var spoken = SpokenNumber()
        for token in tokens(text) {
            if let value = try spoken.add(token) {
                if let finished = value { found.append(finished) }
                continue
            }
            if let value = try spoken.finish() { found.append(value) }
            found.append(contentsOf: written(token))
        }
        if let value = try spoken.finish() { found.append(value) }
        return found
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
    mutating func add(_ word: String) throws -> Decimal?? {
        if let unit = MeaningGuard.units[word] {
            // "five six" is two numbers; "twenty five" is one.
            let ended = started && (lastWasUnit || (current % 100 != 0 && !lastWasTen)) ? try finish() : nil
            current = try checked(current.addingReportingOverflow(unit))
            started = true
            lastWasTen = false
            lastWasUnit = true
            return .some(ended)
        }
        if let ten = MeaningGuard.tens[word] {
            let ended = started && (lastWasTen || lastWasUnit || current % 100 != 0) ? try finish() : nil
            current = try checked(current.addingReportingOverflow(ten))
            started = true
            lastWasTen = true
            lastWasUnit = false
            return .some(ended)
        }
        if let scale = MeaningGuard.scales[word] {
            if !started { current = 1 }
            let scaled = try checked(current.multipliedReportingOverflow(by: scale))
            if scale == 100 {
                current = scaled
            } else {
                total = try checked(total.addingReportingOverflow(scaled))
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
    mutating func finish() throws -> Decimal? {
        defer { self = SpokenNumber() }
        guard started else { return nil }
        return Decimal(try checked(total.addingReportingOverflow(current)))
    }

    private struct Overflow: Error {}

    private func checked(_ result: (partialValue: Int, overflow: Bool)) throws -> Int {
        guard !result.overflow else { throw Overflow() }
        return result.partialValue
    }
}
