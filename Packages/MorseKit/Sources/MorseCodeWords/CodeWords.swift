import MorseCore

/// The code-words stage: writes code the way it's spelled when the speech
/// model heard every word but wrote it as English. "open app model dot swift"
/// → `AppModel.swift`, "the speech to text protocol" → `SpeechToText`,
/// "recorder dot stop" → `recorder.stop`, "dot slash dot dot dot" → `./...`.
///
/// Runs after the rules stage, in code places only, and never inside a span
/// the user's or the project's words wrote. Each rule needs a trigger ordinary
/// English doesn't produce: a file extension after "dot", a code noun
/// ("function", "protocol") after a run of words, a said "dot", "dash" or
/// "slash" between words. When unsure it leaves the words as said.
/// docs/adr/0017-code-words-get-written-the-way-they-re-spelled-b.md.
public enum CodeWords {
    /// The stage's rules, in the order they run. Ids start with `code-` so
    /// eval fire counts show them apart from the rules stage's.
    public static let standard = TextRules([
        // Files first: "app model dot swift" is a file, not a member.
        TextRule(id: "code-files", edits: Files.edits),
        TextRule(id: "code-initials", places: [.terminal, .codeEditor], edits: Initials.edits),
        // Not in chat apps, where "polka dot dress" and "at published rates" are English.
        TextRule(id: "code-members", places: [.terminal, .codeEditor], edits: Members.edits),
        TextRule(id: "code-paths", edits: Paths.edits),
        TextRule(id: "code-hyphens", edits: Hyphens.edits),
        TextRule(id: "code-camel-case", edits: Names.explicitCamel),
        TextRule(id: "code-names", places: [.terminal, .codeEditor], edits: Names.edits),
        TextRule(id: "code-names", places: [.aiChat], edits: Names.chatEdits),
        TextRule(id: "code-attributes", places: [.terminal, .codeEditor], edits: Attributes.edits),
        TextRule(id: "code-http-methods", edits: Attributes.httpMethods),
    ])
}
