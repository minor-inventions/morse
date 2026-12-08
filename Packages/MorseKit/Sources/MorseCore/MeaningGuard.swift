import Foundation

/// Checks that cleanup kept what the user meant: the same numbers, and the
/// same "not"s. "Don't deploy" pasted as "deploy", or "port 3000" as "port
/// 300", is worse than an um left in, so a reply that changes either is
/// thrown away and the text as heard is pasted instead.
///
/// The rules:
/// - **Numbers.** Compared by value, so "3" and "three", "1st" and "first",
///   "twenty five" and "25", "3,000" and "3000" all match. A reply may never
///   bring in a number that wasn't said. It may drop one only when the speaker
///   corrected themselves (`CleanupGate` found a correction: "at 3, no, at 4"
///   becomes "at 4"), since dropping the first number is the point.
/// - **Negations.** Counted: not, no, never, nothing, nobody, none, neither,
///   nor, nowhere, cannot and every "n't". "Do not" → "don't" is a swap, so
///   it's fine; a reply with more negations than were said is never fine, and
///   one with fewer only after a correction ("don't, scratch that, do deploy"),
///   where the "no" or "don't" taken back is meant to go. "No no no" counts once,
///   so a repeat can be cut.
public enum MeaningGuard {
    /// What a reply changed. Names only, so they can be logged.
    public enum Change: String, Sendable, Equatable {
        case numbers
        case negation
    }

    /// What `cleaned` changed about the meaning of `said`, or nil if it kept it.
    public static func change(from said: String, to cleaned: String) -> Change? {
        let corrected = CleanupGate.signals(in: said).contains(.correction)
        let saidNumbers = numbers(in: said)
        let cleanedNumbers = numbers(in: cleaned)
        if !cleanedNumbers.isSubset(of: saidNumbers) { return .numbers }
        if !corrected, cleanedNumbers != saidNumbers { return .numbers }
        let saidNots = negations(in: said)
        let cleanedNots = negations(in: cleaned)
        if cleanedNots > saidNots || (!corrected && cleanedNots < saidNots) { return .negation }
        return nil
    }

    /// Every number in `text`, by value: digits, ordinals and number words.
    static func numbers(in text: String) -> Set<Decimal> {
        var found = Set<Decimal>()
        var spoken = SpokenNumber()
        for token in tokens(text) {
            if let value = spoken.add(token) {
                if let finished = value { found.insert(finished) }
                continue
            }
            if let value = spoken.finish() { found.insert(value) }
            found.formUnion(written(token))
        }
        if let value = spoken.finish() { found.insert(value) }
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
        "not", "no", "never", "nothing", "nobody", "none", "neither", "nor", "nowhere", "cannot",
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
