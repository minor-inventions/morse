import Foundation

extension CleanupGate {
    /// These cues can retract the entire preceding clause. Finding a cue
    /// permits trying cleanup. Only the full content check can accept it.
    static let wholeClause = ["scratch that", "never mind"]

    static let retractionPattern = wholeClause.joined(separator: "|").replacingOccurrences(of: " ", with: #"\s+"#)
    private static let retraction = try! NSRegularExpression(
        pattern: #"\b(?:"# + retractionPattern + #")\b"#, options: .caseInsensitive)

    static func hasRetractionCue(in span: Substring) -> Bool {
        retraction.firstMatch(in: span.base, range: NSRange(span.startIndex..<span.endIndex, in: span.base)) != nil
    }

    static func removedRetraction(from said: String, to reply: String) -> Bool {
        func count(_ text: String) -> Int {
            retraction.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
        let before = count(said)
        return before > 0 && before > count(reply)
    }

    /// Walk the cues, quotations and requests in order so a long quotation
    /// with many mentions only needs one scan.
    static func retractionCue(in text: String) -> String.Index? {
        let matches = retraction.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }
        var requests = SpokenRepair.requests(in: text)[...]
        var quotes = MeaningGuard.quotations(in: text)[...]
        var last: String.Index?
        for match in matches {
            guard let cue = Range(match.range, in: text) else { continue }
            while let quote = quotes.first, quote.endIndex <= cue.lowerBound { quotes.removeFirst() }
            if let quote = quotes.first, quote.startIndex < cue.upperBound { continue }
            while let request = requests.first, NSMaxRange(request.range) <= match.range.location {
                requests.removeFirst()
            }
            if let request = requests.first, NSIntersectionRange(request.range, match.range).length > 0 { continue }
            last = cue.lowerBound
        }
        return last
    }

    static func repeatsAction(_ dropped: ArraySlice<String>, in replacement: ArraySlice<String>) -> Bool {
        let skip = dropped.starts(with: ["do", "not"]) ? 2 : 1
        guard dropped.first == "don't" || skip == 2, dropped.count > skip else { return false }
        return replacement.starts(with: dropped.dropFirst(skip))
    }

    static func verifiesRetraction(from said: String, to cleaned: String) -> Bool {
        keepsLocalContent(from: said, to: cleaned, requireRetraction: true)
    }
}

extension MeaningGuard {
    /// Only the "no" between the two alternatives is a cue. A new sentence needs
    /// an explicit pause ("Tuesday. No, Wednesday"), and "no to tea" is a refusal.
    static func correctionNo(in text: String, at range: Range<String.Index>) -> Bool {
        let before = text[..<range.lowerBound].reversed().drop(while: \.isWhitespace)
        let after = text[range.upperBound...].drop(while: \.isWhitespace)
        guard let prior = before.first, let next = after.first else { return false }
        if next != ",", ".!?".contains(prior) || after.prefix(while: \.isLetter).lowercased() == "to" { return false }
        // "No to working on Monday" governs more than the adjacent word.
        // An earlier "yes to coffee" can be followed by an independent action.
        let sentence = before.drop(while: { ",.!?".contains($0) }).prefix(while: { !".!?".contains($0) })
        let words = String(sentence.reversed()).lowercased().split { !$0.isLetter }
        var separateAction = false
        for (answer, following) in zip(words, words.dropFirst()).reversed() {
            if answer == "and" || answer == "but" { separateAction = true }
            if following == "to", answer == "no" || (answer == "yes" && !separateAction) { return false }
        }
        return true
    }

    /// Verify one replacement. Everything before the old words and from the new
    /// words onward must survive, including refusals in either direction.
    static func keptNegations(from said: String, to cleaned: String, dropped: Int) -> Bool {
        CleanupGate.verifiesRetraction(from: said, to: cleaned)
            || verifiesSubstitution(from: said, reply: CleanupGate.content(in: cleaned), dropped: dropped)
    }

    static func verifiesSubstitution(from said: String, reply: [String], dropped: Int) -> Bool {
        let cues = said.matches(
            of: #/(?i)\b(?:no(?:[,\s]+no)*(?:[,\s]+i mean(?:t)?)?|i mean(?:t)?|sorry|actually|or rather|make that)\b/#)
        // A refusal can follow the actual correction. Bound the number of
        // candidates so validation stays linear on a long dictation.
        let quotes = quotations(in: said)
        return cues.suffix(4).contains { cue in
            guard
                !quotes.contains(where: { $0.startIndex <= cue.range.lowerBound && cue.range.lowerBound < $0.endIndex })
            else { return false }
            return verifiesReplacement(in: said, at: cue.range, reply: reply, dropped: dropped)
        }
    }

    /// Capture the words between each pair of marks. A missing closing
    /// mark protects the rest of the transcript. Apostrophes in words
    /// and possessives like "the users' guide" do not open a quotation.
    static func quotations(in text: String) -> [Substring] {
        var quotes: [Substring] = []
        var open: (start: String.Index, end: Character)?
        for index in text.indices {
            let mark = text[index]
            if mark == "'" || mark == "’", index != text.startIndex,
                text[text.index(before: index)].isLetter,
                open == nil || text[text.index(after: index)...].first?.isLetter == true
            {
                continue
            }
            if let quote = open {
                if mark == quote.end {
                    quotes.append(text[quote.start..<index])
                    open = nil
                }
                continue
            }
            let end: Character
            switch mark {
            case "“": end = "”"
            case "‘": end = "’"
            case "«": end = "»"
            case "\"", "'": end = mark
            default: continue
            }
            open = (text.index(after: index), end)
        }
        if let open { quotes.append(text[open.start...]) }
        return quotes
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
            let new = after.prefix(length)
            guard !old.elementsEqual(new) else { return false }
            if old.first == "without", new.first == "with", old.dropFirst().elementsEqual(new.dropFirst()) {
                return dropped == (no ? 2 : 1)
            }
            guard no, dropped == 1, negations(in: old.joined(separator: " ")) == 0 else { return false }
            // Punctuation alone cannot prove that the removed words are one
            // alternative. For a literal repair, compare its entire result.
            let normalized = said.replacingCharacters(in: cue, with: "no")
            switch SpokenRepair.resolve(normalized) {
            case .repaired(let edit): return CleanupGate.content(in: edit.text) == reply
            case .unsafe, .separateClause: return false
            case .unmatched: break
            }
            // A combined cue can follow an answer ("a refund, no, I mean we ...").
            // Only the literal rules above can verify such a correction.
            if marker.contains("i mean") { return false }
            if namedAlternative(in: said, at: cue, old: old, new: after) { return true }
            guard length <= after.count else { return false }
            // Allow a changed value in the same frame ("at 3" / "at 4",
            // "the second paragraph" / "the third paragraph", "use --debug").
            if length > 1, zip(old, new).count(where: { $0 != $1 }) == 1 {
                // Repeating a unit ("five guests, no, six guests") doesn't
                // authorize appending a predicate ("six guests will join").
                // Only the remainder of this sentence can be a predicate.
                // Keep punctuation inside values like New.swift and items[1].
                let tail = SpokenRepair.firstSentence(in: said[cue.upperBound...])
                let sentence = CleanupGate.content(in: String(tail)).dropFirst(after.startIndex)
                guard sentence.starts(with: new) else { return false }
                let rest = sentence.dropFirst(length)
                return rest.isEmpty || SpokenRepair.endsPhrase(Substring(" " + rest.joined(separator: " ")))
            }
            guard length == 1, !numbers(in: old.joined()).isEmpty, !numbers(in: new.joined()).isEmpty else {
                return false
            }
            // The number alone cannot vouch for an arbitrary following clause.
            guard
                let value = said[cue.upperBound...].prefixMatch(
                    of: #/(?i)[,\s]*(?:(?:it['’]s|make it)\s+)?[^\s,]+/#)
            else { return false }
            return SpokenRepair.endsCount(said[value.range.upperBound...])
        }
        return false
    }

    /// A name can be shorter than the one it replaces. Keep the casing here:
    /// "New York" is one name, "text John" includes a separate instruction.
    private static func namedAlternative(
        in said: String, at cue: Range<String.Index>, old: ArraySlice<String>, new: ArraySlice<String>
    ) -> Bool {
        guard let prior = said[..<cue.lowerBound].firstMatch(of: #/\b(\p{Lu}\p{Ll}+(?:\s+\p{Lu}\p{Ll}+){0,3}),\s*$/#),
            let next = said[cue.upperBound...].prefixMatch(of: #/,?\s*(\p{Lu}\p{Ll}+)\b/#),
            next.1.lowercased() == new.first, SpokenRepair.endsPhrase(said[next.range.upperBound...])
        else { return false }
        let name = prior.1.split(whereSeparator: \.isWhitespace).suffix(old.count)
        return name.map { $0.lowercased() }.elementsEqual(old)
    }
}
