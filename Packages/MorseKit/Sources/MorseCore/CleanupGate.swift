import Foundation

/// Whether a dictation needs the cleanup model, decided on this Mac in
/// microseconds (step 2). Parakeet already
/// writes punctuation and capitals, so a dictation with no fillers, repeats or
/// self-corrections is pasted as it is: no round trip, nothing sent.
///
/// When unsure it says clean. A messy dictation pasted raw is worse than a
/// cleanup call that changes nothing.
public enum CleanupGate {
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

    /// Dictations at least this long go to the model whatever else is found.
    /// Long rambles are where cleanup earns its keep, and checks by word
    /// can't see a false start or a point made twice.
    public static let longWords = 40

    /// The signals found in `text`. Empty means paste it as it is.
    public static func signals(in text: String) -> Set<Signal> {
        let words = Word.split(text)
        var found = Set<Signal>()
        if words.count >= longWords { found.insert(.long) }
        for index in words.indices {
            let check = At(words: words, index: index)
            if check.isFiller { found.insert(.filler) }
            if check.isRepeat { found.insert(.repeated) }
            if check.isCorrection { found.insert(.correction) }
            if At.casual.contains(words[index].text) { found.insert(.casual) }
        }
        return found
    }

    /// Small local models sometimes answer a question or keep the detail the speaker
    /// took back. Accept punctuation, filler and repetition edits. For corrections
    /// require the actual replacement in order, including everything said after it.
    /// This only checks a proposed edit. It never writes or sends a transcript.
    package static func keepsLocalContent(from said: String, to reply: String) -> Bool {
        let words = Word.split(said)
        let proposed = content(Word.split(reply))
        guard !proposed.isEmpty else { return false }
        if content(words) == proposed { return true }
        // The last marker decides, except that a false restart hands over to a marker in the
        // clause it restarts: "Sarah. I mean Priya, she owns it" looks like a restart at "she".
        var floor = 0
        for pivot in words.indices.reversed() where At(words: words, index: pivot).isCorrection {
            let marker = At(words: words, index: pivot)
            guard pivot >= floor else { return false }
            if keeps(words, correctedAt: pivot, as: proposed) { return true }
            guard marker.isRestart else { return false }
            floor = marker.previousClause.lowerBound
        }
        return false
    }

    /// Pronouns for words of the corrected clause ("book it for": "book the flight for").
    private static let standIns: Set<String> = ["it", "them"]

    /// Whether `opening` says the corrected sentence's start again: the same words in order,
    /// first and last as said, and one pronoun between them for one to four words.
    private static func restates(_ opening: [String], _ said: ArraySlice<String>) -> Bool {
        guard opening.count >= 3, let first = opening.first, let last = opening.last,
            !standIns.contains(first), !standIns.contains(last), opening.filter(standIns.contains).count == 1
        else { return false }
        var rest = said
        for (index, word) in opening.enumerated() {
            if standIns.contains(word) {
                let run = rest.prefix(while: { $0 != opening[index + 1] })
                guard (1...4).contains(run.count), !run.contains(where: standIns.contains),
                    MeaningGuard.negations(in: run.joined(separator: " ")) == 0
                else { return false }
                rest = rest.dropFirst(run.count)
            } else {
                guard rest.first == word else { return false }
                rest = rest.dropFirst()
            }
        }
        return rest.isEmpty
    }

