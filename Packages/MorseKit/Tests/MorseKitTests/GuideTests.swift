import CoreGraphics
import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

/// Guide mode: asked how to do something, the planner points at it on screen instead of
/// doing it.
@Suite struct GuideTests {
    @Test("point, circle, highlight and arrow read as marks on a control or a spot")
    func grammar() throws {
        #expect(try AgentCommand.parse("point #2") == .show(GuideMark(.point, .control(2))))
        #expect(try AgentCommand.parse("circle 640 212") == .show(GuideMark(.circle, .pixel(PixelPoint(640, 212)))))
        #expect(try AgentCommand.parse("highlight #1") == .show(GuideMark(.highlight, .control(1))))
        #expect(
            try AgentCommand.parse(#"arrow #2 "then Back""#)
                == .show(GuideMark(.arrow, .control(2), text: "then Back")))
        #expect(try AgentCommand.parse("arrow 10 20") == .show(GuideMark(.arrow, .pixel(PixelPoint(10, 20)))))
    }

    @Test("A highlight needs a control, only an arrow takes words, and nothing else follows")
    func grammarRefusals() {
        #expect(throws: LineError.self) { try AgentCommand.parse("highlight 10 20") }
        #expect(throws: LineError.self) { try AgentCommand.parse(#"circle #2 "here""#) }
        #expect(throws: LineError.self) { try AgentCommand.parse("point") }
        #expect(throws: LineError.self) { try AgentCommand.parse("circle #2 #3") }
        #expect(AgentCommand.meant("circle#4"))
    }

    @Test("A mark draws nothing on the Mac by itself, but is planned from the picture")
    func notAnAction() {
        let mark = AgentCommand.show(GuideMark(.circle, .control(2)))
        #expect(!mark.acts)
        #expect(mark.looks)
        #expect(mark.verb == "show")
    }

    @Test("A control is found where Accessibility read it, with the window, app and what's around it")
    func onControl() throws {
        var observation = AgentFixtures.observation
        observation.pid = 42
        observation.windowFrame = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let found = try Pointing.find(GuideMark(.arrow, .control(2), text: "then Back"), on: observation)
        #expect(found.kind == .arrow)
        #expect(found.rect == CGRect(x: 90, y: 45, width: 18, height: 18))
        #expect(found.text == "then Back")
        #expect(found.window == CGRect(x: 0, y: 25, width: 1440, height: 875))
        #expect(found.pid == 42)
        #expect(found.secrets == [CGRect(x: 500, y: 400, width: 200, height: 24)])
        #expect(found.others.count == 2)
    }

    @Test("A spot in the picture becomes a fingertip-sized place on screen")
    func onSpot() throws {
        // 1280×800 pixels show 1440×900 points: pixel 640,400 is point 720,450.
        let found = try Pointing.find(GuideMark(.circle, .pixel(PixelPoint(640, 400))), on: AgentFixtures.observation)
        #expect(found.rect == CGRect(x: 704, y: 434, width: 32, height: 32))
    }

