import Foundation
import MorseDo
import MorseShell
import Testing

@MainActor
@Suite struct ChatRequestTests {
    // MARK: A failed or refused answer stays in the card

    @Test("A refused answer stays in the open card with its question, past the pill's ending")
    func refusalStays() async throws {
        let desk = RequestDesk()
        await desk.answer("What is this?", with: VisualSession.withheld)
        desk.session.dismiss()
        #expect(desk.session.phase == .idle)
        let turn = try #require(desk.request?.unsaved)
        #expect(turn.request == "What is this?")
        #expect(turn.message(during: .chat(.ready))?.text == VisualSession.withheld)
        #expect(turn.status(during: .chat(.ready)) == .failed)
        #expect(desk.request?.live == nil)
    }

    @Test("A failed drawing stays with its question")
    func failedDrawingStays() throws {
        var request = Chat.Request(.drawing(.draw), "Draw a gear", id: 4, generation: 1)
        let saved = request.follow(.finished("I couldn’t finish that drawing. Try again."), cardOpen: true)
        #expect(saved == nil)
        let turn = try #require(request.unsaved)
        #expect(turn.id == "4")
        #expect(turn.request == "Draw a gear")
        #expect(turn.reply == "I couldn’t finish that drawing. Try again.")
    }

    @Test("An ambiguous local app or file stays in the open card and out of history")
    func localQuestion() {
        var request = Chat.Request(.task, "Open PDF Expert", id: 1, generation: 1, isLocal: true)
        let question = "Which app or file should I open?"
        #expect(request.follow(.finished(question), cardOpen: true) == nil)
        #expect(Chat.turns(history: [], unsaved: request.unsaved).first?.reply == question)
        #expect(Chat.task("What time is it?", history: []) == "What time is it?")
    }

    @Test("A question refused before it ran shows the full reason")
    func refusedBeforeItRan() {
        var request = Chat.Request(.text, "Why is the sky blue?", id: 1, generation: 1)
        let saved = request.follow(.failed("Pick a model"), detail: "Pick a model in Settings.", cardOpen: true)
        #expect(saved == nil)
        #expect(request.unsaved?.reply == "Pick a model in Settings.")
    }

    @Test("A refused question never enters history or a later request")
    func refusalStaysPrivate() async {
        let desk = RequestDesk()
        await desk.answer("My secret question", with: VisualSession.withheld)
        desk.session.dismiss()
        #expect(desk.history.entries.isEmpty)
        desk.begin(.text, "Next question")
        #expect(desk.request?.unsaved == nil)
        #expect(Chat.task("Next question", history: desk.history.entries) == "Next question")
    }

    @Test("Closing the card clears the failure, but not a request still running")
    func closingTheCard() {
        var request = Chat.Request(.text, "Why?", id: 1, generation: 1)
        request.closeCard()
        _ = request.follow(.finished("I couldn’t finish that answer."), cardOpen: true)
        _ = request.follow(.idle, cardOpen: true)
        let shownAfterwards = request.unsaved != nil
        request.closeCard()
        #expect(shownAfterwards)
        #expect(request.unsaved == nil)
    }

    @Test("Asking again after a failure saves one exchange, the one that worked")
    func retry() async {
        let desk = RequestDesk()
        await desk.answer("Why is the sky blue?", with: "I couldn’t finish that answer.")
        desk.begin(.text, "Why is the sky blue?")
        desk.end(.finished("Scattering."))
        #expect(desk.history.entries.map(\.answer) == ["Scattering."])
        #expect(desk.history.entries.first?.interruption == nil)
        #expect(desk.request?.unsaved == nil)
    }

    // MARK: An interrupted task is saved

    @Test("Dictation over a task saves it as stopped, with its steps, correction and Check Sent")
    func dictationInterrupts() throws {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.dismiss()
        #expect(desk.session.phase == .idle)
        let entry = try #require(desk.history.entries.first)
        #expect(entry.text == "Reply to Ana")
        #expect(entry.app == "Mail")
        #expect(entry.interruption == .stopped)
        #expect(entry.steps == RequestDesk.sendSteps)
        #expect(entry.corrections?.map(\.text) == ["Say Tuesday"])
        let recovery = try #require(desk.request?.recovery)
        #expect(recovery.kind == .sent)
        #expect(recovery.matches(entry, generation: 1))
    }

