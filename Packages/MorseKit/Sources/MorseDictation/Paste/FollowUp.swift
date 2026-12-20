import Foundation
import MorseSpeech

/// Local, literal edits. Only interpret correction cues in a fresh, verified field.
public struct FollowUp: Equatable, Sendable {
    public struct Spelling: Equatable, Sendable {
        public let heard: String
        public let written: String
    }
    public let text: String
    public let spelling: Spelling?

    /// A proposed edit never authorizes itself. A changed destination can only
    /// receive a clipboard preview, even if the parser found an exact match.
    public enum Action: Equatable, Sendable {
        case insert(prefix: String, body: String)
        case replace(FollowUp)
        case copy(String)
    }

    public static func plan(previous: String, spoken: String, intent: Intent?, verified: Bool) -> Action {
        if let intent, let edit = correction(previous: previous, intent: intent) {
            return verified ? .replace(edit) : .copy(edit.text)
        }
        guard verified else { return .insert(prefix: "", body: spoken) }
        if case .paragraph(let body) = intent { return .insert(prefix: "\n\n", body: body) }
        return .insert(prefix: separator(after: previous, before: spoken), body: spoken)
    }

    public static func separator(after previous: String, before next: String) -> String {
        guard let last = previous.last, let first = next.first,
            !last.isWhitespace, !first.isWhitespace, !"([{“‘/".contains(last),
            !".,;:!?)]}’”".contains(first),
            !unspaced(last), !unspaced(first)
        else { return "" }
        return " "
    }

    /// Only the short current utterance reaches the parser. It cannot read or modify a field.
    public enum Intent: Equatable, Sendable {
        case replace(String, with: String)
        case reschedule(String)
        case invalidReplacement
        case rememberSpelling
        case undo
        case paragraph(String)
        case request(String)
        case revision(String)

        package var editsPrevious: Bool {
            switch self {
            case .invalidReplacement, .replace, .reschedule, .revision: true
            default: false
            }
        }

