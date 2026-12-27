import Foundation
import MorseDo
import MorseShell
import Testing

/// What an interrupted request still offers, and to which model.
@MainActor
@Suite struct ChatRequestOfferTests {
    /// A drawing typed over a task that may have sent mail.
    private func interrupted(by text: String = "Draw a gear", _ route: VisualRoute = .draw) -> RequestDesk {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.stop("Stopped for a new request")
        desk.begin(.drawing(route), text)
        return desk
    }

    // MARK: Check Sent

    @Test("A drawing typed over a Mail task leaves Check Sent on the task, while it draws and if it fails")
    func checkSentOutlivesAFailedDrawing() {
        let desk = interrupted()
        #expect(desk.offered?.text == "Reply to Ana")
        desk.session.preview(.thinking("Draw a gear"))
        desk.session.preview(.finished("I couldn’t finish that drawing. Try again."))
        #expect(desk.request?.unsaved?.request == "Draw a gear")
        #expect(desk.request?.recovery?.kind == .sent)
        #expect(desk.offered?.text == "Reply to Ana")
        desk.begin(.text, "Pause it", isLocal: true)
        desk.end(.control("Animation paused."))
        #expect(desk.offered?.text == "Reply to Ana")
    }

    @Test("Once something newer is saved, Check Sent is gone, and the newer entry never gets it")
    func checkSentGivesWay() async {
        let desk = interrupted()
        desk.history.add("Draw a gear", app: "Morse", answer: "A gear.", steps: [])
        #expect(desk.offered == nil)
        desk.end(.finished("A gear."))
        #expect(desk.request?.recovery == nil)

        let task = interrupted()
        task.begin(.task, "Open Notes")
        task.session.preview(.thinking("Open Notes"))
        task.session.stop("Stopped")
        #expect(task.history.entries.first?.text == "Open Notes")
        #expect(task.request?.recovery == nil)
    }

    @Test("A failed edit offers Retry edit, unless Check Sent is still on the card")
    func checkSentBeforeRetry() throws {
        let desk = RequestDesk()
        let drawing = try desk.draw()
        desk.sendMail()
        desk.session.stop("Stopped for a new request")
        desk.begin(.drawing(.edit), "Make the diagram simpler")
        desk.failEdit(of: drawing)
        #expect(desk.request?.recovery?.kind == .sent)
        #expect(desk.offered?.text == "Reply to Ana")

        desk.history.add("Why three servers?", app: "Morse", answer: "To share it.", steps: [], aboutDrawing: true)
        desk.begin(.drawing(.edit), "Make the diagram simpler")
        desk.failEdit(of: drawing)
        let revision = try #require(drawing.visual?.flow.revision)
        #expect(desk.request?.recovery?.kind == .edit(revision, "Make the diagram simpler"))
    }

    // MARK: Changing the model

    @Test("Changing the model while a reply stops never offers Continue to the new one", arguments: [true, false])
    func continueStaysWithItsModel(handedOver: Bool) throws {
        let desk = RequestDesk()
        desk.begin(handedOver ? .text : .task, "Explain lift")
        if handedOver, let run = desk.request?.run {
            let accepted = desk.request?.handOff(to: .task, run: run)
            #expect(accepted == true)
        }
        desk.session.preview(.thinking("Explain lift"))
        desk.request?.stopping(at: .caption("Wings push air"))
        desk.generation = 2
        desk.session.dismiss()
        #expect(desk.history.entries.first?.answer == "Wings push air")
        #expect(desk.request?.recovery?.kind == .reply)
        #expect(desk.offered == nil)
        desk.generation = 1
        #expect(desk.offered?.text == "Explain lift")
    }

    @Test("Changing the model doesn't hide Check Sent, which sends it nothing")
    func checkSentSurvivesAModelChange() {
        let desk = RequestDesk()
        desk.sendMail()
        desk.session.stop("Stopped")
        desk.generation = 2
        #expect(desk.offered?.text == "Reply to Ana")
    }
}
