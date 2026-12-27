import Foundation
import MorseDecide
import MorseShell
import Synchronization
import Testing

@testable import MorseDo

extension AgentSessionTests {
    @Test(
        "One deliberate answer sends only the reviewed draft and ends the planner stream",
        arguments: ["button", "Send it.", "send this message"])
    func now(answer: String) async throws {
        let session = AgentSession(clock: ManualClock())
        let ran = SessionHands()
        session.start("send it") { run(["press #3\npress #3\ndone\n"], executor: ran, hooks: $0) }
        try await awaitSession { session.pendingReview != nil }
        let id = try #require(session.replyID)
        #expect(session.runningID != id)
        let runID = try #require(session.runningID)
        #expect(session.answerReview("send it", to: runID) == .stale)
        switch answer {
        case "button": #expect(session.approve(id))
        case "Send it.":
            var take = PushToTalk()
            let start = ContinuousClock.now
            #expect(take.keyDown(at: start) == .listen)
            session.listening("")
            let up = start + .seconds(1)
            #expect(take.keyUp(at: up) == .finish(held: .seconds(1)))
            guard case .run(let words, _) = take.heard(.success(answer)) else {
                Issue.record("No voice reply")
                return
            }
            #expect(session.answerReview(words, to: id) == .handled)
        default:
            var draft = Chat.Draft()
            draft.edit(answer, during: session.replyID)
            guard case .reply(let bound) = draft.destination else { Issue.record("No reply"); return }
            #expect(session.answerReview(draft.text, to: bound) == .handled)
        }
        #expect(!session.approve(id))
        try await awaitSession { session.phase == .finished("Message sent.") }
        #expect(ran.lines.withLock { $0 } == ["submit"])
    }

    @Test("A correction drops the old question even within the same run", arguments: [true, false])
    func replyDuringCountdown(onPresentation: Bool) async throws {
        let session = AgentSession(clock: ManualClock())
        let ran = SessionHands()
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
                task: "send it", planner: planner, observer: FixedObserver(sessionSight),
                executor: GatedExecutor(ran, gate: gate, confirm: hooks.confirm))
        }
        if !onPresentation {
            try await awaitSession { session.pendingReview != nil }
            correct()
        }
        try await awaitSession { planner.asked.withLock { $0.count } == 2 && session.pendingReview != nil }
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
        let ran = SessionHands()
        session.start("send it") { run(["press #3\n"], executor: ran, hooks: $0) }
        try await awaitSession { session.pendingReview != nil }
        let old = try #require(session.pendingReview?.id)
        var take = PushToTalk()
        let start = ContinuousClock.now
        _ = take.keyDown(at: start)
        _ = take.keyUp(at: start + .seconds(1))
        switch how {
        case "esc": session.escape()
        case "takeover": session.takeOver()
        case "stop": #expect(session.answerReview("Stop.", to: old) == .handled)
        default: session.dismiss()
        }
        session.start("send another") { run(["press #3\n"], executor: ran, hooks: $0) }
        try await awaitSession { session.pendingReview != nil }
        guard case .run(let late, _) = take.heard(.success("Send it")) else {
            Issue.record("Expected a delayed transcript")
            return
        }
        #expect(session.answerReview(late, to: old) == .stale)
        session.escape()
        #expect(ran.lines.withLock { $0.isEmpty })
    }

}

extension AgentSessionTests {
    @Test("An unrelated Delete still counts down, hurries and cancels", arguments: ["wait", "now", "escape"])
    func ordinaryCountdown(action: String) async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        let ran = SessionHands()
        var seen = sessionSight
        seen.controls = [.init(number: 3, role: "button", label: "Delete", value: nil, frame: .zero)]
        session.start("delete") { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil))
            return AgentRun(
                task: "delete", planner: ScriptedPlanner(pieces: ["press #3\ndone\n"]),
                observer: FixedObserver(seen), executor: GatedExecutor(ran, gate: gate, confirm: hooks.confirm))
        }
        for remaining in [3, 2, 1] {
            try await awaitSession {
                session.phase == .confirming(.init(target: "Delete", remaining: remaining, app: "Mail"))
            }
            #expect(ran.lines.withLock { $0.isEmpty })
            try await clock.waitForTimers()
            if action == "now" { session.goNow(); break }
            if action == "escape" { session.escape(); break }
            clock.advance(by: .seconds(1))
        }
        try await awaitSession { !session.phase.isRunning }
        #expect(ran.lines.withLock { $0 } == (action == "escape" ? [] : ["press", "done"]))
    }
}

extension AgentSessionTests {
    @Test("Stopping or correcting a suspended recheck never offers Check Sent", arguments: [true, false])
    func pausedRead(correct: Bool) async throws {
        let desk = RequestDesk()
        desk.begin(.task, "Reply to Ana")
        let session = desk.session
        let (resume, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let hands = SessionHands { for await _ in resume { break } }
        session.start("send it") { run(["press #3\ndone\n"], executor: hands, hooks: $0) }
        try await awaitSession { session.pendingReview != nil }
        let id = try #require(session.pendingReview?.id)
        #expect(session.approve(id))
        try await awaitSession { hands.reads.withLock { $0 } == 2 }
        if correct {
            #expect(session.reply("Actually, Thursday", to: session.runningID ?? UUID()))
            signal.yield()
            try await awaitSession { session.pendingReview != nil || !session.phase.isRunning }
        }
        session.stop()
        signal.finish()
        #expect(hands.lines.withLock { $0.isEmpty })
        #expect(desk.request?.recovery == nil)
    }

    @Test("A lost acknowledgment reaches Check Sent exactly once through the session callback")
    func mailRecovery() async throws {
        let desk = RequestDesk()
        desk.begin(.task, "Reply to Ana")
        let session = desk.session
        let hands = SessionHands(result: .unknown)
        session.start("send it") { run(["press #3\npress #3\n"], executor: hands, hooks: $0) }
        try await awaitSession { session.pendingReview != nil }
        let id = try #require(session.pendingReview?.id)
        #expect(session.approve(id))
        try await awaitSession { !session.phase.isRunning }
        #expect(hands.lines.withLock { $0 } == ["submit"])
        #expect(desk.request?.recovery?.kind == .sent)
        #expect(desk.history.entries.first?.steps == [StepWords.goingAhead("Send")])
    }
}
