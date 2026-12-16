import Foundation
import MorseContext
import MorseVoice
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseModels
@testable import MorseOverlay

@MainActor
@Suite struct GuidanceTests {
    private struct EmptyVoice: TextToSpeech {
        let name = "Empty"
        func speak(_ sentence: String) async throws -> SpokenAudio { .init(samples: [], sampleRate: 24_000) }
    }

    private struct FailedOutput: AudioOutput {
        func play(_ audio: SpokenAudio) async throws { throw CocoaError(.fileWriteUnknown) }
        func drain() async {}
        func stop() async {}
    }

    @Test("An unheard instruction cannot advance a walkthrough", arguments: [true, false])
    func unheard(empty: Bool) async {
        let voice: any TextToSpeech = empty ? EmptyVoice() : Ears()
        let output: any AudioOutput = empty ? Queue() : FailedOutput()
        let turn = AssistantTurn(
            assistant: Writer(pieces: ["[[progressed]]Choose PDF."]), voice: voice, output: output, provider: "Test")
        let answer = await turn.run(
            Question(text: "Check step", screen: DrawingTurnTests.screen, capabilities: .standard(cloud: true)))
        #expect(answer.text == "Choose PDF.")
        #expect(answer.heard.isEmpty)
        #expect(!answer.delivered && answer.cues.isEmpty)
    }

    @Test("A gradual resize still invalidates a mark placed on the original window")
    func gradualResize() async throws {
        let canvas = FakeCanvas()
        let world = MarkStageTests.World()
        let clock = ManualClock()
        let stage = MarkStageTests.stage(canvas, world, clock: clock)
        stage.show([.draw(MarkStageTests.a)])
        world.window?.origin.x += 10
        world.window?.size.width += 2
        try await windowCheck(clock)
        try await waitForDrawing { canvas.calls.count == 2 }
        try #require(stage.shown.first?.rect == MarkStageTests.a.rect.offsetBy(dx: 10, dy: 0))
        world.window?.size.width += 2
        try await windowCheck(clock)
        try await waitForDrawing { stage.shown.isEmpty }
    }

