import Foundation
import MorseDictation
import MorseMeetings
import MorseModels
import MorseSpeech

extension ProviderSettings {
    /// What writes the notes of a meeting recorded with this permission, best first.
    /// The model the user picked comes first, while the permission stands. When it can't, this Mac
    /// writes them: never another service, and a model on this Mac never hands over to one.
    public func meetingWriters(grant: UUID?) -> [NotesWriter] {
        guard let grant, grant == summary.grant else { return localWriters }
        // Asked again as it's sent: the user may have switched back while the call was transcribed.
        return [writer(summaryModel) { [weak self] in self?.summary.grant == grant }] + localWriters
    }

    private func writer(
        _ model: SummaryModel, allowed: @escaping @MainActor @Sendable () -> Bool = { true }
    ) -> NotesWriter {
        var id = model.id, room = 240_000, provider = title(model.item)
        switch model {
        case .onThisMac: break
        case .plan(let account, _):
            id = account.uuidString + "/" + id
            // Its label tells two accounts apart. One needs no label.
            let label = accounts.chatGPTIDs.count > 1 ? profile(model.item).map(accountLabel) : nil
            provider = label ?? model.item.name
        case .api(let preset, _, _):
            id = preset.id + "/" + id
            // A server of the user's own can hold as little as a model on this Mac, and says nothing when
            // it drops the start of a longer text.
            if preset.editableAddress { room = 8_000 }
        }
        return NotesWriter(id: id, name: label(.summary(model)), provider: provider, section: room) {
            [weak self] instructions, text, _, wanted in
            guard let self else { throw CancellationError() }
            return try await writeSummary(with: model, instructions: instructions, prompt: text) {
                wanted() && allowed()
            }
        }
    }

    /// Gemma first when it's downloaded, since it holds more of a call at once, then Apple Intelligence.
    public var localWriters: [NotesWriter] {
        [LocalTextModel.downloaded, .apple].compactMap { model in
            cleanup.engine(for: model).map { NotesWriter(id: model.rawValue, name: model.name, engine: $0) }
        }
    }

    /// Every model ready to write one meeting's notes again. Naming one is permission for that meeting.
    public var rewriteWriters: [NotesWriter] {
        let online = configured.filter { $0.supports(.summaries) && problem($0) == nil }.flatMap { item in
            // OpenRouter lists hundreds. Only the one the user picked.
            connection(item)?.usesPublicCatalog == true
                ? [summaryModel].filter { $0.item == item && canUseSummary($0) } : summaryOptions(item)
        }
        return localWriters + online.map { writer($0) }
    }
}