    private static func keeps(_ words: [Word], correctedAt pivot: Int, as proposed: [String]) -> Bool {
        let marker = At(words: words, index: pivot)
        let phrase = (At.takeBacks + ["i mean"]).first(where: marker.starts)
        let skip = marker.isRestart ? 0 : (phrase?.split(separator: " ").count ?? 1)
        // Even a full restart only replaces the immediately preceding clause.
        let fixed = content(Array(words.prefix(marker.previousClause.lowerBound)))
        // Negations count from the sentence's start: "Don't, uh, delete it" is one clause.
        let sentence = content(Array(words.prefix(marker.sentenceStart)))
        let before = content(Array(words.prefix(pivot)))
        let after = content(Array(words.dropFirst(pivot + skip)))
        let tail = words.dropFirst(pivot + skip)
        let end = tail.firstIndex { $0.after != .none }.map { $0 + 1 } ?? words.count
        let head = content(Array(tail.prefix(end - tail.startIndex))).count
        func keeps(_ replacement: ArraySlice<String>, opening: [String] = []) -> Bool {
            guard !replacement.isEmpty, proposed.suffix(replacement.count).elementsEqual(replacement) else {
                return false
            }
            let retained = proposed.dropLast(replacement.count)
            guard retained.starts(with: fixed), retained.starts(with: sentence), before.starts(with: retained)
            else { return false }
            let dropped = before.dropFirst(retained.count)
            let kept = MeaningGuard.negations(in: retained.dropFirst(sentence.count).joined(separator: " "))
            // Dropping only what the correction says again changes nothing.
            guard !dropped.elementsEqual(replacement) else { return false }
            if !opening.isEmpty, !restates(opening, retained.dropFirst(sentence.count)) { return false }
            if marker.isRestart {
                // A second subject is enough to try cleanup, never proof that
                // a complete clause can go. Require a dangling “...ing to”.
                return retained.elementsEqual(fixed) && marker.word(-1) == "to"
                    && marker.word(-2)?.hasSuffix("ing") == true
                    && MeaningGuard.negations(in: dropped.joined(separator: " ")) == 0
            }
            // A clause taken back whole, or said again ("send it, no, send it later"), can't
            // leave its "don't" behind to turn the replacement around.
            if let phrase, At.wholeClause.contains(phrase) { return !dropped.isEmpty && kept == 0 }
            if replacement.starts(with: dropped.prefix(2)), kept > 0 { return false }
            // A short substitution may replace “at 3” with “at 4”: no more words than the correction
            // says before its first pause ("I mean Priya, she…" is one), and no negation.
            return (1...4).contains(dropped.count) && dropped.count <= head - (after.count - replacement.count)
                && MeaningGuard.negations(in: dropped.joined(separator: " ")) == 0
        }
        if keeps(after[...]) { return true }
        if after.starts(with: ["make", "it"]) { return keeps(after.dropFirst(2)) }
        if after.first == "it's" { return keeps(after.dropFirst()) }
        guard !marker.isRestart, after.count > 3 else { return false }
        return (3...min(4, after.count - 1)).contains { keeps(after.dropFirst($0), opening: Array(after.prefix($0))) }
    }

    private static func content(_ words: [Word]) -> [String] {
        var result: [String] = []
        var index = 0
        while index < words.count {
            let at = At(words: words, index: index)
            if at.isFiller && at.starts("you know") {
                index += 2
            } else if at.starts("so yeah") || at.starts("and yeah") {
                result.append(at.word.text)
                index += 2
            } else if let repeated = at.repeatedLength {
                index += repeated
            } else {
                // A pause after "to" or "should" signals a filler, but the word
                // itself matters. Never let the model drop it on that basis.
                if !at.isFiller || At.joining.contains(at.word.text) { result.append(at.word.text) }
                index += 1
            }
        }
        return result
    }
}

/// A word, lowercased, and what punctuation sits on each side of it.
private struct Word {
    enum Pause { case none, comma, stop }

    var text: String
    var before: Pause
    var after: Pause
    /// Ends in a hyphen: a word cut off part-way ("wor- word").
    var cut: Bool

    /// Words and the pauses between them. The text's start and end count as stops.
    static func split(_ text: String) -> [Word] {
        var words: [Word] = []
        var current = ""
        var pause = Pause.stop
        func finish() {
            guard !current.isEmpty else { return }
            let cut = current.hasSuffix("-")
            let word = current.trimmingCharacters(in: CharacterSet(charactersIn: "-'"))
            let dashes = current.allSatisfy { $0 == "-" }
            current = ""
            guard !word.isEmpty else {
                // A dash on its own is a pause: "tuesday - no - wednesday". A flag's dash ("-i") isn't.
                if dashes, pause == .none, !words.isEmpty { pause = .comma }
                return
            }
            if !words.isEmpty { words[words.count - 1].after = pause }
            words.append(Word(text: word.lowercased(), before: pause, after: .stop, cut: cut))
            pause = .none
        }
        for character in text {
            if character.isLetter || character.isNumber || character == "'" || character == "’" || character == "-" {
                current.append(character == "’" ? "'" : character)
                continue
            }
            finish()
            switch character {
            case ".", "!", "?": pause = .stop
            case ",", ";", ":", "—", "–", "…": if pause == .none { pause = .comma }
            default: break
            }
        }
        finish()
        if !words.isEmpty { words[words.count - 1].after = .stop }
        return words
    }
}

