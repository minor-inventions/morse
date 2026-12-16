import Foundation

extension ProviderSettings {
    /// Once, at launch: an assistant saved as a brain cut on 2026-12-16 moves to the ChatGPT
    /// plan when one is signed in, with the model Morse recommends for it. Otherwise, or if the
    /// user had turned it off, it stays off and Settings says why (`AssistantSettings.cutBrain`).
    /// False when the account's models didn't load, to try again at a later launch.
    /// ponytail: delete with `Leftovers`.
    public func moveCutBrain() async -> Bool {
        await moveCutBrain { try await self.assistant.providers.models(for: $0) }
    }

    func moveCutBrain(fetch: @MainActor (ProviderConnection) async throws -> [ProviderModel]) async -> Bool {
        guard assistant.cutBrain != nil, !assistant.cutBrainPaused else { return true }
        let ready = assistant.chatGPTIDs.filter { profile(.chatGPT($0))?.status == .ready }
        guard let id = ready.first(where: { $0 == assistant.chatGPTID }) ?? ready.first else { return true }
        let source = ProviderConnection.chatGPT(id)
        do { try await load(source) { try await fetch(source) } } catch { return false }
        // The user may have picked something while the list loaded.
        guard assistant.cutBrain != nil, let models = catalogs[source],
            let model = models.first(where: { $0.id == CleanupModel.gptTerra.id }) ?? models.first
        else { return true }
        select(ModelSelection(connection: source, modelID: model.id))
        return true
    }
}
