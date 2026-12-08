import Foundation
import MorseCore

/// Code names in the text around the cursor, as a word list: `ParakeetSpeech`
/// on screen means "parakeet speech" is written that way. Only names that
/// can't be ordinary words are taken: camel and Pascal case with two parts or
/// more, snake case, file names and `Type.member`. Kept in memory for one
/// dictation, never logged or stored (docs/adr/0017-code-words-get-written-the-way-they-re-spelled-b.md).
public enum NearbyNames {
    /// Names taken from one text, the ones nearest its end (the cursor, in a terminal) first.
    static let mostNames = 200

    public static func words(in text: String) -> WordList {
        var files: [String] = []
        var symbols: [String] = []
        var seen = Set<String>()
        for name in names(in: text).reversed() where seen.insert(name).inserted {
            if isFile(name) { files.append(name) } else { symbols.append(name) }
            if seen.count >= mostNames { break }
        }
        // Reversed back so the nearest names come last, and win a clash.
        return SpokenForms.words(files: files.reversed(), symbols: symbols.reversed())
    }

    /// Every code-looking name in `text`, in order.
    public static func names(in text: String) -> [String] {
        let piece = #"[A-Za-z_][A-Za-z0-9_]*"#
        guard let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_.])\(piece)(?:\\.\(piece))*") else {
            return []
        }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length))
            .map { source.substring(with: $0.range) }
            .filter(isCode)
    }

    static func isCode(_ name: String) -> Bool {
        guard name.count <= SpokenForms.longestName else { return false }
        let pieces = name.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.allSatisfy({ !$0.isEmpty }) else { return false }
        if pieces.count > 1 {
            // A file, `Type.member`, or `fyi.savi.morse`; not "e.g" or "end.Then".
            if isFile(name) { return true }
            if pieces.contains(where: { isCompound($0) }) { return true }
            // `Transcript.clean`: a type, then a member. A sentence has a space after its dot.
            if pieces.count == 2, pieces.allSatisfy({ $0.count >= 3 }), pieces[0].first?.isUppercase == true,
                pieces[0].dropFirst().contains(where: \.isLowercase), pieces[1].first?.isLowercase == true
            {
                return true
            }
            return pieces.count >= 3 && pieces.allSatisfy { $0.count >= 2 && $0 == $0.lowercased() }
        }
        return isCompound(pieces[0])
    }

    /// `useState`, `AppModel`, `api_key`: more than one part, written as one word.
    private static func isCompound(_ piece: Substring) -> Bool {
        let letters = piece.filter(\.isLetter)
        guard letters.count >= 4 else { return false }
        let snake = piece.contains("_") && piece.split(separator: "_").filter { !$0.isEmpty }.count > 1
        let camel = zip(piece, piece.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
        return snake || camel
    }

    private static func isFile(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return fileExtensions.contains(name[name.index(after: dot)...].lowercased())
    }

    /// The code-words stage's extensions (`Files` in MorseCodeWords), plus a few it
    /// leaves alone when said but that are worth knowing on screen.
    static let fileExtensions: Set<String> = [
        "swift", "kt", "kts", "java", "cs", "tsx", "jsx", "vue", "svelte", "py", "rb", "rs", "go", "dart", "ts",
        "js", "mjs", "cjs", "json", "yml", "yaml", "toml", "md", "mdx", "txt", "sh", "zsh", "css", "scss", "html",
        "xml", "plist", "sql", "cpp", "csv", "lock", "c", "h",
    ]
}
