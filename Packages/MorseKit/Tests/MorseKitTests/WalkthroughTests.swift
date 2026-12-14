import Testing

@testable import MorseAgent
@testable import MorseOverlay

@Suite struct WalkthroughTests {
    @Test("Only native controls can start a walkthrough or arm a single click")
    func consent() {
        var guide = Walkthrough(goal: "Export it", firstStep: "Open File.")
        #expect(guide.request(.click) == false)
        #expect(guide.request(.button) == false)
        #expect(guide.arm() == false)
        guide.start()
        #expect(guide.request(.click) == false)
        #expect(guide.arm() == true)
        #expect(guide.request(.click) == true)
        #expect(guide.request(.click) == false)
        #expect(guide.request(.button) == false)
        #expect(guide.checking)
        guide.heard("Now choose PDF.", cues: [.progressed])
        #expect(guide.step == 2)
        #expect(guide.request(.click) == false)
        #expect(guide.request(.button) == true)
        #expect(guide.instruction.contains("Export it") && guide.instruction.contains("Now choose PDF."))
    }

    @Test("An app or window switch disarms the click until the user explicitly continues")
    func paused() {
        var guide = Walkthrough(goal: "Fix it", firstStep: "Click here.")
        guide.start()
        #expect(guide.arm() == true)
        guide.pause()
        #expect(guide.request(.click) == false)
        #expect(guide.request(.button) == false)
        #expect(guide.arm() == false)
        #expect(guide.request(.continueHere) == true)
        guide.heard("You opened Help. Return to Edit.", cues: [.guide])
        #expect(guide.step == 1)
        #expect(!guide.armed)
        #expect(guide.request(.button) == true)
        guide.retry()
        #expect(guide.step == 1)
        #expect(guide.instruction.contains("Return to Edit."))
    }

    @Test("Changing windows during a check pauses it and ignores the old result")
    func pausedDuringCheck() {
        var guide = Walkthrough(goal: "Save", firstStep: "Click Save.")
        guide.start()
        #expect(guide.request(.button) == true)
        guide.pause()
        guide.heard("Done.", cues: [.complete])
        #expect(guide.state == .paused && guide.step == 1)
        #expect(guide.request(.button) == false)
        #expect(guide.request(.continueHere) == true)
    }

    @Test("Model tags outside a check cannot advance a guide or declare success")
    func completion() {
        var guide = Walkthrough(goal: "Export it", firstStep: "Open File.")
        guide.heard("Done.", cues: [.complete])
        #expect(!guide.finished)
        guide.start()
        guide.heard("Done.", cues: [.complete])
        #expect(!guide.finished)
        #expect(guide.request(.button) == true)
        guide.heard("It saved.", cues: [.complete, .progressed])
        #expect(guide.finished)
        #expect(guide.arm() == false)
        #expect(guide.request(.button) == false)
    }
}
