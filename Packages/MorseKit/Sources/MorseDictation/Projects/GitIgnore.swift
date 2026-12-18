import Foundation

/// One `.gitignore` file: which paths git leaves out. Covers what projects
/// actually use: `*`, `?`, `[abc]`, `**`, a leading `/` to anchor, a trailing
/// `/` for folders only, and `!` to bring something back.
public struct GitIgnore: Sendable {
    struct Rule: Sendable {
        let regex: NSRegularExpression
        let negated: Bool
        let directoryOnly: Bool
        /// Matched against the whole path below `base`, not just the last name.
        let anchored: Bool
    }

    let rules: [Rule]
    /// The folder the file is in, relative to the project ("" for the top).
    let base: String

    public init(parsing text: String, base: String = "") {
        self.base = base
        rules = text.split(whereSeparator: \.isNewline).compactMap(Self.rule)
    }

    /// Whether `path` (relative to the project, "/"-separated) is ignored:
    /// true or false if a rule says so (the last matching rule wins), nil if none does.
    public func ignores(_ path: String, isDirectory: Bool) -> Bool? {
        let relative: Substring
        if base.isEmpty {
            relative = path[...]
        } else {
            guard path.hasPrefix(base + "/") else { return nil }
            relative = path.dropFirst(base.count + 1)
        }
        let name = relative.split(separator: "/").last.map(String.init) ?? String(relative)
        for rule in rules.reversed() {
            if rule.directoryOnly && !isDirectory { continue }
            let subject = rule.anchored ? String(relative) : name
            let range = NSRange(subject.startIndex..., in: subject)
            if rule.regex.firstMatch(in: subject, range: range) != nil { return !rule.negated }
        }
        return nil
    }

    private static func rule(_ line: Substring) -> Rule? {
        var pattern = String(line)
        // Trailing spaces don't count unless escaped; leading ones do.
        while pattern.hasSuffix(" ") && !pattern.hasSuffix("\\ ") { pattern.removeLast() }
        guard !pattern.isEmpty, !pattern.hasPrefix("#") else { return nil }
        var negated = false
        if pattern.hasPrefix("!") {
            negated = true
            pattern.removeFirst()
        } else if pattern.hasPrefix("\\!") || pattern.hasPrefix("\\#") {
            pattern.removeFirst()
        }
        var directoryOnly = false
        if pattern.hasSuffix("/") {
            directoryOnly = true
            pattern.removeLast()
        }
        // A slash anywhere but the end ties the pattern to this folder.
        let anchored = pattern.contains("/")
        if pattern.hasPrefix("/") { pattern.removeFirst() }
        guard !pattern.isEmpty, let regex = try? NSRegularExpression(pattern: "^" + Self.regex(pattern) + "$")
        else { return nil }
        return Rule(regex: regex, negated: negated, directoryOnly: directoryOnly, anchored: anchored)
    }

    /// A glob as a regular expression. `**` crosses folders; `*` and `?` don't.
    static func regex(_ glob: String) -> String {
        var out = ""
        let characters = Array(glob)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            switch character {
            case "*":
                let double = index + 1 < characters.count && characters[index + 1] == "*"
                if double {
                    let atStart = index == 0 || characters[index - 1] == "/"
                    let slashAfter = index + 2 < characters.count && characters[index + 2] == "/"
                    if atStart && slashAfter {
                        out += "(?:.*/)?"  // "**/x" and "a/**/b": any folders, or none
                        index += 3
                        continue
                    }
                    out += ".*"
                    index += 2
                    continue
                }
                out += "[^/]*"
            case "?":
                out += "[^/]"
            case "[":
                if let close = characters[(index + 1)...].firstIndex(of: "]") {
                    var set = String(characters[(index + 1)..<close])
                    if set.hasPrefix("!") { set = "^" + set.dropFirst() }
                    out += "[" + set.replacingOccurrences(of: "\\", with: "\\\\") + "]"
                    index = close + 1
                    continue
                }
                out += "\\["
            case "\\":
                if index + 1 < characters.count {
                    out += NSRegularExpression.escapedPattern(for: String(characters[index + 1]))
                    index += 2
                    continue
                }
            default:
                out += NSRegularExpression.escapedPattern(for: String(character))
            }
            index += 1
        }
        return out
    }
}
