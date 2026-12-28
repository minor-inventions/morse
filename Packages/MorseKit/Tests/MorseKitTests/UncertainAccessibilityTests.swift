import ApplicationServices
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// A write an app never confirmed may have landed all the same: a press that opens a sheet holds
/// its answer past the timeout. It's never sent twice, nothing is sent in its place, and the
/// planner hears that it may have happened.
@Suite struct UncertainAccessibilityTests {
    private static let pressed = StepRefusal(
        "#1 never confirmed the press, so it may have happened: look before pressing it again", inputPosted: true)
    private static let held = "#2 may already hold the text: look before typing it again"
    private static let set = StepRefusal(held, inputPosted: true)
    private static func focus(_ number: Int) -> StepRefusal {
        StepRefusal(
            "#\(number) never confirmed taking focus: look before typing", inputPosted: true, selectionOnly: true)
    }
    private static let selection = StepRefusal(
        "#2 never confirmed selecting its text: look before typing", inputPosted: true, selectionOnly: true)
    private static let lunch = AgentCommand.typeInto(2, "Lunch")

    private func expect(
        _ app: FakeApp, _ command: AgentCommand, throws refusal: StepRefusal, posted: [String],
        landed: [FakeApp.Call]? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        await #expect(throws: refusal, sourceLocation: sourceLocation) { try await app.perform(command).get() }
        #expect(app.posted == posted, sourceLocation: sourceLocation)
        if let landed { #expect(app.landed == landed, sourceLocation: sourceLocation) }
    }

    // MARK: What each answer means

    @Test(
        "An answer that isn't a documented refusal of the write leaves it uncertain",
        arguments: [
            .cannotComplete, .failure, .noValue, .notificationUnsupported, .parameterizedAttributeUnsupported,
            .notEnoughPrecision, AXError(rawValue: -1),
        ].compactMap { $0 })
    func uncertain(_ answer: AXError) async {
        await expect(FakeApp(answers: [.press: answer]), .pressControl(1), throws: Self.pressed, posted: ["press"])
        let set = FakeApp(answers: [.setValue: answer], dropped: [.setValue])
        await expect(set, Self.lunch, throws: Self.set, posted: ["set Lunch"])
    }

    @Test(
        "A documented refusal of the write means nothing was sent",
        arguments: [
            AXError.illegalArgument, .invalidUIElement, .attributeUnsupported, .notImplemented, .apiDisabled,
        ])
    func refused(_ answer: AXError) async throws {
        let press = FakeApp(answers: [.press: answer], dropped: [.press])
        await expect(press, .pressControl(1), throws: StepRefusal("#1 didn't respond"), posted: ["press"])
        let focus = FakeApp(answers: [.focus: answer], dropped: [.focus])
        await expect(focus, .typeInto(3, "Sam"), throws: StepRefusal("#3 can't take focus"), posted: ["focus"])
        // A field that takes no value is typed into, and one that takes no selection gets ⌘A.
        let set = FakeApp(answers: [.setValue: answer], dropped: [.setValue])
        #expect(try await set.perform(Self.lunch).get() == "typed 5 characters into #2")
        #expect(set.posted == ["set Lunch", "focus", "select", "type Lunch"])
        let select = FakeApp(setting: .refused, answers: [.select: answer], dropped: [.select])
        #expect(try await select.perform(Self.lunch).get() == "typed 5 characters into #2")
        #expect(select.posted == ["set Lunch", "focus", "select", "cmd+a", "type Lunch"])
    }

    // MARK: Press

    @Test("Press: sent once and never clicked instead, whether it landed or not", arguments: [true, false])
    func press(_ lands: Bool) async {
        let app = FakeApp(answers: [.press: .cannotComplete], dropped: lands ? [] : [.press])
        await expect(app, .pressControl(1), throws: Self.pressed, posted: ["press"], landed: lands ? [.press] : [])
    }

    @Test("Press: a stop or a reply meanwhile doesn't hide that it may have happened", arguments: Interruption.allCases)
    func pressInterrupted(_ interruption: Interruption) async {
        let app = FakeApp(answers: [.press: .cannotComplete], interruption, during: .press)
        await expect(app, .pressControl(1), throws: Self.pressed, posted: ["press"])
    }

    @Test("Press: a control that offers none is clicked, though the app would say a press worked")
    func pressNotOffered() async throws {
        let app = FakeApp(offersPress: false)
        #expect(try await app.perform(.pressControl(1)).get() == "clicked #1")
        #expect(!app.posted.contains("press") && app.posted.count == 1)
        // Another button over it, in the same app, would get the click: nothing is sent.
        let under = FakeApp(offersPress: false, covered: true)
        await expect(
            under, .pressControl(1),
            throws: StepRefusal("#1 doesn't take a press, and something else covers it: look again"), posted: [])
        // Which window is there is looked at last, after the slower question of what covers it.
        #expect(app.calls([.cover, .window]).suffix(2) == [.cover, .window])
        // One that doesn't say is pressed, as before.
        let silent = FakeApp(offersPress: nil)
        #expect(try await silent.perform(.pressControl(1)).get() == "pressed #1")
    }

    @Test("What's under a click is another control when it's over or inside this one, not when it's around it")
    func covers() {
        func covers(_ under: [String], _ own: [String]) -> Bool {
            ScreenReader.covers(under, own, same: ==) { $0.hasPrefix("button") || $0.hasPrefix("link") }
        }
        let own = ["button Save", "group", "page"]
        #expect(!covers(["button Save", "group", "page"], own))
        #expect(!covers(["text", "button Save", "group", "page"], own))
        #expect(covers(["button inner", "button Save", "group"], own))
        #expect(covers(["icon", "button Delete", "link card", "page"], ["link card", "page"]))
        #expect(!covers(["group", "page"], own))
        #expect(!covers(["link card", "page"], ["button Save", "link card", "page"]))
        #expect(covers(["button Delete", "group", "page"], own))
        #expect(covers(["text", "button Delete", "dialog", "page"], own))
    }

    // MARK: Focus

    @Test("Focus: goes ahead only once this field shows it has focus")
    func focus() async throws {
        let landed = FakeApp(answers: [.focus: .cannotComplete])
        #expect(try await landed.perform(.focus(2)).get() == "focused #2")
        let typed = FakeApp(answers: [.focus: .cannotComplete])
        #expect(try await typed.perform(.typeInto(3, "Sam")).get() == "typed 3 characters into #3")
        #expect(typed.posted == ["focus", "type Sam"])

        for silent in [[:], [FakeApp.Call.focused: 1]] {
            let lost = FakeApp(answers: [.focus: .cannotComplete], dropped: [.focus], silent: silent)
            await expect(lost, .focus(2), throws: Self.focus(2), posted: ["focus"], landed: [])
            let untyped = FakeApp(answers: [.focus: .cannotComplete], dropped: [.focus], silent: silent)
            await expect(untyped, .typeInto(3, "Sam"), throws: Self.focus(3), posted: ["focus"], landed: [])
        }
        // It landed, but nothing says so.
        let unread = FakeApp(answers: [.focus: .cannotComplete], silent: [.focused: 1])
        await expect(unread, .typeInto(3, "Sam"), throws: Self.focus(3), posted: ["focus"], landed: [.focus])
    }

    @Test("Focus: nothing is typed once interrupted")
    func focusInterrupted() async {
        let moved = StepRefusal(
            "the user changed the request (the focus or selection already changed in #3)", inputPosted: true,
            selectionOnly: true)
        let landed = FakeApp(answers: [.focus: .cannotComplete], .reply, during: .focus)
        await expect(landed, .typeInto(3, "Sam"), throws: moved, posted: ["focus"])
        let lost = FakeApp(answers: [.focus: .cannotComplete], dropped: [.focus], .reply, during: .focus)
        await expect(lost, .typeInto(3, "Sam"), throws: Self.focus(3), posted: ["focus"])
        for dropped in [[], [FakeApp.Call.focus]] as [Set<FakeApp.Call>] {
            let stopped = FakeApp(answers: [.focus: .cannotComplete], dropped: dropped, .stop, during: .focus)
            await #expect(throws: CancellationError.self) { try await stopped.perform(.typeInto(3, "Sam")).get() }
            #expect(stopped.posted == ["focus"])
        }
    }

    // MARK: Set

    @Test("Set: kept once the field shows the text, even late, and otherwise never typed over")
    func set() async throws {
        for setting in [FakeApp.Setting.late(0), .late(2)] {
            let landed = FakeApp(setting: setting, answers: [.setValue: .cannotComplete])
            #expect(try await landed.perform(Self.lunch).get() == "set #2 to 5 characters")
            #expect(landed.posted == ["set Lunch"])
        }
        let lost = FakeApp(answers: [.setValue: .cannotComplete], dropped: [.setValue])
        await expect(lost, Self.lunch, throws: Self.set, posted: ["set Lunch"], landed: [])
    }

    @Test("Set: a read that fails confirms nothing, not even that the field is empty", arguments: ["Lunch", ""])
    func setUnread(_ text: String) async {
        let app = FakeApp(answers: [.setValue: .cannotComplete], silent: [.value: 1])
        await expect(app, .typeInto(2, text), throws: Self.set, posted: ["set \(text)"], landed: [.setValue])
        #expect(app.calls([.value]) == [.value], "each read of an app that hangs takes 250 ms")
    }

    // A field that drops the spaces itself reads the same as one that never took the text.
    @Test("Set: an edit to the spaces around the text counts only once they show", arguments: ["Hi ", " Hi", "Hi\n"])
    func setSpaces(_ text: String) async throws {
        let landed = FakeApp(answers: [.setValue: .cannotComplete])
        #expect(try await landed.perform(.typeInto(2, text)).get() == "set #2 to 3 characters")
        let lost = FakeApp(answers: [.setValue: .cannotComplete], dropped: [.setValue])
        await expect(lost, .typeInto(2, text), throws: Self.set, posted: ["set \(text)"], landed: [])
    }

    @Test("Set: nothing more is sent once interrupted")
    func setInterrupted() async throws {
        let landed = FakeApp(answers: [.setValue: .cannotComplete], .reply, during: .setValue)
        #expect(try await landed.perform(Self.lunch).get() == "set #2 to 5 characters")
        #expect(landed.posted == ["set Lunch"])
        let lost = FakeApp(answers: [.setValue: .cannotComplete], dropped: [.setValue], .reply, during: .setValue)
        await expect(lost, Self.lunch, throws: Self.set, posted: ["set Lunch"])
        let stopped = FakeApp(answers: [.setValue: .cannotComplete], dropped: [.setValue], .stop, during: .setValue)
        await #expect(throws: CancellationError.self) { try await stopped.perform(Self.lunch).get() }
        #expect(stopped.posted == ["set Lunch"])
    }

    // MARK: Selection

    @Test("Select all: typed over only once all of the text shows as selected, and never given ⌘A")
    func selectAll() async throws {
        let landed = FakeApp(setting: .refused, answers: [.select: .cannotComplete])
        #expect(try await landed.perform(Self.lunch).get() == "typed 5 characters into #2")
        #expect(landed.posted == ["set Lunch", "focus", "select", "type Lunch"])
        let lost = FakeApp(setting: .refused, answers: [.select: .cannotComplete], dropped: [.select])
        await expect(
            lost, Self.lunch, throws: Self.selection, posted: ["set Lunch", "focus", "select"], landed: [.focus])
        let unread = FakeApp(setting: .refused, answers: [.select: .cannotComplete], silent: [.selection: 1])
        await expect(unread, Self.lunch, throws: Self.selection, posted: ["set Lunch", "focus", "select"])
    }

    @Test("Select all: a range that isn't all of the field's text now confirms nothing")
    func selectAllGrown() async {
        let uncertain: [FakeApp.Call: AXError] = [.select: .cannotComplete]
        for app in [
            FakeApp(setting: .refused, answers: uncertain, grows: .select),
            // Between reading the range and the length.
            FakeApp(setting: .refused, answers: uncertain, grows: .selection),
            FakeApp(setting: .refused, answers: uncertain, silent: [.count: 2]),
        ] {
            await expect(
                app, Self.lunch, throws: Self.selection, posted: ["set Lunch", "focus", "select"],
                landed: [.focus, .select])
        }
    }

    @Test("Select all: nothing is typed once interrupted")
    func selectAllInterrupted() async {
        let posted = ["set Lunch", "focus", "select"]
        let moved = StepRefusal(
            "the user changed the request (the focus or selection already changed in #2)", inputPosted: true,
            selectionOnly: true)
        let landed = FakeApp(setting: .refused, answers: [.select: .cannotComplete], .reply, during: .select)
        await expect(landed, Self.lunch, throws: moved, posted: posted)
        let lost = FakeApp(
            setting: .refused, answers: [.select: .cannotComplete], dropped: [.select], .reply, during: .select)
        await expect(lost, Self.lunch, throws: Self.selection, posted: posted)
        for dropped in [[], [FakeApp.Call.select]] as [Set<FakeApp.Call>] {
            let stopped = FakeApp(
                setting: .refused, answers: [.select: .cannotComplete], dropped: dropped, .stop, during: .select)
            await #expect(throws: CancellationError.self) { try await stopped.perform(Self.lunch).get() }
            #expect(stopped.posted == posted)
        }
    }

    @Test("An uncertain focus or selection doesn't hide that the text may have landed before it")
    func heldBefore() async {
        let focus = FakeApp(setting: .ignored, answers: [.focus: .cannotComplete], dropped: [.focus])
        await expect(
            focus, Self.lunch, throws: StepRefusal("\(Self.focus(2).reason) (\(Self.held))", inputPosted: true),
            posted: ["set Lunch", "focus"])
        let select = FakeApp(setting: .ignored, answers: [.select: .cannotComplete], dropped: [.select])
        await expect(
            select, Self.lunch, throws: StepRefusal("\(Self.selection.reason) (\(Self.held))", inputPosted: true),
            posted: ["set Lunch", "focus", "select"])
    }

    // MARK: Time

    @Test("A write that shows is confirmed however late this Mac gets around to looking")
    func starved() async throws {
        let uncertain: [FakeApp.Call: AXError] = [.setValue: .cannotComplete]
        // Three reads always happen, and the last one starts after the app had its 300 ms.
        for (late, clock) in [
            (2, SlowClock(pause: .seconds(1))), (3, SlowClock(read: .milliseconds(100))),
        ] {
            let app = FakeApp(setting: .late(late), answers: uncertain, clock: clock)
            #expect(try await app.perform(Self.lunch).get() == "set #2 to 5 characters", "late by \(late)")
            #expect(app.posted == ["set Lunch"])
        }
    }

    @Test("An app that takes nearly 250 ms for each answer is asked three times, no more")
    func slowApp() async {
        func app(_ call: FakeApp.Call, _ setting: FakeApp.Setting = .refused, grows: FakeApp.Call? = nil) -> FakeApp {
            FakeApp(
                setting: setting, answers: [call: .cannotComplete], dropped: grows == nil ? [call] : [], grows: grows,
                clock: SlowClock(read: .milliseconds(249)))
        }
        let (focus, set) = (app(.focus), app(.setValue, .late(0)))
        await expect(focus, .focus(2), throws: Self.focus(2), posted: ["focus"])
        #expect(focus.calls([.focused]).count <= 3)
        await expect(set, Self.lunch, throws: Self.set, posted: ["set Lunch"])
        #expect(set.calls([.value]).count <= 3)
        // The length, read once before selecting, is read again only once the range is right.
        let selecting = ["set Lunch", "focus", "select"]
        let (select, grown) = (app(.select), app(.select, grows: .select))
        await expect(select, Self.lunch, throws: Self.selection, posted: selecting)
        #expect(select.calls([.selection]).count <= 3 && select.calls([.count]).count == 1)
        await expect(grown, Self.lunch, throws: Self.selection, posted: selecting)
        #expect(grown.calls([.selection, .count]) == [.count, .selection, .count])
    }

    /// On the last turn nothing else notices a stop. With a second between reads the third is the last.
    @Test("A stop during any read that would end the wait ends the run as stopped, not as a refused step")
    func stoppedReading() async {
        func app(
            _ write: FakeApp.Call, _ setting: FakeApp.Setting = .refused, silent: [FakeApp.Call: Int] = [:],
            grows: FakeApp.Call? = nil, during read: FakeApp.Call, nth: Int
        ) -> FakeApp {
            FakeApp(
                setting: setting, answers: [write: .cannotComplete], dropped: grows == nil ? [write] : [],
                silent: silent, grows: grows, clock: SlowClock(pause: .seconds(1)), .stop, during: read, nth: nth)
        }
        let selecting = ["set Lunch", "focus", "select"]
        for (why, line, posted, app) in [
            ("focus unread", "focus #2", ["focus"], app(.focus, silent: [.focused: 1], during: .focused, nth: 1)),
            ("focus, last read", "focus #2", ["focus"], app(.focus, during: .focused, nth: 3)),
            (
                "set unread", "type #2 \"Lunch\"", ["set Lunch"],
                app(.setValue, .late(0), silent: [.value: 1], during: .value, nth: 1)
            ),
            ("set, last read", "type #2 \"Lunch\"", ["set Lunch"], app(.setValue, .late(0), during: .value, nth: 3)),
            (
                "range unread", "type #2 \"Lunch\"", selecting,
                app(.select, silent: [.selection: 1], during: .selection, nth: 1)
            ),
            ("range, last read", "type #2 \"Lunch\"", selecting, app(.select, during: .selection, nth: 3)),
            (
                "length unread", "type #2 \"Lunch\"", selecting,
                app(.select, silent: [.count: 2], grows: .select, during: .count, nth: 2)
            ),
            ("length wrong", "type #2 \"Lunch\"", selecting, app(.select, grows: .select, during: .count, nth: 2)),
        ] {
            let planner = ScriptedPlanner(pieces: [line + "\n"])
            let run = AgentRun(task: "Lunch", planner: planner, observer: app, executor: app.executor, turns: 1)
            let steps = Mutex(0)
            let result = await Task {
                try await run.run { event in
                    switch event {
                    case .ran, .refused: steps.withLock { $0 += 1 }
                    default: break
                    }
                }
            }.result
            #expect(throws: CancellationError.self, "\(why)") { try result.get() }
            #expect(steps.withLock { $0 } == 0, "\(why)")
            #expect(app.posted == posted, "\(why)")
        }
    }

    // MARK: Before a write, and after it

    @Test("A read that times out before the write means nothing was sent", arguments: [FakeApp.Call.frame, .label])
    func unreadBefore(_ call: FakeApp.Call) async {
        for (command, number) in [(AgentCommand.pressControl(1), 1), (.focus(2), 2), (Self.lunch, 2)] {
            let app = FakeApp(silent: [call: 1])
            let why = call == .frame ? "moved or closed since the picture" : "changed since the picture"
            await expect(app, command, throws: StepRefusal("#\(number) \(why): look again"), posted: [])
        }
    }

    @Test("A length that can't be read before selecting still falls back to ⌘A")
    func uncounted() async throws {
        let app = FakeApp(setting: .refused, silent: [.count: 1])
        #expect(try await app.perform(Self.lunch).get() == "typed 5 characters into #2")
        #expect(app.posted == ["set Lunch", "focus", "cmd+a", "type Lunch"])
    }

    @Test("A failed focus tells the planner whether the selection may have changed", arguments: [true, false])
    func focusHistory(uncertain: Bool) async throws {
        let app = FakeApp(answers: [.focus: uncertain ? .cannotComplete : .illegalArgument], dropped: [.focus])
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "ask \"Which field?\"\n" : "type #3 \"Sam\"\npress #1\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Type Sam", planner: planner, observer: app, executor: app.executor, turns: 2)
        #expect(try await run.run { _ in } == .asked("Which field?", choices: []))
        #expect(app.posted == ["focus"])
        let next = try #require(planner.asked.withLock { $0.last?.text })
        let result =
            uncertain
            ? "only focus or selection may have changed, no text entered: \(Self.focus(3).reason)"
            : "refused: #3 can't take focus"
        #expect(next.contains("turn 1: type #3 \"Sam\" (\(result))"))
    }