    @Test("No mark on a password field, a control that isn't there, or a spot without a picture")
    func refusals() {
        let observation = AgentFixtures.observation
        #expect(throws: StepRefusal.self) { try Pointing.find(GuideMark(.circle, .control(3)), on: observation) }
        #expect(throws: StepRefusal.self) { try Pointing.find(GuideMark(.circle, .control(9)), on: observation) }
        #expect(throws: StepRefusal.self) {
            try Pointing.find(GuideMark(.point, .pixel(PixelPoint(1, 1))), on: Sight(app: "Safari"))
        }
        #expect(throws: StepRefusal.self) {
            try Pointing.find(GuideMark(.point, .pixel(PixelPoint(2000, 1))), on: observation)
        }
    }

    @Test("An arrow's words are cut to what fits beside it")
    func longWords() throws {
        let words = String(repeating: "a", count: 60)
        let found = try Pointing.find(GuideMark(.arrow, .control(2), text: words), on: AgentFixtures.observation)
        #expect(found.text?.count == Pointing.longestText)
        #expect(found.text?.hasSuffix("…") == true)
    }

    @Test("Only a still visible small control reaches the drawing callback")
    func executorShows() async throws {
        let box = CGRect(x: 90, y: 45, width: 12, height: 12)
        var sight = FakeApp.sight()
        sight.controls = [AppControl(number: 1, role: "button", label: "Back", value: nil, frame: box)]
        enum Change: CaseIterable { case none, moved, closed, renamed, covered, switched }
        for change in Change.allCases {
            let shown = Mutex<[Pointing]>([])
            let calls = AccessibilityCalls(
                frame: { _ in
                    if change == .closed { return nil }
                    return change == .moved ? box.offsetBy(dx: 12, dy: 0) : box
                },
                label: { _ in change == .renamed ? "Next" : "Back" },
                covered: { _, _, _ in change == .covered })
            let executor = MacExecutor(
                input: NoInput(), controls: AccessibilityControls(calls: calls),
                front: { change == .switched ? 43 : 42 }, say: { _ in },
                show: { pointing in shown.withLock { $0.append(pointing) } })
            let command = AgentCommand.show(GuideMark(.highlight, .control(1)))
            if change == .none {
                let effect = try await executor.perform(command, on: sight)
                #expect(effect == "highlighted #1")
                #expect(shown.withLock { $0 }.map(\.rect) == [box])
            } else {
                await #expect(throws: StepRefusal.self) { try await executor.perform(command, on: sight) }
                #expect(shown.withLock { $0.isEmpty })
            }
        }
    }

    @Test("The dry run says where the mark would go")
    func dryRun() async throws {
        let effect = try await DryRunExecutor().perform(
            .show(GuideMark(.circle, .control(2))), on: AgentFixtures.observation)
        #expect(effect == "would circle (90, 45, 18×18) pt")
    }

    @Test("Steps read as what Morse shows")
    func stepWords() {
        let observation = AgentFixtures.observation
        #expect(StepWords.describe(.show(GuideMark(.circle, .control(2))), observation) == "Circling “Back”")
        #expect(StepWords.describe(.show(GuideMark(.point, .control(2))), observation) == "Pointing at “Back”")
        #expect(StepWords.describe(.show(GuideMark(.highlight, .control(1))), observation) == "Highlighting “Address”")
        #expect(StepWords.describe(.show(GuideMark(.arrow, .pixel(PixelPoint(1, 1)))), observation) == "Showing where")
    }

    @Test("A mark after an open waits for the new picture, like a click", .timeLimit(.minutes(1)))
    func staleMark() async throws {
        let planner = ScriptedPlanner(pieces: [#"open "Safari""# + "\ncircle #2\n", "done\n"])
        let events = Events()
        let run = AgentRun(
            task: "where is back", planner: planner, observer: FixedObserver(), executor: LiveDry(), turns: 2)
        _ = try await run.run(events.add)
        #expect(events.all.contains { $0.hasPrefix("refused circle #2: held back: open changed the screen") })
    }

    @Test("What Morse says comes through as plain words, without Markdown's marks")
    func plainWords() throws {
        #expect(
            try AgentCommand.parse(#"done "Click the **B** button, or press `⌘B`.""#)
                == .done("Click the B button, or press ⌘B."))
        #expect(try AgentCommand.parse(#"say "Use __Share__ at the top""#) == .say("Use Share at the top"))
        #expect(try AgentCommand.parse(#"say "5 * 3 is 15""#) == .say("5 * 3 is 15"))
    }

}

/// Input that must never be posted.
private struct NoInput: InputDriver {
    func move(to point: CGPoint) async throws { Issue.record("moved") }
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws { Issue.record("clicked") }
    func drag(from start: CGPoint, to end: CGPoint) async throws { Issue.record("dragged") }
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { Issue.record("scrolled") }
    func type(_ text: String, pid: Int32?) async throws { Issue.record("typed") }
    func press(_ chord: KeyChord, pid: Int32?) async throws { Issue.record("pressed") }
}

/// The dry run, counted as live: an `open` changes the screen.
private struct LiveDry: CommandExecutor {
    var isLive: Bool { true }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        try await DryRunExecutor().perform(command, on: observation)
    }
}
