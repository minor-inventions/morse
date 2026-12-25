import Foundation
import MorseDo
import MorseShell
import Testing

/// What the open card shows of a request that history doesn't hold.
@MainActor
@Suite struct ChatRequestCardTests {
    private func turns(_ desk: RequestDesk, choices: Chat.Choices? = nil) -> [Chat.Turn] {
        Chat.turns(
            history: desk.history.entries, live: desk.request?.live, unsaved: desk.request?.unsaved, choices: choices,
            keeping: desk.request?.editedDrawing)
    }

    @Test("A drawing control that asks which part shows its question, unmarked and unsaved")
    func controlAsksBack() throws {
        let desk = RequestDesk()
        desk.begin(.text, "Hide the gear", isLocal: true)
        #expect(turns(desk).isEmpty)
        desk.end(.control(VisualPartEdits.whichPart + "Left gear, Right gear."))
        let turn = try #require(turns(desk).last)
        #expect(turn.request == "Hide the gear")
        #expect(turn.message(during: .chat(.ready))?.text == "Which part? Left gear, Right gear.")
        #expect(turn.status(during: .chat(.ready)) == nil)
        #expect(desk.history.entries.isEmpty)
        desk.begin(.text, "The left one", isLocal: true)
        #expect(turns(desk).isEmpty)
    }

    @Test("A drawing control that only confirms a change adds nothing to the chat")
    func controlConfirms() {
        let desk = RequestDesk()
        desk.begin(.text, "Pause it", isLocal: true)
        desk.end(.control("Animation paused."))
        #expect(desk.request?.ending == .finished("Animation paused."))
        #expect(turns(desk).isEmpty)
        #expect(desk.history.entries.isEmpty)
    }

    @Test("A question answered with the drawing's own caption stays in the card, not in history")
    func captionInstead() throws {
        let desk = RequestDesk()
        desk.begin(.drawing(.explain), "Why does it turn?")
        desk.end(.shown("Two gears share one belt."))
        let turn = try #require(turns(desk).last)
        #expect(turn.reply == "Two gears share one belt.")
        #expect(turn.interruption == nil)
        #expect(desk.history.entries.isEmpty)
        desk.request?.closeCard()
        #expect(turns(desk).isEmpty)
    }

    @Test("An unsaved ending comes last, on today's first turn, and takes one of the card's places")
    func placement() async throws {
        let desk = RequestDesk()
        let yesterday = Date.now.addingTimeInterval(-86_400)
        for index in 1...Chat.shown {
            desk.history.add("Question \(index)", app: "", at: yesterday, answer: "Answer", steps: [])
        }
        await desk.answer("Why is the sky blue?", with: "I couldn’t finish that answer. Please try again.")
        let shown = turns(desk)
        #expect(shown.count == Chat.shown)
        #expect(shown.first?.request == "Question 2")
        let last = try #require(shown.last)
        #expect(last.request == "Why is the sky blue?")
        #expect(last.day == "Today")
        #expect(last.interruption == .failed)
    }

    @Test("An older question's answers aren't offered above an unsaved ending")
    func choicesGiveWay() async throws {
        let desk = RequestDesk()
        desk.history.add("Email Priya", app: "", answer: "Which Priya?", steps: [])
        let entry = try #require(desk.history.entries.first)
        let choices = Chat.Choices(entry: entry.id, answers: ["Priya Raman", "Priya Shah"])
        #expect(turns(desk, choices: choices).last?.choices.count == 2)
        await desk.answer("Why?", with: "I couldn’t finish that answer. Please try again.")
        let offered = turns(desk, choices: choices).flatMap(\.choices)
        #expect(offered.isEmpty)
    }

