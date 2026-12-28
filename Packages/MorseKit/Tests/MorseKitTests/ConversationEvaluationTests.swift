import Foundation
import MorseContext
import MorseDecide
import MorseVisuals
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

/// Synthetic transcripts, classifier labels, planner streams and destinations. No screen or input driver.
@MainActor @Suite struct ConversationEvaluationTests {
    typealias Entry = IntentPrior.Entry
    private enum Missing: Error { case transcript, review, task, visual(VisualSession.Result) }

    private struct Input {
        let entry: Entry
        let text: String
        let target: Chat.Draft.Destination

        init(_ words: String, via entry: Entry, during review: UUID? = nil) throws {
            self.entry = entry
            switch entry {
            case .chat:
                var draft = Chat.Draft()
                draft.edit(words, during: review)
                text = draft.text
                target = draft.destination
            case .shortcut:
                var take = PushToTalk()
                let start = ContinuousClock.now
                let down = take.keyDown(at: start)
                try #require(down == .listen)
                target = .init(run: review)
                let up = take.keyUp(at: start + .seconds(1))
                try #require(up == .finish(held: .seconds(1)))
                guard case .run(let transcript, _) = take.heard(.success(words)) else {
                    throw Missing.transcript
                }
                text = transcript
            }
        }

        @MainActor func answer(_ session: AgentSession) throws -> AgentSession.Answer {
            guard case .reply(let id) = target else { throw Missing.review }
            return session.answerReview(text, to: id)
        }

        @MainActor func request(
            _ desk: RequestDesk, conversation: VisualConversation = .init(), now: Date = .now
        ) -> AssistantRequest {
            AssistantRequest(
                text, entry: entry, history: desk.history.entries, planner: ScriptedPlanner(pieces: []),
                conversation: conversation, replying: target != .newRequest, previousRequest: desk.request, now: now)
        }

        // Inject at the existing classifier seam. Never consult the installed classifier or app inventory.
        func replay(_ label: TaskIntent, for request: AssistantRequest) async throws -> AssistantRequest.Destination {
            try #require(request.destination == .classify)
            let intent = await AssistantIntent.route(
                text, context: request.context, entry: entry, specialist: nil,
                engine: AssistantIntentTests.Fake(label: label.rawValue), applicationExists: { _ in false })
            return request.resolved(intent)
        }
    }