        /// A second take in an agent composer is usually another prompt.
        package static func route(_ spoken: String, in place: Place) -> Self? {
            let phrase = spoken.trimmingCharacters(in: .whitespaces)
            let addressed = phrase.range(of: #"^morse[,.:]?\s+"#, options: [.caseInsensitive, .regularExpression])
            if place == .terminal || ((place == .codeEditor || place == .aiChat) && addressed == nil) { return nil }
            if let addressed,
                phrase[addressed.upperBound...].range(
                    of: #"^remember (?:that|this) spelling[.!?]?$"#, options: [.regularExpression, .caseInsensitive])
                    != nil
            {
                return .rememberSpelling
            }
            let literal = parse(phrase)
            // "Make that shorter" and "make that Friday" share a prefix.
            if case .reschedule = literal, let addressed,
                let request = LocalRevision.request(String(phrase[addressed.upperBound...]))
            {
                return .request(request)
            }
            if let literal { return literal }
            if let addressed {
                let body = String(phrase[addressed.upperBound...])
                if body.lowercased().hasPrefix("replace ") { return .invalidReplacement }
                if let request = LocalRevision.request(body) { return .request(request) }
            }
            return LocalRevision.request(phrase).map(Self.request)
        }

        public static func parse(_ spoken: String) -> Self? {
            guard spoken.utf16.count <= 180, !spoken.contains(where: \.isNewline) else { return nil }
            let phrase = spoken.trimmingCharacters(in: .whitespaces)
            if phrase.range(
                of:
                    #"^(?:morse[,.:]?\s+)?(?:undo (?:that|(?:that|the last|my last) edit)|restore the original)[.!?]?$"#,
                options: [.caseInsensitive, .regularExpression]) != nil
            {
                return .undo
            }
            guard
                let prefix = phrase.range(
                    of: #"^(?:actually|morse)[,.:]?\s+"#,
                    options: [.regularExpression, .caseInsensitive])
            else { return nil }
            let rest = phrase[prefix.upperBound...]
            if let split = rest.range(of: #"^new paragraph[,.:]?\s+"#, options: [.regularExpression, .caseInsensitive])
            {
                return .paragraph(String(rest[split.upperBound...]))
            }
            let cue = rest.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if cue.lowercased().hasPrefix("make that ") {
                return .reschedule(String(cue.dropFirst(10)))
            }
            guard cue.lowercased().hasPrefix("replace ") else { return nil }
            let pair = String(cue.dropFirst(8))
            guard let split = pair.range(of: " with ", options: .caseInsensitive) else { return nil }
            let old = pair[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
            let new = pair[split.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !old.isEmpty, !new.isEmpty, !new.localizedCaseInsensitiveContains(" with ") else { return nil }
            return .replace(old, with: new)
        }
    }

    /// Split only a final literal correction. A spoken instruction by itself
    /// belongs to the previous-take path. Never search model-generated text.
    static func trailingCorrection(_ heard: String) -> (draft: String, intent: Intent)? {
        guard heard.utf16.count <= 4096,
            heard.localizedCaseInsensitiveContains("replace") || heard.localizedCaseInsensitiveContains("make that")
        else { return nil }
        let text = heard.trimmingCharacters(in: .whitespaces)
        // Speech recognition sometimes drops "actually" or hears "More".
        // Accept those variants only after a sentence break, with a matching draft.
        let cue =
            #"(?:\s+(?:(?:morse[,.:]?\s+)?replace|(?:actually|morse)[,.:]?\s+make that)|(?<=\.)\s+(?:more replace|make that))\s+[^.!?;\n]+[.!?]?$"#
        guard let range = text.range(of: cue, options: [.regularExpression, .caseInsensitive]) else { return nil }
        var command = String(text[range]).trimmingCharacters(in: .whitespaces)
        let bare = command.lowercased().hasPrefix("replace ")
        if bare {
            command = "Morse " + command
        } else if command.lowercased().hasPrefix("more replace ") {
            command = "Morse " + command.dropFirst(5)
        } else if command.lowercased().hasPrefix("make that ") {
            command = "Actually " + command
        }
        guard let intent = Intent.parse(command) else { return nil }
        var draft = String(text[..<range.lowerBound])
        guard draft.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        // Without punctuation, only accept an immediate repetition of the
        // target. Keep instructions like “Can you replace Friday with Monday?”
        // intact even when Friday appeared earlier in the prompt.
        if bare, case .replace(let old, _) = intent, let last = draft.last, !".!,;:—–".contains(last) {
            guard let target = draft.range(of: old, options: [.caseInsensitive, .anchored, .backwards]),
                boundary(draft[..<target.lowerBound].last)
            else { return nil }
        }
        if let last = draft.last, ",;:—–".contains(last) {
            draft.removeLast()
            draft = draft.trimmingCharacters(in: .whitespaces)
        }
        if let end = text.last, ".!?".contains(end), let last = draft.last, !".!?".contains(last) {
            draft.append(end)
        }
        // Without a unique match, leave the utterance intact. It may be a
        // question about Morse or a request meant for another application.
        guard correction(previous: draft, intent: intent) != nil else { return nil }
        return (draft, intent)
    }

    public static func correction(previous: String, spoken: String) -> Self? {
        guard let intent = Intent.parse(spoken) else { return nil }
        return correction(previous: previous, intent: intent)
    }

    public static func correction(previous: String, intent: Intent) -> Self? {
        if case .revision(let text) = intent { return Self(text: text, spelling: nil) }
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?"))
        let prefix = previous.prefix(while: { $0.isWhitespace })
        let base = previous.trimmingCharacters(in: trim)
        guard !base.isEmpty, previous.dropFirst(prefix.count).hasPrefix(base) else { return nil }
        let end = String(previous.dropFirst(prefix.count + base.count))
        switch intent {
        case .rememberSpelling, .invalidReplacement, .undo, .paragraph, .revision, .request: return nil
        case .replace(let old, let new):
            guard !old.isEmpty, !new.isEmpty, old != new else { return nil }
            // Count whole matches only, including across a multi-line draft.
            var match: Range<String.Index>?
            var start = base.startIndex
            while let candidate = base.range(of: old, options: .caseInsensitive, range: start..<base.endIndex) {
                if boundary(base[..<candidate.lowerBound].last), boundary(base[candidate.upperBound...].first) {
                    guard match == nil else { return nil }
                    match = candidate
                }
                start = base.index(after: candidate.lowerBound)
            }
            guard let range = match else { return nil }
            let original = String(base[range])
            guard original != new else { return nil }
            let short = [original, new].allSatisfy { $0.count <= 40 && $0.split(separator: " ").count <= 3 }
            return Self(
                text: String(prefix) + base.replacingCharacters(in: range, with: new) + end,
                spelling: short ? Spelling(heard: original, written: new) : nil)
        case .reschedule(let replacement):
            guard !base.contains(where: \.isNewline) else { return nil }
            return reschedule(base, replacement: replacement, prefix: String(prefix), end: end)
        }
    }

    private static func reschedule(_ base: String, replacement: String, prefix: String, end: String) -> Self? {
        // A weekday and optional time must end both phrases. Never guess the
        // referent of a general request such as "make that more concise".
        let day = #"(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today)"#
        let time =
            #"(?:[0-9]{1,2}(?::[0-9]{2})?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|noon|midnight)(?:\s?[ap]\.?m\.?)?"#
        for pattern in [day + " at " + time, day, time] {
            let options: String.CompareOptions = [.caseInsensitive, .regularExpression]
            guard replacement.range(of: "^" + pattern + "$", options: options) != nil,
                let range = base.range(of: #"\b"# + pattern + "$", options: options)
            else { continue }
            if pattern == time && !base[..<range.lowerBound].lowercased().hasSuffix("at ") { continue }
            return Self(text: String(prefix) + String(base[..<range.lowerBound]) + replacement + end, spelling: nil)
        }
        return nil
    }

    private static func unspaced(_ c: Character) -> Bool {
        guard let value = c.unicodeScalars.first?.value else { return false }
        return (0x3040...0x30FF).contains(value) || (0x3400...0x9FFF).contains(value)
            || (0x0E00...0x0E7F).contains(value)
    }

    private static func boundary(_ c: Character?) -> Bool {
        guard let c else { return true }
        return !c.isLetter && !c.isNumber && c != "_"
    }
}
