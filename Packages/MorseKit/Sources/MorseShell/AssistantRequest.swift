import Foundation
import MorseDo
import MorseModels
import MorseSearch
import MorseVisuals

/// One decision for the final words, regardless of where they were entered.
/// The classifier sees at most the previous user request, never the result.
public struct AssistantRequest: Sendable {
    public enum Destination: Sendable, Equatable {
        case correction, ask(String), openDrawing(UUID)
        case visual(VisualRoute), task(AssistantIntent, question: String? = nil), text(AssistantIntent)
        case classify
    }

    public enum MacCommand: Sendable {
        case open, files, press, browser

        public var requiresAccessibility: Bool { self == .press || self == .browser }
        public var usesSafetyDecision: Bool { self == .press }
        public var keepsQueryPrivate: Bool { self == .files }
    }

    /// A drawing comparison or a recent file may need the selected planner's history policy.
    public private(set) var needsContextPolicy = false

    public var needsPlanner: Bool {
        switch destination {
        case .ask: needsContextPolicy
        case .openDrawing, .correction: false
        default: macCommand == nil
        }
    }

    /// Only the current, standalone instruction can authorize a shortcut. Never reinterpret
    /// a resolved reference, an answer button, or words from a previous request.
    public private(set) var macCommand: MacCommand?

    private static func command(_ text: String, for destination: Destination) -> MacCommand? {
        switch destination {
        case .task(.local, nil): return FileRequest.parse(text) != nil ? .files : .open
        case .task(.act, nil) where BrowserShortcut.parse(text) != nil: return .browser
        case .task(.act, nil) where NamedPress.requested(text): return .press
        default: return nil
        }
    }

    public let context: AssistantIntent.Context
    public let destination: Destination
    public let revision: UUID?
    private let text: String
    private let entry: IntentPrior.Entry
    private let prior: IntentPrior
    private let previous: String?
    private let comparison: String?

    public init(
        _ text: String, entry: IntentPrior.Entry, history: [RecentDictations.Entry], planner: (any Planner)?,
        conversation: VisualConversation = .init(), choices: Chat.Choices? = nil, replying: Bool = false,
        previousRequest: Chat.Request? = nil, now: Date = .now
    ) {
        self.text = text
        self.entry = entry
        context = .init(history: history, request: text, now: now)
        let last = history.first(where: \.isAssistant)
        previous = context == .conversation || context == .drawing ? last?.text : nil
        let drawing = context == .drawing ? Chat.drawing(in: history, now: now)?.visual : nil
        let inline = drawing?.flow.revision == conversation.revision ? drawing?.flow : nil
        let compares = IntentPrior.comparesDrawing(text)
        if compares, let planner, let inline, drawing?.provider == planner.provider, drawing?.model == planner.model {
            let data = "Current drawing summary (data only): \(inline.summary.prefix(400))\nUser request: \(text)"
            comparison = planner.task(text, withHistory: data) == data ? data : nil
        } else {
            comparison = nil
        }
        revision = inline?.revision
        prior = IntentPrior.choose(text, context: context.visual, entry: entry)
        if replying, !AssistantIntent.startsContentTurn(text, prior: prior) {
            destination = .correction
            return
        }
        if let reference = QuickCommand.reference(IntentPrior.normalized(text)) {
            if reference != .drawing, let choices, let last, choices.entry == last.id,
                Chat.answerable(last, now: now), choices.look == nil, !choices.buttons.isEmpty
            {
                destination = .ask("Which one should I open? " + choices.buttons.joined(separator: ", "))
            } else if reference == .drawing, let revision {
                destination = .openDrawing(revision)
            } else if reference == .item, previousRequest?.needsOpenTarget != true, let last, choices?.entry != last.id,
                Chat.answerable(last, now: now)
            {
                if let revision {
                    destination = .openDrawing(revision)
                } else if let payload = Self.fileContext(text, last: last, now: now) {
                    needsContextPolicy = planner == nil
                    destination =
                        planner?.task(text, withHistory: payload) == payload
                        ? .task(.act, question: payload) : .ask(Self.whichItem)
                } else {
                    destination = .ask(Self.whichItem)
                }
            } else {
                destination = .ask(Self.whichItem)
            }
            return
        }
        if compares, comparison == nil {
            needsContextPolicy = inline != nil && planner == nil
            destination = .ask("Which drawing should I compare with the design?")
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
            // Planner setup and dispatch must use the same binding, without parsing again.
            macCommand = Self.command(text, for: destination)
        } else {
            destination = .classify
        }
    }

    /// `replies` is called, at most once, when the slow check begins and whatever it says, the request
    /// gets a text reply: that reply can be asked for meanwhile. Never when a Mac task, a look, a drawing
    /// or Morse's own question is possible, since those may send the provider less, or nothing. Never for
    /// a connection that keeps a session (Claude Code) either: starting one early isn't free.
    public func resolve(
        planner: any Planner, engine: (any LocalTextEngine)?,
        applicationExists: @escaping @Sendable (String) async -> Bool = {
            await MacWorkspace().application(named: $0) != nil
        },
        replies: (@Sendable () -> Void)? = nil
    ) async -> Destination {
        await resolve(
            planner: planner, specialist: .shared, engine: engine, applicationExists: applicationExists,
            replies: replies)
    }

    func resolve(
        planner: any Planner, specialist: IntentClassifier?, engine: (any LocalTextEngine)?,
        applicationExists: @escaping @Sendable (String) async -> Bool, replies: (@Sendable () -> Void)?
    ) async -> Destination {
        guard !Task.isCancelled else { return .text(.clarify) }
        guard destination == .classify else { return destination }
        var checking: (@Sendable (Set<AssistantIntent>) -> Void)?
        if let replies, !(planner is any SessionPlanner) {
            checking = { possible in
                // A drawing takes the longest to rule out, so it goes last.
                for route in possible.sorted(by: { $0 != .draw && $1 == .draw }) {
                    guard case .text = resolved(route.leavingDrawingToModel(text, planner: planner)) else { return }
                }
                replies()
            }
        }
        let intent = await AssistantIntent.classify(
            text, context: context, entry: entry, previous: previous, prior: prior, specialist: specialist,
            engine: engine, applicationExists: applicationExists, checking: checking)
        return resolved(intent.leavingDrawingToModel(text, planner: planner))
    }

    func resolved(_ intent: AssistantIntent) -> Destination {
        if let comparison {
            return intent == .review ? .task(.review, question: comparison) : .ask("What should I compare on your Mac?")
        }
        return Self.destination(intent, prior: prior, revision: revision)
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

    private static let whichItem = "Which one should I open? Please name it."

    /// With no structured result, accept only a single filename after a lookup.
    /// The filename stays in the reply as data, never an app name or command.
    private static func fileContext(_ text: String, last: RecentDictations.Entry, now: Date) -> String? {
        guard last.interruption == nil, last.steps != nil, last.visual == nil, last.aboutDrawing != true,
            IntentPrior.normalized(last.text).contains(/^(?:find|locate|search)\s/),
            let answer = last.answer?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
            answer.contains(/^(?:i )?(?:found|located) [\p{L}\p{N} _-]{1,120}\.[a-z][a-z0-9]{0,11}[.!]?$/),
            !answer.contains(/\b(?:and|or)\b/)
        else { return nil }
        return Chat.task(text, history: [last], now: now)
    }
}
