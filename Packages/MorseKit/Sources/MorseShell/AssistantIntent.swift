import Foundation
import MorseDo
import MorseModels
import MorseSearch
import Synchronization

/// Shared policy for typed and spoken requests. The local classifier can see
/// one recent user request. It has no tools, model replies or observations.
public enum AssistantIntent: String, Equatable, Sendable {
    case local, answer, followUp, review, act, continueAction, draw, edit, clarify

    public enum Context: String, Sendable {
        case fresh = "no recent conversation"
        case conversation = "recent conversation"
        case drawing = "editable picture"
        case expired = "expired picture"

        public init(history: [RecentDictations.Entry], request: String? = nil, now: Date = .now) {
            switch VisualRoute.context(history: history, request: request, now: now) {
            case .drawing: self = .drawing
            case .ambiguous: self = .expired
            case .fresh:
                let last = history.first(where: \.isAssistant)
                self = last.map { Chat.answerable($0, now: now) } == true ? .conversation : .fresh
            }
        }

        public var visual: IntentPrior.Context {
            switch self {
            case .fresh, .conversation: .fresh
            case .drawing: .drawing
            case .expired: .ambiguous
            }
        }
    }

    /// Loads the fast classifier in the background once a request looks likely. Never at launch.
    public static func getReady() {
        Task.detached(priority: .utility) { await IntentClassifier.shared.load() }
    }

    /// Keep explicit edits on the active canvas. Only the current request can
    /// supply a destination outside chat, even if a drawing mentions an app.
    public static func canvasEdit(_ text: String, nodeIDs: [String]) -> Bool {
        guard IntentPrior.surface(text) == nil, !IntentPrior.blocked(text) else { return false }
        let request = IntentPrior.normalized(text)
        if request.hasPrefix("highlight ") || IntentPrior.exploresDrawing(request) { return true }
        if let match = request.firstMatch(of: Patterns.whatIf),
            nodeIDs.contains(where: { $0.lowercased() == match.1 })
        {
            return true
        }
        return IntentPrior.creationDestination(text) == .chat
            && request.contains(Patterns.makeDrawing)
    }

    public static func referencesDrawing(_ text: String) -> Bool {
        let words = IntentPrior.normalized(text)
        return words.contains(Patterns.drawing)
            || words.contains(Patterns.goesOn)
    }

    /// The local classifier can take "come up with a name" for a drawing. When the user's own words
    /// name nothing visual, the text model decides, since it can answer, draw or do both.
    public func leavingDrawingToModel(_ text: String, planner: any Planner) -> Self {
        guard self == .draw, Self.direct(text, context: .fresh, entry: .chat) != .draw,
            AssistantReply.mayDraw(text, planner: planner),
            !text.lowercased().contains(Patterns.visual)
        else { return self }
        return .answer
    }

    /// A request to produce content can start a new turn while a background
    /// task is running. Never pass it to the driver as free-form corrections.
    public static func startsContentTurn(_ text: String) -> Bool {
        startsContentTurn(text, prior: IntentPrior.choose(text, context: .fresh, entry: .chat))
    }

    static func startsContentTurn(_ text: String, prior: IntentPrior) -> Bool {
        if IntentPrior.normalized(text).contains(Patterns.length) {
            return false
        }
        return IntentPrior.creationDestination(text) != nil || prior == .draw
            || (prior == .edit && IntentPrior.exploresDrawing(IntentPrior.normalized(text)))
    }

    /// Control events and explicitly local operations already have a destination.
    public static func direct(_ text: String, context: Context, entry: IntentPrior.Entry) -> Self? {
        direct(text, context: context, prior: IntentPrior.choose(text, context: context.visual, entry: entry))
    }

