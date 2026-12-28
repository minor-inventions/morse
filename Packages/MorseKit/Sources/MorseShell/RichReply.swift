import Foundation

/// A bounded presentation of a completed answer. History keeps the original text.
public struct RichReply: Equatable, Sendable {
    public enum Block: Equatable, Sendable {
        case paragraph(String)
        case heading(String)
        case steps([Step])
        case code(language: String, source: String, output: String?)
        case table(Table)
    }

    public struct Step: Equatable, Sendable {
        public let marker: String
        public let text: String
        public var title: String? { split?.0 }
        public var time: String? { split?.1 }
        public var detail: String { split?.2 ?? text }

        private var split: (String, String?, String)? {
            guard text.hasPrefix("**"), let end = text.dropFirst(2).range(of: "**") else { return nil }
            let title = String(text[text.index(text.startIndex, offsetBy: 2)..<end.lowerBound])
            var detail = text[end.upperBound...].trimmingCharacters(in: .whitespaces)
            for prefix in ["— ", "– ", ": ", "- "] where detail.hasPrefix(prefix) { detail.removeFirst(prefix.count) }
            guard !title.isEmpty, !detail.isEmpty else { return nil }
            let fields = title.components(separatedBy: " · ")
            if fields.count == 2 { return (fields[0], fields[1], detail) }
            return (title, nil, detail)
        }
    }

    public struct Table: Equatable, Sendable {
        public let headers: [String]
        public let rows: [[String]]
        public let bars: [Int: [Double]]
        public let recommended: Int?

        /// Only compare complete, nonnegative columns in a single unit. Display the original values.
        private static func quantity(_ text: String) -> (String, Double)? {
            guard let m = text.wholeMatch(of: Pattern.quantity),
                let n = Double(m.2.replacingOccurrences(of: ",", with: "") + String(m.3 ?? "")), n.isFinite
            else { return nil }
            return (String(m.1) + String(m.4), n)
        }

        init(headers: [String], rows: [[String]], lead: String) {
            self.headers = headers
            self.rows = rows
            let matches = rows.indices.filter { lead.contains("**" + rows[$0][0] + "**") }
            recommended = matches.count == 1 ? matches.first : nil
            var values = [Int: [Double]]()
            for column in headers.indices.dropFirst() where rows.count > 1 {
                let numbers = rows.compactMap { Self.quantity($0[column]) }
                guard numbers.count == rows.count, Set(numbers.map(\.0)).count == 1,
                    let max = numbers.map(\.1).max(), max > 0
                else { continue }
                values[column] = numbers.map { $0.1 / max }
            }
            bars = values
        }
    }

    /// Built once: a literal where it's used is compiled again for every line and cell.
    /// `Regex` isn't marked `Sendable`, but these are plain literals that nothing changes.
    private enum Pattern {
        nonisolated(unsafe) static let quantity =
            /^([$€£]?)([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(\.[0-9]+)?[ \t]*([a-zA-Z%°]*)$/
        nonisolated(unsafe) static let divider = /^:?-{2,}:?$/
        nonisolated(unsafe) static let step = /^\s*(?:([0-9]{1,3})[.)]|[-*•])\s+(.+)$/
        nonisolated(unsafe) static let heading = /^#{1,4} +(.+)$/
    }

    public let blocks: [Block]

    public init(_ text: String) {
        guard text.utf8.count <= 16_000 else { blocks = [.paragraph(text)]; return }
        let lines = text.components(separatedBy: "\n")
        var parts = [Block]()
        var i = 0
        func cells(_ line: String) -> [String]? {
            var s = line.trimmingCharacters(in: .whitespaces)
            guard s.contains("|"), !s.contains("\\|") else { return nil }
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") { s.removeLast() }
            return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        func table() -> Table? {
            guard i + 2 < lines.count, let head = cells(lines[i]), (2...8).contains(head.count),
                !head.contains(""), let divider = cells(lines[i + 1]), divider.count == head.count,
                divider.allSatisfy({ $0.wholeMatch(of: Pattern.divider) != nil })
            else { return nil }
            var rows = [[String]]()
            var end = i + 2
            while end < lines.count, let row = cells(lines[end]) {
                guard row.count == head.count, rows.count < 40 else { return nil }
                rows.append(row)
                end += 1
            }
            guard !rows.isEmpty else { return nil }
            let lead: String
            if case .paragraph(let previous) = parts.last { lead = previous } else { lead = "" }
            i = end
            return Table(headers: head, rows: rows, lead: lead)
        }
        func step(_ line: String) -> Step? {
            guard let m = line.wholeMatch(of: Pattern.step) else { return nil }
            return Step(marker: m.1.map(String.init) ?? "•", text: String(m.2))
        }
        while i < lines.count {
            guard parts.count < 80 else { blocks = [.paragraph(text)]; return }
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.isEmpty { i += 1; continue }
            if line.hasPrefix("```") {
                guard
                    let end = lines.indices.dropFirst(i + 1).first(where: {
                        lines[$0].trimmingCharacters(in: .whitespaces) == "```"
                    })
                else { parts.append(.paragraph(lines[i...].joined(separator: "\n"))); break }
                let source = lines[(i + 1)..<end].joined(separator: "\n")
                i = end + 1
                var output: String?
                var next = i
                while next < lines.count && lines[next].isEmpty { next += 1 }
                if next + 3 < lines.count, lines[next] == "Output:",
                    ["```text", "```"].contains(lines[next + 1]), lines[next + 3] == "```"
                {
                    output = lines[next + 2]
                    i = next + 4
                } else if next < lines.count, lines[next].hasPrefix("Output: ") {
                    i = next
                    output = String(lines[i].dropFirst(8))
                    i += 1
                }
                parts.append(.code(language: String(line.dropFirst(3)), source: source, output: output))
            } else if let t = table() {
                parts.append(.table(t))
            } else if let h = line.wholeMatch(of: Pattern.heading) {
                parts.append(.heading(String(h.1)))
                i += 1
            } else if let first = step(line) {
                var items = [first]
                i += 1
                while i < lines.count, let next = step(lines[i]), items.count < 40 {
                    items.append(next)
                    i += 1
                }
                parts.append(.steps(items))
            } else {
                parts.append(.paragraph(lines[i]))
                i += 1
            }
        }
        blocks = parts
    }

    public static func webLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }
}