/// The checks for one word, looking at its neighbours.
private struct At {
    let words: [Word]
    let index: Int

    var word: Word { words[index] }
    func word(_ offset: Int) -> String? {
        words.indices.contains(index + offset) ? words[index + offset].text : nil
    }
    /// The words from here on, joined, matching `phrase` exactly.
    func starts(_ phrase: String) -> Bool {
        let parts = phrase.split(separator: " ")
        guard index + parts.count <= words.count else { return false }
        return zip(parts, words[index...]).allSatisfy { $0 == $1.text }
    }
    /// The pause after the word `offset` words on.
    func after(_ offset: Int) -> Word.Pause { words[index + offset].after }

    /// Sounds with no meaning: always fillers.
    static let sounds: Set<String> = [
        "um", "umm", "uh", "uhh", "uhm", "er", "erm", "ah", "ahh", "hmm", "hm", "mm", "mhm", "eh",
    ]

    /// Words a sentence can't pause after: the comma after one is where the
    /// speech model dropped an "um" or "you know" ("we should, ship it").
    static let joining: Set<String> = [
        "a", "an", "the", "my", "your", "our", "their", "should", "would", "could", "will", "can", "must",
        "is", "are", "was", "were", "to", "of", "with", "from",
    ]

    var isFiller: Bool {
        // "uh-huh", "um-hmm" come through as one word.
        if word.text.split(separator: "-").contains(where: { Self.sounds.contains(String($0)) }) || word.cut {
            return true
        }
        if word.after == .comma, Self.joining.contains(word.text) { return true }
        switch word.text {
        case "like":
            // "like, we could" or "it was, like, fine"; never "I'd like to" or "looks like rain".
            return word.before == .comma || word.after == .comma
                || (word.before == .stop && word.after != .stop)
                || ["and", "but", "so", "um", "uh"].contains(word(-1) ?? "")
                // "it was like really slow"; a simile ("it was like a dream") is only a wasted call.
                || ["was", "is", "were", "are", "it's", "that's", "i'm", "he's", "she's", "we're", "they're"]
                    .contains(word(-1) ?? "")
                || ["really", "so", "totally", "super", "just", "literally"].contains(word(1) ?? "")
        case "you" where starts("you know"):
            // ", you know," but not "as you know," "do you know" or "let you know."
            let guarded = ["as", "do", "did", "don't", "if", "let", "would", "will", "you'll", "i'll", "to", "what"]
            return !guarded.contains(word(-1) ?? "") && (word.before != .none || after(1) != .none)
        case "so" where starts("so yeah"), "yeah" where starts("yeah so"), "and" where starts("and yeah"):
            return true
        case "basically", "literally":
            return true
        default:
            return false
        }
    }

    static let casual: Set<String> = [
        "gonna", "wanna", "gotta", "kinda", "sorta", "dunno", "lemme", "gimme", "y'know", "cuz", "ain't",
    ]

    /// Numbers, as digits or as the speech model writes them: "port eighty eighty" is 8080.
    static func isNumber(_ word: String) -> Bool {
        word.allSatisfy(\.isNumber) || numberWords.contains(word)
    }

    static let numberWords: Set<String> = [
        "zero", "oh", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
        "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
        "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "double",
    ]

    /// Doubles people say on purpose.
    static let meantTwice: Set<String> = ["had", "that", "bye", "ha", "knock", "is"]

    var isRepeat: Bool { repeatedLength != nil }

    var repeatedLength: Int? {
        guard let next = word(1) else { return nil }
        if next == word.text, !Self.meantTwice.contains(word.text), !Self.isNumber(word.text) { return 1 }
        // "I think I think", "we need to we need to": two to four words said again.
        for length in 2...4 where index + 2 * length <= words.count {
            let first = words[index..<index + length].map(\.text)
            let again = words[index + length..<index + 2 * length].map(\.text)
            if first == again, !first.allSatisfy(Self.isNumber) { return length }
        }
        return nil
    }