    static func direct(_ text: String, context: Context, prior route: IntentPrior) -> Self? {
        if QuickCommand.reference(IntentPrior.normalized(text)) != nil { return .clarify }
        if BrowserShortcut.parse(text) != nil { return .act }
        if FileRequest.parse(text) != nil { return .local }
        // Check before parsing "make" as creation and "in" as a workspace delimiter.
        if context.visual == .fresh, SettingReview.matches(text) { return .review }
        if case .candidate = IntentPrior.creationDestination(text) { return nil }
        if VisualLesson.Command.parse(text, active: false) == .restart { return nil }
        if route == .edit, canvasEdit(text, nodeIDs: []) { return .edit }
        if route == .draw {
            if VisualRoute.lessonRequested(text) { return .draw }
            // Explanations may discuss visuals without asking for one.
            if text.lowercased().contains(Patterns.explains) { return nil }
            return .draw
        }
        if IntentPrior.isScreenReview(text) { return .review }
        // The calendar answers on the Mac, through the agent's calendar lines, not a text reply.
        if CalendarQuestion.asks(text), CalendarQuestion.line(text) != nil { return .act }
        if CalendarQuestion.changes(text) || CalendarQuestion.undoes(text) { return .act }
        if route != .guide, !IntentPrior.normalized(text).hasPrefix("show me "), QuickCommand.parse(text) != nil {
            return .local
        }
        // A single imperative input command is already unambiguous. Preserve
        // its payload verbatim even when it contains conversational text.
        if ActionEvidence(text).referencesReply { return context == .conversation ? nil : .clarify }
        if route == .act, NamedPress.requested(text) {
            return .act
        }
        if route == .act, text.lowercased().contains(Patterns.inputs) { return .act }
        if IntentPrior.blocked(text) && IntentPrior.surface(text) != nil && route == .clarify { return .clarify }
        return nil
    }

    public static func route(
        _ text: String, context: Context, entry: IntentPrior.Entry, previous: String? = nil,
        engine: (any LocalTextEngine)? = nil,
        applicationExists: @escaping @Sendable (String) async -> Bool = {
            await MacWorkspace().application(named: $0) != nil
        }
    ) async -> Self {
        await route(
            text, context: context, entry: entry, previous: previous, specialist: .shared,
            engine: engine, applicationExists: applicationExists)
    }

    static func route(
        _ text: String, context: Context, entry: IntentPrior.Entry, previous: String? = nil,
        specialist: IntentClassifier?, engine: (any LocalTextEngine)?,
        applicationExists: @escaping @Sendable (String) async -> Bool = {
            await MacWorkspace().application(named: $0) != nil
        }
    ) async -> Self {
        guard !Task.isCancelled else { return .clarify }
        let prior = IntentPrior.choose(text, context: context.visual, entry: entry)
        if let known = direct(text, context: context, prior: prior) { return known }
        return await classify(
            text, context: context, entry: entry, previous: previous, prior: prior, specialist: specialist,
            engine: engine, applicationExists: applicationExists)
    }

