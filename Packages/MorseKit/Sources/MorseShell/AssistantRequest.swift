import Foundation
import MorseDo
import MorseModels
import MorseVisuals

/// One decision for the final words, regardless of where they were entered.
/// The classifier sees at most the previous user request, never the result.
public struct AssistantRequest: Sendable {
    public enum Destination: Sendable, Equatable {
        case correction, ask(String), openDrawing(UUID)
        case visual(VisualRoute), task(AssistantIntent), text(AssistantIntent)
        case classify
    }

    public let context: AssistantIntent.Context
    public let destination: Destination
    public let revision: UUID?
    private let text: String
    private let entry: IntentPrior.Entry
    private let prior: IntentPrior
    private let previous: String?

    public init(
        _ text: String, entry: IntentPrior.Entry, history: [RecentDictations.Entry], planner: any Planner,
        conversation: VisualConversation = .init(), choices: Chat.Choices? = nil, replying: Bool = false,
        afterFileSearch: Bool = false, now: Date = .now
    ) {
        self.text = text
        self.entry = entry
        context = .init(history: history, request: text, now: now)
        let last = history.first(where: \.isAssistant)
        previous = context == .conversation || context == .drawing ? last?.text : nil
        let drawing = context == .drawing ? Chat.drawing(in: history, now: now)?.visual.flow : nil
        let inline = drawing?.revision == conversation.revision ? drawing : nil
        revision = inline?.revision
        prior = IntentPrior.choose(text, context: context.visual, entry: entry)
        if replying, !AssistantIntent.startsContentTurn(text, prior: prior) {
            destination = .correction
            return
        }
        if let reference = QuickCommand.reference(IntentPrior.normalized(text)) {
            if afterFileSearch, reference != .drawing {
                destination = .ask("Choose the result in the file search window.")
            } else if let revision, reference != .qualified {
                destination = .openDrawing(revision)
            } else if reference == .item, context == .conversation, let last,
                choices?.entry != last.id, Self.hasSingleResult(last),
                planner.task(text, withHistory: text + " context") != text
            {
                destination = .task(.continueAction)
            } else {
                destination = .ask("Which one should I open? Please name it.")
            }
            return
        }
        let direct = AssistantIntent.direct(text, context: context, prior: prior)
        if prior == .edit, let inline, AssistantIntent.canvasEdit(text, nodeIDs: inline.nodes.map(\.id)) {
            destination = .visual(.edit)
        } else if prior == .explain, direct == nil, let inline,
            AssistantIntent.referencesDrawing(text)
                || VisualGuide.subject(in: inline, question: text, previous: conversation.topic) != nil
        {
            destination = .visual(.explain)
        } else if let direct {
            destination = Self.destination(direct, prior: prior, revision: revision)
        } else {
            destination = .classify
        }
    }

    public func resolve(
        planner: any Planner, engine: (any LocalTextEngine)?,
        applicationExists: @escaping @Sendable (String) async -> Bool = {
            await MacWorkspace().application(named: $0) != nil
        }
    ) async -> Destination {
        guard !Task.isCancelled else { return .text(.clarify) }
        guard destination == .classify else { return destination }
        let intent = await AssistantIntent.classify(
            text, context: context, entry: entry, previous: previous, prior: prior, specialist: .shared,
            engine: engine, applicationExists: applicationExists)
        return Self.destination(intent.leavingDrawingToModel(text, planner: planner), prior: prior, revision: revision)
    }

    private static func destination(_ intent: AssistantIntent, prior: IntentPrior, revision: UUID?) -> Destination {
        switch intent {
        case .local, .review, .act, .continueAction: return .task(intent)
        case .draw: return .visual(.draw)
        case .edit: return revision == nil ? .ask("Which drawing should I edit?") : .visual(.edit)
        case .followUp where prior == .explain && revision != nil: return .visual(.explain)
        case .answer, .followUp, .clarify: return .text(intent)
        }
    }

    /// Planner replies are prose, not executable targets. Only carry a single
    /// positive lookup result, as data, through the normal gated task path.
    private static func hasSingleResult(_ last: RecentDictations.Entry) -> Bool {
        guard last.interruption == nil, last.steps != nil, last.visual == nil, last.aboutDrawing != true,
            let answer = last.answer?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
            !answer.contains(
                /[\n?,;•]|\b(?:and|or|both|multiple|several|two|three|nothing|none|no|results|matches|files)\b/),
            !answer.contains(/\b[2-9]\d*\s|[.!]\s|[&|]/)
        else { return false }
        return answer.contains(/^(?:i )?(?:found|located|opened) \S/)
    }

    public static func task(
        _ text: String, history: [RecentDictations.Entry], fromReply: Bool = false, now: Date = .now
    ) -> String {
        if !fromReply, QuickCommand.reference(IntentPrior.normalized(text)) != nil {
            guard let last = history.first(where: \.isAssistant), hasSingleResult(last) else { return text }
            return Chat.task(text, history: [last], now: now)
        }
        return Chat.task(text, history: history, fromReply: fromReply, now: now)
    }
}