    @Test("A new request while a stopped reply winds down keeps the words shown, and Continue")
    func interruptedWhileStopping() throws {
        let desk = RequestDesk()
        desk.begin(.task, "Explain lift")
        desk.session.preview(.thinking("Explain lift"))
        desk.request?.stopping(at: .caption("Wings push air"))
        desk.session.dismiss()
        let entry = try #require(desk.history.entries.first)
        #expect(entry.answer == "Wings push air")
        #expect(entry.interruption == .stopped)
        #expect(desk.request?.recovery?.kind == .reply)
    }

    @Test("Typing a drawing request over a task saves the task, like a spoken request does")
    func contentRequestInterrupts() throws {
        let typed = RequestDesk()
        typed.sendMail()
        typed.session.dismiss()
        typed.begin(.drawing(.draw), "Draw a gear")
        let spoken = RequestDesk()
        spoken.sendMail()
        spoken.session.stop("Stopped")
        #expect(typed.history.entries.count == 1)
        #expect(typed.history.entries.first?.steps == spoken.history.entries.first?.steps)
        #expect(typed.history.entries.first?.interruption == spoken.history.entries.first?.interruption)
        #expect(typed.history.entries.first?.answer == spoken.history.entries.first?.answer)
        #expect(typed.request?.live?.id == 2)
    }

    @Test("A failed task is saved and marked failed, and offers Check Sent only after a send")
    func failedTask() {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.preview(.failed("Something went wrong"))
        #expect(desk.history.entries.first?.interruption == .failed)
        #expect(desk.request?.recovery?.kind == .sent)
        #expect(desk.request?.unsaved == nil)

        var request = Chat.Request(.task, "Open Notes", id: 1, generation: 1)
        request.step("Opening Notes", progress: nil)
        request.step(StepWords.goingAhead("Delete"), progress: nil)
        let saved = request.follow(.failed("Failed"), detail: "Morse couldn't finish it.", cardOpen: true)
        #expect(saved?.recovery == nil)
        #expect(saved?.reply == "Morse couldn't finish it.")
    }

    @Test("A stopped answer isn't saved, and says what stopped")
    func stoppedAnswers() {
        let notices: [(Chat.Request.Kind, String)] = [
            (.text, "Reply stopped."), (.drawing(.explain), "Reply stopped."),
            (.drawing(.draw), "Drawing stopped."), (.drawing(.edit), "Edit stopped. Drawing unchanged."),
        ]
        for (kind, notice) in notices {
            var request = Chat.Request(kind, "Ask", id: 1, generation: 1)
            #expect(request.stopNotice == nil)
            let saved = request.follow(.stopped("Stopped"), cardOpen: true)
            #expect(saved == nil)
            #expect(request.stopNotice == notice)
        }
    }

    // MARK: Nothing carries over

    @Test("A task refused after an interrupted Mail send doesn't offer Check Sent")
    func sendEvidenceStaysWithItsTask() {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.dismiss()
        desk.begin(.task, "Open Notes")
        desk.session.couldNotStart("Allow Accessibility in System Settings")
        #expect(desk.history.entries.first?.text == "Open Notes")
        #expect(desk.history.entries.first?.interruption == .failed)
        #expect(desk.request?.recovery == nil)
    }

    @Test("A new task starts with no steps, correction, words or sent mail from the last")
    func inheritsNothing() {
        let desk = RequestDesk()
        desk.sendMail()
        desk.request?.stopping(at: .caption("Sending it"))
        desk.session.dismiss()
        desk.begin(.task, "Explain lift")
        #expect(desk.request?.live?.steps == [])
        #expect(desk.request?.live?.corrections == [])
        desk.session.preview(.thinking("Explain lift"))
        desk.session.stop("Stopped")
        #expect(desk.history.entries.first?.answer == "Stopped")
        #expect(desk.request?.recovery == nil)
    }
}
