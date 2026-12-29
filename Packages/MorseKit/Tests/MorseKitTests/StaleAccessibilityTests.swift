import MorseDecide
import Testing

@testable import MorseContext
@testable import MorseDo

/// A stop or a reply can arrive while an app is slow to answer an Accessibility read. The input
/// that read was for is never sent, and nothing else is sent in its place.
@Suite struct StaleAccessibilityTests {
    private static let changed = "the user changed the request"
    private static let moved = "the focus or selection already changed in #"
    private static let held = "#2 may already hold the text: look before typing it again"

    /// A stop ends the run. A reply refuses the step, saying what had `landed` by then.
    private func expect(
        _ result: Result<String, any Error>, endedBy interruption: Interruption, landed: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        switch interruption {
        case .stop:
            #expect(throws: CancellationError.self, sourceLocation: sourceLocation) { try result.get() }
        case .reply:
            let refusal = StepRefusal(
                Self.changed + (landed.map { " (\($0))" } ?? ""), inputPosted: landed != nil,
                selectionOnly: landed != nil && landed != Self.held)
            #expect(throws: refusal, sourceLocation: sourceLocation) { try result.get() }
        }
    }

    @Test("Undisturbed, each action is sent once")
    func undisturbed() async throws {
        let press = FakeApp()
        #expect(try await press.perform(.pressControl(1)).get() == "pressed #1")
        #expect(press.posted == ["press"])
        let click = FakeApp(pressable: false)
        #expect(try await click.perform(.pressControl(1)).get() == "clicked #1")
        #expect(click.posted == ["press", "click"])
        let focus = FakeApp()
        #expect(try await focus.perform(.focus(2)).get() == "focused #2")
        #expect(focus.posted == ["focus"])
        let set = FakeApp()
        #expect(try await set.perform(.typeInto(2, "Lunch")).get() == "set #2 to 5 characters")
        #expect(set.posted == ["set Lunch"])
        let select = FakeApp(setting: .refused)
        #expect(try await select.perform(.typeInto(2, "Lunch")).get() == "typed 5 characters into #2")
        #expect(select.posted == ["set Lunch", "focus", "select", "type Lunch"])
        let keys = FakeApp(setting: .refused, countable: false)
        #expect(try await keys.perform(.typeInto(2, "Lunch")).get() == "typed 5 characters into #2")
        #expect(keys.posted == ["set Lunch", "focus", "cmd+a", "type Lunch"])
    }

    @Test("Press: nothing is sent once interrupted during the last read", arguments: Interruption.allCases)
    fileprivate func press(_ interruption: Interruption) async {
        let app = FakeApp(interruption)
        expect(await app.perform(.pressControl(1)), endedBy: interruption)
        #expect(app.posted.isEmpty)
        // A password field's label is never read: its place is the last read.
        let secure = FakeApp(interruption, during: .frame)
        expect(await secure.perform(.pressControl(4)), endedBy: interruption)
        #expect(secure.posted.isEmpty)
    }

    @Test("Press: a control that takes no press isn't clicked once interrupted", arguments: Interruption.allCases)
    fileprivate func pressFallback(_ interruption: Interruption) async {
        for call in [FakeApp.Call.press, .window] {
            let app = FakeApp(pressable: false, interruption, during: call)
            expect(await app.perform(.pressControl(1)), endedBy: interruption)
            #expect(app.posted == ["press"], "\(call)")
        }
    }

    @Test("Focus: nothing is sent once interrupted during the last read", arguments: Interruption.allCases)
    fileprivate func focus(_ interruption: Interruption) async {
        let app = FakeApp(interruption)
        expect(await app.perform(.focus(2)), endedBy: interruption)
        #expect(app.posted.isEmpty)
    }

    @Test("Set: nothing is sent once interrupted during the last read", arguments: Interruption.allCases)
    fileprivate func set(_ interruption: Interruption) async {
        let app = FakeApp(interruption)
        expect(await app.perform(.typeInto(2, "Lunch")), endedBy: interruption)
        #expect(app.posted.isEmpty)
    }

    // Before selecting, the label is read for the set, the focus and the check for a late set,
    // which also reads the value.
    @Test("Select all: nothing more is sent once interrupted during a read", arguments: Interruption.allCases)
    fileprivate func selectAll(_ interruption: Interruption) async {
        for (call, nth) in [(FakeApp.Call.value, 1), (.label, 4), (.count, 1)] {
            let app = FakeApp(setting: .refused, interruption, during: call, nth: nth)
            expect(await app.perform(.typeInto(2, "Lunch")), endedBy: interruption, landed: Self.moved + "2")
            #expect(app.posted == ["set Lunch", "focus"], "\(call)")
        }
    }

