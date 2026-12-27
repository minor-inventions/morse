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
    private static let day = #"(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today)"#
    private static let number =
        "(?:"
        + (Array(MeaningGuard.units.keys) + Array(MeaningGuard.tens.keys)
        + Array(MeaningGuard.scales.keys) + ["twelfth", "thirteenth", "fourteenth", "fifteenth", "thirtieth"]).sorted()
        .joined(separator: "|") + ")"
    private static let amount = #"(?:(?:\$|£|€)?\d[\d,.:]*\d|(?:\$|£|€)?\d|"# + number + ")(?: " + number + "){0,4}"
    private static let end =
        #"(?=[.!?]?$|, | (?:morning|evening|afternoon|at|on|by|for|before|after|and|to|in|please|boxes|people|seconds|minutes|dollars)\b)"#
    private enum Kind { case literal, name, calendar }

    private static let patterns: [(Kind, NSRegularExpression)] = {
        let name = #"(?-i:\p{Lu}\p{Ll}{1,30})"#
        let month = "(?:january|february|march|april|may|june|july|august|september|october|november|december)"
        let rules: [(Kind, String)] = [
            (.literal, #"\bto ([a-z]+)[, .]+(?:no|sorry|i mean)[, .]+to ([a-z]+)"# + end),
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
                .literal,
                #"\b(?:invite|ask|email) ("# + name + " and " + name + ")" + cue + "(" + name + " and " + name + ")"
                    + end
            ),
            (.calendar, #"\b("# + day + ")" + cue + #"(?:on |for )?("# + day + ")" + end),
            (.literal, #"(?<![\w$£€.,:])("# + amount + ")" + cue + #"(?:at |to |the )?("# + amount + ")" + end),
            (
                .literal,
                #"(?<![\w$£€.,:])("# + amount + #" (seconds|minutes|hours|dollars))"# + cue + "(" + amount + #" \2)"#
                    + end
            ),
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

    /// Counts and other literal matches never name a recipient. A calendar
    /// match can still be a name in "Text May" or "Send a message to May".
    private static func isRecipient(_ kind: Kind, prefix: String, hasNo: Bool) -> Bool {
        switch kind {
        case .literal:
            return false
        case .name:
            return hasNo || !prefix.contains(#/(?i)\b(?:to|with)\s+$/#)
        case .calendar:
            // "Move the call to Tuesday" uses call as a noun. Only look
            // for indirect recipients within the current action.
            guard let clause = prefix.split(whereSeparator: { ".,!?;".contains($0) }).last else { return false }
            let words = clause.lowercased().split(whereSeparator: { !$0.isLetter })
            guard let lead = words.last else { return false }
            if lead == "to" || lead == "with" {
                let action = words.dropLast().reversed().prefix { !["and", "but", "then"].contains($0) }
                return action.contains { ["send", "reply", "forward", "write", "share", "talk", "speak"].contains($0) }
            }
            return ["text", "message", "email", "call", "ask", "tell", "copy", "invite"].contains(lead)
        }
    }

    /// A single corrected recipient can end the sentence or have a short
    /// modifier. "Jane and I will call" starts a clause of its own.
    static func endsName(_ suffix: Substring) -> Bool {
        suffix.prefixMatch(
            of: #/(?i)(?:,?\s+please|\s+(?:at|on|by|before|after)\s+[\w:]+)?(?:[.!?](?=\s|$)|$)/#
        ) != nil
    }

    static func apply(_ input: String) -> Edit? {
        guard input.utf16.count <= 2000, !input.contains(where: \.isNewline),
            !input.contains("“"), !input.contains("\""), !input.contains("‘")
        else { return nil }
        if let edit = spelling(input) { return edit }
        guard
            input.range(
                of: #"\b(?:no|sorry|actually|mean(?:t)?|rather|make|scratch)\b"#,
                options: [.regularExpression, .caseInsensitive]) != nil
        else { return nil }
        let all = NSRange(input.startIndex..., in: input)
        for (kind, regex) in patterns {
            guard let match = regex.firstMatch(in: input, range: all),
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
            else { return nil }
            // Don't split a larger amount or discard its currency or magnitude.
            if !MeaningGuard.numbers(in: original).isEmpty {
                if let prior = prefix.split(separator: " ").last,
                    !MeaningGuard.numbers(in: String(prior)).isEmpty
                {
                    return nil
                }
                for unit in ["$", "€", "£", "thousand", "million", "billion"]
                where original.lowercased().contains(unit) && !replacement.lowercased().contains(unit) { return nil }
            }
            if isRecipient(kind, prefix: prefix, hasNo: no != nil), !endsName(input[new.upperBound...]) {
                return nil
            }
            let suffix = String(input[new.upperBound...])
            if suffix.range(of: #"^, (?:no|actually|sorry|i mean)\b"#, options: [.regularExpression, .caseInsensitive])
                != nil
            {
                return nil
            }
            return Edit(draft: prefix + original + suffix, text: prefix + replacement + suffix)
        }
        return nil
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
