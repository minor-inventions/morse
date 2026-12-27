import Foundation
import Observation

/// What Settings → Coding agents shows and does: each tool found on this Mac with its state,
/// Connect and Remove, and the one question asked before Morse's hooks that were changed by
/// hand are replaced or removed.
@MainActor @Observable
public final class AgentHookSetup {
    public enum Action: Equatable, Sendable {
        case connect, remove
    }

    /// Asking before touching hooks the user changed.
    public struct Question: Equatable, Sendable {
        public let tool: AgentHooks.Tool
        public let action: Action

        public var title: String {
            action == .connect
                ? "Replace your changes to Morse’s \(tool.name) hooks?" : "Remove Morse’s \(tool.name) hooks?"
        }
        public var message: String {
            action == .connect
                ? "Morse puts back its own hooks. Your other hooks and settings stay."
                : "This removes them with your changes. Your other hooks and settings stay."
        }
        public var button: String { action == .connect ? "Replace" : "Remove" }
    }

    public let files: AgentHookFiles
    public private(set) var states: [AgentHookFiles.State] = []
    public var question: Question?
    /// The last Connect or Remove that didn't work, in words.
    public private(set) var problem: (tool: AgentHooks.Tool, text: String)?
    /// Drawn instead of the files' real states (snapshots).
    public var shown: [AgentHookFiles.State]?

    public init(files: AgentHookFiles) {
        self.files = files
    }

    public var visible: [AgentHookFiles.State] { shown ?? states }

    /// The Settings list's line for this page.
    public var summary: String {
        let states = visible
        if states.isEmpty { return "None found" }
        let connected = states.filter { $0.status == .connected && $0.trust != .needsTrust }.count
        if connected == 0 { return "Not connected" }
        return connected == states.count ? "Connected" : "\(connected) of \(states.count) connected"
    }

    public func refresh() {
        states = files.installed().map(files.state)
    }

    public func perform(_ action: Action, _ tool: AgentHooks.Tool, confirmed: Bool = false) {
        problem = nil
        do {
            switch action {
            case .connect: try files.connect(tool, replacingEdits: confirmed)
            case .remove: try files.remove(tool, includingEdits: confirmed)
            }
        } catch {
            switch error {
            case .needsConfirmation: question = Question(tool: tool, action: action)
            case .changedMeanwhile: problem = (tool, "\(tool.file) changed while Morse was working. Try again.")
            case .unreadable(let reason): problem = (tool, "Morse can’t read ~/\(tool.file). \(reason)")
            case .couldNotWrite(let reason): problem = (tool, "Morse couldn’t save ~/\(tool.file). \(reason)")
            }
        }
        refresh()
    }

    public func answer(_ question: Question) {
        self.question = nil
        perform(question.action, question.tool, confirmed: true)
    }
}