    @Test("Split offers never enter speech or conversation and can never run an action", arguments: [true, false])
    func offers(enabled: Bool) async {
        let voice = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: ["[[gu", "ide]][[handoff]]Start here.[[guide write]]"]),
            voice: voice, output: Queue(), provider: "Test")
        let caps: Capabilities = enabled ? .standard(cloud: true) : Capabilities()
        let answer = await turn.run(Question(text: "How?", screen: DrawingTurnTests.screen, capabilities: caps))
        #expect(answer.delivered)
        #expect(answer.text == "Start here." && answer.heard == "Start here.")
        #expect(voice.said.withLock { $0 } == ["Start here."])
        #expect(answer.cues == (enabled ? [.guide, .handoff] : []))
        #expect(answer.actions == 0)
    }

    @Test("New ink, a missing picture or disappearing text is not proof the user did anything")
    func evidence() {
        var window = Screen(app: "Shop", title: "Cart", picture: Data([1]))
        let original = Walkthrough.Evidence(window)
        window.focusHint = "Look here"
        window.forBrain = Data([2])
        window.elements = [.init(id: 1, role: "UserFocus", label: "Your circle")]
        #expect(!Walkthrough.Evidence(window).changed(from: original))
        window.picture = nil
        #expect(!Walkthrough.Evidence(window).changed(from: original))
        window.picture = Data([2])
        #expect(Walkthrough.Evidence(window).changed(from: original))
        window.picture = nil
        window.elements.append(.init(id: 2, role: "StaticText", label: "Paid"))
        #expect(Walkthrough.Evidence(window).changed(from: original))
        window.elements.append(.init(id: 3, role: "StaticText", label: "Details"))
        window.picture = Data([3])
        let detailed = Walkthrough.Evidence(window)
        window.elements.removeLast()
        window.picture = nil
        window.cut = true
        #expect(!Walkthrough.Evidence(window).changed(from: detailed))
    }

    @Test("A spoken clarification cannot use up the evidence for the next step check")
    func clarification() throws {
        let first = Walkthrough.Evidence(Screen(app: "Editor", title: "Draft"))
        let ready = Walkthrough.Evidence(Screen(app: "Editor", title: "Export"))
        var guide = Walkthrough(goal: "Save", firstStep: "Click Export.", evidence: first)
        guide.start()
        guide.heard("Choose a format.", cues: [.progressed], evidence: ready)
        let earlier = try #require(guide.evidence)
        #expect(ready.changed(from: earlier))
        #expect(guide.request(.button) == true)
        guide.heard("Choose PDF.", cues: [.progressed], evidence: ready)
        let later = try #require(guide.evidence)
        #expect(!ready.changed(from: later))
        #expect(guide.step == 2)
    }

    @Test("A chart can change while the window's text stays the same")
    func changingChart() {
        var conversation = Conversation(at: 0)
        var chart = Screen(app: "Charts", picture: Data([1]))
        let turn = conversation.beginTurn()
        _ = conversation.question("Sales?", screen: chart, capabilities: Capabilities())
        var answer = AssistantTurn.Answer()
        answer.heard = "Ten units."
        conversation.add("Sales?", answer, at: 1, from: turn)
        chart.picture = Data([2])
        let changed = conversation.question("And now?", screen: chart, capabilities: Capabilities())
        #expect(AssistantPrompt.picture(changed) == Data([2]))
        #expect(!changed.screenUnchanged)
        let repeated = conversation.question("Sure?", screen: chart, capabilities: Capabilities())
        #expect(repeated.screenUnchanged)
        #expect(AssistantPrompt.picture(repeated) == nil)
        chart.picture = nil
        #expect(!conversation.question("Which chart?", screen: chart, capabilities: Capabilities()).screenUnchanged)
    }

    @Test("Replay follows actual page steps without another request or any page script")
    func revisit() {
        let canvas = FakePageCanvas()
        let stage = PageStage(canvas: canvas)
        stage.hold()
        stage.open("Invoice")
        stage.light(1)
        stage.light(3)
        stage.light(3)
        stage.finish()
        #expect(stage.steps == [1, 3])
        stage.revisit(0)
        #expect(canvas.calls.last == .light(1) && stage.currentStep == 0)
        stage.revisit(-1)
        #expect(stage.currentStep == 0)
        stage.revisit(1)
        #expect(canvas.calls.last == .light(3))
        stage.open("Next")
        #expect(stage.steps.isEmpty)
        stage.clear()
    }

    @Test("Scrubbing a board leaves the full diagram ready for a follow-up")
    func replayBoard() {
        let canvas = FakeBoardCanvas()
        let stage = BoardStage(canvas: canvas)
        stage.hold()
        stage.show(BoardStageTests.step([.node(id: "a", label: "Pickup")]))
        stage.show(BoardStageTests.step([.node(id: "b", label: "Shipping")]))
        stage.finish()
        stage.revisit(0)
        #expect(canvas.calls.last == .show(steps: 1))
        #expect(stage.currentStep == 0 && stage.stepCount == 2)
        stage.show(BoardStageTests.step([.edge(from: "a", to: "b", label: nil)]))
        #expect(canvas.calls.last == .show(steps: 3))
        stage.clear()
        #expect(stage.stepCount == 0)
    }

    @Test("A held hint stays until the user acts, but still clears on a private screen")
    func holdMark() async throws {
        let canvas = FakeCanvas()
        let world = MarkStageTests.World()
        let clock = ManualClock()
        let stage = MarkStageTests.stage(canvas, world, linger: .milliseconds(10), clock: clock)
        stage.show([.draw(MarkStageTests.a)])
        stage.finish()
        stage.hold()
        // Well past the linger, three window checks later: still up, and only the check waits.
        for _ in 0..<3 { try await windowCheck(clock) }
        try await clock.waitForTimers(1)
        #expect(stage.shown == [MarkStageTests.a])
        #expect(clock.waiting == 1)
        world.allowed = false
        try await windowCheck(clock)
        try await waitForDrawing { stage.shown.isEmpty }
    }

    @Test("Held marks follow a moved window and disappear on a resize")
    func moveWhileWaiting() async throws {
        let canvas = FakeCanvas()
        let world = MarkStageTests.World()
        let clock = ManualClock()
        let stage = MarkStageTests.stage(canvas, world, clock: clock)
        stage.hold()
        stage.show([.draw(MarkStageTests.a)])
        stage.finish()
        world.window = MarkStageTests.window.offsetBy(dx: 75, dy: 120)
        try await windowCheck(clock)
        try await waitForDrawing { stage.shown.first?.rect == MarkStageTests.a.rect.offsetBy(dx: 75, dy: 120) }
        world.window = MarkStageTests.window.insetBy(dx: 75, dy: 50)
        try await windowCheck(clock)
        try await waitForDrawing { stage.shown.isEmpty }
    }

    @Test("An ordinary mark also clears on resize and never reappears after scrolling")
    func ordinaryMark() async throws {
        let canvas = FakeCanvas()
        let world = MarkStageTests.World()
        let clock = ManualClock()
        let stage = MarkStageTests.stage(canvas, world, clock: clock)
        stage.show([.draw(MarkStageTests.a)])
        world.window = MarkStageTests.window.insetBy(dx: 40, dy: 40)
        try await windowCheck(clock)
        try await waitForDrawing { stage.shown.isEmpty }
        world.window = MarkStageTests.window
        stage.show([.draw(MarkStageTests.b)])
        stage.invalidate()
        stage.show([.draw(MarkStageTests.a)])
        #expect(stage.shown.isEmpty)
    }

    /// Runs the stage's next window check (every 20 ms in these tests) on the test's clock.
    private func windowCheck(_ clock: ManualClock) async throws {
        try await clock.waitForTimers(1)
        clock.advance(by: .milliseconds(20))
    }
}
