import Foundation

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
        case paragraph(String)
        case request(String)
        case revision(String)

        public static func parse(_ spoken: String) -> Self? {
            guard spoken.utf16.count <= 180, !spoken.contains(where: \.isNewline) else { return nil }
            let phrase = spoken.trimmingCharacters(in: .whitespaces)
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

    public static func correction(previous: String, spoken: String) -> Self? {
        guard let intent = Intent.parse(spoken) else { return nil }
        return correction(previous: previous, intent: intent)
    }

    public static func correction(previous: String, intent: Intent) -> Self? {
        if case .revision(let text) = intent { return Self(text: text, spelling: nil) }
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?"))
        let prefix = previous.prefix(while: { $0.isWhitespace })
        let base = previous.trimmingCharacters(in: trim)
        guard !base.isEmpty, !base.contains(where: \.isNewline)
        else { return nil }
        guard previous.dropFirst(prefix.count).hasPrefix(base) else { return nil }
        let end = String(previous.dropFirst(prefix.count + base.count))
        switch intent {
        case .paragraph, .revision, .request: return nil
        case .replace(let old, let new):
            guard !old.isEmpty, !new.isEmpty,
                let range = base.range(of: old, options: .caseInsensitive),
                range == base.range(of: old, options: [.caseInsensitive, .backwards]),
                boundary(base[..<range.lowerBound].last), boundary(base[range.upperBound...].first)
            else { return nil }
            let original = String(base[range])
            guard original != new else { return nil }
            let short = [original, new].allSatisfy { $0.count <= 40 && $0.split(separator: " ").count <= 3 }
            return Self(
                text: String(prefix) + base.replacingCharacters(in: range, with: new) + end,
                spelling: short ? Spelling(heard: original, written: new) : nil)
        case .reschedule(let replacement):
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
