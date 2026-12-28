import Foundation
import MorseDo

/// The normal chat's session, with explicit commands to keep a reviewed
/// definition. Private chats use a separate, memory-only Workflows value.
@MainActor public struct WorkflowLibrary {
    private var session = Workflows()
    private let archive: WorkflowArchive
    private var latest: (name: String, recipe: Workflow, receipt: Workflow.Receipt)?
    private var review: (name: String, recipe: WorkflowArchive.Recipe, before: WorkflowArchive.Versions?)?

    public init(folder: URL = HistoryFile.standard.url.deletingLastPathComponent()) {
        archive = WorkflowArchive(url: folder.appendingPathComponent("workflows.json"))
    }

    public private(set) var deletionPending = false

    public mutating func clear() throws {
        session = Workflows()
        latest = nil
        review = nil
        deletionPending = true
        try archive.clear()
        deletionPending = false
    }

    public mutating func handle(_ text: String, keepHistory: Bool) -> Workflows.Result {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = line.split(separator: " ", maxSplits: 3).map(String.init)
        let pending = review
        review = nil
        guard parts.count >= 2, parts[0] == "/workflow",
            ["remember", "confirm", "kept", "load", "restore", "forget"].contains(parts[1])
        else {
            let result = session.handle(text)
            // Changing a recipe and changing it back still needs a new successful run.
            if let latest, session.saved[latest.name] != latest.recipe { self.latest = nil }
            if parts.count >= 3, case .run(let replay) = result, let recipe = session.saved[parts[2]] {
                latest = (parts[2], recipe, replay.receipt)
            }
            return result
        }
        session.discardDraft()
        guard !deletionPending else { return .message("Couldn’t clear workflows. Try clearing history again.") }
        guard keepHistory else { return .message("Remembering workflows needs saved history.") }
        do {
            if parts == ["/workflow", "kept"] {
                let names = try archive.read().keys.sorted()
                return .message(names.isEmpty ? "No remembered workflows." : names.joined(separator: ", "))
            }
            guard parts.count == 3, parts[2].wholeMatch(of: /[a-z][a-z0-9-]{0,31}/) != nil else {
                return .message("Use /workflow kept or give one workflow name.")
            }
            let name = parts[2]
            let version = try archive.read()[name]
            switch parts[1] {
            case "remember":
                guard let latest, latest.name == name, latest.receipt.completed, session.saved[name] == latest.recipe
                else { return .message("Run \(name) successfully before remembering it.") }
                review = (name, .init(latest.recipe), version)
                let preview = latest.recipe.preview(replacing: version?.current.workflow)
                return .message(
                    "Keep \(name) on this Mac?\n\(preview)\nType /workflow confirm \(name)")
            case "confirm":
                guard let pending, pending.name == name else { return .message("Review the workflow first.") }
                try archive.remember(pending.recipe, named: name, replacing: pending.before)
                return .message("Remembered \(name) on this Mac.")
            case "kept":
                guard let current = version?.current.workflow else { return .message("No such remembered workflow.") }
                let previous = version?.previous?.workflow.map { "\nPrevious: " + $0.review } ?? ""
                return .message("Current: \(current.review)\(previous)")
            case "load":
                guard let current = version?.current.workflow else { return .message("No such remembered workflow.") }
                guard session.saved[name] == nil else { return .message("Remove the session copy first.") }
                session.replace(name, with: current)
                return .message("Loaded \(name). Review before running:\n\(current.review)")
            case "restore":
                guard let version, let previous = version.previous?.workflow else {
                    return .message("No earlier version to restore.")
                }
                try archive.restore(name, reviewed: version)
                session.replace(name, with: previous)
                latest = nil
                return .message("Restored \(name). No steps ran.\n\(previous.review)")
            case "forget":
                guard let version else { return .message("No such remembered workflow.") }
                try archive.forget(name, reviewed: version)
                session.replace(name, with: nil)
                latest = nil
                return .message("Forgot \(name) and its earlier version.")
            default: return .message("Unknown workflow command.")
            }
        } catch {
            return .message("Couldn’t update remembered workflows. Check the saved versions before trying again.")
        }
    }
}
