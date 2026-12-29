import Foundation

/// Interpret only paired cues in short prose. A lone "period", "question mark"
/// or "new paragraph" could just as easily describe the text being discussed.
enum SpokenFormatting {
    static func apply(_ text: String) -> String? {
        guard text.utf8.count <= 1024 else { return nil }
        let lower = text.lowercased()
        if lower.hasSuffix(" question mark?") {
            return trailingQuestion(text)
        }
        guard
            lower.hasSuffix("question mark.") || lower.hasSuffix("question mark")
                || lower.hasSuffix("period.") || lower.hasSuffix("period")
        else { return nil }
        guard !text.contains(where: \.isNewline), MeaningGuard.quotations(in: text).isEmpty else { return nil }

        let body = text.last == "." ? text.dropLast() : text[...]
        if let cue = body.range(of: "? question mark", options: [.anchored, .backwards, .caseInsensitive]) {
            let question = body[..<cue.lowerBound]
            guard let first = question.split(separator: " ").first, question.last?.isLetter == true,
                ["are", "is", "can", "could", "would", "will", "do", "does", "did", "should"].contains(
                    first.lowercased()), question.contains(" ")
            else { return nil }
            return CleanupGate.finished(String(question) + "?")
        }

        guard let end = body.range(of: " period", options: [.anchored, .backwards, .caseInsensitive]) else {
            return nil
        }
        let draft = body[..<end.lowerBound]
        guard let split = draft.range(of: " new paragraph", options: .caseInsensitive) else { return nil }
        let first = String(draft[..<split.lowerBound])
        var second = draft[split.upperBound...]
        guard !second.localizedCaseInsensitiveContains("new paragraph") else { return nil }
        if second.first == "," || second.first == "." { second = second.dropFirst() }
        guard second.first == " " else { return nil }
        second = second.dropFirst()

        // Decline noun phrases such as "a new paragraph about the billing period".
        let left = first.lowercased().split(separator: " ").map(String.init)
        let right = second.lowercased().split(separator: " ").map(String.init)
        guard left.count >= 2, right.count >= 2, let before = left.last, let after = right.first,
            let final = right.last,
            before.last?.isLetter == true, final.last?.isLetter == true,
            !["a", "the", "this", "that", "each", "my", "your", "our", "another", "start", "insert", "add"].contains(
                before),
            !["is", "was", "has", "about", "for", "on", "with", "in", "to"].contains(after),
            !["a", "the", "this", "that", "billing", "trial", "grace", "time"].contains(final)
        else { return nil }
        return CleanupGate.finished(first) + "\n\n" + CleanupGate.finished(String(second) + ".")
    }

    // Some recognizers put the punctuation after the cue. Only accept a
    // complete short question so "Are you using question mark?" stays literal.
    private static func trailingQuestion(_ text: String) -> String? {
        let question = text.dropLast(" question mark?".count)
        let words = question.lowercased().split(separator: " ", omittingEmptySubsequences: false)
        guard words.count == 3 || (words.count == 4 && words[2] == "still"),
            let predicate = words.last,
            ["ready", "available", "free", "busy", "done", "finished", "working", "open", "closed", "online", "there"]
                .contains(predicate)
        else { return nil }
        switch (words[0], words[1]) {
        case ("are", "you"), ("are", "we"), ("are", "they"), ("is", "it"), ("is", "he"), ("is", "she"):
            return CleanupGate.finished(String(question) + "?")
        default: return nil
        }
    }
}
