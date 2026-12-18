/// The English words that tell the code-words rules where a name starts and
/// stops. A name is a run of other words: "open app model dot swift" is the
/// verb "open", then the name. All lowercase; compare with `lowercased()`.
enum Vocabulary {
    /// Words that start a noun phrase. A name that runs back to one of these
    /// is a whole name ("the speech to text protocol"), so it may hold a
    /// connector like "to".
    static let determiners: Set<String> = [
        "the", "a", "an", "this", "that", "these", "those", "my", "your", "our", "their", "its", "his", "her",
        "each", "every", "some", "any", "no", "another",
    ]

    /// Small words that can sit inside a name: speech-to-text, get-user-by-id.
    static let connectors: Set<String> = ["to", "by", "for", "from", "with", "of", "at", "in", "on", "into", "as"]

    /// Words that are never part of a name or a member: pronouns, conjunctions,
    /// auxiliaries, prepositions, sentence starters and the spoken symbols.
    static let function: Set<String> = determiners.union(connectors).union([
        "i", "me", "you", "we", "us", "they", "them", "he", "him", "she", "it", "one",
        "and", "or", "but", "nor", "so", "then", "than", "if", "when", "while", "because", "since", "until",
        "unless", "where", "which", "who", "whom", "whose", "what", "why", "how", "whether",
        "is", "are", "was", "were", "be", "been", "being", "am", "do", "does", "did", "done", "doing",
        "has", "have", "had", "having", "will", "would", "can", "could", "should", "shall", "may", "might",
        "must", "let", "lets", "let's", "please", "now", "also", "just", "only", "still", "even", "not",
        "never", "always", "too", "very", "really", "here", "there", "again", "about", "after", "before",
        "over", "under", "up", "down", "out", "off", "onto", "upon", "via", "per", "without",
        "within", "between", "through", "around", "like", "unlike", "yes", "yeah", "ok", "okay", "well",
        "first", "next", "last", "finally", "maybe", "perhaps", "instead", "both", "all", "either", "neither",
        "dot", "dash", "slash", "underscore", "colon", "comma", "period", "hash", "pound",
    ])

    /// Verbs people start an instruction with: "open", "rename", "call".
    static let verbs: Set<String> = [
        "add", "remove", "rename", "call", "use", "make", "create", "delete", "move", "open", "close", "edit",
        "fix", "run", "write", "read", "update", "change", "check", "import", "export", "implement",
        "refactor", "mark", "set", "put", "pass", "return", "returns", "extract", "split", "wrap", "define",
        "declare", "show", "hide", "find", "replace", "convert", "see", "look", "try", "keep", "drop",
        "invoke", "debug", "log", "print", "build", "install", "copy", "paste", "save", "load", "push",
        "pull", "commit", "merge", "revert", "review", "start", "stop", "inline", "rewrite", "document",
        "clean", "format", "lint", "deploy", "ship", "send", "get", "give", "take", "need",
        "needs", "want", "wants", "calls", "uses", "opens", "reads", "writes", "creates", "takes",
        "fixed", "added", "removed", "renamed", "changed", "moved", "made", "said", "says", "go", "goes",
    ]

    /// Words that describe a thing rather than name it: "a new class", "the
    /// whole function", "a good helper function".
    static let describing: Set<String> = [
        "new", "old", "same", "other", "whole", "entire", "base", "parent", "child", "abstract", "final",
        "static", "private", "public", "internal", "generic", "custom", "existing", "current", "wrong",
        "right", "empty", "nested", "inner", "outer", "top", "root", "separate", "single", "own", "async",
        "sync", "simple", "small", "big", "large", "little", "original", "real", "fake", "shared", "global",
        "local", "default", "extra", "actual", "specific", "different", "similar", "following", "above",
        "below", "correct", "broken", "failing", "flaky", "slow", "fast", "long", "short", "huge", "tiny",
        "good", "bad", "great", "nice", "clean", "pure", "clear", "proper", "better", "best", "worse",
        "worst", "dedicated", "recursive", "anonymous", "standalone", "reusable", "special", "common",
        "multiple", "many", "few", "several", "more", "most", "less", "least", "main", "second", "third",
        "previous", "quick", "tricky", "weird", "important", "only", "certain",
        "world", "middle", "working", "upper", "lower", "business", "economy", "master", "high", "low",
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
    ]

    /// Never the start or end of a file name or a code name.
    static let notInNames: Set<String> = function.union(verbs).union(describing).union([
        "file", "files", "folder", "directory", "called", "named", "name", "type", "code",
    ])

    static func isName(_ word: Substring) -> Bool { isName(String(word)) }

    /// A word that could be part of a name: letters (and digits or `_`), not
    /// a word that only joins or describes.
    static func isName(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter, word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
        else { return false }
        return !notInNames.contains(word.lowercased())
    }
}
