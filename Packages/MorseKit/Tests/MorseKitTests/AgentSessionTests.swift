import Foundation
import MorseContext
import MorseCore
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

/// Waits (in real time, briefly) until `condition` holds on the main actor.
@MainActor private func until(_ condition: @MainActor () -> Bool, _ what: String = "") async throws {
    for _ in 0..<500 {
        if condition() { return }
        // timing-ok: a capped poll for the session's own tasks to catch up; never a deadline.
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Timed out waiting: \(what)")
}

private let send = AppControl(
    number: 3, role: "button", label: "Send", value: nil, frame: CGRect(x: 10, y: 10, width: 60, height: 20))
private let seen = Sight(
    app: "Mail", picture: Sight.Picture(jpeg: Data(), geometry: AgentFixtures.geometry), controls: [send])

private final class Ran: CommandExecutor, DraftDestination, Sendable {
    func draft(for command: AgentCommand, on sight: Sight) async -> SendReview.Draft? {
        .init(
            app: "Mail", account: "me@example.com", recipients: "ana@example.com", subject: "Lunch",
            body: "See you Friday", attachments: "None", window: .init(pid: 42, id: 1, bounds: .zero), button: send)
    }

    func submit(_ draft: SendReview.Draft, on sight: Sight) throws -> SendResult {
        lines.withLock { $0.append("submit") }
        return .sent
    }

    let lines = Mutex<[String]>([])
    var isLive: Bool { true }

    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        lines.withLock { $0.append(command.verb) }
        return "ran"
    }
}

/// Input that must never be posted.
private struct NoPosting: InputDriver {
    func move(to point: CGPoint) async throws { Issue.record("moved") }
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws { Issue.record("clicked") }
    func drag(from start: CGPoint, to end: CGPoint) async throws { Issue.record("dragged") }
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { Issue.record("scrolled") }
    func type(_ text: String, pid: Int32?) async throws { Issue.record("typed") }
    func press(_ chord: KeyChord, pid: Int32?) async throws { Issue.record("pressed") }
}