    @Test("Refused before it ran: a task is saved as failed, a question only stays in the card")
    func refusedBeforeRouting() {
        let intents: [(AssistantIntent, Bool)] = [
            (.act, true), (.local, true), (.review, true), (.continueAction, true), (.draw, false),
            (.edit, false), (.answer, false), (.followUp, false), (.clarify, false),
        ]
        for (intent, saved) in intents {
            let desk = RequestDesk()
            desk.begin(.init(intent), "Ask")
            desk.session.couldNotStart("Pick a model")
            #expect(desk.history.entries.count == (saved ? 1 : 0), "\(intent)")
            #expect(desk.history.entries.first?.interruption == (saved ? .failed : nil), "\(intent)")
            #expect((desk.request?.unsaved == nil) == saved, "\(intent)")
        }
        #expect(Chat.Request.Kind(nil) == .text)
    }

    @Test("A task refused as an answer hands over is saved once, with the full reason")
    func refusedHandOff() throws {
        let desk = RequestDesk()
        desk.begin(.text, "Open Notes")
        desk.session.preview(.thinking("Open Notes"))
        let answering = try #require(desk.request?.run)
        let accepted = desk.request?.handOff(to: .task, front: desk.mail, run: answering)
        #expect(accepted == true)
        desk.end(.failed("Allow Accessibility so Morse can click."))
        desk.session.dismiss()
        desk.session.couldNotStart("Allow Accessibility")
        #expect(desk.history.entries.map(\.answer) == ["Allow Accessibility so Morse can click."])
        #expect(desk.history.entries.first?.interruption == .failed)
        #expect(desk.request?.unsaved == nil)
    }

    @Test("Dictation gives its reason, and the pill is idle at once")
    func dictationSaysWhy() {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.stop("Stopped for dictation")
        desk.session.dismiss()
        #expect(desk.session.phase == .idle)
        #expect(desk.history.entries.map(\.answer) == ["Stopped for dictation"])
        #expect(desk.request?.recovery?.kind == .sent)
        #expect(desk.request?.unsaved == nil)
    }

    @Test("A failed edit keeps its drawing, and so its Retry edit, among the turns shown")
    func failedEditKeepsItsDrawing() throws {
        let desk = RequestDesk()
        let drawing = try desk.draw()
        for index in 1..<Chat.shown {
            desk.history.add("Question \(index)", app: "", answer: "Answer", steps: [])
        }
        desk.begin(.drawing(.edit), "Make the diagram simpler")
        desk.failEdit(of: drawing)
        #expect(desk.offered?.id == drawing.id)
        let shown = turns(desk)
        #expect(shown.count == Chat.shown)
        #expect(shown.first?.visual == drawing.visual)
        #expect(shown.dropFirst().first?.request == "Question 2")
        #expect(shown.last?.request == "Make the diagram simpler")
    }

    @Test("A failed edit keeps its drawing even when Check Sent takes the place of Retry edit")
    func failedEditKeepsItsDrawingBesideCheckSent() throws {
        let desk = RequestDesk()
        let drawing = try desk.draw()
        for index in 1...(Chat.shown - 2) {
            desk.history.add("Question \(index)", app: "", answer: "Answer", steps: [])
        }
        desk.sendMail()
        desk.session.stop("Stopped")
        desk.begin(.drawing(.edit), "Make the diagram simpler")
        desk.failEdit(of: drawing)
        #expect(desk.offered?.text == "Reply to Ana")
        let shown = turns(desk)
        #expect(shown.count == Chat.shown)
        #expect(shown.first?.visual == drawing.visual)
        #expect(shown.suffix(2).map(\.request) == ["Reply to Ana", "Make the diagram simpler"])
    }

    @Test("An answer from the drawing window saved after a failure leaves two rows with their own ids")
    func answerSavedAfterFailure() async throws {
        let desk = RequestDesk()
        await desk.answer("Why is the sky blue?", with: "I couldn’t finish that answer. Please try again.")
        let alone = try #require(turns(desk).last)
        desk.history.add("Why two gears?", app: "Morse", answer: "To reverse it.", steps: [], aboutDrawing: true)
        let shown = turns(desk)
        #expect(alone.id == "1")
        #expect(shown.map(\.request) == ["Why two gears?", "Why is the sky blue?"])
        #expect(Set(shown.map(\.id)).count == 2)
        #expect(shown.first?.id == "1")
    }
}
