import Foundation
import MorseModelCore

/// How long a request may take and how much may come back. Cleanup's by default: someone is waiting to paste.
package struct ReplyLimits: Sendable {
    /// Seconds with nothing arriving.
    var quiet: TimeInterval = 5
    /// Anthropic needs a limit. It counts thinking too.
    var tokens = 4_096
    /// Told to OpenAI, which is known to take the parameter.
    var capsOpenAI = false
    /// Bytes of reply. More than this isn't what was asked for.
    var bytes = Int.max

    package static let cleanup = ReplyLimits()
    /// Notes run to a page. A model can read and think about an hour-long call for a while before it starts.
    package static let notes = ReplyLimits(quiet: 180, tokens: 16_000, capsOpenAI: true, bytes: 200_000)
    static let notesDeadline = Duration.seconds(600)
}

extension ProviderSettings {
    /// The model picked for new meetings. A server moved since then isn't the one the user agreed to.
    public var summaryModel: SummaryModel {
        if case .api(let provider, _, let address) = summary.model, address != cleanup.address(for: provider) {
            return .onThisMac
        }
        return summary.model
    }

    public func canUseSummary(_ model: SummaryModel) -> Bool {
        let id = model.id
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch model {
        case .onThisMac: return true
        case .plan(let account, _):
            return profile(model.item)?.status == .ready
                && eligible(.chatGPT(account), id: id, for: .cleanup, saved: summary.model == model ? id : "")
        case .api(let provider, _, let address):
            guard address == cleanup.address(for: provider), CleanupSettings.server(at: address) != nil,
                canUse(provider)
            else { return false }
            // Anthropic's settings differ by model, so only the ones Morse knows.
            if provider.api == .anthropicMessages {
                return provider.summaryModel(id) != nil
                    && catalogs[.api(provider)]?.contains(where: { $0.id == id }) != false
            }
            return eligible(.api(provider), id: id, for: .cleanup, saved: summary.model == model ? id : "")
        }
    }

    /// What `item` can write notes with.
    public func summaryOptions(_ item: ProviderItem) -> [SummaryModel] {
        switch item {
        case .onDevice: return [.onThisMac]
        case .claudeCLI, .chatGPT(nil): return []
        case .chatGPT(let id?):
            guard profile(item)?.status == .ready else { return [] }
            // Until its list loads after a launch, the one already picked is all Morse knows of.
            guard catalogs[.chatGPT(id)] != nil else { return summaryModel.item == item ? [summaryModel] : [] }
            let best = CleanupProvider.openAI.recommendedSummary?.id
            let ids = models(.chatGPT(id), for: .cleanup).map(\.id)
            return (ids.filter { $0 == best } + ids.filter { $0 != best }).map { .plan(id, $0) }
        case .api(let provider):
            let address = cleanup.address(for: provider)
            var ids =
                ProviderConnection.api(provider).requiresCatalog
                ? models(.api(provider), for: .cleanup).map(\.id)
                : provider.summaryModels.map(\.id).filter { id in
                    catalogs[.api(provider)]?.contains { $0.id == id } != false
                }
            // One the user typed, here or, for their own server, for cleanup.
            var typed = provider.editableAddress ? [cleanup.model(for: provider)] : []
            if summaryModel.item == item { typed.append(summaryModel.id) }
            for id in typed where !ids.contains(id) { ids.insert(id, at: 0) }
            return ids.map { .api(provider, $0, address: address) }.filter(canUseSummary)
        }
    }

    /// The one Morse recommends from `item`, once its own list says the account has it.
    public func recommendedSummary(from item: ProviderItem) -> SummaryModel? {
        let provider: CleanupProvider
        switch item {
        case .chatGPT: provider = .openAI
        case .api(let preset): provider = preset
        case .claudeCLI, .onDevice: return nil
        }
        guard let id = provider.recommendedSummary?.id, let source = connection(item),
            catalogs[source]?.contains(where: { $0.id == id }) == true
        else { return nil }
        return summaryOptions(item).first { $0.id == id }
    }

    @discardableResult
    public func selectSummary(_ model: SummaryModel) -> Bool {
        guard canUseSummary(model) else { return false }
        summary.use(model)
        return true
    }

    /// One request to `model`. Throws `CleanupError`. `allowed` is asked right before anything is sent.
    public func writeSummary(
        with model: SummaryModel, instructions: String, prompt: String,
        allowed: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> String {
        guard allowed() else { throw CancellationError() }
        do {
            return try await withDeadline(ReplyLimits.notesDeadline, request(model, instructions, prompt, allowed))
        } catch CleanupError.badKey {
            rejectKey(model.item)
            throw CleanupError.badKey
        }
    }

    private func request(
        _ model: SummaryModel, _ instructions: String, _ prompt: String,
        _ allowed: @escaping @MainActor @Sendable () -> Bool
    ) throws -> @Sendable () async throws -> String {
        let providers = accounts.providers
        switch model {
        case .onThisMac: throw CleanupError.localUnavailable
        case .plan(let account, let id):
            let effort = CleanupProvider.openAI.summaryModel(id)?.reasoningEffort
            return {
                try await providers.planText(
                    id: account, model: id, instructions: instructions, prompt: prompt, effort: effort,
                    limits: .notes, allowed: allowed, firstText: {})
            }
        case .api(let provider, let id, let address):
            guard address == cleanup.address(for: provider), let server = CleanupSettings.server(at: address) else {
                throw CleanupError.badAddress
            }
            let key = account(model.item).flatMap(accounts.keys.key)
            guard key != nil || !cleanup.needsKey(for: provider) else {
                throw hasKey(model.item) ? CleanupError.badKey : .noKey
            }
            if provider.api == .anthropicMessages {
                guard let settings = provider.summaryModel(id) else { throw CleanupError.badModel }
                let client = AnthropicCleanup(model: settings, key: key ?? "", http: providers.http)
                return {
                    try await client.complete(
                        instructions: instructions, prompt: prompt, limits: .notes, firstText: {})
                }
            }
            var client = OpenAICompatibleCleanup(
                provider: provider, baseURL: server, model: id, key: key, http: providers.http)
            client.router = providers.router
            client.allowed = allowed
            return { [client] in
                try await client.complete(
                    instructions: instructions, prompt: prompt, effort: provider.summaryModel(id)?.reasoningEffort,
                    limits: .notes, firstText: {})
            }
        }
    }
}

/// A stream can keep trickling, so silence alone can't end it.
private func withDeadline(
    _ limit: Duration, _ work: @escaping @Sendable () async throws -> String
) async throws -> String {
    try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask(operation: work)
        group.addTask {
            try await Task.sleep(for: limit)
            throw CleanupError.timeout
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