    @Test("Select all: ⌘A doesn't stand in for it once interrupted", arguments: Interruption.allCases)
    fileprivate func selectAllFallback(_ interruption: Interruption) async {
        for call in [FakeApp.Call.count, .keys] {
            let app = FakeApp(setting: .refused, countable: false, interruption, during: call)
            expect(await app.perform(.typeInto(2, "Lunch")), endedBy: interruption, landed: Self.moved + "2")
            #expect(app.posted == ["set Lunch", "focus"], "\(call)")
        }
    }

    @Test("A set the field refuses or doesn't keep isn't followed by typing", arguments: Interruption.allCases)
    fileprivate func setFallback(_ interruption: Interruption) async {
        // The field changed meanwhile too, but the interruption is why the step ends.
        let refused = FakeApp(setting: .refused, renamedAt: 2, interruption, during: .setValue)
        expect(await refused.perform(.typeInto(2, "Lunch")), endedBy: interruption)
        #expect(refused.posted == ["set Lunch"])
        // The value is read 30 times. No pause follows the last, so nothing else notices a stop there.
        for nth in [1, 30] {
            let ignored = FakeApp(setting: .ignored, interruption, during: .value, nth: nth)
            expect(await ignored.perform(.typeInto(2, "Lunch")), endedBy: interruption, landed: Self.held)
            #expect(ignored.posted == ["set Lunch"], "read \(nth)")
        }
    }

    @Test("A reply leaves a set under way to finish, and one that shows late still counts as done")
    func settling() async throws {
        let settling = FakeApp(setting: .late(2), .reply, during: .value)
        #expect(try await settling.perform(.typeInto(2, "Lunch")).get() == "set #2 to 5 characters")
        #expect(settling.posted == ["set Lunch"])
        // Missed by the 30 reads after the set, seen by a final read without refocusing.
        let late = FakeApp(setting: .late(30), .reply, during: .value, nth: 31)
        #expect(try await late.perform(.typeInto(2, "Lunch")).get() == "set #2 to 5 characters")
        #expect(late.posted == ["set Lunch"])
    }

    @Test("Any later refusal says what had landed, and only that")
    func laterRefusals() async {
        let changed = "changed since the picture: look again"
        let held = FakeApp(setting: .ignored, renamedAt: 2)
        await #expect(
            throws: StepRefusal("#2 couldn't read the result. Check the control before continuing.", inputPosted: true)
        ) {
            try await held.perform(.typeInto(2, "Lunch")).get()
        }
        #expect(held.posted == ["set Lunch"])
        let nothing = FakeApp(setting: .refused, renamedAt: 2)
        await #expect(throws: StepRefusal("#2 \(changed)")) { try await nothing.perform(.typeInto(2, "Lunch")).get() }
        let focused = FakeApp(behind: true, renamedAt: 2)
        await #expect(throws: StepRefusal("#3 \(changed) (\(Self.moved)3)", inputPosted: true, selectionOnly: true)) {
            try await focused.perform(.typeInto(3, "Sam")).get()
        }
        #expect(focused.posted == ["focus"])
    }

    @Test("A possibly delivered set never falls through to selection or typing")
    func heldThroughSelection() async throws {
        let app = FakeApp(setting: .ignored, .reply, during: .keys)
        let refusal = try await #require(throws: StepRefusal.self) {
            try await app.perform(.typeInto(2, "Lunch")).get()
        }
        #expect(refusal.inputPosted)
        #expect(app.posted == ["set Lunch"])
    }

    @Test("A driver's own word on what it typed comes through as it is")
    func partlyTyped() async {
        let partly = StepRefusal("only part of it was typed: look before doing it again", inputPosted: true)
        let app = FakeApp(typing: .refused(partly))
        await #expect(throws: partly) { try await app.perform(.typeInto(3, "Sam")).get() }
        #expect(app.posted == ["focus", "type Sam"])
    }

    @Test("Interrupted after an empty field took focus, nothing is typed", arguments: Interruption.allCases)
    fileprivate func typing(_ interruption: Interruption) async {
        let drive = FakeApp(interruption, during: .focus)
        expect(await drive.perform(.typeInto(3, "Sam")), endedBy: interruption, landed: Self.moved + "3")
        #expect(drive.posted == ["focus"])
        let background = FakeApp(behind: true, interruption, during: .value)
        expect(await background.perform(.typeInto(3, "Sam")), endedBy: interruption, landed: Self.moved + "3")
        #expect(background.posted == ["focus"])
    }

    @Test("After a set that may have landed, the run waits for the screen and asks the user")
    func planner() async throws {
        let app = FakeApp(setting: .ignored, .reply, during: .value)
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : "type #2 \"Lunch\"\npress #1\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Subject Lunch", planner: planner, observer: app, executor: app.executor)
        let ending = try await RunReplies.$current.withValue(RunReplies()) { try await run.run { _ in } }
        guard case .asked = ending else { Issue.record("Expected a question"); return }
        #expect(app.posted == ["set Lunch"])
        #expect(app.calls([.look, .settle]) == [.look, .settle, .look])
        #expect(planner.asked.withLock { $0.count } == 1)
    }
}