@MainActor
@Suite struct AgentSessionTests {
    private func run(_ reply: [String], executor: any CommandExecutor, hooks: AgentSession.Hooks) -> AgentRun {
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: MacTargets())
        return AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: reply), observer: FixedObserver(seen),
            executor: GatedExecutor(executor, gate: gate, confirm: hooks.confirm), turns: 1)
    }

    @Test("A request runs to done: thinking, the steps as words, the planner's summary, then idle")
    func done() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        let ran = Ran()
        var phases: [AgentSession.Phase] = []
        session.onChange = { phases.append($0) }
        session.start("open gmail", released: clock.now) {
            run(["open \"https://mail.google.com\"\n", "done \"Opened Gmail\"\n"], executor: ran, hooks: $0)
        }
        try await until({ session.phase == .finished("Opened Gmail") }, "finished")
        #expect(phases.first == .thinking("open gmail"))
        #expect(phases.contains(.acting("Opening mail.google.com")))
        #expect(session.firstAction == .zero)
        #expect(ran.lines.withLock { $0 } == ["open", "done"])
        try await clock.waitForTimers()
        clock.advance(by: AgentSession.linger)
        try await until({ session.phase == .idle }, "idle")
    }

    @Test("What Morse says is shown as it's said, never as a step")
    func sayIsNotAStep() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        var phases: [AgentSession.Phase] = []
        session.onChange = { phases.append($0) }
        session.start("what is two plus two", released: clock.now) { hooks in
            run(
                ["say \"Two plus two is four.\"\n", "done \"4\"\n"],
                executor: MacExecutor(input: NoPosting(), say: hooks.say), hooks: hooks)
        }
        try await until({ session.phase == .finished("4") && session.said != nil }, "finished, words heard")
        #expect(!phases.contains(.acting("Two plus two is four.")))
        #expect(!phases.contains { if case .acting = $0 { true } else { false } })
    }

    @Test("Chat follows speech, the next action and speech again, while bare done keeps the last words")
    func latestAction() async throws {
        let session = AgentSession(clock: ManualClock())
        let label = "Send this message from the shared account"
        let button = AppControl(number: 3, role: "button", label: label, value: nil, frame: send.frame)
        let screen = Sight(app: "Mail", picture: seen.picture, controls: [button])
        let (lines, planner) = AsyncThrowingStream<String, any Error>.makeStream()
        defer { planner.finish() }
        session.start("where is Send") { hooks in
            AgentRun(
                task: "where is Send", planner: ScriptedPlanner { _ in lines }, observer: FixedObserver(screen),
                executor: MacExecutor(input: NoPosting(), say: hooks.say), turns: 1)
        }
        planner.yield("say \"Looking\"\n")
        try await until({ session.said == "Looking" }, "first caption")
        planner.yield("circle #3\n")
        let step = "Circling “\(label)”"
        try await until({ session.chatProgress == .step(step) }, "current step")
        #expect(session.said == "Looking")
        for blank in ["", "   "] {
            planner.yield("say \"\(blank)\"\n")
            try await until({ session.said == blank }, "blank caption")
            #expect(session.chatProgress == .step(step))
        }
        planner.yield("say \"Here it is\"\n")
        try await until({ session.chatProgress == .caption("Here it is") }, "new caption")
        for blank in ["", "   "] {
            planner.yield("say \"\(blank)\"\n")
            try await until({ session.said == blank }, "blank after caption")
            #expect(session.chatProgress == .caption("Here it is"))
        }
        planner.yield("say \"All set\"\n")
        try await until({ session.said == "All set" }, "last words")
        planner.yield("done\n")
        try await until({ session.phase == .finished("All set") }, "last words")
    }

    @Test("Asked how, Morse circles the control, says how, and posts no input")
    func guide() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        var drawn: [Pointing] = []
        var phases: [AgentSession.Phase] = []
        session.onShow = { drawn.append($0) }
        session.onChange = { phases.append($0) }
        session.start("how do I send this", released: clock.now) { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: MacTargets())
            let live = MacExecutor(input: NoPosting(), say: hooks.say, show: hooks.show)
            return AgentRun(
                task: "how do I send this",
                planner: ScriptedPlanner(pieces: ["circle #3\n", "done \"Click Send, circled.\"\n"]),
                observer: FixedObserver(seen), executor: GatedExecutor(live, gate: gate, confirm: hooks.confirm),
                turns: 1)
        }
        try await until({ session.phase == .finished("Click Send, circled.") }, "finished")
        #expect(drawn.map(\.rect) == [send.frame])
        #expect(drawn.first?.kind == .circle)
        #expect(phases.contains(.acting("Circling “Send”")))
        // No countdown: a mark presses nothing.
        #expect(!phases.contains { if case .confirming = $0 { true } else { false } })
    }

    @Test("A mark from a stopped request is never drawn")
    func guideStopped() async throws {
        let session = AgentSession(clock: ManualClock())
        var drawn: [Pointing] = []
        session.onShow = { drawn.append($0) }
        var hooks: AgentSession.Hooks?
        session.start("how do I send this") { made in
            hooks = made
            return run([], executor: Ran(), hooks: made)
        }
        session.escape()
        session.escape()
        hooks?.show(try Pointing.find(GuideMark(.circle, .control(3)), on: seen))
        // timing-ok: an absence check; the mark's hop to the main actor has run by then.
        try await Task.sleep(for: .milliseconds(50))
        #expect(drawn.isEmpty)
    }

    @Test("Typing events keep both drafts with the same preview and never cover a later countdown")
    func typingDuringCountdown() {
        let session = AgentSession(clock: ManualClock())
        var previews: [String] = []
        var drafts: [AgentSession.ChatProgress] = []
        session.onStep = { step, progress in
            previews.append(step)
            drafts.append(progress)
        }
        let prefix = String(repeating: "test ", count: 9)
        session.completed(.type(prefix + "one"), on: nil)
        let countdown = AgentSession.Phase.confirming(.init(target: "Send", remaining: 3))
        session.preview(countdown)
        session.completed(.typeInto(3, prefix + "two"), on: nil)
        #expect(previews.count == 2)
        #expect(previews.first == previews.last)
        #expect(drafts == [.typing("Typing “\(prefix)one”"), .typing("Typing “\(prefix)two”")])
        #expect(session.phase == countdown)
        #expect(session.chatProgress == nil)
    }

    @Test("Dismissal clears typing progress and reports idle before a later voice failure")
    func dismissTyping() {
        let session = AgentSession(clock: ManualClock())
        var phases: [AgentSession.Phase] = []
        session.onChange = { phases.append($0) }
        session.completed(.type("draft"), on: nil)
        session.dismiss()
        #expect(session.chatProgress == nil)
        session.couldNotStart("Nothing heard")
        #expect(phases == [.acting("Typing “draft”"), .idle, .failed("Nothing heard")])
    }

    @Test("An initial send request, silence, a bare yes and a late approval never send")
    func countdown() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        let ran = Ran()
        session.start("send it") { run(["press #3\ndone\n"], executor: ran, hooks: $0) }
        try await until { session.pendingReview != nil }
        let review = try #require(session.pendingReview)
        #expect(review.draft.body == "See you Friday")
        session.goNow()
        #expect(session.answerReview("Yes!", to: review.id) == .handled)
        try await clock.waitForTimers()
        clock.advance(by: .seconds(3600))
        #expect(!session.approve(review.id))
        try await until { !session.phase.isRunning }
        #expect(ran.lines.withLock { $0.isEmpty })
    }

    @Test(
        "One deliberate answer sends only the reviewed draft and ends the planner stream",
        arguments: ["button", "Send it.", "send this message"])
    func now(answer: String) async throws {
        let session = AgentSession(clock: ManualClock())
        let ran = Ran()
        session.start("send it") { run(["press #3\npress #3\ndone\n"], executor: ran, hooks: $0) }
        try await until { session.pendingReview != nil }
        let id = try #require(session.replyID)
        #expect(session.runningID != id)
        let runID = try #require(session.runningID)
        #expect(session.answerReview("send it", to: runID) == .stale)
        if answer == "button" {
            #expect(session.approve(id))
        } else {
            #expect(session.answerReview(answer, to: id) == .handled)
        }
        #expect(!session.approve(id))
        try await until { session.phase == .finished("Message sent.") }
        #expect(ran.lines.withLock { $0 } == ["submit"])
    }

    @Test("A correction drops the old question even within the same run", arguments: [true, false])
    func replyDuringCountdown(onPresentation: Bool) async throws {
        let session = AgentSession(clock: ManualClock())
        let ran = Ran()
        let planner = ScriptedPlanner(pieces: ["press #3\ndone\n"])
        var first: UUID?
        let correct = {
            first = session.replyID
            #expect(session.reply("send it from Outlook", to: session.runningID ?? UUID()))
        }
        if onPresentation {
            session.onChange = { phase in
                guard case .confirming = phase else { return }
                session.onChange = nil
                correct()
            }
        }
        session.start("send it") { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: MacTargets())
            return AgentRun(
                task: "send it", planner: planner, observer: FixedObserver(seen),
                executor: GatedExecutor(ran, gate: gate, confirm: hooks.confirm))
        }
        if !onPresentation {
            try await until { session.pendingReview != nil }
            correct()
        }
        try await until { planner.asked.withLock { $0.count } == 2 && session.pendingReview != nil }
        #expect(planner.asked.withLock { $0.last?.corrections } == ["send it from Outlook"])
        let old = try #require(first)
        #expect(!session.approve(old))
        session.escape()
        #expect(session.phase == .stopped("Stopped before Send"))
        #expect(ran.lines.withLock { $0.isEmpty })
    }

    @Test("Cancel, takeover and restarting invalidate every answer", arguments: ["esc", "takeover", "restart", "stop"])
    func cancelReview(how: String) async throws {
        let session = AgentSession(clock: ManualClock())
        let ran = Ran()
        session.start("send it") { run(["press #3\n"], executor: ran, hooks: $0) }
        try await until { session.pendingReview != nil }
        let old = try #require(session.pendingReview?.id)
        switch how {
        case "esc": session.escape()
        case "takeover": session.takeOver()
        case "stop": #expect(session.answerReview("Stop.", to: old) == .handled)
        default: session.dismiss()
        }
        session.start("send another") { run(["press #3\n"], executor: ran, hooks: $0) }
        try await until { session.pendingReview != nil }
        #expect(session.answerReview("Send it", to: old) == .stale)
        session.escape()
        #expect(ran.lines.withLock { $0.isEmpty })
    }

    @Test("Outside a countdown it takes two Esc within the window to stop; the user's own input stops at once")
    func stopping() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        let slow = ScriptedPlanner { _ in
            AsyncThrowingStream {
                // timing-ok: a planner that never answers; the test stops the run itself.
                try await Task.sleep(for: .seconds(3600))
                return nil
            }
        }
        session.start("go", released: clock.now) { _ in
            AgentRun(task: "go", planner: slow, observer: FixedObserver(seen), executor: Ran(), turns: 1)
        }
        #expect(session.phase == .thinking("go"))
        session.escape()
        #expect(session.escapeArmed && session.phase.isRunning)
        try await until({ clock.waiting > 0 }, "the window's timer")
        clock.advance(by: .seconds(2))
        // Past the window the capsule stops offering "Esc again to stop", and one Esc arms again.
        try await until({ !session.escapeArmed }, "disarmed")
        session.escape()
        #expect(session.phase.isRunning)
        session.escape()
        #expect(session.phase == .stopped("Stopped"))

        session.start("again", released: clock.now) { _ in
            AgentRun(task: "go", planner: slow, observer: FixedObserver(seen), executor: Ran(), turns: 1)
        }
        session.takeOver()
        #expect(session.phase == .stopped("You took over"))
    }

    @Test("A plan needs an account and each API planner needs its own key")
    func planners() throws {
        let keys = ProviderTestKeys()
        let providers = ModelProviders(keys: keys, http: ProviderTestHTTP { _ in throw URLError(.cancelled) })
        let openAI = ModelSelection(connection: .openAI, modelID: "gpt-test")
        #expect(throws: AssistantError.self) { try providers.planner(for: openAI) }
        try keys.setKey("sk-test", for: try #require(CleanupProvider.openAI.keyAccount))
        _ = try providers.planner(for: openAI)
        #expect(throws: AssistantError.self) {
            try providers.planner(for: ModelSelection(connection: .openAI, modelID: " "))
        }
        let anthropic = ModelSelection(connection: .anthropic, modelID: "claude-test")
        #expect(throws: AssistantError.self) { try providers.planner(for: anthropic) }
        try keys.setKey("sk-ant", for: try #require(CleanupProvider.anthropic.keyAccount))
        _ = try providers.planner(for: anthropic)
        _ = try providers.planner(for: ModelSelection(connection: .chatGPT(UUID()), modelID: "gpt-test"))
    }

    @Test("A planner failure or a run out of turns ends in words, never a stuck session")
    func failures() async throws {
        let session = AgentSession(clock: ManualClock())
        session.start("go") { run(["wait 10\n"], executor: Ran(), hooks: $0) }
        try await until({ if case .failed = session.phase { true } else { false } }, "failed")
        session.start("go") { _ in
            AgentRun(
                task: "go", planner: ScriptedPlanner(pieces: ["done\n"]), observer: FixedObserver(seen, refuse: true),
                executor: Ran(), turns: 1)
        }
        try await until({ session.phase == .failed(AgentError.privateScreen.line) }, "private")
        // One line in the pill, the whole of it for the chat.
        #expect(session.failureDetail == AgentError.privateScreen.description)
    }

    @Test("A failure is logged by kind, never by what it carries")
    func failureKinds() {
        #expect(AgentSession.kind(AgentError.inputUnconfirmed) == "AgentError.inputUnconfirmed")
        #expect(AgentSession.kind(AgentError.noApp("Secret Notes")) == "AgentError.noApp")
        #expect(AgentSession.kind(AssistantError.notSetUp("Add a key")) == "AssistantError.notSetUp")
        #expect(AgentSession.kind(AssistantError.server(503)) == "AssistantError.server")
        #expect(AgentSession.kind(AssistantError.cutOff) == "AssistantError.cutOff")
        #expect(AgentSession.kind(URLError(.networkConnectionLost)) == "URLError -1005")
        #expect(AgentSession.kind(StepRefusal("typed hello")) == "StepRefusal")
    }

    @Test("Steps read as words, never coordinates")
    func words() {
        #expect(StepWords.describe(.click(PixelPoint(1, 2), button: .left, count: 1), nil) == "Clicking")
        #expect(StepWords.describe(.pressControl(3), seen) == "Pressing “Send”")
        #expect(StepWords.describe(.pressControl(9), seen) == "Pressing a button")
        #expect(StepWords.describe(.open(.app("Notes")), nil) == "Opening Notes")
        let long = String(repeating: "a", count: 40)
        #expect(StepWords.describe(.type(long), nil, preview: false) == "Typing “\(long)”")
        #expect(StepWords.describe(.type(long), nil) == "Typing “\(String(repeating: "a", count: 31))…”")
    }

    @Test("A held take goes to the speech model whole, its soft ending kept; silence is nothing heard")
    func spoken() async throws {
        let take = [Float](repeating: 0.2, count: Audio.sampleRate) + [Float](repeating: 0.004, count: Audio.sampleRate)
        let sent = Mutex(0)
        let text = try await SpokenTask.text(take, interrupted: false) { samples in
            sent.withLock { $0 = samples.count }
            return " open gmail "
        }
        #expect(text == "open gmail" && sent.withLock { $0 } == take.count)
        let silence = [Float](repeating: 0, count: Audio.sampleRate)
        await #expect(throws: SpokenTask.Problem.quiet) {
            _ = try await SpokenTask.text(silence, interrupted: false) { _ in "x" }
        }
        await #expect(throws: SpokenTask.Problem.interrupted) {
            _ = try await SpokenTask.text(take, interrupted: true) { _ in "x" }
        }
        await #expect(throws: SpokenTask.Problem.nothingHeard) {
            _ = try await SpokenTask.text(take, interrupted: false) { _ in "  " }
        }
    }
}
