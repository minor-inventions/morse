import Foundation
import MorseModels
import MorseShell
import MorseVisuals

extension DoCoordinator {
    /// Never forward a saved drawing after a relaunch, a credential change or Clear. After a change of
    /// settings the chat stays: anything it offers knows which model it's for.
    func resetVisuals(chatStays: Bool = false) {
        refinement?.cancel()
        conversation = VisualConversation()
        canvas.editing = nil
        canvas.diagnostic = nil
        canvas.close()
        // A task under way goes on, and becomes a new entry when it ends.
        if request?.takesReplies == true { return }
        let running = request?.isRunning == true
        if !chatStays { request = nil }
        if running {
            visuals.stop()
            session.dismiss()
        }
    }

    /// A question about the drawing is part of the chat, like any other. It never replaces the drawing.
    func showDrawingReply(
        _ question: String, _ reply: String, revision: UUID, namedPart: String? = nil, route: RequestRoute? = nil
    ) {
        guard editableRevision == revision, let model else { return }
        conversation.record(question, answer: reply, revision: revision, namedPart: namedPart)
        model.recent.add(
            question, app: "Morse", answer: reply, steps: [], requestRoute: route, aboutDrawing: true)
        if model.keepHistory { model.saveHistory() }
    }

    /// Draws under the answer just saved. The chat stays free to use meanwhile, and if the drawing
    /// fails nothing is said: nobody asked for it.
    func illustrate(_ what: String, planner: any Planner, allowed: @escaping @MainActor () -> Bool) {
        // An open drawing window is the user's. A new drawing would close it.
        guard let model, canvas.window == nil, let answer = model.recent.entries.first(where: \.isAssistant)
        else { return }
        refinement?.cancel()
        let generation = model.assistant.selectionRevision
        let draft = canvas.beginDraft(id: answer.id, inline: true)
        refinement = Task { [weak self, weak model] in
            guard let self, let model else { return }
            defer { canvas.endDraft(draft) }
            let trace = model.diagnostics.begin(
                route: .draw, chat: true, provider: planner.provider, model: planner.model)
            defer { trace.finish(Task.isCancelled ? .stopped : .failed) }
            let visual = await Chat.illustration(
                what, history: model.recent, planner: planner, visuals: visuals, trace: trace,
                allowed: { model.assistant.selectionRevision == generation && allowed() })
            guard let visual, !Task.isCancelled, model.assistant.selectionRevision == generation,
                canvas.window == nil, model.recent.illustrate(answer, with: visual)
            else { return }
            trace.capture(visual.flow)
            trace.finish(.committed, kind: visual.flow.scene?.kind)
            canvas.close()
            canvas.diagnostic = (visual.flow.revision, trace)
            conversation.bind(visual)
            canvas.guideStart = (visual.flow.revision, .now, true)
            if model.keepHistory { model.saveHistory() }
            refresh()
        }
    }

