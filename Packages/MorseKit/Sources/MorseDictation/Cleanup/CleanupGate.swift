import Foundation

/// Whether a dictation needs the cleanup model, decided on this Mac in
/// microseconds (step 2). Parakeet already
/// writes punctuation and capitals, so a dictation with no fillers, repeats or
/// self-corrections is pasted as it is: no round trip, nothing sent.
///
/// When unsure it says clean. A messy dictation pasted raw is worse than a
/// cleanup call that changes nothing.
public enum CleanupGate {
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
    package static func keepsLocalContent(from said: String, to reply: String, requireRetraction: Bool = false) -> Bool
    {
        let cue = retractionCue(in: said)
        if requireRetraction, cue == nil { return false }
        let words = Word.split(said)
        var stops = Set<Int>()
        let proposed = content(Word.split(reply)) { if cue != nil { stops.insert($0) } }
        guard !proposed.isEmpty else { return false }
        if !requireRetraction, content(words) == proposed { return true }
        // Only the exact unquoted cue can authorize a whole-clause edit.
        if let cue, let index = words.firstIndex(where: { $0.start == cue }),
            wholeClause.contains(where: At(words: words, index: index).starts),
            keeps(
                words, correctedAt: index, as: proposed, stops: stops,
                besideRequest: SpokenRepair.hasDirectRequest(in: said))
        {
            return true
        }
        guard !requireRetraction, let pivot = words.indices.last(where: { At(words: words, index: $0).isCorrection })
        else { return false }
        let marker = At(words: words, index: pivot)
        guard !wholeClause.contains(where: marker.starts) else { return false }
        // "No, I mean" is one correction, even though both parts signal a retry.
        let combined =
            marker.word(-1) == "no" && marker.word.before != .stop
            && (marker.starts("i mean") || marker.starts("i meant"))
        let start = combined ? pivot - 1 : pivot
        guard keeps(words, correctedAt: start, as: proposed) else { return false }
        guard words[start].text == "no" else { return true }
        let dropped = MeaningGuard.negations(in: said) - MeaningGuard.negations(in: reply)
        return MeaningGuard.verifiesSubstitution(from: said, reply: proposed, dropped: dropped)
    }

    static func content(in text: String) -> [String] {
        content(Word.split(text))
    }

