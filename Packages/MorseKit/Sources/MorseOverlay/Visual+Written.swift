import Foundation

extension Visual.Tag {
    /// The tag as the brain would write it, for the conversation's history (ADR 0040): the
    /// brain sees what it drew last time, with its ids, so a follow-up can add to it.
    public var written: String {
        func quote(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "'") + "\"" }
        let body: String
        switch self {
        case .board(let kind, let title, let unit):
            body = (["board", kind.rawValue, quote(title)] + (unit.map { [quote($0)] } ?? [])).joined(separator: " ")
        case .node(let id, let label): body = "node \(id) \(quote(label))"
        case .edge(let from, let to, let label):
            body = "edge \(from) \(to)" + (label.map { " " + quote($0) } ?? "")
        case .event(let when, let what): body = "event \(quote(when)) \(quote(what))"
        case .columns(let names): body = "columns " + names.map(quote).joined(separator: " ")
        case .row(let label, let cells): body = "row " + ([label] + cells).map(quote).joined(separator: " ")
        case .bar(let label, let value):
            let number = value.rounded() == value ? String(Int(value)) : String(value)
            body = "bar \(quote(label)) \(number)"
        case .focus(let id): body = "focus \(id)"
        case .canvas(let title): body = "canvas \(quote(title))"
        case .step(let n): body = "step \(n)"
        }
        return "[[\(body)]]"
    }
}
