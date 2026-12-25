import Foundation
import MorseDo
import MorseShell
import Testing

/// An ending history won't hold, once the pill has shown it.
@MainActor
@Suite struct ChatRequestPillTests {
    private func refused(cardOpen: Bool) async -> RequestDesk {
        let desk = RequestDesk()
        desk.cardOpen = cardOpen
        await desk.answer("What is this?", with: VisualSession.withheld)
        return desk
    }

    @Test("A spoken question refused with the card closed is gone once its ending leaves the pill")
    func goneWithThePill() async {
        let desk = await refused(cardOpen: false)
        #expect(desk.request?.unsaved?.request == "What is this?")
        desk.session.dismiss()
        #expect(desk.request?.unsaved == nil)
        desk.cardOpen = true
        #expect(desk.request?.unsaved == nil)
        #expect(desk.history.entries.isEmpty)
    }

    @Test("It's gone when the ending runs out by itself, too")
    func goneAfterItsTime() async throws {
        let clock = ManualClock()
        let desk = RequestDesk(clock: clock)
        desk.cardOpen = false
        await desk.answer("What is this?", with: VisualSession.withheld)
        try await clock.waitForTimers()
        #expect(desk.request?.unsaved != nil)
        clock.advance(by: AgentSession.linger)
        for _ in 0..<500 where desk.session.phase != .idle {
            // timing-ok: a capped poll for the linger's own task, never a deadline.
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(desk.session.phase == .idle)
        #expect(desk.request?.unsaved == nil)
    }

    @Test("Opening chat while the pill shows the ending keeps it until the card closes")
    func openedFromThePill() async {
        let desk = await refused(cardOpen: false)
        desk.cardOpen = true
        desk.session.dismiss()
        #expect(desk.request?.unsaved?.reply == VisualSession.withheld)
        desk.request?.closeCard()
        #expect(desk.request?.unsaved == nil)
    }

    @Test("Listening for the next request takes the pill, so the last ending goes")
    func listeningTakesThePill() async {
        let desk = await refused(cardOpen: false)
        desk.session.listening("")
        #expect(desk.request?.unsaved == nil)
    }

    @Test("A card closed while the pill still shows the ending can be opened again with it")
    func closedUnderTheEnding() async {
        let desk = await refused(cardOpen: true)
        desk.cardOpen = false
        desk.request?.closeCard()
        #expect(desk.request?.unsaved != nil)
        desk.session.dismiss()
        #expect(desk.request?.unsaved == nil)
    }

    @Test("Closing and reopening the card while a request runs keeps the failure that follows")
    func reopenedWhileRunning() async {
        let desk = RequestDesk()
        desk.begin(.text, "What is this?")
        desk.session.answer("What is this?") { VisualSession.withheld }
        desk.cardOpen = false
        desk.request?.closeCard()
        desk.cardOpen = true
        await desk.settled()
        desk.session.dismiss()
        #expect(desk.request?.unsaved?.request == "What is this?")
    }

    @Test("A file search refused as an answer hands over reaches the pill before it goes")
    func refusedHandOff() throws {
        let desk = RequestDesk()
        desk.cardOpen = false
        desk.begin(.text, "Find my Atlas project")
        desk.session.preview(.thinking("Find my Atlas project"))
        let answering = try #require(desk.request?.run)
        let accepted = desk.request?.handOff(to: .task, isLocal: true, run: answering)
        #expect(accepted == true)
        desk.end(.failed("Allow Accessibility"))
        desk.session.dismiss()
        desk.session.couldNotStart("Allow Accessibility")
        #expect(desk.request?.unsaved?.reply == "Allow Accessibility")
        desk.session.dismiss()
        #expect(desk.request?.unsaved == nil)
    }
}
