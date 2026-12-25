import Foundation
import MorseContext
import MorseDo
import MorseModels
import MorseSearch
import MorseShell
import MorseVisuals

extension DoCoordinator {
    static func singleRequest(
        _ task: String, answering: Bool, fromReply: Bool = false, planner: any Planner,
        history: @autoclosure () -> [RecentDictations.Entry]
    ) -> (text: String, local: Bool) {
        if !answering {
            if FileRequest.parse(task) != nil { return (task, true) }
            if QuickCommand.parse(task) != nil { return (task, false) }
        }
        return (planner.task(task, withHistory: Chat.task(task, history: history(), fromReply: fromReply)), false)
    }

    /// The calendar for a request: none with `just do-suite --screen-only`, which measures the
    /// same tasks on screen, for that launch only.
    var appCalendar: CalendarDesk? {
        #if DEBUG || LIVE_TEST
            if model?.liveTestAlone == true { return nil }
        #endif
        // A launch argument arrives as the text "NO", which only `bool(forKey:)` reads.
        let settings = AppDefaults.shared
        return settings.object(forKey: "doAppControls") == nil || settings.bool(forKey: "doAppControls")
            ? calendar : nil
    }

    /// Gmail in the browser for a request, unless app controls are off for this launch. The Mail
    /// app open means it holds the user's mail: Gmail then only when the request names it.
    var appGmail: GmailUse? {
        appCalendar == nil ? nil : GmailUse.current()
    }

