import Foundation
import MorseModels

/// One explicit history request. Never registered as an automatic dictation provider.
struct ClaudePolish: Cleanup {
    let planner: any Planner
    var name: String { planner.model }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        let turn = PlannerTurn(instructions: CleanupPrompt.system, text: CleanupPrompt.message(text), frame: nil)
        var reply = ""
        for try await piece in planner.plan(turn) {
            if reply.isEmpty && !piece.isEmpty { firstText() }
            reply += piece
        }
        try Task.checkCancellation()
        return reply
    }
}

extension ProviderSettings {
    public var claudePolishModel: String? {
        guard assistant.connection == .claudeCLI, claudeSignInMethod == "Claude.ai",
            let choice = assistant.selection, canUse(choice)
        else { return nil }
        return choice.modelID
    }

    @MainActor public func polishDictation(_ text: String, revision: Int) async throws -> String {
        guard !text.isEmpty, revision == assistant.selectionRevision, claudePolishModel != nil else {
            throw CleanupError.noModel
        }
        let engine = ClaudePolish(planner: try assistant.makePlanner())
        let reply = try await withTimeout(.seconds(30), .real) {
            try Task.checkCancellation()
            return try await engine.clean(text)
        }
        try Task.checkCancellation()
        guard revision == assistant.selectionRevision, claudePolishModel == engine.name else {
            throw CleanupError.noModel
        }
        let cleaned = Pipeline.trimmed(reply)
        guard !cleaned.isEmpty, !Pipeline.adds(cleaned, to: text), !Pipeline.addsHidden(cleaned, to: text)
        else { throw CleanupError.unusable }
        // An old entry may have lost the original editing context. Always protect code tokens.
        guard MeaningGuard.change(from: text, to: cleaned, in: .codeEditor) == nil else {
            throw CleanupError.changedMeaning
        }
        return cleaned
    }
}