    /// Phrases that only mean the speaker is taking something back.
    static let takeBacks = [
        "scratch that", "strike that", "never mind", "or rather", "i meant", "what i meant", "make that",
        "let me rephrase", "start over", "start again", "let me restart", "no wait", "oh wait", "or actually",
        "no sorry", "sorry i mean", "correction",
    ]

    /// Take-backs that drop the whole clause before them, not just its last words.
    static let wholeClause: Set = [
        "scratch that", "strike that", "never mind", "start over", "start again", "let me restart", "let me rephrase",
    ]

    /// Who a clause starts with, for spotting a sentence begun again.
    static let subjects: Set<String> = ["i", "we", "you", "they", "he", "she", "let's", "i'm", "we're"]

    var previousClause: Range<Int> { start(at: [.comma, .stop])..<index }
    /// Where the sentence before this word starts.
    var sentenceStart: Int { start(at: [.stop]) }
    private func start(at pauses: Set<Word.Pause>) -> Int {
        var start = index
        while start > 0 {
            start -= 1
            if pauses.contains(words[start].before) { break }
        }
        return start
    }

    /// A false start: a short clause cut off at a comma and begun again,
    /// "I was going to, we should rewrite it".
    var isRestart: Bool {
        guard word.before == .comma, Self.subjects.contains(word.text) else { return false }
        let clause = previousClause
        guard (1...4).contains(clause.count) else { return false }
        let first = words[clause.lowerBound]
        return first.before == .stop && Self.subjects.contains(first.text)
    }

    /// The first word of a sentence ("Sorry I'm late", "Actually, the second").
    var opensSentence: Bool { word.before == .stop }

    // The speech model often leaves out the commas around a correction
    // ("five seconds actually ten seconds"), so these don't rely on them.
    // They rule out the everyday uses instead, and send anything else.
    var isCorrection: Bool {
        if Self.takeBacks.contains(where: starts) || isRestart { return true }
        let before = word(-1) ?? ""
        let next = word(1) ?? ""
        switch word.text {
        case "no", "nope":
            // "at 3, no, at 4", "Tuesday. No, Wednesday"; never "there's no time" or a reply that opens with "No".
            // Without commas too ("tuesday no wednesday"): anything but the everyday "no" after these.
            let everyday: Set = [
                "is", "was", "are", "there's", "there", "have", "has", "had", "with", "of", "for", "at", "by", "in",
                "on", "and", "or", "but", "say", "said", "says", "yes", "oh", "to", "got", "get", "it's", "that's",
                "were", "need", "want", "so", "make", "made", "absolutely", "definitely", "just", "means",
            ]
            if word.before == .comma || (opensSentence && index > 0) || ["no", "wait", "sorry"].contains(next) {
                return true
            }
            return word.before == .none && index > 0 && !everyday.contains(before)
        case "wait":
            // "at six wait make it seven"; not "wait for the build" or "we should wait".
            let waiting: Set = [
                "to", "will", "i'll", "we'll", "you'll", "can't", "cannot", "please", "just", "can", "could", "should",
                "must", "and", "or", "not", "don't",
            ]
            return !waiting.contains(before)
                && !["for", "until", "till", "and", "a", "here", "there", "on"].contains(next)
                && !(opensSentence && index == 0 && word.after == .stop)
        case "sorry":
            // "the red folder sorry the blue folder"; not "Sorry I'm late" or "I'm sorry for".
            let apology: Set = [
                "i'm", "so", "very", "really", "am", "feel", "be", "was", "are", "say", "said", "not", "we're",
            ]
            return !opensSentence && !apology.contains(before)
                && !["for", "about", "to", "that", "but", "i'm", "i", "we"].contains(next)
        case "actually":
            // "five seconds actually ten"; not "Actually, the second" or "it is actually cheaper".
            let saying: Set = [
                "is", "was", "are", "were", "it's", "that's", "i", "we", "they", "you", "he", "she", "it", "i'm",
                "we're", "they're", "do", "did", "does", "can", "could", "would", "will", "should", "has", "have",
                "had", "be", "been", "really", "not", "don't",
            ]
            return !opensSentence && !saying.contains(before)
        case "i" where starts("i mean"):
            // "Sarah I mean Priya", "I mean, we could"; not "what I mean", "I mean it." or "I mean to".
            let meant = (word(2) == "it" && after(2) == .stop) || word(2) == "to"
            return before != "what" && !meant
        default:
            return false
        }
    }
}