    /// The active canvas already had a chance to consume a control command.
    func routeRequest(
        _ text: String, fromChat: Bool, model: AppModel, planner: any Planner,
        released: ContinuousClock.Instant, allowed: @escaping @MainActor () -> Bool
    ) -> Bool {
        let history = model.recent
        let context = VisualRoute.context(history: history.entries, request: text)
        let last = Chat.drawing(in: history.entries)?.visual
        let inline = context == .drawing && last?.flow.revision == editableRevision ? last?.flow : nil
        let state = AssistantIntent.Context(history: history.entries, request: text)
        let entry: IntentPrior.Entry = fromChat ? .chat : .shortcut
        let direct = AssistantIntent.direct(text, context: state, entry: entry)
        if direct == .local || direct == .review || direct == .act, let direct {
            start(
                text, released: released, fromChat: fromChat,
                resolved: RequestRoute(direct, context: state, fromChat: fromChat))
            return true
        }
        let original = VisualRoute.choose(text, context: context, entry: fromChat ? .chat : .shortcut)
        if original == .edit, let inline, AssistantIntent.canvasEdit(text, nodeIDs: inline.nodes.map(\.id)) {
            return renderVisual(
                text, fromChat: fromChat, model: model, planner: planner,
                route: .edit, decision: RequestRoute(AssistantIntent.edit, context: state, fromChat: fromChat),
                allowed: allowed)
        }
        if direct == .draw
            || (original == .explain && inline != nil && IntentPrior.surface(text) == nil && direct == nil
                && (AssistantIntent.referencesDrawing(text)
                    || (fromChat
                        && inline.map {
                            VisualGuide.subject(in: $0, question: text, previous: conversation.topic) != nil
                        } == true)))
        {
            let route: VisualRoute = direct == .draw ? .draw : .explain
            return renderVisual(
                text, fromChat: fromChat, model: model, planner: planner,
                route: route, decision: RequestRoute(route, context: context, fromChat: fromChat), allowed: allowed)
        }
        let requestedDrive = drive
        drive = false
        guard let run = begin(.text, text, model: model) else { return false }
        let generation = model.assistant.selectionRevision
        session.answer(text) { [weak self, weak model] in
            guard let self, let model else { return "Stopped" }
            var intent: AssistantIntent
            if let direct {
                intent = direct
            } else {
                intent = await AssistantIntent.route(
                    text, context: state, entry: entry,
                    previous: state == .conversation || state == .drawing
                        ? history.entries.first(where: \.isAssistant)?.text : nil,
                    engine: model.intentEngine)
                if fromChat { intent = intent.leavingDrawingToModel(text, planner: planner) }
            }
            guard !Task.isCancelled, model.assistant.selectionRevision == generation,
                model.recent.entries.first(where: \.isAssistant)?.id == history.entries.first(where: \.isAssistant)?.id
            else { return Self.unanswered }
            let decision = RequestRoute(intent, context: state, fromChat: fromChat)
            request?.note(route: decision, run: run)
            switch intent {
            case .local, .review, .act, .continueAction:
                guard allowed() else { return VisualSession.withheld }
                drive = requestedDrive
                start(text, released: released, fromChat: fromChat, resolved: decision, handing: run)
                return "Stopped"
            case .answer, .followUp, .clarify:
                if intent == .followUp && original == .explain && inline != nil {
                    return handoff(.explain, decision)
                }
                guard allowed() else { return VisualSession.withheld }
                let exchange: AssistantReply.Exchange
                do {
                    exchange = try await AssistantReply.converse(
                        text, planner: planner, history: history.entries, memory: model.memory(spoken: !fromChat),
                        apps: await knownApps.names(), mayDraw: fromChat, spoken: !fromChat)
                } catch { return Self.unanswered }
                guard !Task.isCancelled, model.assistant.selectionRevision == generation, allowed() else {
                    return Self.unanswered
                }
                // A standalone question stays one when it turns into a look.
                let followsUp = intent != .answer && state == .conversation
                var offers = Offers()
                if !exchange.change.isEmpty || exchange.recalled > 0 {
                    offers.memory = (exchange.change, exchange.recalled)
                }
                switch exchange.reply {
                case .text(let words), .illustrated(let words, _): liveTrace()?.answered(words)
                case .offerLook: liveTrace()?.answered(AssistantReply.offer)
                case .offerAct: liveTrace()?.answered(AssistantReply.actOffer)
                default: break
                }
                switch exchange.reply {
                case .text(let answer):
                    request?.note(startsTask: intent == .answer, run: run)
                    return answered(answer, wants: offers, run: run, planner: planner, allowed: allowed)
                case .illustrated(let answer, let drawing):
                    request?.note(startsTask: intent == .answer, run: run)
                    offers.drawing = drawing
                    return answered(answer, wants: offers, run: run, planner: planner, allowed: allowed)
                case .offerLook:
                    request?.note(startsTask: !followsUp, run: run)
                    offers.look = .init(question: text, before: intent)
                    return answered(
                        AssistantReply.offer, wants: offers, run: run, planner: planner, allowed: allowed)
                case .offerAct:
                    // The click needs what came before: "the second one" says nothing by itself.
                    request?.note(startsTask: !Chat.goesOn(history.entries), run: run)
                    offers.look = .init(question: text, before: intent, acts: true)
                    return answered(
                        AssistantReply.actOffer, wants: offers, run: run, planner: planner, allowed: allowed)
                case .act:
                    drive = requestedDrive
                    // The task goes with the conversation the reply saw: "yes" says nothing by itself.
                    start(
                        text, released: released, fromChat: fromChat,
                        resolved: RequestRoute(
                            Chat.goesOn(history.entries) ? .continueAction : .act, context: state,
                            fromChat: fromChat, before: intent), fromReply: true, handing: run)
                    return "Stopped"
                case .look:
                    drive = requestedDrive
                    start(
                        text, released: released, fromChat: fromChat,
                        resolved: RequestRoute(.review, context: state, fromChat: fromChat, before: intent),
                        followsUp: followsUp, handing: run)
                    return "Stopped"
                }
            case .draw, .edit:
                return handoff(intent == .draw ? .draw : .edit, decision)
            }
            @MainActor func handoff(_ route: VisualRoute, _ choice: RequestRoute) -> String {
                _ = self.renderVisual(
                    text, fromChat: fromChat, model: model, planner: planner,
                    route: route, decision: choice, handing: run, allowed: allowed)
                return "Stopped"
            }
        }
        return true
    }

    /// The offered button: the same look or task, now that the user has chosen it. It follows
    /// the offer, whose own entry says whether anything before it belongs.
    func look(_ offer: Chat.Choices.Look) {
        guard AppDefaults.launch.acceptsInput, let model, takesRequests, !session.phase.isRunning,
            session.stoppingID == nil
        else { return }
        canvas.stopTour()
        let button = offer.acts ? AssistantReply.actButton : AssistantReply.offerButton
        if let refused = ready(model, computer: false) {
            _ = begin(.task, button, model: model, front: FrontApp.current())
            refuse(refused)
            return refresh()
        }
        model.chatFollowsRun = true
        start(
            button, released: .now, fromChat: true,
            resolved: RequestRoute(
                offer.acts ? .continueAction : .review, context: .conversation, fromChat: true, before: offer.before),
            question: offer.question, followsUp: true, fromReply: offer.acts)
    }
}