    @Test("An uncertain non-message action still needs a fresh look and another countdown")
    func anotherCountdown() async throws {
        let app = FakeApp(answers: [.press: .cannotComplete])
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 2:") ? "done\n" : "press #1\npress #1\ntype #3 \"Sam\"\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Delete it", planner: planner, observer: app, executor: app.executor, turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        let step: [FakeApp.Call] = [.look, .countdown, .press, .settle]
        #expect(app.calls(Set(step)) == step + step + [.look])
        #expect(app.posted == ["press", "press"])
        let told = planner.asked.withLock { $0.map(\.text) }
        let outcome = "input may have landed in whole or in part, check before repeating"
        #expect(told.count == 3 && told[1].contains("turn 1: press #1 (\(outcome): \(Self.pressed.reason))"))
    }

    @Test("A stop during an uncertain Delete ends the run there")
    func stoppedDelete() async {
        let app = FakeApp(answers: [.press: .cannotComplete], .stop, during: .press)
        let planner = ScriptedPlanner(pieces: ["press #1\n", "press #1\n"])
        let run = AgentRun(task: "Delete it", planner: planner, observer: app, executor: app.executor, turns: 3)
        await #expect(throws: CancellationError.self) { try await Task { try await run.run { _ in } }.value }
        #expect(app.posted == ["press"] && app.calls([.look]) == [.look])
    }
}
