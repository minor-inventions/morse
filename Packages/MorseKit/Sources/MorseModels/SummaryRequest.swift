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
    /// Cleanup takes a 403 to mean the key is bad. An account can also have a good key and not be allowed a model.
    var forbiddenMeansBadKey = true

    package static let cleanup = ReplyLimits()
    /// Notes run to a page. A model can read and think about an hour-long call for a while before it starts.
    package static let notes = ReplyLimits(
        quiet: 180, tokens: 16_000, capsOpenAI: true, bytes: 200_000, forbiddenMeansBadKey: false)
    static let notesDeadline = Duration.seconds(600)
}

extension ProviderSettings {
    /// The model picked for new meetings.
    public var summaryModel: SummaryModel { summary.model }

    /// A server moved to another address isn't the one the user agreed to, even if it moves back.
    func checkSummaryServer() {
        if case .api(let provider, _, let address) = summary.model, address != cleanup.address(for: provider) {
            summary.use(.onThisMac)
        }
    }

    /// Signed out, or its key deleted, while this copy of Morse wasn't looking. Connecting again is a new decision.
    /// A Keychain that can't be read right now, or a plan that has lapsed, says neither.
    func checkSummaryAccount() {
        let item = summary.model.item
        let gone =
            switch summary.model {
            case .onThisMac: false
            case .plan(let id, _):
                accounts.keys.isMissing(ChatGPTAccounts.account(id)) || profile(item)?.status == .signedOut
            case .api(let provider, _, _):
                cleanup.needsKey(for: provider) && account(item).map(accounts.keys.isMissing) == true
            }
        if gone { summary.use(.onThisMac) }
    }

    public func canUseSummary(_ model: SummaryModel) -> Bool { reaches(model) && lists(model) }

    /// Its account or server is connected.
    private func reaches(_ model: SummaryModel) -> Bool {
        switch model {
        case .onThisMac: true
        case .plan: profile(model.item)?.status == .ready
        case .api(let provider, _, let address):
            address == cleanup.address(for: provider) && CleanupSettings.server(at: address) != nil
                && canUse(provider)
        }
    }

    /// Nothing says its account or server hasn't got it.
    private func lists(_ model: SummaryModel) -> Bool {
        let id = model.id
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let saved = summary.model == model ? id : ""
        switch model {
        case .onThisMac: return true
        case .plan(let account, _): return eligible(.chatGPT(account), id: id, for: .cleanup, saved: saved)
        case .api(let provider, _, _):
            // Anthropic's settings differ by model, so only the ones Morse knows.
            if provider.api == .anthropicMessages {
                return model.known != nil && catalogs[.api(provider)]?.contains(where: { $0.id == id }) != false
            }
            return eligible(.api(provider), id: id, for: .cleanup, saved: saved)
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
            // Once for the provider: OpenRouter lists hundreds, and this asks the Keychain.
            guard reaches(.api(provider, "", address: address)) else { return [] }
            var options =
                ProviderConnection.api(provider).requiresCatalog
                ? models(.api(provider), for: .cleanup).map { SummaryModel.api(provider, $0.id, address: address) }
                : provider.summaryModels.map { .api(provider, $0.id, address: address) }.filter(lists)
            // One the user typed, here or, for their own server, for cleanup.
            var typed: [SummaryModel] =
                provider.editableAddress ? [.api(provider, cleanup.model(for: provider), address: address)] : []
            if summaryModel.item == item { typed.append(summaryModel) }
            for model in typed where lists(model) && !options.contains(model) { options.insert(model, at: 0) }
            return options
        }
    }

    private func recommendedSummaryID(_ item: ProviderItem) -> String? {
        switch item {
        case .chatGPT: CleanupProvider.openAI.recommendedSummary?.id
        case .api(let provider): provider.recommendedSummary?.id
        case .claudeCLI, .onDevice: nil
        }
    }

    /// Morse has a model to recommend from `item`, if the account turns out to have it.
    public func recommendsSummaries(_ item: ProviderItem) -> Bool { recommendedSummaryID(item) != nil }

    /// The accounts whose loaded list has the model Morse recommends. Asks the Keychain nothing.
    public var listsWithRecommendedSummary: Set<ProviderConnection> {
        Set(
            catalogs.filter { source, models in
                recommendedSummaryID(source.item).map { id in models.contains { $0.id == id } } ?? false
            }.keys)
    }

    /// The one Morse recommends from `item`, once its own list says the account has it.
    public func recommendedSummary(from item: ProviderItem) -> SummaryModel? {
        guard let id = recommendedSummaryID(item), let source = connection(item),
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
        let (key, send) = try request(model, instructions, prompt) { [weak self] in
            allowed() && self?.canUseSummary(model) == true
        }
        do {
            return try await withDeadline(ReplyLimits.notesDeadline, send)
        } catch CleanupError.badKey {
            // The user may have replaced it, or moved the server, while the request was out.
            if reaches(model), account(model.item).flatMap(accounts.keys.key) == key { rejectKey(model.item) }
            throw CleanupError.badKey
        }
    }

    private func request(
        _ model: SummaryModel, _ instructions: String, _ prompt: String,
        _ allowed: @escaping @MainActor @Sendable () -> Bool
    ) throws -> (key: String?, send: @Sendable () async throws -> String) {
        let providers = accounts.providers
        switch model {
        case .onThisMac: throw CleanupError.localUnavailable
        case .plan(let account, let id):
            // Anything else wrong with the account, the request itself names.
            guard lists(model) || !reaches(model) else { throw CleanupError.badModel }
            let effort = model.known?.reasoningEffort
            return (
                nil,
                {
                    try await providers.planText(
                        id: account, model: id, instructions: instructions, prompt: prompt, effort: effort,
                        limits: .notes, allowed: allowed, firstText: {})
                }
            )
        case .api(let provider, let id, let address):
            guard address == cleanup.address(for: provider), let server = CleanupSettings.server(at: address) else {
                throw CleanupError.badAddress
            }
            guard canUse(provider) else { throw hasKey(model.item) ? CleanupError.badKey : .noKey }
            guard lists(model) else { throw CleanupError.badModel }
            let key = account(model.item).flatMap(accounts.keys.key)
            // The Keychain can say it has a key and still not give it.
            guard key?.isEmpty == false || !cleanup.needsKey(for: provider) else { throw CleanupError.noKey }
            let write: @Sendable () async throws -> String
            if provider.api == .anthropicMessages {
                guard let settings = model.known else { throw CleanupError.badModel }
                let client = AnthropicCleanup(model: settings, key: key ?? "", http: providers.http)
                write = {
                    try await client.complete(
                        instructions: instructions, prompt: prompt, limits: .notes, firstText: {})
                }
            } else {
                var client = OpenAICompatibleCleanup(
                    provider: provider, baseURL: server, model: id, key: key, http: providers.http)
                client.router = providers.router
                client.allowed = allowed
                let effort = model.known?.reasoningEffort
                write = { [client] in
                    try await client.complete(
                        instructions: instructions, prompt: prompt, effort: effort, limits: .notes, firstText: {})
                }
            }
            return (
                key,
                {
                    guard await allowed(), !Task.isCancelled else { throw CancellationError() }
                    return try await write()
                }
            )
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
