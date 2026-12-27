import Foundation

/// Bounded literal repairs. Only the matched span can change. Ambiguous
/// alternatives and unfamiliar instructions stay on the usual cleanup path.
enum SpokenRepair {
    struct Edit {
        let draft: String
        let text: String
        var spelling: FollowUp.Spelling?
    }

    private static let cue =
        #"[, .]+(?:no|sorry|actually|i mean(?:t)?|or rather|scratch that|(?:wait[, ]+)?make (?:that|it))[, .]+"#
    // Speech can split "Sorry, Jane, can you help?" after Jane. A stop
    // after an explicit correction ("no, Tuesday. Can you come?") is fine.
    private static let directRequest: NSRegularExpression = {
        let name = #"(?:to )?[\p{L}’'-]+(?: and [\p{L}’'-]+)?"#
        let address = cue + name + ",?"
        let apology = #"[, .]+sorry[, .]+"# + name + #"\."#
        let question = #" (?:can|could|would|will|do|did|are|have) you\b"#
        return try! NSRegularExpression(
            pattern: #"(?<![, .])(?:"# + address + "|" + apology + ")" + question, options: .caseInsensitive)
    }()

    static func hasDirectRequest(in text: String) -> Bool {
        text.localizedCaseInsensitiveContains("you")
            && directRequest.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func inRequest(_ cue: NSRange, in text: String) -> Bool {
        directRequest.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains {
            NSIntersectionRange($0.range, cue).length > 0
        }
    }

    /// Cleanup can remove fillers and change punctuation. Any further edit
    /// beside a request must match a repair outside the protected words.
    static func keepsDirectRequest(from said: String, to cleaned: String) -> Bool {
        guard hasDirectRequest(in: said) else { return true }
        let proposed = CleanupGate.content(in: cleaned)
        if CleanupGate.content(in: said) == proposed { return true }
        if CleanupGate.verifiesRetraction(from: said, to: cleaned) { return true }
        guard let repair = apply(said) else { return false }
        return CleanupGate.content(in: repair.text) == proposed
    }

    private static let day = #"(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today)"#
    private static let number =
        "(?:"
        + (Array(MeaningGuard.units.keys) + Array(MeaningGuard.tens.keys)
        + Array(MeaningGuard.scales.keys) + ["twelfth", "thirteenth", "fourteenth", "fifteenth", "thirtieth"]).sorted()
        .joined(separator: "|") + ")"
    private static let amount = #"(?:(?:\$|£|€)?\d[\d,.:]*\d|(?:\$|£|€)?\d|"# + number + ")(?: " + number + "){0,4}"
    private static let end =
        #"(?=[.!?](?=\s|$)|$|, | (?:morning|evening|afternoon|at|on|by|for|before|after|and|to|in|please|boxes|people|seconds|minutes|dollars)\b)"#
    private enum Kind { case literal, name, calendar, count }

    private static let patterns: [(Kind, NSRegularExpression)] = {
        let name = #"(?-i:\p{Lu}\p{Ll}{1,30})"#
        let month = "(?:january|february|march|april|may|june|july|august|september|october|november|december)"
        let rules: [(Kind, String)] = [
            (.calendar, #"\bto ("# + day + "|" + month + ")" + cue + "to (" + day + "|" + month + ")" + end),
            (
                .literal,
                #"\b(in (?:the|my) [a-z]+ (?:drive|folder))"# + cue + #"(in (?:the|my) [a-z]+ (?:drive|folder))"# + end
            ),
            (
                .literal,
                #"\bbook (?:the )?(?:flight|room) for ("# + day + #")[.,] scratch that[, .]+book it for ("# + day + ")"
                    + end
            ),
            (.calendar, #"\b("# + month + ")" + cue + "((?:early |late )?" + month + ")" + end),
            (
                .name,
                #"\b(?:invite|ask|email) ("# + name + " and " + name + ")" + cue + "(" + name + " and " + name + ")"
                    + end
            ),
            (.calendar, #"\b("# + day + ")" + cue + #"(?:on |for )?("# + day + ")" + end),
            (.count, #"(?<![\w$£€.,:])("# + amount + ")" + cue + #"(?:at |to |the )?("# + amount + ")" + end),
            (
                .count,
                #"(?<![\w$£€.,:])("# + amount + #" (seconds|minutes|hours|dollars))"# + cue + "(" + amount + #" \2)"#
                    + end
            ),
            (.name, #"\bto ([a-z]+)[, .]+(?:no|sorry|i mean)[, .]+to ([a-z]+)"# + end),
            (
                .name,
                #"\b(?:to|invite|ask|call|email|text|message|with|copy|tell) ("# + name + ")" + cue + "(?:to )?(" + name
                    + ")" + end
            ),
            (
                .literal,
                #"\b((the |a |an )?[a-z]+ (folder|file|button|page))"# + cue + #"((?:the |a |an )?[a-z]+ \3)"# + end
            ),
            (
                .literal,
                #"\b((book (?:the )?(?:flight|room) for |meet on )"# + day + #")[.,] scratch that[, .]+(\2"# + day + ")"
                    + end
            ),
        ]
        return rules.map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }
    }()

    /// Check the rest of the phrase, not just the next word. In particular,
    /// "June and I" is a subject even when May and June matched as months.
    private static func endsAlternative(_ kind: Kind, _ suffix: Substring) -> Bool {
        switch kind {
        case .literal:
            return true
        case .name:
            return endsPhrase(suffix)
        case .calendar:
            if endsPhrase(suffix) { return true }
            if suffix.prefixMatch(of: #/(?i) (?:morning|afternoon|evening)(?:[.!?](?=\s|$)|$)/#) != nil {
                return true
            }
            // A longer time must start with a clock value, not "at work ...".
            guard
                let time = suffix.prefixMatch(
                    of:
                        #/(?i) at ([\w:]+)(?: (?:thirty|fifteen|forty five|am|pm))?(?: tomorrow| today)?(?:[.!?](?=\s|$)|$)/#
                )
            else { return false }
            return !MeaningGuard.numbers(in: String(time.1)).isEmpty
        case .count:
            return endsCount(suffix)
        }
    }

    /// Consume the unit, then check the remaining words. "Six people" and
    /// "six people after lunch" are complete, "six people are coming" isn't.
    static func endsCount(_ suffix: Substring) -> Bool {
        let unit = suffix.prefixMatch(of: #/(?i) (?:people|boxes(?: of [\w-]+)?|seconds|minutes|hours|dollars)\b/#)
        let remainder = unit.map { suffix[$0.range.upperBound...] } ?? suffix
        return endsPhrase(remainder) || remainder.wholeMatch(of: #/(?: --?[\w-]+)+[.!?]?/#) != nil
    }

    /// A replacement can end the sentence or have a short
    /// modifier. "Jane and I will call" starts a clause of its own.
    static func endsPhrase(_ suffix: Substring) -> Bool {
        firstSentence(in: suffix).wholeMatch(
            of: #/(?i)(?:,?\s+please|\s+(?:at|on|by|before|after|in|for|to)\s+(?:the )?[\w:]+)?/#
        ) != nil
    }

    /// A title, initial or abbreviation can introduce a longer subject
    /// ("at St. Mary’s are coming"). Its period doesn't end the correction.
    static func firstSentence(in tail: Substring) -> Substring {
        for stop in tail.ranges(of: #/[.!?](?=\s|$)/#) {
            let head = tail[..<stop.lowerBound]
            if stop.upperBound != tail.endIndex, tail[stop] == ".",
                head.suffix(10).contains(
                    #/(?i)\b(?:[a-z]|mr|mrs|ms|dr|prof|rev|sr|jr|st|mt|ft|ave|rd|dept|gen|lt|col|sgt|capt)$/#)
            {
                continue
            }
            return head
        }
        return tail
    }

    /// Cleanup may verify an unfamiliar edit independently, but must never
    /// override a recognized correction whose continuation is unsafe.
    enum Resolution {
        case unmatched
        case unsafe
        case separateClause
        case repaired(Edit)
    }

    static func apply(_ input: String) -> Edit? {
        guard case .repaired(let edit) = resolve(input) else { return nil }
        return edit
    }

    static func resolve(_ input: String) -> Resolution {
        guard input.utf16.count <= 2000, !input.contains(where: \.isNewline),
            !input.contains("“"), !input.contains("\""), !input.contains("‘"), !input.contains(#/(?:^|\s)'\p{L}/#)
        else { return .unmatched }
        if let edit = spelling(input) { return .repaired(edit) }
        guard
            input.range(
                of: #"\b(?:no|sorry|actually|mean(?:t)?|rather|make|scratch)\b"#,
                options: [.regularExpression, .caseInsensitive]) != nil
        else { return .unmatched }
        let all = NSRange(input.startIndex..., in: input)
        // A direct request is a boundary even if speech dropped the stop.
        // Match and check the continuation in the same unprotected span.
        var spans: [Range<String.Index>] = []
        var start = input.startIndex
        for request in directRequest.matches(in: input, range: all) {
            guard let range = Range(request.range, in: input) else { continue }
            spans.append(start..<range.lowerBound)
            start = range.upperBound
        }
        spans.append(start..<input.endIndex)
        func candidate(_ regex: NSRegularExpression) -> (NSTextCheckingResult, String.Index)? {
            for span in spans {
                if let match = regex.firstMatch(in: input, range: NSRange(span, in: input)) {
                    return (match, span.upperBound)
                }
            }
            return nil
        }
        for (kind, regex) in patterns {
            guard let (match, end) = candidate(regex),
                let old = Range(match.range(at: 1), in: input),
                let new = Range(match.range(at: match.numberOfRanges - 1), in: input)
            else { continue }
            let gap = input[old.upperBound..<new.lowerBound]
            let original = String(input[old])
            let prefix = String(input[..<old.lowerBound])
            let no = gap.firstMatch(of: #/(?i)\bno\b/#)
            if let no, !MeaningGuard.correctionNo(in: input, at: no.range) { continue }
            var replacement = String(input[new])
            if old.lowerBound == input.startIndex, original.first?.isUppercase == true {
                replacement = replacement.prefix(1).uppercased() + replacement.dropFirst()
            }
            guard MeaningGuard.negations(in: original) == 0, MeaningGuard.negations(in: replacement) == 0,
                original.caseInsensitiveCompare(replacement) != .orderedSame
            else { return .unsafe }
            // Don't split a larger amount or discard its currency or magnitude.
            if !MeaningGuard.numbers(in: original).isEmpty {
                if let prior = prefix.split(separator: " ").last,
                    !MeaningGuard.numbers(in: String(prior)).isEmpty
                {
                    return .unsafe
                }
                for unit in ["$", "€", "£", "thousand", "million", "billion"]
                where original.lowercased().contains(unit) && !replacement.lowercased().contains(unit) {
                    return .unsafe
                }
            }
            // A new sentence can also follow "sorry" or "actually". Keep
            // the existing comma aside in "I mean Priya, she owns that page".
            let continuation = input[new.upperBound..<end]
            let inlineAside = no == nil && !gap.contains(".") && continuation.hasPrefix(",")
            if !inlineAside, !endsAlternative(kind, continuation) {
                return gap.contains(".") ? .separateClause : .unsafe
            }
            let suffix = String(input[new.upperBound...])
            if continuation.range(
                of: #"^, (?:no|actually|sorry|i mean)\b"#, options: [.regularExpression, .caseInsensitive])
                != nil
            {
                return .unsafe
            }
            return .repaired(Edit(draft: prefix + original + suffix, text: prefix + replacement + suffix))
        }
        // A request can sit beside an independent substitution or retraction.
        // A leading "No calls" alone has nothing to take back.
        if spans.count > 1 {
            let possibleCorrection = spans.contains { span in
                CleanupGate.hasRetractionCue(in: input[span])
                    || input[span].ranges(of: #/(?i)\bno\b/#).contains { MeaningGuard.correctionNo(in: input, at: $0) }
            }
            if !possibleCorrection { return .separateClause }
        }
        return .unmatched
    }

    private static let letters = try! NSRegularExpression(
        pattern: #"(?i)\b([a-z]{2,24})[, .]+(?:spelled |that’s |that's )?([a-z](?:[-. ]+[a-z]){1,23})[.!?]?$"#)
    private static let capital = try! NSRegularExpression(
        pattern:
            #"(?i)\b([a-z]+) ([a-z]+)[, .]+one word[, .]+capital ([a-z])(?: and |[, ]+capital |[, ]+and capital )([a-z])[.!?]?$"#
    )
    private static let compound = try! NSRegularExpression(
        pattern: #"(?i)\b([a-z]{4,32})[, .]+one word[, .]+capital ([a-z]) and ([a-z])[.!?]?$"#)
    private static let finalLetter = try! NSRegularExpression(
        pattern: #"(?i)\b([a-z]{2,24})(?:[, .]+\1)? (?:ending in|with) an? ([a-z])(?: at the end)?[.!?]?$"#)

    // "An H" can be transcribed as "an age". Only remove that aside
    // when the repeated name already ends in H. Never guess a new spelling.
    private static let repeatedH = try! NSRegularExpression(
        pattern: #"\b([A-Z][a-z]+h)[, .]+\1 with an age[.!?]?$"#)

    private static func spelling(_ input: String) -> Edit? {
        let all = NSRange(input.startIndex..., in: input)
        for regex in [letters, capital, compound, finalLetter, repeatedH] {
            guard let match = regex.firstMatch(in: input, range: all), let span = Range(match.range, in: input) else {
                continue
            }
            func part(_ index: Int) -> String {
                Range(match.range(at: index), in: input).map { String(input[$0]) } ?? ""
            }
            var heard = part(1)
            let written: String
            if regex === repeatedH {
                written = heard
            } else if regex === letters {
                let spelled = part(2).filter(\.isLetter)
                guard spelled.count >= 3, spelled.first?.lowercased() == heard.first?.lowercased(),
                    abs(spelled.count - heard.count) <= 2
                else { continue }
                written = spelled.capitalized
            } else if regex === compound {
                let lower = heard.lowercased()
                guard lower.hasPrefix(part(2).lowercased()),
                    let index = lower.dropFirst().firstIndex(of: Character(part(3).lowercased())),
                    lower[lower.index(after: index)...].firstIndex(of: lower[index]) == nil
                else { continue }
                written = String(lower[..<index]).capitalized + String(lower[index...]).capitalized
            } else if regex === capital {
                guard heard.first?.lowercased() == part(3).lowercased(),
                    part(2).first?.lowercased() == part(4).lowercased()
                else { continue }
                written = heard.capitalized + part(2).capitalized
                heard += " " + part(2)
            } else {
                let letter = part(2).lowercased()
                guard heard.first?.isUppercase == true, heard.count > 2,
                    !heard.lowercased().dropLast().contains(letter) || heard.lowercased().hasSuffix(letter)
                else { continue }
                written = heard.lowercased().hasSuffix(letter) ? heard : heard + letter
            }
            let prefix = String(input[..<span.lowerBound])
            let end = input.last.map { ".!?".contains($0) ? String($0) : "" } ?? ""
            return Edit(
                draft: heard == written ? input : prefix + heard + end, text: prefix + written + end,
                spelling: heard == written ? nil : .init(heard: heard, written: written))
        }
        return nil
    }
}
