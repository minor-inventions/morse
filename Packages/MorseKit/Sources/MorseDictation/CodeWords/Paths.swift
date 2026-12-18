import Foundation
import MorseSpeech

/// Paths said out loud: "dot slash scripts slash build dot sh" →
/// `./scripts/build.sh`, "go test dot slash dot dot dot" → `go test ./...`,
/// "src slash app" → `src/app`, "run slash review" → `run /review`. Needs a
/// said "slash": "dot dot dot" alone could be an ellipsis.
enum Paths {
    static func edits(_ text: String) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, _ in path(match[0]) }
    }

    /// Words, dots and slashes with at least one slash. A path part is a name,
    /// maybe with dots inside (`build.sh` from the files rule), never ending in
    /// one (that's a full stop).
    private static let pattern: NSRegularExpression = {
        let part = #"[A-Za-z0-9_](?:[A-Za-z0-9_.-]*[A-Za-z0-9_])?"#
        let piece = "(?:[Dd]ot|[Ss]lash|\(part))"
        let pattern = "(?<![A-Za-z0-9_./-])\(piece)(?: \(piece))*?(?: [Ss]lash)(?: \(piece))*(?![A-Za-z0-9_])"
        return try! NSRegularExpression(pattern: pattern)  // A fixed pattern; CodeWordsTests run it.
    }()

    /// Words before a slash command: "run slash review", "type slash help".
    static let commandWords: Set<String> = ["run", "type", "use", "try", "call", "the", "a", "then", "invoke", "with"]

    /// The written path for the matched words, or nil to leave them.
    private static func path(_ said: String) -> String? {
        var words = said.split(separator: " ").map(String.init)
        func isSymbol(_ index: Int) -> Bool { ["dot", "slash"].contains(words[index].lowercased()) }
        func isSlash(_ index: Int) -> Bool { index >= 0 && index < words.count && words[index].lowercased() == "slash" }
        // A word belongs to the path when it's a name right next to a slash, or
        // right after a dot that follows another symbol ("dot slash dot dot").
        func belongs(_ index: Int) -> Bool {
            if isSymbol(index) { return true }
            let word = words[index]
            if word.contains(".") || word.contains("_") || word.contains("-") {
                return isSlash(index - 1) || isSlash(index + 1)
            }
            // After a slash any word but a small one ("slash review"); before one, only
            // a name, so "run slash review" is a command, not a path.
            if isSlash(index - 1), !Vocabulary.function.contains(word.lowercased()) { return true }
            return isSlash(index + 1) && Vocabulary.isName(word)
        }
        var lead = 0
        while lead < words.count, !belongs(lead) { lead += 1 }
        var tail = words.count
        while tail > lead, !belongs(tail - 1) { tail -= 1 }
        // Stop at the first word inside that doesn't belong: "src slash app and then".
        if let gap = (lead..<tail).first(where: { !belongs($0) }) { tail = gap }
        let kept = words[lead..<tail]
        // The path needs a slash and something next to it.
        guard kept.count > 1, let slash = kept.firstIndex(where: { $0.lowercased() == "slash" }) else { return nil }
        // Describing the symbol ("the slash key", "forward slash key"), not a path.
        if slash + 1 < tail,
            ["key", "command", "icon", "symbol"].contains(words[slash + 1].lowercased()),
            slash == lead || ["forward", "back"].contains(words[slash - 1].lowercased())
        {
            return nil
        }
        // A slash with nothing before it is a command ("run slash review"), but only
        // after a word that runs one: "we need to slash costs" is the verb.
        if kept.first?.lowercased() == "slash", lead > 0, !commandWords.contains(words[lead - 1].lowercased()) {
            return nil
        }
        let written = kept.map { word in
            switch word.lowercased() {
            case "dot": "."
            case "slash": "/"
            default: word
            }
        }.joined()
        words.replaceSubrange(lead..<tail, with: [written])
        let out = words.joined(separator: " ")
        return out == said ? nil : out
    }
}