    /// `checking` hears that the slow on-device model is about to be asked, with every route its answer
    /// could still give, listed only when someone is listening. It isn't called for the checks that can
    /// only allow or refuse a Mac task.
    static func classify(
        _ text: String, context: Context, entry: IntentPrior.Entry, previous: String?, prior: IntentPrior,
        specialist: IntentClassifier?, engine: (any LocalTextEngine)?,
        applicationExists: @escaping @Sendable (String) async -> Bool,
        checking: (@Sendable (Set<Self>) -> Void)? = nil
    ) async -> Self {
        guard !Task.isCancelled else { return .clarify }
        let destination = IntentPrior.creationDestination(text)
        let verifying = Mutex(false)
        // Out of time, failed or cancelled, any check but an operation's ends in one of these.
        @Sendable func possible(_ answers: Set<Self>) -> Set<Self> {
            answers.union([.clarify, fallback(text, context: context, prior: prior, verifying: false)])
        }
        let result: Self? =
            text.utf8.count <= 4096
            ? await TaskIntent.bounded(.seconds(3)) {
                let checked: IntentPrior.CreationDestination?
                if case .candidate(let name) = destination {
                    if await applicationExists(name) {
                        checked = .application(name)
                    } else {
                        if prior == .draw { return .draw }
                        checked = .chat
                    }
                } else {
                    checked = destination
                }
                let action = ActionEvidence(text)
                let scope = action.scoped
                if let scope, !(await applicationExists(scope.application)) { return .clarify }
                try Task.checkCancellation()
                // The fast classifier sees just the current message and conversation kind.
                // Never grant a capability based on confidence alone. A disagreement
                // with the local destination check falls back to the existing classifier.
                if let specialist, let estimate = try? await specialist.predict(text, context: context),
                    let label = estimate.accepted
                {
                    if let scope {
                        return scopedRoute(label, instruction: scope.instruction, entry: entry)
                    }
                    let route = resolve(label, text: text, context: context, prior: prior, destination: checked)
                    // The Mac expert only resolves blocked operations. It cannot
                    // replace an answer, initiate observation or choose an app.
                    if route == .clarify, label == .act, checked == nil,
                        prior == .clarify || prior == .act || prior == .local,
                        action.canReconsider
                    {
                        verifying.withLock { $0 = true }
                        return await verifyTask(text, engine: engine)
                    }
                    // A standalone answer cannot see an explicitly referenced
                    // live surface. Ask the local fallback to resolve that conflict.
                    if route == .answer, IntentPrior.surface(text) != nil, !IntentPrior.blocked(text) {
                        async let told: Void? = checking?(
                            possible([
                                .answer,
                                resolve(
                                    .inspectComputer, text: text, context: context, prior: prior,
                                    destination: checked),
                            ]))
                        let second = try? await TaskIntent.predict(
                            text, context: context, previous: previous, engine: engine, destination: checked)
                        await told
                        guard second == .inspectComputer else { return .answer }
                        return resolve(second, text: text, context: context, prior: prior, destination: checked)
                    }
                    // A comparative question can depend on earlier options.
                    // Limit the second opinion to text-only outcomes.
                    if route == .answer, context == .conversation, previous != nil,
                        text.lowercased().contains(Patterns.comparative)
                    {
                        async let told: Void? = checking?(possible([.answer, .followUp]))
                        let second = try? await TaskIntent.predict(
                            text, context: context, previous: previous, engine: engine, destination: .chat)
                        await told
                        return second == .followUp ? .followUp : .answer
                    }
                    // If the request lacks permission for input, a second model
                    // cannot supply it. Keep that refusal local.
                    if route != .clarify || [.unclear, .mixed, .act, .continueAction].contains(label) { return route }
                }
                try Task.checkCancellation()
                // Alongside the check: working this out takes long enough to delay it.
                async let told: Void = {
                    guard let checking, scope == nil else { return }
                    let labels: [TaskIntent?] = TaskIntent.allCases + [nil]
                    let answers = labels.map {
                        resolve($0, text: text, context: context, prior: prior, destination: checked)
                    }
                    checking(possible(Set(answers)))
                }()
                let prediction = try await TaskIntent.predict(
                    text, context: context, previous: previous, engine: engine, destination: checked)
                await told
                if let scope { return scopedRoute(prediction, instruction: scope.instruction, entry: entry) }
                return resolve(prediction, text: text, context: context, prior: prior, destination: checked)
            } : nil
        guard !Task.isCancelled else { return .clarify }
        if let result { return result }
        return fallback(text, context: context, prior: prior, verifying: verifying.withLock { $0 })
    }

    static func fallback(_ text: String, context: Context, prior: IntentPrior, verifying: Bool) -> Self {
        // Once an operation is being verified, a deadline cannot turn it into a screen read.
        if verifying { return .clarify }
        let evidence = ActionEvidence(text)
        if evidence.scoped != nil || (evidence.canReconsider && prior == .clarify) { return .clarify }
        return resolve(nil, text: text, context: context, prior: prior)
    }

    private static func verifyTask(_ text: String, engine: (any LocalTextEngine)?) async -> Self {
        guard let fresh = try? await IntentClassifier.macTask.predict(text, context: .fresh),
            fresh.accepted == .act, !Task.isCancelled
        else { return .clarify }
        let confirmation = try? await TaskIntent.predict(
            text, context: .fresh, engine: engine, destination: nil, verifyOperation: true)
        return confirmation == .act ? .act : .clarify
    }

    // A verified workspace supplies the target, never the verb or permission.
    private static func scopedRoute(_ label: TaskIntent?, instruction: String, entry: IntentPrior.Entry) -> Self {
        if label == .answer { return .answer }
        guard label == .act, !IntentPrior.blocked(instruction),
            IntentPrior.creationDestination(instruction) == nil,
            !instruction.contains(Patterns.chained),
            !ActionEvidence(instruction).referencesReply
        else { return .clarify }
        let prior = IntentPrior.choose(instruction, context: .fresh, entry: entry)
        return ActionEvidence(instruction).permitsInput(prior: prior) ? .act : .clarify
    }

    static func resolve(_ label: TaskIntent?, text: String, context: Context, prior: IntentPrior) -> Self {
        resolve(label, text: text, context: context, prior: prior, destination: IntentPrior.creationDestination(text))
    }