    func startVisual(
        _ text: String, fromChat: Bool, model: AppModel, planner: any Planner, retry: UUID? = nil,
        released: ContinuousClock.Instant = .now, incoming: AssistantRequest? = nil,
        allowed: @escaping @MainActor () -> Bool = VisualSession.maySend
    ) -> Bool {
        refinement?.cancel()
        canvas.emphasis = nil
        let history = model.recent
        // A retry already names its drawing, however long ago it was made.
        let context =
            retry == nil ? VisualRoute.context(history: history.entries, request: text) : VisualRoute.Context.drawing
        let last = Chat.drawing(in: history.entries)?.visual
        let inline = context == .drawing && last?.flow.revision == editableRevision ? last?.flow : nil
        let diagnostics = model.diagnostics
        if let retry {
            guard inline?.revision == retry else { return false }
            // A revised prompt is data for the existing drawing, never a new computer task.
            return renderVisual(
                text, fromChat: fromChat, model: model, planner: planner, route: .edit,
                decision: RequestRoute(VisualRoute.edit, context: context, fromChat: fromChat),
                retry: retry, allowed: allowed)
        }
        let incoming =
            incoming
            ?? AssistantRequest(
                text, entry: fromChat ? .chat : .shortcut, history: history.entries, planner: planner,
                conversation: conversation, choices: choices, afterFileSearch: request?.isFileSearch == true)
        switch incoming.destination {
        case .correction: return false
        case .openDrawing(let revision):
            guard let inline, inline.revision == revision else { return false }
            canvas.present(inline, fromChat: fromChat)
            return localReply("Opened the drawing.", to: text, model: model)
        case .ask(let question):
            return localReply(question, to: text, model: model, asking: true)
        case .task, .visual, .text, .classify: break
        }
        if let response = canvas.command(text, fromChat: fromChat, inline: inline, subject: conversation.topic) {
            if let name = canvas.editedPart, let revision = inline?.revision, canvas.current?.revision == revision {
                conversation.edited(name, revision: revision)
            }
            guard let run = begin(.text, text, model: model, isLocal: true) else { return false }
            let generation = model.assistant.selectionRevision
            let asked = canvas.onScreen
            session.answer(text) { [weak self, weak model] in
                let trace = diagnostics.begin(
                    route: .local, chat: fromChat, provider: planner.provider, model: planner.model)
                defer { trace.finish(Task.isCancelled ? .stopped : .playback) }
                guard context == .drawing, let canvas = self?.canvas, canvas.askingWhy, let flow = canvas.current,
                    let last, last.flow.revision == flow.revision, flow.revision == self?.editableRevision,
                    last.provider == planner.provider, last.model == planner.model,
                    let stages = flow.scene?.narration, let index = canvas.frame.focus
                else {
                    // Asked why, the part's own caption is all there is.
                    self?.end(self?.canvas.askingWhy == true ? .shown(response) : .control(response), run: run)
                    return response
                }
                var notes = stages
                if let scene = flow.scene { notes += canvas.frame.edits.notes(scene) }
                if let sim = flow.scene?.simulation {
                    notes.append(canvas.readout(sim))
                }
                trace.event(.generation, .start)
                let followUp = self?.conversation.planner(
                    planner, for: last, route: .explain, request: text, context: context, focus: index)
                let answer = await VisualSession.explain(
                    text, title: flow.title, stages: notes,
                    selected: index, planner: followUp ?? planner
                ) {
                    canvas.onScreen.stillAnswers(asked)
                        && model?.assistant.selectionRevision == generation && allowed()
                }
                guard !Task.isCancelled, canvas.onScreen.stillAnswers(asked) else {
                    return Self.drawingChanged
                }
                trace.event(.generation, answer == nil ? .unavailable : .accepted)
                if let answer {
                    self?.end(.finished(answer), run: run)
                    self?.showDrawingReply(text, answer, revision: flow.revision)
                } else {
                    self?.end(.shown(response), run: run)
                }
                canvas.frame.explanation = answer
                return answer ?? response
            }
            return true
        }
        if case .task(let intent) = incoming.destination {
            start(
                text, released: released, fromChat: fromChat,
                resolved: RequestRoute(intent, context: incoming.context, fromChat: fromChat))
            return true
        }
        if case .visual(let route) = incoming.destination {
            return renderVisual(
                text, fromChat: fromChat, model: model, planner: planner, route: route,
                decision: RequestRoute(route, context: context, fromChat: fromChat), allowed: allowed)
        }
        return routeRequest(
            text, incoming: incoming, fromChat: fromChat, model: model, planner: planner, released: released,
            allowed: allowed)
    }

    private func localReply(_ words: String, to text: String, model: AppModel, asking: Bool = false) -> Bool {
        guard let run = begin(.text, text, model: model, isLocal: true) else { return false }
        session.answer(text) { [weak self] in
            self?.end(asking ? .shown(words) : .finished(words), run: run)
            return words
        }
        return true
    }

