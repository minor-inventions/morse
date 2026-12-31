import Foundation

/// Skip model cleanup when the recognizer already produced clean text.
/// When unsure, try cleanup and validate the proposed edit before paste.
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

    /// Whether asking for a cleanup could improve text with these signals. One that can't reword
    /// (`Cleanup.rewords`) has nothing to do for text that's only long or casual.
    static func isWorthAsking(for signals: Set<Signal>, rewords: Bool) -> Bool {
        rewords ? !signals.isEmpty : !signals.isDisjoint(with: [.filler, .repeated, .correction])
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
        guard !proposed.isEmpty, MeaningGuard.keepsQuotes(from: said, to: reply) else { return false }
        if !requireRetraction, content(words) == proposed { return true }
        // Only the exact unquoted cue can authorize a whole-clause edit.
        if let cue, let index = retraction(in: words, at: cue),
            keeps(
                words, correctedAt: index, as: proposed, stops: stops,
                besideRequest: SpokenRepair.hasDirectRequest(in: said))
        {
            return true
        }
        guard !requireRetraction, let start = substitution(in: words) else { return false }
        guard keeps(words, correctedAt: start, as: proposed) else { return false }
        guard words[start].text == "no" else { return true }
        let dropped = MeaningGuard.negations(in: said) - MeaningGuard.negations(in: reply)
        return MeaningGuard.verifiesSubstitution(from: said, reply: proposed, dropped: dropped)
    }

    /// The word an unquoted "scratch that" starts at.
    static func retraction(in words: [Word], at cue: String.Index) -> Int? {
        guard let index = words.firstIndex(where: { $0.start == cue }),
            wholeClause.contains(where: At(words: words, index: index).starts)
        else { return nil }
        return index
    }

    /// The word the last correction starts at, unless it takes back a whole clause.
    static func substitution(in words: [Word]) -> Int? {
        guard let pivot = words.indices.last(where: { At(words: words, index: $0).isCorrection }) else { return nil }
        let marker = At(words: words, index: pivot)
        guard !wholeClause.contains(where: marker.starts) else { return nil }
        // "No, I mean" is one correction, even though both parts signal a retry.
        let combined =
            marker.word(-1) == "no" && marker.word.before != .stop
            && (marker.starts("i mean") || marker.starts("i meant"))
        return combined ? pivot - 1 : pivot
    }

    /// What was said around a correction. An accepted reply is the start of `before`,
    /// however much of it, then the whole of one of the `replacements`.
    struct Correction {
        let phrase: String?
        /// How many words the correction itself takes.
        let skip: Int
        let before: [String]
        let after: [String]

        init(in words: [Word], at pivot: Int) {
            let marker = At(words: words, index: pivot)
            phrase = (At.takeBacks + ["i mean"]).first(where: marker.starts)
            skip = marker.isRestart ? 0 : (phrase?.split(separator: " ").count ?? 1)
            before = content(Array(words.prefix(pivot)))
            after = content(Array(words.dropFirst(pivot + skip)))
        }

        var replacements: [ArraySlice<String>] {
            if after.starts(with: ["make", "it"]) { return [after[...], after.dropFirst(2)] }
            if after.first == "it's" { return [after[...], after.dropFirst()] }
            return [after[...]]
        }
    }

    static func content(in text: String) -> [String] {
        content(Word.split(text))
    }

    private static func keeps(
        _ words: [Word], correctedAt pivot: Int, as proposed: [String], stops: Set<Int> = [],
        besideRequest: Bool = false
    ) -> Bool {
        let marker = At(words: words, index: pivot)
        let correction = Correction(in: words, at: pivot)
        let (skip, before, after) = (correction.skip, correction.before, correction.after)
        let wholeClause = correction.phrase.map(CleanupGate.wholeClause.contains) == true
        // Even a full restart only replaces the immediately preceding clause.
        let fixed = content(Array(words.prefix(marker.previousClause.lowerBound)))
        // Negations count from the sentence's start: "Don't, uh, delete it" is one clause.
        let sentence = content(Array(words.prefix(marker.sentenceStart)))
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
            if wholeClause {
                // Speech may lose every pause in "no. Don't deploy, scratch that, deploy it."
                // Require the reply to separate the answer and repeat the action.
                if retained.last == "no", stops.contains(retained.count), repeatsAction(dropped, in: replacement) {
                    return true
                }
                // "Don't scratch that" and "I never mind waiting" are ordinary clauses.
                if marker.word.before == .none || marker.after(1) == .none { return false }
            }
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
        return correction.replacements.contains(where: keeps)
    }

    static func content(_ words: [Word], onStop: ((Int) -> Void)? = nil) -> [String] {
        var result: [String] = []
        _ = read(words, into: &result, onStop: onStop)
        return result
    }

    /// Adds what `words` say to `result`, from `start` until a word that isn't `ready`. Returns that word's index.
    static func read(
        _ words: [Word], from start: Int = 0, into result: inout [String], while ready: (At) -> Bool = { _ in true },
        onStop: ((Int) -> Void)? = nil
    ) -> Int {
        var index = start
        while index < words.count {
            let at = At(words: words, index: index)
            guard ready(at) else { break }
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
        return index
    }
}
