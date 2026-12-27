import Foundation

extension Waiting {
    /// One line of the hover list: the tool, what happened, and the folder's last part. Never
    /// anything the session said, which Morse never receives.
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: Key
        /// "Claude Code needs you", "Codex finished".
        public let title: String
        public let folder: String?
        public let needsYou: Bool
    }

    /// The hover list shows at most this many sessions; the rest are counted (`hidden`).
    public static let shownRows = 3

    /// The hover list, in click order: the first is what a click opens.
    public var rows: [Row] {
        items.prefix(Self.shownRows).map { item in
            Row(
                id: item.key,
                title: "\(Self.name(of: item.tool)) \(item.state == .needsYou ? "needs you" : "finished")",
                folder: item.folderName, needsYou: item.state == .needsYou)
        }
    }

    /// How many more wait than `rows` shows.
    public var hidden: Int { max(0, items.count - Self.shownRows) }

    /// How the hover list names a tool: its product's name for the ones Morse knows, else the
    /// tool's own short name with a capital.
    public static func name(of tool: String) -> String {
        switch tool {
        case "claude": "Claude Code"
        case "codex": "Codex"
        case "t3", "t3code": "T3 Code"
        case "cursor": "Cursor"
        case "gemini": "Gemini"
        default: tool.prefix(1).uppercased() + tool.dropFirst()
        }
    }

    /// The same as `rows` reads to VoiceOver, one sentence: "Claude Code needs you in nomu."
    public var spoken: String {
        let lines = rows.map { row in row.folder.map { "\(row.title) in \($0)" } ?? row.title }
        let more = hidden > 0 ? ["\(hidden) more"] : []
        return (lines + more).joined(separator: ". ") + "."
    }
}
