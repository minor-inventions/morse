import Foundation

/// An explicit, local preview. Only break out labels the speaker supplied at a
/// sentence or line boundary. Never infer a goal, reorder instructions or fill gaps.
public enum CodingBrief {
    public static func draft(for entry: RecentDictations.Entry) -> String? {
        guard entry.answer == nil else { return nil }
        let text = entry.text
        let label = /(?:Goal|Constraints?|Done when|Completion criteria|(?:Open )?Questions?):(?=\s|$)/
        let literals = text.matches(of: #/"[^"]*"|“[^”]*”|\B'[^'\n]*'|`[^`]*`/#)
        var headings: [Substring] = []
        for match in text.matches(of: label.ignoresCase()) {
            let start = match.range.lowerBound
            guard !literals.contains(where: { $0.range.contains(start) }) else { continue }
            let preceding = text[(headings.last?.endIndex ?? text.startIndex)..<start]
            // A second label can immediately follow an empty section.
            if preceding.isEmpty || preceding.contains(/(?:^|\R|[.!?]\h)\h*\z/) {
                headings.append(match.output)
            }
        }
        guard let first = headings.first else { return text }

        var sections: [String] = []
        var introduction = text[..<first.startIndex]
        while introduction.last?.isWhitespace == true { introduction.removeLast() }
        if !introduction.isEmpty {
            sections.append(String(introduction))
        }
        for (heading, end) in zip(headings, headings.dropFirst().map(\.startIndex) + [text.endIndex]) {
            var body = text[heading.endIndex..<end].drop(while: { $0 == " " || $0 == "\t" })
            if body.first?.isNewline == true { body.removeFirst() }
            while body.last?.isWhitespace == true { body.removeLast() }
            guard !body.isEmpty else { continue }
            sections.append(String(heading) + "\n" + body)
        }
        return sections.joined(separator: "\n\n")
    }
}
