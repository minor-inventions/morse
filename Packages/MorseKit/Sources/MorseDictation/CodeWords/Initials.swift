import Foundation
import MorseSpeech

/// A short list of initials, only as separate words. Leave lowercase names
/// like "cicd" alone. Consume quoted spans first so nothing inside matches.
enum Initials {
    private static let pattern = try! NSRegularExpression(
        pattern: #"`[^`]*(?:`|$)|"[^"]*(?:"|$)|(?<!\w)'[^']*(?:'|$)|“[^”]*(?:”|$)|‘[^’]*(?:’|$)"#
            + #"|(?<!\S)((?i:p r|c i c d|ci cd)|CICD)(?=[.,!?]?(?:\s|$))"#)

    /// Prefer a missed spelling over rewriting command arguments or file names.
    private static let introductions = Vocabulary.determiners.union(["for", "with", "and", "in", "on"])
    private static let instructions: Set<String> = [
        "fix", "review", "merge", "create", "check", "enable", "use", "set up",
    ]

    static func edits(_ text: String) -> [Edit] {
        TextRules.edits(pattern, in: text) { match, before in
            guard !match[1].isEmpty else { return nil }
            // "Merge P R" starts an instruction. "git merge P R" takes arguments.
            let prefix = before.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let previous = String(prefix.split(separator: " ").last ?? "")
            guard prefix.isEmpty || instructions.contains(prefix) || introductions.contains(previous) else {
                return nil
            }
            return match[1].lowercased() == "p r" ? "PR" : "CI/CD"
        }
    }
}