    private static func keeps(
        _ words: [Word], correctedAt pivot: Int, as proposed: [String], stops: Set<Int> = [],
        besideRequest: Bool = false
    ) -> Bool {
        let marker = At(words: words, index: pivot)
        let phrase = (At.takeBacks + ["i mean"]).first(where: marker.starts)
        let wholeClause = phrase.map(CleanupGate.wholeClause.contains) == true
        // "Don't scratch that" and "I never mind waiting" are ordinary clauses.
        if wholeClause, marker.word.before == .none || marker.after(1) == .none { return false }
        let skip = marker.isRestart ? 0 : (phrase?.split(separator: " ").count ?? 1)
        // Even a full restart only replaces the immediately preceding clause.
        let fixed = content(Array(words.prefix(marker.previousClause.lowerBound)))
        // Negations count from the sentence's start: "Don't, uh, delete it" is one clause.
        let sentence = content(Array(words.prefix(marker.sentenceStart)))
        let before = content(Array(words.prefix(pivot)))
        let after = content(Array(words.dropFirst(pivot + skip)))
        // Words the correction says before its first pause, after the `skipped` it opens with.
        func head(skipping skipped: Int) -> Int {
            var seen = 0
            for index in words.indices.dropFirst(pivot + skip) {
                let at = At(words: words, index: index)
                if at.isFiller, !At.joining.contains(at.word.text) { continue }
                seen += 1
                if seen > skipped, at.word.after != .none { break }
            }
            return max(0, seen - skipped)
        }
        func keeps(_ replacement: ArraySlice<String>) -> Bool {
            guard !replacement.isEmpty, proposed.suffix(replacement.count).elementsEqual(replacement) else {
                return false
            }
            let retained = proposed.dropLast(replacement.count)
            guard retained.starts(with: fixed), retained.starts(with: sentence), before.starts(with: retained)
            else { return false }
            let dropped = before.dropFirst(retained.count)
            let kept = retained.dropFirst(sentence.count)
            // Dropping only what the correction says again changes nothing.
            guard !dropped.elementsEqual(replacement) else { return false }
            if marker.isRestart {
                // A second subject is enough to try cleanup, never proof that
                // a complete clause can go. Require a dangling “...ing to”.
                return retained.elementsEqual(fixed) && marker.word(-1) == "to"
                    && marker.word(-2)?.hasSuffix("ing") == true
                    && MeaningGuard.negations(in: dropped.joined(separator: " ")) == 0
            }
            // A "don't" kept from a clause taken back whole, said again ("send it, no, send it
            // later") or right before the replacement ("don't ever merge it, no, revert it") reverses it.
            // A previous sentence's "no" stays separate only if the reply keeps the stop.
            let scope = wholeClause && !stops.contains(sentence.count) ? retained : kept
            let last = scope.reversed().first { !At.adverbs.contains($0) }
            if let last, MeaningGuard.negations(in: last) > 0 { return false }
            if MeaningGuard.negations(in: kept.joined(separator: " ")) > 0 {
                // Speech can join "No calls, don't deploy, scratch that, deploy it, sorry, Jane..."
                // with commas. Only the repeated action can override the earlier refusal check.
                if wholeClause {
                    return besideRequest && retained.elementsEqual(fixed)
                        && repeatsAction(dropped, in: replacement)
                }
                if replacement.starts(with: dropped.prefix(2)) { return false }
            }
            if wholeClause, retained.elementsEqual(fixed) { return !dropped.isEmpty }
            // A short substitution may replace “at 3” with “at 4”: no more words than the correction
            // says before its first pause ("I mean Priya, she…" is one), and no negation.
            // A delimited "no" may replace a longer name ("New York, no, Paris").
            let explicit = marker.word.text == "no" && marker.word.before == .comma && marker.word.after == .comma
            let bound = explicit ? 4 : min(replacement.count, head(skipping: after.count - replacement.count))
            return (1...4).contains(dropped.count) && dropped.count <= bound
                && MeaningGuard.negations(in: dropped.joined(separator: " ")) == 0
        }
        if keeps(after[...]) { return true }
        if after.starts(with: ["make", "it"]) { return keeps(after.dropFirst(2)) }
        if after.first == "it's" { return keeps(after.dropFirst()) }
        return false
    }

    private static func content(_ words: [Word], onStop: ((Int) -> Void)? = nil) -> [String] {
        var result: [String] = []
        var index = 0
        while index < words.count {
            let at = At(words: words, index: index)
            if at.word.before == .stop { onStop?(result.count) }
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

    var start: String.Index
    var text: String
    var before: Pause
    var after: Pause
    /// Ends in a hyphen: a word cut off part-way ("wor- word").
    var cut: Bool

    /// Words and the pauses between them. The text's start and end count as stops.
    static func split(_ text: String) -> [Word] {
        var words: [Word] = []
        var start = text.startIndex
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
            words.append(Word(start: start, text: word.lowercased(), before: pause, after: .stop, cut: cut))
            pause = .none
        }
        for index in text.indices {
            let character = text[index]
            if character.isLetter || character.isNumber || character == "'" || character == "’" || character == "-" {
                if current.isEmpty { start = index }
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
    static let takeBacks =
        CleanupGate.wholeClause + [
            "strike that", "or rather", "i meant", "what i meant", "make that",
            "let me rephrase", "start over", "start again", "let me restart", "no wait", "oh wait", "or actually",
            "no sorry", "no i mean", "no i meant", "sorry i mean", "correction",
        ]

    static let adverbs: Set<String> = ["ever", "even", "really", "just", "still", "yet", "again", "please", "always"]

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