    func renderVisual(
        _ text: String, fromChat: Bool, model: AppModel, planner: any Planner,
        route: VisualRoute, decision: RequestRoute, retry: UUID? = nil, handing answer: UUID? = nil,
        allowed: @escaping @MainActor () -> Bool
    ) -> Bool {
        let history = model.recent
        // A retry already names its drawing, however long ago it was made.
        let context =
            retry == nil ? VisualRoute.context(history: history.entries, request: text) : VisualRoute.Context.drawing
        let last = Chat.drawing(in: history.entries)?.visual
        let inline = context == .drawing && last?.flow.revision == editableRevision ? last?.flow : nil
        let diagnostics = model.diagnostics
        let entry: VisualRoute.Entry = fromChat ? .chat : .shortcut
        guard let run = begin(.drawing(route), text, model: model, route: decision, handing: answer) else {
            return false
        }
        drive = false
        canvas.failedEdit = false
        if route == .edit, fromChat, let inline {
            canvas.comparison = InlineComparison()
            if canvas.window == nil && canvas.current?.revision != inline.revision {
                canvas.update(inline)
                canvas.frame.origin = canvas.inlineStart
            }
            canvas.editing = (inline.revision, String(history.nextID))
        } else {
            canvas.editing = nil
        }
        let generation = model.assistant.selectionRevision
        session.answer(text) { [weak self, weak model] in
            let trace = diagnostics.begin(
                route: route, chat: fromChat, provider: planner.provider, model: planner.model)
            defer { trace.finish(.stopped) }
            guard let self, let model else { return "Stopped" }
            guard model.assistant.selectionRevision == generation else { return Self.drawingChanged }
            if route == .clarify {
                trace.finish(.clarification)
                let question = "Do you mean the drawing or an action on your Mac? Please name the target."
                end(.shown(question), run: run)
                return question
            }
            let focus = canvas.current?.revision == last?.flow.revision ? canvas.frame.focus : nil
            let selectedPart = focus.flatMap { index -> String? in
                guard let scene = last?.flow.scene else { return nil }
                let parts =
                    scene.kind == .generated ? scene.narration.map { String($0.prefix { $0 != ":" }) } : scene.targets
                guard parts.indices.contains(index) else { return nil }
                return parts[index]
            }
            let followUp = conversation.planner(
                planner, for: last, route: route, request: text, context: context, focus: focus)
            if route == .explain, let last {
                let revision = last.flow.revision
                trace.event(.generation, .start)
                let answer = await VisualSession.explainDrawing(
                    text, visual: last, revision: editableRevision, selected: focus,
                    viewNotes: canvas.current?.revision == revision
                        ? last.flow.scene.map { canvas.frame.edits.notes($0) } ?? [] : [], planner: followUp
                ) {
                    model.assistant.selectionRevision == generation && self.editableRevision == revision && allowed()
                }
                guard !Task.isCancelled, model.assistant.selectionRevision == generation,
                    Chat.drawing(in: model.recent.entries)?.visual.flow.revision == revision
                else { return Self.drawingChanged }
                trace.event(.generation, answer == nil ? .unavailable : .accepted)
                trace.finish(answer == nil ? .degraded : .playback)
                if let answer {
                    end(.finished(answer), run: run)
                    let subject =
                        context == .drawing && focus == nil
                        ? VisualGuide.subject(in: last.flow, question: text, previous: conversation.topic) : nil
                    showDrawingReply(text, answer, revision: revision, namedPart: subject?.name, route: decision)
                    if fromChat, let subject, canvas.comparison.isCurrent, !canvas.floating {
                        canvas.emphasis = (revision, subject.part, .now)
                    }
                } else {
                    end(.shown(last.flow.summary), run: run)
                }
                return answer ?? last.flow.summary
            }
            if route == .edit && (last == nil || last?.flow.revision != editableRevision) {
                trace.event(.routing, .stale)
                trace.finish(.failed)
                return "Please describe a new diagram. I can’t send this saved drawing to the current model."
            }
            let (updates, sender) = AsyncStream<VisualSession.Result>.makeStream()
            let race = GeneratedScene.Race { item in sender.yield(.answer(item)) }
            race.trace = trace
            let draft =
                route == .draw && (fromChat || SpatialProgram.requested(text))
                ? canvas.beginDraft(id: history.nextID, inline: fromChat) : nil
            defer {
                race.stopPreviews()
                if let draft { canvas.endDraft(draft) }
            }
            if let draft, SpatialProgram.requested(text) {
                race.draft = draft
                race.pacing = visualPacing
                race.persist = model.keepHistory
                race.onPreview = { [weak self, weak model, weak draft] data in
                    guard let self, let draft, self.canvas.draft === draft,
                        model?.assistant.selectionRevision == generation, allowed()
                    else { return }
                    draft.show(data)
                }
            }
            let requestID = session.runningID
            let preview: @MainActor @Sendable (String) -> Void = { [weak self, weak model] summary in
                guard !Task.isCancelled, let self, session.runningID == requestID,
                    model?.assistant.selectionRevision == generation
                else { return }
                session.answerPreview(summary)
            }
            let work = Task { @MainActor [self] () -> VisualSession.Result in
                let result = await GeneratedScene.resolve(
                    text, route: route, last: last, planner: followUp,
                    allowed: { model.assistant.selectionRevision == generation && allowed() },
                    progress: preview, race: race
                ) {
                    guard !Task.isCancelled, model.assistant.selectionRevision == generation else { return .stopped }
                    return await visuals.respond(
                        text, entry: entry, context: context, history: history, planner: followUp,
                        conversation: conversation, selectedPart: selectedPart, retry: retry, resolvedRoute: route,
                        allowed: allowed,
                        trace: trace, preview: preview)
                }
                sender.yield(result)
                sender.finish()
                return result
            }
            let result = await withTaskCancellationHandler {
                var iterator = updates.makeAsyncIterator()
                return await iterator.next() ?? .stopped
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, model.assistant.selectionRevision == generation else {
                work.cancel()
                _ = await work.value
                return "Stopped"
            }
            switch result {
            case .answer(let visual):
                guard visual.commit(text, into: &model.recent, requestRoute: decision) else {
                    trace.event(.delivery, .stale)
                    trace.finish(.failed)
                    work.cancel(); return Self.drawingChanged
                }
                canvas.editing = nil
                trace.capture(visual.flow)
                trace.event(.delivery, .accepted)
                trace.finish(.committed, kind: visual.flow.scene?.kind)
                end(.finished(visual.flow.summary), run: run)
                canvas.diagnostic = (visual.flow.revision, trace)
                conversation.bind(
                    visual, replacing: route == .edit ? last?.flow.revision : nil, edit: route == .edit ? text : nil,
                    selectedPart: selectedPart)
                if model.keepHistory { model.saveHistory() }
                if route == .edit, canvas.current?.revision == last?.flow.revision {
                    canvas.update(visual.flow)
                    if !fromChat && canvas.window == nil { canvas.present(visual.flow, fromChat: false) }
                } else if !fromChat {
                    canvas.present(visual.flow, fromChat: false)
                } else {
                    canvas.close()
                }
                if fromChat { canvas.guideStart = (visual.flow.revision, .now, route == .draw) }
                let playback = canvas.cue
                refinement = Task { @MainActor [weak self, weak model] in
                    let final = await withTaskCancellationHandler {
                        await work.value
                    } onCancel: {
                        work.cancel()
                    }
                    guard case .answer(let selected) = final, let self, let model,
                        !Task.isCancelled, model.assistant.selectionRevision == generation,
                        self.editableRevision == visual.flow.revision,
                        self.canvas.onScreen.mayImprove(visual, since: playback),
                        race.mayUpdate(visual, originalCue: playback, currentCue: self.canvas.cue),
                        allowed()
                    else { return }
                    if selected != visual {
                        guard model.recent.selectVisual(visual, with: selected) else { return }
                        trace.capture(selected.flow)
                        trace.event(.selection, .replaced)
                        self.canvas.diagnostic = (selected.flow.revision, trace)
                        self.conversation.bind(selected, replacing: visual.flow.revision)
                        if model.keepHistory { model.saveHistory() }
                        if self.canvas.current?.revision == visual.flow.revision { self.canvas.update(selected.flow) }
                        self.refresh()
                    }
                    let visual = selected
                    let samples = visual.flow.scene?.program.flatMap { race.frames[$0] }
                    race.frames.removeAll()
                    let canReview = { @MainActor [weak self, weak model] in
                        guard let self, let model, !Task.isCancelled,
                            model.assistant.selectionRevision == generation,
                            self.editableRevision == visual.flow.revision,
                            Chat.drawing(in: model.recent.entries)?.visual == visual,
                            self.canvas.onScreen.mayImprove(visual, since: playback)
                        else { return false }
                        return allowed()
                    }
                    trace.event(.refinement, .start)
                    let replacement: VisualAttachment?
                    if visual.flow.scene?.program != nil {
                        replacement = await SceneCritic.refine(
                            visual, request: text, planner: planner, allowed: canReview, cached: samples)
                    } else {
                        replacement = await VisualSession.refine(
                            visual, request: text, planner: planner, allowed: canReview,
                            assess: { await VisualReview.assess($0, request: text) })
                    }
                    guard let improved = replacement, canReview(),
                        model.recent.refineVisual(visual, with: improved)
                    else { trace.event(.refinement, Task.isCancelled ? .cancelled : .unchanged); return }
                    trace.capture(improved.flow)
                    trace.event(.refinement, .replaced)
                    self.canvas.diagnostic = (improved.flow.revision, trace)
                    self.conversation.bind(improved, replacing: visual.flow.revision)
                    if model.keepHistory { model.saveHistory() }
                    if self.canvas.current?.revision == visual.flow.revision { self.canvas.update(improved.flow) }
                }
                if route == .draw, VisualRoute.lessonRequested(text),
                    let response = canvas.command("Start the lesson", fromChat: fromChat, inline: visual.flow)
                {
                    return response
                }
                return visual.flow.summary
            case .fallback(let why):
                if let editing = canvas.editing, editing.revision == last?.flow.revision,
                    let entry = Chat.drawing(in: history.entries)?.entry
                {
                    canvas.failedEdit = true
                    request?.offerRetry(editing.revision, text, of: entry.id, in: model.recent.entries)
                }
                trace.event(.delivery, .rejected); trace.finish(.failed); return why
            case .route:
                trace.finish(.clarification);
                return "Please describe a new diagram. This model can’t use the previous drawing."
            case .stopped: return Self.drawingChanged
            }
        }
        return true
    }
}
