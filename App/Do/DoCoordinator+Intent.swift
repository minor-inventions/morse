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
        return (
            planner.task(task, withHistory: Chat.task(task, history: history(), fromReply: fromReply)),
            false
        )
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

    private func localReply(_ words: String, to text: String, model: AppModel, asking: Bool = false) -> Bool {
        guard let run = begin(.text, text, model: model, isLocal: true) else { return false }
        session.answer(text) { [weak self] in
            self?.end(asking ? .shown(words) : .finished(words), run: run)
            return words
        }
        return true
    }

    /// Something private was in front when the request was about to go.
    private struct Withheld: Error {}

    /// The active canvas already had a chance to consume a control command.
    func routeRequest(
        _ text: String, incoming: AssistantRequest, fromChat: Bool, model: AppModel, planner: (any Planner)?,
        released: ContinuousClock.Instant, allowed: @escaping @MainActor () -> Bool
    ) -> Bool {
        let history = model.recent
        let state = incoming.context
        switch incoming.destination {
        case .correction: return false
        case .openDrawing(let revision):
            guard let flow = Chat.drawing(in: history.entries)?.visual.flow,
                flow.revision == revision, revision == editableRevision
            else { return false }
            canvas.present(flow, fromChat: fromChat)
            return localReply("Opened the drawing.", to: text, model: model)
        case .ask(let question):
            return localReply(question, to: text, model: model, asking: true)
        case .task(let intent, let question):
            if intent == .review, SettingReview.matches(text), !allowed() {
                return localReply(VisualSession.withheld, to: text, model: model, asking: true)
            }
            start(
                text, released: released, fromChat: fromChat,
                resolved: RequestRoute(intent, context: state, fromChat: fromChat), question: question,
                command: incoming.macCommand)
            return true
        case .visual(let route):
            guard let planner else { return localReply(Self.needsModel.line, to: text, model: model, asking: true) }
            return renderVisual(
                text, fromChat: fromChat, model: model, planner: planner, route: route,
                context: state.visual, revision: incoming.revision, allowed: allowed)
        case .text, .classify: break
        }
        guard let planner else { return localReply(Self.needsModel.line, to: text, model: model, asking: true) }
        let requestedDrive = drive
        drive = false
        guard let run = begin(.text, text, model: model) else { return false }
        let generation = model.assistant.selectionRevision
        session.answer(text) { [weak self, weak model] in
            guard let self, let model else { return "Stopped" }
            @MainActor func isCurrent() -> Bool {
                !Task.isCancelled && self.request?.run == run && model.assistant.selectionRevision == generation
                    && model.recent.entries.first(where: \.isAssistant)?.id
                        == history.entries.first(where: \.isAssistant)?.id
            }
            let reply = EarlyReply { @MainActor () throws -> AssistantReply.Exchange in
                // This can take a moment, so it comes before the last check on whether to send.
                let apps = await self.knownApps.names()
                guard isCurrent() else { throw CancellationError() }
                guard allowed() else { throw Withheld() }
                return try await AssistantReply.converse(
                    text, planner: planner, history: history.entries, memory: model.memory(spoken: !fromChat),
                    apps: apps, mayDraw: fromChat, spoken: !fromChat)
            }
            defer { reply.cancel() }
            let destination = await incoming.resolve(
                planner: planner, engine: model.intentEngine, replies: { reply.start() })
            guard isCurrent() else { return Self.unanswered }
            @MainActor func currentDrawing() -> Bool {
                guard let revision = incoming.revision else { return false }
                return revision == self.editableRevision
                    && Chat.drawing(in: model.recent.entries)?.visual.flow.revision == revision
            }
            switch destination {
            case .task(let intent, let question):
                if question != nil, !currentDrawing() { return Self.drawingChanged }
                guard allowed() else { return VisualSession.withheld }
                drive = requestedDrive
                let decision = RequestRoute(intent, context: state, fromChat: fromChat)
                start(
                    text, released: released, fromChat: fromChat, resolved: decision, question: question, handing: run)
                return "Stopped"
            case .visual(let route):
                guard route == .draw || currentDrawing() else { return Self.drawingChanged }
                _ = renderVisual(
                    text, fromChat: fromChat, model: model, planner: planner, route: route,
                    context: state.visual, revision: incoming.revision, handing: run,
                    allowed: allowed)
                return "Stopped"
            case .ask(let question):
                end(.shown(question), run: run)
                return question
            case .correction, .openDrawing, .classify: return Self.unanswered
            case .text(let intent):
                request?.note(route: RequestRoute(intent, context: state, fromChat: fromChat), run: run)
                let exchange: AssistantReply.Exchange
                do {
                    exchange = try await reply.value()
                } catch is Withheld {
                    return VisualSession.withheld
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
                let words: String
                let startsTask: Bool
                switch exchange.reply {
                case .text(let answer): (words, startsTask) = (answer, intent == .answer)
                case .illustrated(let answer, let drawing):
                    (words, startsTask) = (answer, intent == .answer)
                    offers.drawing = drawing
                case .offerLook:
                    (words, startsTask) = (AssistantReply.offer, !followsUp)
                    offers.look = .init(question: text, before: intent)
                case .offerAct:
                    // The click needs what came before: "the second one" says nothing by itself.
                    (words, startsTask) = (AssistantReply.actOffer, !Chat.goesOn(history.entries))
                    offers.look = .init(question: text, before: intent, acts: true)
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
                if offers.look == nil { liveTrace()?.answered(words) } else { liveTrace()?.offered(words) }
                request?.note(startsTask: startsTask, run: run)
                return answered(words, wants: offers, run: run, planner: planner, allowed: allowed)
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
        if let refused = ready(model) {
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
