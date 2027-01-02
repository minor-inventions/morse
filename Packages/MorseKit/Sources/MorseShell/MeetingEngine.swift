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
        var chosen = writer(summaryModel, for: recipient(summaryModel.item)) { [weak self] in
            self?.summary.grant == grant
        }
        chosen.includesHighlights = summary.sharesHighlights
        return [chosen] + localWriters
    }

    /// Who a meeting goes to. Asks the Keychain, so once for each account, not for each of its models.
    private func recipient(_ item: ProviderItem) -> String {
        guard item.isChatGPT else { return title(item) }
        // An account's label tells it from another. One needs no label.
        let account = accounts.chatGPTIDs.count > 1 ? profile(item) : nil
        return account?.label ?? item.name
    }

    /// `model`, to write one meeting's notes again.
    public func rewriteWriter(_ model: SummaryModel) -> NotesWriter { writer(model, for: recipient(model.item)) }

    private func writer(
        _ model: SummaryModel, for recipient: String, allowed: @escaping @MainActor @Sendable () -> Bool = { true }
    ) -> NotesWriter {
        var id = model.id, room = 240_000
        switch model {
        case .onThisMac: break
        case .plan(let account, _): id = account.uuidString + "/" + id
        case .api(let preset, _, _):
            id = preset.id + "/" + id
            // A server of the user's own can hold as little as a model on this Mac, and says nothing when
            // it drops the start of a longer text.
            if preset.editableAddress { room = 8_000 }
        }
        return NotesWriter(id: id, name: label(.summary(model)), provider: recipient, section: room, model: model) {
            [weak self] instructions, text, _, wanted in
            guard let self else { throw CancellationError() }
            return try await writeSummary(with: model, instructions: instructions, prompt: text) {
                wanted() && allowed()
            }
        }
    }

    /// Gemma first when it's downloaded, since it holds more of a call at once, then Apple Intelligence.
    public var localWriters: [NotesWriter] {
        var writers: [NotesWriter] = []
        if let engine = cleanup.providers.localText, engine.isInstalled {
            let gemma = TextWeights.standard
            writers.append(NotesWriter(id: gemma.pinned.folder, name: gemma.name, engine: engine))
        }
        if let engine = cleanup.engine(for: .apple) {
            let apple = LocalTextModel.apple
            writers.append(NotesWriter(id: apple.rawValue, name: apple.name, engine: engine))
        }
        return writers
    }

    /// Every model ready to write one meeting's notes again. Naming one is permission for that meeting.
    public var rewriteWriters: [NotesWriter] {
        // A list that wouldn't load says nothing about whether the provider can write.
        let online = configured.filter {
            $0.supports(.summaries) && problem($0, checkingCatalog: false) == nil
        }.flatMap {
            item -> [NotesWriter] in
            let recipient = recipient(item)
            // OpenRouter lists hundreds. Only the one the user picked.
            let models =
                connection(item)?.usesPublicCatalog == true
                ? [summaryModel].filter { $0.item == item && canUseSummary($0) } : summaryOptions(item)
            return models.map { writer($0, for: recipient) }
        }
        return localWriters + online
    }
}