    private static func resolve(
        _ label: TaskIntent?, text: String, context: Context, prior: IntentPrior,
        destination: IntentPrior.CreationDestination?
    ) -> Self {
        if destination == .ambiguous { return .clarify }
        if case .candidate = destination { return .clarify }
        if case .application = destination {
            // The user must name a workspace AND the classifier must agree.
            return label == .createInApp ? .act : .clarify
        }
        if IntentPrior.comparesDrawing(text) {
            return context == .drawing && label == .inspectComputer && !IntentPrior.blocked(text) ? .review : .clarify
        }
        let target = IntentPrior.surface(text)
        let blocked = IntentPrior.blocked(text)
        // Quoted commands and negations can be discussed in plain text.
        // An old drawing must not block an independent, tool-free answer.
        if label == .answer && target == nil { return .answer }
        if prior == .clarify && blocked { return .clarify }
        if target != nil && blocked && text.lowercased().contains(Patterns.negated) {
            return .clarify
        }
        let words = text.lowercased()
        let pointsAtUI =
            prior == .guide
            && words.contains(Patterns.pointsAtUI)
        let visible = target != nil || pointsAtUI
        let action = ActionEvidence(text)
        if destination == .chat {
            switch label {
            case .act, .continueAction, .createInApp, .inspectComputer: return .clarify
            case nil:
                if prior == .draw { return .draw }
                if prior == .edit { return .edit }
                return .clarify
            default: break
            }
        }
        switch label {
        case .answer: return .answer
        case .followUp: return context == .fresh ? .clarify : .followUp
        case .inspectComputer:
            guard visible else { return .clarify }
            guard !blocked || (pointsAtUI && words.hasPrefix("where")) else { return .clarify }
            return .review
        case .act, .continueAction:
            guard action.permitsInput(prior: prior) else { return .clarify }
            if label == .continueAction || action.referencesReply {
                return context == .conversation ? .continueAction : .clarify
            }
            return .act
        case .editPicture:
            return context == .drawing && target == nil ? .edit : .clarify
        case .createPicture: return target == nil ? .draw : .clarify
        case .createInApp: return .clarify
        case .mixed, .unclear: return .clarify
        case nil:
            // Keep explicit operations usable on Macs with no local model.
            if prior == .edit { return .edit }
            if visible && !blocked { return .review }
            if prior == .act && action.permitsInput(prior: prior) && !action.referencesReply
                && !words.contains(Patterns.hesitates)
            {
                return .act
            }
            return prior == .act && target == nil ? .answer : .clarify
        }
    }
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let whatIf = /^what (?:if|happens if) (\w+)\b/
    nonisolated(unsafe) static let makeDrawing = /^make (?:the|this) (?:drawing|diagram|visual)\s/
    nonisolated(unsafe) static let drawing =
        /\b(?:drawing|diagram|illustration|animation|you drew|lesson|that one|other side|which part)\b/
    nonisolated(unsafe) static let goesOn = /^(?:wait|pause|hold on|go on|say more|and then|why is that)\b/
    nonisolated(unsafe) static let visual =
        /\b(?:draw|sketch|diagram|chart|graph|plot|visual|picture|image|illustrat|animat|poster|logo|icon|3d|map|model|simulat|interactive|slider)/
    nonisolated(unsafe) static let length = /^make (?:it|that|this) (?:shorter|longer)[.!?]?$/
    nonisolated(unsafe) static let explains = /^(?:explain|compare|help|teach)\b/
    nonisolated(unsafe) static let inputs = /^(?:click|press|paste|type|insert|scroll)\s+/
    nonisolated(unsafe) static let comparative = /\b(?:that|those|these|which|either)\b/
    nonisolated(unsafe) static let chained =
        /\b(?:and|or|if|it|this|that|those|them|previous|above|again)\b|[;:?]/
    nonisolated(unsafe) static let negated = /\b(?:not|never|don['’]?t|stop|leave|avoid)\b/
    nonisolated(unsafe) static let pointsAtUI =
        /\b(?:button|menu|sidebar|toolbar|tab|icon|dialog|control|checkbox|click)\b/
    nonisolated(unsafe) static let hesitates = /^(?:um|uh|okay|ok|hey morse)[, ]/
}
