import Foundation
import MorseMeetings
import MorseModels
import Observation

/// One look at a meeting's page: the model lists it has asked for, and what it found to offer.
@MainActor @Observable public final class SummaryVisit {
    private var answer: (question: SummaryOffer.Question, offer: SummaryOffer?)?
    /// Each list's last request, and the credentials it went with.
    @ObservationIgnored private var requests: [ProviderConnection: (credentials: Int, task: Task<Void, Never>)] = [:]

    public init() {}

    /// Nil until `question` has been looked into, so what a button sends can't change under the pointer.
    public func offer(for question: SummaryOffer.Question?) -> SummaryOffer? {
        answer.flatMap { $0.question == question ? $0.offer : nil }
    }

    /// Loads the lists the page needs, then answers `question`. Nothing about the meeting goes with that.
    public func look(into question: SummaryOffer.Question?, _ settings: ProviderSettings, loading: Bool = true) async {
        if loading {
            // A plan's models are only known once its list loads, and "Write again with…" shows them all.
            for id in settings.accounts.chatGPTIDs where !Task.isCancelled { await load(.chatGPT(id), settings) }
            if question?.kind == .tryOne { await loadFirstRecommended(settings) }
        }
        guard let question, !Task.isCancelled else { return }
        answer = (question, settings.summaryOffer(question))
    }

    /// In the order `summaryOffer` looks, until one has a model to offer.
    private func loadFirstRecommended(_ settings: ProviderSettings) async {
        for item in settings.all where settings.recommendsSummaries(item) {
            if Task.isCancelled { return }
            if let source = settings.connection(item) { await load(source, settings) }
            if settings.recommendedSummary(from: item) != nil { return }
        }
    }

    /// Once a visit for the same credentials, even if it fails. Its own task, since the page looks again
    /// whenever a list arrives, and that mustn't drop a request already out.
    private func load(_ source: ProviderConnection, _ settings: ProviderSettings) async {
        let credentials = settings.credentialRevision
        if let request = requests[source], request.credentials == credentials { return await request.task.value }
        guard !settings.hasCatalog(source), settings.isReady(source.item) else { return }
        let task = Task { _ = try? await settings.load(source) }
        requests[source] = (credentials, task)
        await task.value
    }
}

extension ProviderSettings {
    fileprivate func isReady(_ item: ProviderItem) -> Bool {
        if case .api(let provider) = item { return canUse(provider) }
        return profile(item)?.status == .ready
    }

    /// What saying yes to an offer did.
    public enum Accepted {
        /// Its model is writing that meeting again. No setting changed.
        case rewriting(Task<Void, Never>)
        /// Its model writes future meetings.
        case keeping
    }

    /// Nil when it could do neither.
    public func accept(_ offer: SummaryOffer, for meeting: Meeting.ID, in notes: Meetings) -> Accepted? {
        switch offer.kind {
        case .tryOne: notes.rewrite(meeting, with: rewriteWriter(offer.model)).map(Accepted.rewriting)
        case .keep: selectSummary(offer.model) ? .keeping : nil
        }
    }

    /// Either no: neither is offered again.
    public func declineSummaryOffer() { summary.settle() }
}
