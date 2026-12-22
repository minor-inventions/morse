import Foundation
import MorseDo
import MorseShell
import Testing

@MainActor
struct ChatStopTests {
    @Test func waitsForWorkerAndRejectsLateAnswers() async throws {
        let session = AgentSession()
        var gate: CheckedContinuation<String, Never>?
        session.answer("draw") { await withCheckedContinuation { gate = $0 } }
        while gate == nil { await Task.yield() }
        let id = try #require(session.runningID)
        #expect(!session.requestStop(UUID()))
        #expect(session.requestStop(id))
        #expect(!session.requestStop(id))
        session.escape()
        session.stop()
        session.answerPreview("stale")
        #expect(session.chatProgress == nil)
        #expect(session.runningID == nil)
        #expect(session.stoppingID == id)
        #expect(session.phase.isRunning)
        #expect(Chat.Stop(session: session, drive: false, route: .edit, hasSteps: false)?.pending == true)
        gate?.resume(returning: "too late")
        for _ in 0..<500 where session.phase.isRunning { await Task.yield() }
        #expect(session.phase == .stopped("Stopped"))
        #expect(session.stoppingID == nil)
    }

    @Test func replacementOwnsItsResult() async throws {
        let session = AgentSession()
        session.answer("old") { "old" }
        let id = try #require(session.runningID)
        #expect(session.requestStop(id))
        session.answer("new") { "new" }
        #expect(!session.requestStop(id))
        for _ in 0..<500 where session.phase.isRunning { await Task.yield() }
        #expect(session.phase == .finished("new"))
    }

    @Test func stopsAStreamingPlannerWithoutSendingTheDraft() async throws {
        let session = AgentSession()
        let (stream, sink) = AsyncThrowingStream<String, any Error>.makeStream()
        defer { sink.finish() }
        let planner = ScriptedPlanner { _ in stream }
        session.start("explain") { _ in
            AgentRun(task: "explain", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
        }
        let id = try #require(session.runningID)
        var draft = Chat.Draft()
        draft.edit("Go slower", during: id)
        sink.yield("say \"The plane banks.\"\n")
        for _ in 0..<500 where session.chatProgress == nil {
            // timing-ok: bounded poll for the planner reader, no fixed event deadline.
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(session.chatProgress == .caption("The plane banks."))
        #expect(session.requestStop(id))
        #expect(session.chatProgress == .caption("The plane banks."))
        #expect(!session.reply(draft.text, to: id))
        sink.yield("done \"Late result\"\n")
        for _ in 0..<500 where session.phase.isRunning {
            // timing-ok: bounded poll for cancellation.
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(session.phase == .stopped("Stopped"))
        #expect(draft.destination == .reply(id))
        #expect(draft.text == "Go slower")
    }

    @Test func placement() {
        let session = AgentSession()
        func control(_ route: VisualRoute? = nil, steps: Bool = false, drive: Bool = false) -> Chat.Stop.Kind? {
            Chat.Stop(session: session, drive: drive, route: route, hasSteps: steps)?.kind
        }
        #expect(control() == nil)
        session.preview(.thinking("test"))
        #expect(control() == .reply)
        #expect(control(.explain) == .reply)
        #expect(control(.edit) == .edit)
        #expect(control(.draw) == .drawing)
        #expect(control(steps: true) == .task)
        #expect(control(drive: true) == nil)
        session.preview(.confirming(.init(target: "Send", remaining: 2)))
        #expect(control(steps: true) == nil)
        if let id = session.runningID { #expect(!session.requestStop(id)) }
        session.escape()
        #expect(session.phase == .stopped("Stopped before Send"))
    }
}
