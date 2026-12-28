import Foundation
import Synchronization

/// Only the definition survives a run. The command language has no textual substitution.
public struct Workflow: Sendable, Equatable {
    public let apps: [String]
    public let site: String?

    static let builtIns = ["Notes", "Calendar", "Reminders", "Calculator", "TextEdit", "Maps", "Mail"]

    public init?(apps: [String], site: String?) {
        guard !apps.isEmpty, Set(apps).count == apps.count, apps.allSatisfy(Self.builtIns.contains),
            site.map({ QuickCommand.searchTemplates[$0] != nil }) ?? true
        else { return nil }
        self.apps = apps
        self.site = site
    }

    package var review: String {
        let opens = apps.map { "Open " + $0 }.joined(separator: " → ")
        guard let site, let template = QuickCommand.searchTemplates[site] else {
            return opens + "\nNo input required. Run with the name only."
        }
        return """
            \(opens) → Search \(site)
            \(template){QUERY}
            Supply one new query each run. The browser and site receive it. Morse doesn’t save it.
            """
    }

    package func preview(replacing current: Workflow?) -> String {
        guard let current, current != self else { return review }
        return "Replaces: \(current.review)\nProposed: \(review)"
    }

    public func bind(query: String?) -> Replay? {
        var targets = apps.map(OpenTarget.app)
        if let site {
            guard let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                query.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
                let template = QuickCommand.searchTemplates[site],
                let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                let url = URL(string: template + encoded)
            else { return nil }
            targets.append(.web(url))
        } else if query != nil {
            return nil
        }
        return Replay(targets: targets)
    }

    package final class Receipt: Sendable {
        fileprivate let opened = Mutex(false)
        package var completed: Bool { opened.withLock { $0 } }
    }

    public struct Replay: Sendable {
        package let receipt = Receipt()
        fileprivate let targets: [OpenTarget]

        // The normal open event carries the full URL into diagnostics. Emit no command lines here.
        func perform(in run: AgentRun) async throws -> AgentRun.Ending {
            guard !run.executor.answersOnly else { throw AgentError.stopped }
            for target in targets {
                try GatedExecutor.stillWanted()
                try await run.observer.check()
                try GatedExecutor.stillWanted()
                _ = try await QuickCommand.$opening.withValue(true) {
                    try await Workflow.$replaying.withValue(true) {
                        try await run.executor.perform(.open(target), on: Sight(app: nil))
                    }
                }
                if run.executor.isLive { await run.observer.follow(target) }
            }
            try GatedExecutor.stillWanted()
            if run.executor.isLive { receipt.opened.withLock { $0 = true } }
            return .asked(
                "Workflow finished. Opened \(targets.count) destination\(targets.count == 1 ? "" : "s").", choices: [])
        }
    }

    @TaskLocal static var replaying = false
}

/// The slash command is reserved even when incomplete. Only a fresh chat submission can run it.
public struct Workflows: Sendable {
    public enum Result: Sendable {
        case message(String)
        case run(Workflow.Replay)
    }

    package private(set) var saved: [String: Workflow] = [:]
    private var draft: (name: String, workflow: Workflow)?

    package mutating func replace(_ name: String, with workflow: Workflow?) {
        draft = nil
        saved[name] = workflow
    }

    package mutating func discardDraft() { draft = nil }

    private let lifetime: String

    public init(privateChat: Bool = false) {
        lifetime = privateChat ? "until private chat ends" : "until quit"
    }

    public static func reserved(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("/workflow")
    }

    static let help = """
        Try /workflow teach study open Notes Calendar search github
        Choose one or more of \(Workflow.builtIns.joined(separator: ", ")). Optionally end with search github, youtube or wikipedia.
        To change a saved workflow, use /workflow revise NAME open ... then save it.
        Use /workflow list, show NAME, save NAME, run NAME or remove NAME with the same /workflow prefix.
        """

    public mutating func handle(_ text: String) -> Result {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = line.split(separator: " ", maxSplits: 3).map(String.init)
        guard parts.first == "/workflow", parts.count >= 2,
            line.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        else {
            draft = nil
            return .message(Self.help)
        }
        let verb = parts[1]
        let pending = draft
        draft = nil
        if verb == "list", parts.count == 2 {
            return .message(saved.isEmpty ? "No saved workflows." : saved.keys.sorted().joined(separator: ", "))
        }
        guard parts.count >= 3, parts[2].wholeMatch(of: /[a-z][a-z0-9-]{0,31}/) != nil else {
            return .message(Self.help)
        }
        let name = parts[2]
        let tail = parts.count == 4 ? parts[3] : nil
        switch verb {
        case "teach", "revise":
            let current = saved[name]
            if verb == "teach", current != nil {
                return .message("Use /workflow revise \(name) open ... to change it.")
            }
            if verb == "revise", current == nil { return .message("No such workflow.") }
            var words = (tail ?? "").split(separator: " ").map(String.init)
            guard words.first == "open" else { return .message(Self.help) }
            words.removeFirst()
            var site: String?
            if words.count >= 2, words[words.count - 2] == "search" {
                site = words.removeLast()
                words.removeLast()
            }
            guard let workflow = Workflow(apps: words, site: site) else { return .message(Self.help) }
            guard current != workflow else { return .message("No changes to \(name).") }
            draft = (name, workflow)
            let preview = workflow.preview(replacing: current)
            return .message("Review \(name)\n\(preview)\nTo keep \(lifetime), type /workflow save \(name)")
        case "save" where tail == nil:
            guard let draft = pending, draft.name == name else { return .message("Teach \(name) first to review it.") }
            saved[name] = draft.workflow
            return .message(
                "Saved \(name) \(lifetime). Type /workflow run \(name)" + (draft.workflow.site == nil ? "" : " QUERY"))
        case "remove" where tail == nil:
            guard saved.removeValue(forKey: name) != nil else { return .message("No such workflow.") }
            return .message("Removed \(name).")
        case "show" where tail == nil:
            return .message(saved[name]?.review ?? "No such workflow.")
        case "run":
            guard let workflow = saved[name] else { return .message("No such workflow.") }
            guard let replay = workflow.bind(query: tail) else {
                return .message(workflow.site == nil ? "This workflow takes no query." : "Supply a search query.")
            }
            return .run(replay)
        default: return .message(Self.help)
        }
    }
}