    @discardableResult private func task(
        _ desk: RequestDesk, input: Input, destination: AssistantRequest.Destination, on sight: Sight, reply: String,
        step: String = "", expected: [AgentCommand] = []
    ) async throws -> String {
        guard case .task(let intent, let question) = destination else { throw Missing.task }
        let payload = question ?? input.text
        let reviewing = intent == .review
        let planner = ScriptedPlanner(pieces: [step + "done \"\(reply)\"\n"])
        let commands = Mutex<[AgentCommand]>([])
        let watched = WatchedExecutor { command in commands.withLock { $0.append(command) } }
        let executor: any CommandExecutor
        if reviewing {
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: FakeTargets(hits: { _ in nil }))
            var gated = GatedExecutor(watched, gate: gate) { _ in
                Issue.record("Unexpected confirmation during review")
                return false
            }
            gated.answersOnly = true
            executor = gated
            do {
                _ = try await executor.perform(.type("Overwrite design"), on: sight)
                Issue.record("A review allowed typing")
            } catch is StepRefusal {}
        } else {
            executor = watched
        }
        desk.begin(.task, input.text)
        desk.session.start(input.text) { _ in
            AgentRun(
                task: payload, said: input.text, planner: planner, observer: FixedObserver(sight), executor: executor,
                quick: !reviewing)
        }
        try await awaitSession { !desk.session.phase.isRunning }
        #expect(desk.session.phase == .finished(reply))
        #expect(commands.withLock { $0 } == expected + [.done(reply)])
        let turns = planner.asked.withLock { $0 }
        try #require(turns.count == 1)
        #expect(turns[0].text.contains(payload))
        #expect(turns[0].instructions.contains(PlannerPrompt.questionRule) == reviewing)
        return turns[0].text
    }

    @Test(arguments: [Entry.chat, .shortcut])
    func lookup(_ first: Entry) async throws {
        let other: Entry = first == .chat ? .shortcut : .chat
        let find = try Input("Find the brief", via: first)
        let open = try Input("Open it", via: other)
        for answer in ["Found Launch Brief.pdf.", "Found Launch Brief.pdf and Brand Brief.pdf."] {
            let desk = RequestDesk()
            let route = try await find.replay(.act, for: find.request(desk))
            try #require(route == .task(.act))
            try await task(desk, input: find, destination: route, on: Sight(app: "Finder"), reply: answer)
            let saved = try #require(desk.history.entries.first)
            #expect(saved.answer == answer)
            desk.history.add("private dictation", app: "Notes")
            let request = open.request(desk)
            #expect(request.macCommand == nil)
            if answer == "Found Launch Brief.pdf." {
                guard case .task(.act, let payload?) = request.destination else {
                    Issue.record("Lost the unique filename"); return
                }
                #expect(payload.contains("Launch Brief.pdf") && payload.contains(open.text))
                #expect(!payload.contains("private dictation"))
                let expired = open.request(desk, now: saved.date + Chat.followUpWindow + 1)
                guard case .ask = expired.destination else { Issue.record("Opened a stale result"); return }
                let finder = Sight(
                    app: "Finder",
                    controls: [
                        AppControl(number: 1, role: "link", label: "Other.pdf", value: nil, frame: .zero),
                        AppControl(number: 2, role: "link", label: "Launch Brief.pdf", value: nil, frame: .zero),
                    ])
                let target = try #require(finder.control(2))
                #expect(target.label == "Launch Brief.pdf")
                let prompt = try await task(
                    desk, input: open, destination: request.destination, on: finder, reply: "Opened Launch Brief.pdf.",
                    step: "press #2\n", expected: [.pressControl(target.number)])
                #expect(prompt.contains("#\(target.number) link \"Launch Brief.pdf\""))
            } else {
                guard case .ask = request.destination else { Issue.record("Guessed between two files"); return }
            }
        }
    }

    @Test(arguments: [Entry.chat, .shortcut])
    func privateSearch(_ first: Entry) async throws {
        let desk = RequestDesk()
        desk.history.add("Find the budget", app: "Finder", answer: "Found Budget.pdf.", steps: [])
        let search = try Input("Search my files for the brief", via: first)
        let command = try #require(search.request(desk).macCommand)
        try #require(command == .files)
        desk.begin(.task, search.text, isLocal: command.keepsQueryPrivate)
        var queries: [String] = []
        let observer = FixedObserver()
        desk.session.start(search.text) { _ in
            AgentRun(
                task: search.text, planner: nil, observer: observer, executor: DryRunExecutor(),
                showFiles: { queries.append($0.text) })
        }
        try await awaitSession { !desk.session.phase.isRunning }
        #expect(desk.session.phase == .finished(nil))
        #expect(queries == ["the brief"])
        #expect(observer.looks.withLock { $0 } == 0)
        #expect(desk.history.entries.map(\.text) == ["Find the budget"])
        let open = try Input("Open it", via: first == .chat ? .shortcut : .chat)
        guard case .ask = open.request(desk).destination else { Issue.record("Opened the older budget"); return }
    }

    private func lesson(_ desk: RequestDesk, first: Entry, other: Entry) async throws {
        let session = VisualSession()
        var conversation = VisualConversation()
        func render(_ input: Input, _ expected: VisualRoute, _ json: String) async throws -> VisualAttachment {
            let request = input.request(desk, conversation: conversation)
            try #require(request.destination == .visual(expected))
            let planner = ScriptedPlanner(pieces: [json])
            let result = await session.respond(
                input.text, entry: input.entry, context: request.context.visual, history: desk.history,
                planner: planner, conversation: conversation, retry: request.revision, resolvedRoute: expected,
                allowed: { true })
            guard case .answer(let visual) = result else { throw Missing.visual(result) }
            #expect(planner.asked.withLock { $0.count } == 1)
            try #require(visual.commit(input.text, into: &desk.history))
            conversation.bind(visual, replacing: request.revision, edit: input.text)
            return visual
        }
        let original = try await render(
            Input("Teach me how a car engine works", via: first), .draw,
            #"{"kind":"crank","title":"Crank","summary":"The piston slides."}"#)
        let scene = try #require(original.flow.scene)
        #expect(scene.hasMotion && scene.kind == .crank)
        var lesson = VisualLesson(revision: original.flow.revision, lines: scene.narration)
        let next = try Input("Next step", via: other)
        let step = try #require(VisualLesson.Command.parse(next.text, active: true))
        let advanced = lesson.seek(step, hidden: [])
        #expect(advanced && lesson.index == 1)
        let slow = try Input("Slow it down", via: first)
        #expect(VisualPlayback.parse(slow.text, control: scene.control) == .speed(0.5))
        let old = conversation
        let edited = try await render(
            Input("Show me an exploded view of it.", via: other), .edit,
            #"{"kind":"crank","title":"Exploded","summary":"Separated parts."}"#)
        #expect(edited.parentRevision == lesson.revision && edited.flow.revision != lesson.revision)
        let compare = try Input("Compare this to the design in Figma.", via: first)
        guard case .ask = compare.request(desk, conversation: old).destination else {
            Issue.record("Compared a stale revision"); return
        }
        let request = compare.request(desk, conversation: conversation)
        let declined = try await compare.replay(.unclear, for: request)
        guard case .ask = declined else { Issue.record("Unclear comparison opened an app"); return }
        #expect(request.revision == edited.flow.revision)
        let destination = try await compare.replay(.inspectComputer, for: request)
        guard case .task(.review, let payload?) = destination else { Issue.record("Lost Figma"); return }
        #expect(payload.contains("Separated parts.") && payload.contains(compare.text))
        #expect(!payload.contains(original.flow.summary))
        try await task(
            desk, input: compare, destination: destination, on: Sight(app: "Figma"),
            reply: "The design has a longer rod.")
        print("Lesson | \(first) | crank step 2, half speed, edited revision, Figma review")
    }

    enum Ending: CaseIterable {
        case approve, uncertain, silence, ambiguous, cancel, changed, stale
    }

    @Test(arguments: [Entry.chat, .shortcut], Ending.allCases)
    func draft(_ first: Entry, ending: Ending) async throws {
        let other: Entry = first == .chat ? .shortcut : .chat
        let clock = ManualClock()
        let desk = RequestDesk(clock: clock)
        if ending == .approve { try await lesson(desk, first: first, other: other) }

        let draft = try Input("Use the Mail app to draft a note to Ana about Friday lunch", via: other)
        let route = try await draft.replay(.createInApp, for: draft.request(desk))
        try #require(route == .task(.act))
        let session = desk.session
        defer { session.dismiss() }
        let composer = SendReviewTests.Composer(uncertain: ending == .uncertain)
        let planner = ScriptedPlanner { turn in
            if turn.corrections == ["Make it shorter"] {
                composer.current.withLock { $0?.body = "Friday works." }
            }
            return AsyncThrowingStream { stream in
                stream.yield("press #1\npress #1\ndone\n")
                stream.finish()
            }
        }
        desk.begin(.task, draft.text)
        session.start(draft.text) { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: composer)
            return AgentRun(
                task: draft.text, planner: planner, observer: FixedObserver(composer.sight),
                executor: GatedExecutor(composer, gate: gate, confirm: hooks.confirm), turns: 3)
        }
        try await awaitSession { session.pendingReview != nil }
        let original = try #require(session.pendingReview)
        #expect(original.draft.body == "Friday at noon works.")
        let early = try Input("Send it", via: other, during: session.replyID)
        let edit = try Input("Make it shorter", via: first, during: session.replyID)
        try #require(try edit.answer(session) == .correction)
        try #require(edit.request(desk).destination == .correction)
        let run = try #require(session.runningID)
        try #require(session.reply(edit.text, to: run))
        desk.request?.correct(edit.text)
        try await awaitSession { session.pendingReview != nil }
        let revised = try #require(session.pendingReview)
        #expect(revised.id != original.id && session.runningID == run)
        #expect(revised.draft.recipients == "ana@example.com" && revised.draft.body == "Friday works.")
        if ending == .stale || ending == .approve {
            #expect(try early.answer(session) == .stale)
            #expect(session.pendingReview == revised)
        }
        #expect(composer.attempts.withLock { $0.isEmpty })

        let fresh = try Input("Send it", via: other, during: session.replyID)
        switch ending {
        case .silence, .ambiguous, .stale:
            if ending == .ambiguous {
                let yes = try Input("Yes!", via: other, during: session.replyID)
                #expect(try yes.answer(session) == .handled)
                #expect(session.pendingReview == revised)
            }
            try await clock.waitForTimers()
            clock.advance(by: SendReview.lifetime + .seconds(1))
        case .cancel:
            let cancel = try Input("Cancel", via: other, during: session.replyID)
            #expect(try cancel.answer(session) == .handled)
        case .changed, .approve, .uncertain:
            if ending == .changed {
                composer.current.withLock { $0?.recipients = "sam@example.com" }
            }
            #expect(try fresh.answer(session) == .handled)
            #expect(try fresh.answer(session) == .stale)
        }
        try await awaitSession { !session.phase.isRunning }
        #expect(try fresh.answer(session) == .stale)
        let attempts = composer.attempts.withLock { $0 }
        #expect(attempts == (ending == .approve || ending == .uncertain ? [revised.draft] : []))
        #expect(planner.asked.withLock { $0.map(\.corrections) } == [[], [edit.text]])
        #expect(desk.history.entries.first?.corrections?.map(\.text) == [edit.text])
        switch ending {
        case .approve: #expect(session.phase == .finished(SendResult.sent.summary))
        case .changed: #expect(session.phase == .finished(SendResult.changed.summary))
        case .uncertain: #expect(desk.request?.recovery?.kind == .sent)
        case .cancel: #expect(session.phase == .stopped("Stopped before Send"))
        case .silence, .ambiguous, .stale: #expect(session.phase == .stopped("Draft left unsent"))
        }
        print("Draft | \(first) correction | \(other) \(ending) | fake attempts \(attempts.count)")
    }
}
