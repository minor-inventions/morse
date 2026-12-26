import Foundation
import MorseDo
import MorseShell
import Testing

/// Handing over, late events and Continue.
@MainActor
@Suite struct ChatRequestRunTests {
    // MARK: Handing over

    @Test("An answer that becomes a task stays one request, and the old answer can't end it")
    func handOff() throws {
        let desk = RequestDesk()
        desk.begin(.text, "Reply to Ana")
        let answering = try #require(desk.request?.run)
        let accepted = desk.request?.handOff(to: .task, front: desk.mail, run: answering)
        #expect(accepted == true)
        #expect(desk.request?.live?.id == 1)
        #expect(desk.request?.takesReplies == true)
        let late = desk.request?.end(.finished("An answer after all"), run: answering)
        #expect(late == nil)
        let route = RequestRoute(AssistantIntent.act, context: .fresh, fromChat: true)
        let current = try #require(desk.request?.run)
        desk.request?.note(route: route, startsTask: true, run: current)
        desk.request?.note(startsTask: false, run: answering)
        desk.session.preview(.thinking("Reply to Ana"))
        desk.step("Clicking Reply")
        desk.session.preview(.finished("Done"))
        #expect(desk.history.entries.map(\.text) == ["Reply to Ana"])
        #expect(desk.history.entries.first?.steps == ["Clicking Reply"])
        #expect(desk.history.entries.first?.app == "Mail")
        #expect(desk.history.entries.first?.requestRoute == route)
        #expect(desk.history.entries.first?.startsTask == true)
    }

    @Test("An answer that becomes a drawing takes the drawing's route")
    func handOffToDrawing() {
        var request = Chat.Request(.text, "Show me a gear", id: 1, generation: 1)
        #expect(request.route == nil)
        let accepted = request.handOff(to: .drawing(.draw), run: request.run)
        #expect(accepted)
        #expect(request.route == .draw)
        #expect(!request.takesReplies)
    }

    @Test("After Stop, an answer still winding down can't start a task or be saved")
    func stoppedAnswerCannotAct() {
        var request = Chat.Request(.text, "Send it", id: 1, generation: 1)
        let answering = request.run
        request.stopping(at: .thinking)
        let handed = request.handOff(to: .task, run: answering)
        let saved = request.end(.finished("Sent"), run: answering)
        #expect(!handed)
        #expect(saved == nil)
        #expect(request.isRunning)
    }

    // MARK: Late events

    @Test("An answer from a replaced request changes nothing")
    func replacedAnswer() async throws {
        let desk = RequestDesk()
        var gate: CheckedContinuation<Void, Never>?
        var late: Chat.Request.Save?
        var returned = false
        desk.begin(.text, "Old")
        let old = try #require(desk.request?.run)
        desk.session.answer("Old") {
            await withCheckedContinuation { gate = $0 }
            late = desk.request?.end(.finished("Old answer"), run: old)
            returned = true
            return "Old answer"
        }
        while gate == nil { await Task.yield() }
        desk.session.dismiss()
        desk.begin(.text, "New")
        gate?.resume()
        for _ in 0..<500 where !returned { await Task.yield() }
        #expect(returned)
        #expect(late == nil)
        #expect(desk.request?.isRunning == true)
        #expect(desk.request?.live?.request == "New")
        #expect(desk.history.entries.isEmpty)
    }

    @Test("Nothing changes a request that has ended")
    func endedStays() {
        var request = Chat.Request(.task, "Open Notes", id: 1, generation: 1)
        let first = request.follow(.finished(nil), cardOpen: true)
        #expect(first?.reply == "Done")
        request.step("Clicking", progress: nil, during: .acting("Clicking"))
        request.correct("No")
        request.stopping(at: .caption("Late"))
        request.note(startsTask: true, run: request.run)
        let handed = request.handOff(to: .drawing(.draw), run: request.run)
        let endings = [
            request.follow(.failed("Late"), cardOpen: true), request.follow(.stopped("Late"), cardOpen: true),
            request.follow(.idle, cardOpen: true),
            request.end(.finished("Late"), run: request.run),
        ]
        #expect(!handed)
        #expect(endings.allSatisfy { $0 == nil })
        #expect(request.ending == .finished("Done"))
        #expect(request.kind == .task)
        #expect(request.unsaved == nil)
        #expect(request.stopNotice == nil)
    }

    // MARK: Continue

    @Test("Continue keeps its offer until it works, for ten minutes and the same model")
    func continuing() throws {
        let desk = RequestDesk()
        desk.begin(.task, "Explain lift")
        desk.session.preview(.thinking("Explain lift"))
        desk.request?.stopping(at: .caption("Wings"))
        desk.session.stop("Stopped")
        let entry = try #require(desk.history.entries.first)
        let offer = try #require(desk.request?.recovery)

        desk.begin(.continuing, "Continue")
        #expect(desk.request?.recovery == offer)
        #expect(desk.request?.live == nil)
        #expect(desk.request?.takesReplies == false)
        desk.session.preview(.thinking("Continue"))
        desk.session.preview(.finished("Couldn’t continue the reply."))
        #expect(desk.request?.recovery == offer)
        #expect(desk.request?.unsaved == nil)
        #expect(offer.matches(entry, generation: 1, now: entry.date.addingTimeInterval(599)))
        #expect(!offer.matches(entry, generation: 1, now: entry.date.addingTimeInterval(601)))
        #expect(!offer.matches(entry, generation: 2))

        desk.begin(.continuing, "Continue")
        desk.end(.finished("push air down."))
        #expect(desk.request?.recovery == nil)
        #expect(desk.history.entries == [entry])
    }

    @Test("A task that took steps never offers Continue")
    func continueNeverReplaysActions() {
        var request = Chat.Request(.task, "Open Notes", id: 1, generation: 1)
        request.step("Opening Notes", progress: nil, during: .acting("Opening Notes"))
        request.stopping(at: .caption("Opening it"))
        let stepped = request.follow(.stopped("Stopped"), cardOpen: true)
        #expect(stepped?.interruption == .stopped)
        #expect(stepped?.recovery == nil)

        var corrected = Chat.Request(.task, "Explain lift", id: 1, generation: 1)
        corrected.correct("Shorter")
        corrected.stopping(at: .caption("Wings"))
        let saved = corrected.follow(.stopped("Stopped"), cardOpen: true)
        #expect(saved?.interruption == .stopped)
        #expect(saved?.recovery == nil)
    }

    // MARK: File searches

    @Test("A file search stays out of the chat unless it fails, and is never saved")
    func localRequests() {
        let desk = RequestDesk()
        desk.begin(.task, "Find my Atlas project", isLocal: true)
        #expect(desk.request?.live == nil)
        desk.session.preview(.thinking("Find my Atlas project"))
        desk.session.preview(.finished("Found it"))
        #expect(desk.request?.unsaved == nil)
        desk.begin(.task, "Find my Atlas project", isLocal: true)
        desk.session.preview(.failed("Search isn’t ready"))
        #expect(desk.request?.unsaved?.reply == "Search isn’t ready")
        #expect(desk.history.entries.isEmpty)
    }
}
