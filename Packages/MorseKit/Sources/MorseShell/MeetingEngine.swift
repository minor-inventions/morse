import Foundation
import MorseDictation
import MorseMeetings
import MorseModelCore
import MorseModels
import MorseSpeech

extension ProviderSettings {
    /// What writes the notes of a meeting that started then, best first.
    /// The model the user picked comes first, for meetings since they picked it. When it can't, this Mac
    /// writes them: never another service, and a model on this Mac never hands over to one.
    public func meetingWriters(started: Date) -> [NotesWriter] {
        let model = summaryModel
        guard model != .onThisMac, started >= summary.since else { return localWriters }
        // Asked again as it's sent: the user may have switched back while the call was transcribed.
        return [writer(model) { [weak self] in self?.summaryModel == model }] + localWriters
    }

    private func writer(_ model: SummaryModel, allowed: @escaping @MainActor @Sendable () -> Bool) -> NotesWriter {
        var id = model.id, room = 240_000
        switch model {
        case .onThisMac: break
        case .plan(let account, _): id = account.uuidString + "/" + id
        case .api(let provider, _, _):
            id = provider.id + "/" + id
            // A server of the user's own can hold as little as a model on this Mac, and says nothing when
            // it drops the start of a longer text.
            if provider.editableAddress { room = 8_000 }
        }
        return NotesWriter(id: id, name: label(.summary(model)), section: room, excuse: Self.excuse) {
            [weak self] instructions, text, _ in
            guard let self else { throw CancellationError() }
            return try await writeSummary(with: model, instructions: instructions, prompt: text, allowed: allowed)
        }
    }

    /// Our own words for each kind of error, since a server's message could quote the call.
    nonisolated static func excuse(_ error: any Error) -> String {
        if error is CancellationError { return "it was turned off" }
        guard let error = error as? CleanupError else { return "something went wrong" }
        return switch error {
        case .offline: "you were offline"
        case .busy: "it was busy, or your account is out of credit"
        case .planLimit: "you reached your ChatGPT usage limit"
        case .planAccess: "ChatGPT needs you to sign in again"
        case .noKey: "it has no key"
        case .badKey: "its key wasn’t accepted"
        case .noModel, .badModel: "that model isn’t available"
        case .noZeroRetention: "nobody offers it with zero data retention"
        case .refused: "it declined"
        case .timeout: "it took too long"
        case .badAddress, .unreachable: "Morse couldn’t reach it"
        case .unusable, .changedMeaning: "its reply couldn’t be used"
        case .localUnavailable: "it isn’t available on this Mac"
        case .server(let status): "it had a problem (error \(status))"
        }
    }

    /// Gemma first when it's downloaded, since it holds more of a call at once, then Apple Intelligence.
    public var localWriters: [NotesWriter] {
        [LocalTextModel.downloaded, .apple].compactMap { model in
            cleanup.engine(for: model).map { NotesWriter(id: model.rawValue, name: model.name, engine: $0) }
        }
    }

    /// Every model ready to write one meeting's notes again.
    public var rewriteOptions: [RewriteOption] {
        let local = localWriters.map { RewriteOption(writer: $0, provider: nil) }
        let online = configured.filter { $0.supports(.summaries) && problem($0) == nil }.flatMap { item in
            // OpenRouter lists hundreds. Only the one the user picked.
            let models = summaryOptions(item).filter {
                connection(item)?.usesPublicCatalog != true || $0 == summaryModel
            }
            return models.map { model in
                RewriteOption(
                    writer: writer(model) { [weak self] in self?.canUseSummary(model) == true },
                    provider: item.isChatGPT ? item.name : title(item))
            }
        }
        return local + online
    }
}

public struct RewriteOption: Identifiable, Sendable {
    public let writer: NotesWriter
    /// Who gets the meeting's text. Nil when it stays on this Mac.
    public let provider: String?
    public var id: String { writer.id }
    public var name: String { provider.map { writer.name + " · " + $0 } ?? writer.name }
}
