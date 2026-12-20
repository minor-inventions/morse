import Foundation
import MorseModels
import MorseSpeech

extension ProviderSettings {
    /// Validate the same account and model as a permanent selection. No preference writes.
    @MainActor package func practiceEngine(_ choice: ProviderChoice, revision: Int) -> (any Cleanup)? {
        guard revision == credentialRevision, let item = choice.item else { return nil }
        guard choice.task == .cleanup, isValid(choice) else { return nil }
        let settings = CleanupSettings(practice: item, model: choice.id, copying: cleanup)
        return settings.makeCleanup { [weak self] in
            !Task.isCancelled && self?.credentialRevision == revision
        }
    }

    @MainActor public func polishPractice(_ text: String, choice: ProviderChoice, revision: Int) async throws -> String
    {
        guard !text.isEmpty, let engine = practiceEngine(choice, revision: revision) else {
            throw CleanupError.noModel
        }
        try Task.checkCancellation()
        let reply = try await withTimeout(.seconds(30), .real) {
            try Task.checkCancellation()
            return try await engine.clean(text, backupAfter: nil).0
        }
        try Task.checkCancellation()
        guard revision == credentialRevision else { throw CleanupError.noModel }
        return try Pipeline.practiceReply(reply, for: text)
    }
}

extension Pipeline {
    static func practiceReply(_ reply: String, for text: String) throws -> String {
        let result = trimmed(reply)
        guard !result.isEmpty, !adds(result, to: text), !addsHidden(result, to: text) else {
            throw CleanupError.unusable
        }
        guard MeaningGuard.change(from: text, to: result) == nil else { throw CleanupError.changedMeaning }
        return result
    }
}
