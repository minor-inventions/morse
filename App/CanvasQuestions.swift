import AppKit
import MorseModels
import MorseShell

/// Only text and public scene descriptions go through the drawing explanation path.
@MainActor @Observable final class CanvasQuestions {
    private(set) var open = false
    var draft = ""
    private(set) var question = ""
    private(set) var answer = ""
    private(set) var pending: Task<Void, Never>?
    private var ticket = UUID()

    func show(_ canvas: VisualPanel) {
        canvas.stopTour()
        open = true
        canvas.window?.takesKeys = true
        canvas.window?.makeKey()
    }

    func cancel() {
        ticket = UUID()
        pending?.cancel()
        pending = nil
        answer = "Stopped."
    }

    func close(_ canvas: VisualPanel, resume: Bool = false) {
        guard open else { return }
        cancel()
        open = false
        draft = ""
        question = ""
        answer = ""
        canvas.window?.takesKeys = false
        canvas.window?.resignKey()
        if resume, canvas.lesson != nil { _ = canvas.prepareLesson(.resume) }
    }

    func submit(_ canvas: VisualPanel) {
        guard let model = canvas.model else { return }
        do {
            try send(canvas, planner: model.assistant.makePlanner(), allowed: VisualSession.maySend)
        } catch {
            answer = "Choose an assistant model in Settings to ask about this drawing."
        }
    }

    func send(_ canvas: VisualPanel, planner: any Planner, allowed: @escaping @MainActor () -> Bool) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard open, pending == nil, !text.isEmpty, let model = canvas.model else { return }
        guard model.doing.takesRequests, !model.doing.session.phase.isRunning else {
            answer = "Wait for the current task to finish."
            return
        }
        guard let visual = Chat.drawing(in: model.recent.entries)?.visual,
            canvas.current?.revision == visual.flow.revision,
            model.doing.editableRevision == visual.flow.revision,
            visual.provider == planner.provider, visual.model == planner.model
        else {
            answer = "Ask about the latest drawing in this chat, with the model that made it."
            return
        }
        let revision = visual.flow.revision
        let generation = model.assistant.selectionRevision
        let focus = canvas.frame.focus
        let context = model.doing.conversation.planner(
            planner, for: visual, route: .explain, request: text, context: .drawing, focus: focus)
        var notes = visual.flow.scene.map { canvas.frame.edits.notes($0) } ?? []
        if let simulation = visual.flow.scene?.simulation { notes.append(canvas.readout(simulation)) }
        question = text
        draft = ""
        answer = ""
        let id = UUID()
        ticket = id
        pending = Task { [weak self, weak canvas, weak model] in
            guard let self, let canvas, let model, ticket == id else { return }
            defer { if ticket == id { pending = nil } }
            @MainActor func current() -> Bool {
                ticket == id && model.assistant.selectionRevision == generation
                    && model.doing.editableRevision == revision && canvas.current?.revision == revision
                    && Chat.drawing(in: model.recent.entries)?.visual.flow.revision == revision
            }
            let trace = model.diagnostics.begin(
                route: .explain, chat: true, provider: planner.provider, model: planner.model)
            defer { trace.finish(.stopped) }
            trace.event(.generation, .start)
            let result = await VisualSession.explainDrawing(
                text, visual: visual, revision: revision, selected: focus, viewNotes: notes, planner: context
            ) { current() && allowed() }
            guard !Task.isCancelled, current() else { return }
            trace.event(.generation, result == nil ? .unavailable : .accepted)
            trace.finish(result == nil ? .degraded : .playback)
            guard let result else {
                answer = "I couldn’t answer that. Try again or check your assistant settings."
                draft = text
                return
            }
            answer = result
            // A chat request under way owns the chat's next entry. This answer then stays in the viewer.
            if model.doing.session.phase.isRunning {
                model.doing.conversation.record(text, answer: result, revision: revision)
            } else {
                model.doing.showDrawingReply(text, result, revision: revision)
            }
        }
    }
}
