import Foundation
import MorseMeetings
import MorseModels
import MorseSpeech

/// What a meeting's page asks someone whose summaries are written on this Mac: to see how a provider they've
/// connected writes this one, then, once they have, whether to keep using it. Never both, and no longer once
/// they say no to either or pick a model themselves.
public struct SummaryOffer: Equatable, Sendable {
    /// Which of the two could show, and what the answer rests on. Reads no Keychain, so a view can ask on every
    /// redraw and call `summaryOffer` only when it changes.
    public struct Question: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case tryOne
            /// This model has just written this meeting again.
            case keep(SummaryModel)
        }
        let meeting: Meeting.ID
        public let kind: Kind
        let credentials: Int
        let lists: Set<ProviderConnection>
    }

    public let kind: Question.Kind
    public let model: SummaryModel
    public let title: String
    /// What is sent, and to whom.
    public let text: String
    public let accept: String
    public let decline: String
}

extension ProviderSettings {
    /// Nil when the page of `meeting` should ask nothing.
    public func summaryQuestion(for meeting: Meeting, in notes: Meetings) -> SummaryOffer.Question? {
        guard !summary.settled, summaryModel == .onThisMac, meeting.stage == .done, meeting.notes != nil,
            !meeting.transcript.isEmpty, meeting.fallback == nil, notes.rewriteProblem[meeting.id] == nil,
            notes.rewriting[meeting.id] == nil, !notes.isPending(meeting.id)
        else { return nil }
        let kind: SummaryOffer.Question.Kind
        if let model = notes.rewroteWith[meeting.id]?.model {
            kind = .keep(model)
        } else if meeting.writtenBy.map({ LocalTextModel.allCases.map(\.name).contains($0) }) ?? true {
            // Meetings from before Morse kept the name were all written on this Mac.
            kind = .tryOne
        } else {
            return nil
        }
        return .init(
            meeting: meeting.id, kind: kind, credentials: credentialRevision, lists: listsWithRecommendedSummary)
    }

    /// Asks the Keychain, so only when the question changes. Nil when nothing connected can be used now.
    public func summaryOffer(_ question: SummaryOffer.Question) -> SummaryOffer? {
        switch question.kind {
        case .tryOne:
            // ChatGPT comes first in `all`.
            guard let model = all.lazy.compactMap({ self.recommendedSummary(from: $0) }).first else { return nil }
            let name = label(.summary(model))
            return SummaryOffer(
                kind: question.kind, model: model, title: "See how \(service(model)) writes this one?",
                text: "This sends \(company(model)) this meeting’s text, with what everyone said and their names. "
                    + "The audio stays on this Mac." + account(model),
                accept: "Try \(name)", decline: "No thanks")
        case .keep(let model):
            guard canUseSummary(model) else { return nil }
            return SummaryOffer(
                kind: question.kind, model: model, title: "Use \(label(.summary(model))) for future meetings?",
                text: summaryConsent(model) + account(model),
                accept: "Use for future meetings", decline: "Keep using this Mac")
        }
    }

    /// Loads the model lists `summaryOffer` needs, in its order, until one has a model to offer. Nothing about
    /// the meeting goes with that.
    public func loadLists(for question: SummaryOffer.Question) async {
        guard question.kind == .tryOne else { return }
        for item in all where recommendsSummaries(item) {
            if let source = connection(item), !hasCatalog(source), isReady(item) { try? await load(source) }
            if Task.isCancelled || recommendedSummary(from: item) != nil { return }
        }
    }

    private func isReady(_ item: ProviderItem) -> Bool {
        if case .api(let provider) = item { return canUse(provider) }
        return profile(item)?.status == .ready
    }

    /// What picking `model` for every meeting sends, and to whom. Empty for this Mac.
    public func summaryConsent(_ model: SummaryModel) -> String {
        let sent =
            "the text of future meetings, including what other people said and their names. The audio stays on this Mac."
        var lines: [String] = []
        switch model {
        case .onThisMac: break
        case .plan:
            lines.append("Morse will send OpenAI \(sent) If OpenAI can’t write a summary, this Mac does.")
            lines.append("Meeting summaries use this ChatGPT plan or credits and stay out of your conversations.")
        case .api(let provider, _, _):
            let name = title(model.item)
            if cleanup.needsKey(for: provider) {
                let who = company(model)
                lines.append("Morse will send \(who) \(sent) If \(who) can’t write a summary, this Mac does.")
                lines.append("Meeting summaries use your saved key.")
            } else {
                lines.append("\(name) on this Mac will get \(sent)")
            }
            if let note = provider.note { lines.append(note) }
        }
        return lines.joined(separator: "\n\n")
    }

    private func service(_ model: SummaryModel) -> String { model.item.isChatGPT ? "ChatGPT" : company(model) }

    /// Who gets the text.
    private func company(_ model: SummaryModel) -> String {
        guard case .api(let provider, _, _) = model else { return "OpenAI" }
        return provider.editableAddress ? title(model.item) : provider.name
    }

    /// With two ChatGPT accounts, which.
    private func account(_ model: SummaryModel) -> String {
        guard accounts.chatGPTIDs.count > 1, let profile = profile(model.item) else { return "" }
        return " Uses ChatGPT account \(profile.label)."
    }
}
