import Foundation
import MorseModels

/// One explicit history request. Never registered as an automatic dictation provider.
extension ProviderSettings {
    public var claudePolishModel: String? {
        guard claudeSignInMethod == "Claude.ai", canUseClaude(accounts.claudeModel) else { return nil }
        return accounts.claudeModel
    }

    @MainActor public func polishDictation(_ text: String, revision: Int) async throws -> String {
        guard !text.isEmpty, revision == accounts.claudeRevision, let model = claudePolishModel else {
            throw CleanupError.noModel
        }
        let providers = accounts.providers
        let reply = try await withTimeout(.seconds(30), .real) {
            try Task.checkCancellation()
            return try await providers.polish(
                CleanupPrompt.message(text), instructions: CleanupPrompt.system, model: model)
        }
        try Task.checkCancellation()
        guard revision == accounts.claudeRevision, claudePolishModel == model else {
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
