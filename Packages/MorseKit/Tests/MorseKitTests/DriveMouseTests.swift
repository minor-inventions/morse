import CoreGraphics
import Synchronization
import Testing

@testable import MorseDo

/// Drive's clicks, drags and scrolls are real events. None starts once a stop or a reply arrived,
/// a button that goes down always comes up, and a stopped drag drops nothing on its target.
@Suite struct DriveMouseTests {
    private typealias Step = FakeMouse.Step
    private static let refused = StepRefusal("macOS refused the input event")
    private static let changed = StepRefusal("the user changed the request")

    private static let from = PixelPoint(20, 40)
    private static let to = PixelPoint(212, 136)
    /// The same places on screen.
    private static let start = CGPoint(x: 110, y: 70)
    private static let end = CGPoint(x: 206, y: 118)

    private static let move = Step(type: .mouseMoved, at: start)
    private static let gap = Step(pause: .milliseconds(8))
    private static func clicked(_ down: CGEventType, _ up: CGEventType, _ button: Int64, nth: Int64 = 1) -> [Step] {
        [down, up].flatMap { [Step(type: $0, at: start, button: button, clicks: nth), gap] }
    }
    private static func left(_ nth: Int64) -> [Step] { clicked(.leftMouseDown, .leftMouseUp, 0, nth: nth) }
    private static let once = [move, gap] + left(1)
    private static let twice = once + left(2)

    private static let press = Step(type: .leftMouseDown, at: start, clicks: 1)
    private static let path = (1...12).map {
        Step(type: .leftMouseDragged, at: CGPoint(x: 110 + 8 * $0, y: 70 + 4 * $0), clicks: 1)
    }
    private static let dragged =
        [move, press] + path.flatMap { [Step(pause: .milliseconds(16)), $0] } + [Step(type: .leftMouseUp, at: end)]
    /// How a stopped drag ends: back where it began.
    private static let back = [
        Step(type: .leftMouseDragged, at: start, clicks: 1), Step(type: .leftMouseUp, at: start),
    ]

    private static let scrolled = [move, gap, Step(type: .scrollWheel, at: start, wheel: [3, -2])]

    private static let drag = AgentCommand.drag(from: from, to: to)
    private static let scroll = AgentCommand.scroll(at: from, dx: 2, dy: -3)
    private static let click = AgentCommand.click(from, button: .left, count: 1)

    private static func events(_ steps: [Step]) -> [Step] { steps.filter { $0.pause == nil } }

    /// A stop ends the run. A reply refuses the step, which posted nothing an app acts on.
    private func expect(
        _ result: Result<String, any Error>, endedBy interruption: Interruption, _ comment: Comment,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        switch interruption {
        case .stop:
            #expect(throws: CancellationError.self, comment, sourceLocation: sourceLocation) { try result.get() }
        case .reply: #expect(throws: Self.changed, comment, sourceLocation: sourceLocation) { try result.get() }
        }
    }

    @Test("Undisturbed, each event goes out once, in order, with its pauses and feedback")
    func undisturbed() async throws {
        let right = Self.clicked(.rightMouseDown, .rightMouseUp, 1)
        let middle = Self.clicked(.otherMouseDown, .otherMouseUp, 2)
        let tap = FakeMouse.Drawn(kind: .tap, at: Self.start)
        let drops = Self.path.map { FakeMouse.Drawn(kind: .drag, at: $0.at) } + [.init(kind: .drop, at: Self.end)]
        let actions: [(AgentCommand, String, [Step], [FakeMouse.Drawn])] = [
            (.move(Self.from), "moved the pointer to (110, 70) pt", [Self.move], []),
            (Self.click, "clicked left at (110, 70) pt", Self.once, [tap]),
            (
                .click(Self.from, button: .right, count: 1), "clicked right at (110, 70) pt",
                [Self.move, Self.gap] + right, []
            ),
            (
                .click(Self.from, button: .middle, count: 1), "clicked middle at (110, 70) pt",
                [Self.move, Self.gap] + middle, []
            ),
            (.double(Self.from), "double-clicked at (110, 70) pt", Self.twice, [tap, tap]),
            (
                .click(Self.from, button: .left, count: 3), "clicked left at (110, 70) pt ×3",
                Self.twice + Self.left(3), [tap, tap, tap]
            ),
            (Self.drag, "dragged from (110, 70) pt to (206, 118) pt", Self.dragged, drops),
            (Self.scroll, "scrolled -3 down, 2 right at (110, 70) pt", Self.scrolled, []),
        ]
        for (command, effect, steps, drawn) in actions {
            let mac = FakeMouse()
            #expect(try await mac.perform(command).get() == effect)
            #expect(mac.steps == steps, "\(effect)")
            #expect(mac.drawn == drawn, "\(effect)")
        }
    }

    @Test("Nothing goes out once interrupted before the first event", arguments: Interruption.allCases)
    func before(_ interruption: Interruption) async {
        let actions: [(AgentCommand, looks: Int)] = [
            (.move(Self.from), 1), (Self.click, 1), (.double(Self.from), 1), (Self.drag, 2), (Self.scroll, 1),
        ]
        for (command, looks) in actions {
            for moment in [FakeMouse.Moment.window(looks), .making(1)] {
                let mac = FakeMouse(interruption, during: moment)
                let result = await mac.perform(command)
                expect(result, endedBy: interruption, "\(command.verb), \(moment)")
                #expect(mac.steps.isEmpty, "\(command.verb), \(moment)")
            }
        }
    }

    @Test("Once the pointer moved, an interruption still keeps the input back", arguments: Interruption.allCases)
    func pointerMoved(_ interruption: Interruption) async {
        let actions: [(AgentCommand, [FakeMouse.Moment])] = [
            (Self.click, [.sending(1), .pausing(1)]), (.double(Self.from), [.sending(1), .pausing(1)]),
            // A drag presses right after the pointer moves, with no pause.
            (Self.drag, [.sending(1)]), (Self.scroll, [.sending(1), .pausing(1), .making(2)]),
        ]
        for (command, moments) in actions {
            for moment in moments {
                let mac = FakeMouse(interruption, during: moment)
                let result = await mac.perform(command)
                expect(result, endedBy: interruption, "\(command.verb), \(moment)")
                #expect(mac.sent == [Self.move], "\(command.verb), \(moment)")
                #expect(mac.drawn.isEmpty, "\(command.verb), \(moment)")
            }
        }
    }

    @Test("A reply leaves a click, double click, drag or scroll under way to finish")
    func replyUnderWay() async throws {
        for (command, steps) in [
            (Self.click, Self.once), (.double(Self.from), Self.twice), (Self.drag, Self.dragged),
            (Self.scroll, Self.scrolled),
        ] {
            for nth in 2...Self.events(steps).count {
                let mac = FakeMouse(.reply, during: .sending(nth))
                let result = await mac.perform(command)
                #expect(throws: Never.self, "\(command.verb), \(nth)") { try result.get() }
                #expect(mac.steps == steps, "\(command.verb), \(nth)")
            }
        }
        for nth in 2...5 {
            let mac = FakeMouse(.reply, during: .pausing(nth))
            let result = await mac.perform(.double(Self.from))
            #expect(throws: Never.self, "\(nth)") { try result.get() }
            #expect(mac.steps == Self.twice, "\(nth)")
        }
    }

    @Test("A stop lets the click under way come up, and never starts the next one")
    func stopClicking() async {
        // During the first click, or after it: the second never starts.
        for moment in [FakeMouse.Moment.sending(2), .pausing(2), .sending(3), .pausing(3)] {
            let mac = FakeMouse(.stop, during: moment)
            let result = await mac.perform(.double(Self.from))
            expect(result, endedBy: .stop, "\(moment)")
            #expect(mac.sent == Self.events(Self.once), "\(moment)")
        }
        // By the last click it's all done.
        for moment in [FakeMouse.Moment.sending(4), .pausing(4), .sending(5)] {
            let mac = FakeMouse(.stop, during: moment)
            let result = await mac.perform(.double(Self.from))
            #expect(throws: Never.self, "\(moment)") { try result.get() }
            #expect(mac.sent == Self.events(Self.twice), "\(moment)")
        }
    }

    @Test("A stopped drag goes back and lets go where it began, never on the target", arguments: 0...12)
    func stopDragging(steps: Int) async {
        // As the button goes down or a step goes out, or in the pause after it. None follows the last.
        for moment in [FakeMouse.Moment.sending(steps + 2)] + (steps < 12 ? [.pausing(steps + 1)] : []) {
            let mac = FakeMouse(.stop, during: moment)
            let result = await mac.perform(Self.drag)
            expect(result, endedBy: .stop, "\(moment)")
            #expect(mac.sent == [Self.move, Self.press] + Self.path.prefix(steps) + Self.back, "\(moment)")
            #expect(mac.drawn.last == .init(kind: .drop, at: Self.start), "\(moment)")
        }
    }

    @Test("A stop as the drag lets go comes too late")
    func stopDropping() async throws {
        let mac = FakeMouse(.stop, during: .sending(15))
        #expect(try await mac.perform(Self.drag).get() == "dragged from (110, 70) pt to (206, 118) pt")
        #expect(mac.steps == Self.dragged)
    }

    @Test("An event macOS refuses to make keeps the whole step back, and no button stays down")
    func refusedEvent() async {
        for (command, events) in [
            (.move(Self.from), 1), (Self.click, 3), (.double(Self.from), 5), (Self.drag, 17), (Self.scroll, 2),
        ] as [(AgentCommand, Int)] {
            let whole = FakeMouse()
            _ = await whole.perform(command)
            #expect(whole.made == events, "\(command.verb)")
            for nth in 1...events {
                let mac = FakeMouse(failing: nth)
                let result = await mac.perform(command)
                #expect(throws: Self.refused, "\(command.verb), \(nth)") { try result.get() }
                #expect(mac.held == 0, "\(command.verb), \(nth)")
                // A scroll is made where the pointer is, so that has moved by then.
                #expect(mac.sent == (command == Self.scroll && nth == 2 ? [Self.move] : []), "\(command.verb), \(nth)")
            }
        }
    }

    /// Control or Option, with the side it's on, and Caps Lock, all on top of what's always there.
    private static let modifiers = [0x40001, 0x80040, 0x10000].map { FakeMouse.idle.union(.init(rawValue: $0)) }

    @Test("Each event carries the modifiers held as it goes out, let go or pressed since it was made")
    func modifiers() async throws {
        let drags = Self.events(Self.dragged)
        for (command, events) in [
            (.move(Self.from), [Self.move]), (Self.click, Self.events(Self.once)),
            (.double(Self.from), Self.events(Self.twice)), (Self.drag, drags),
            (Self.scroll, Self.events(Self.scrolled)),
        ] as [(AgentCommand, [Step])] {
            for held in Self.modifiers {
                for (before, after) in [(held, FakeMouse.idle), (FakeMouse.idle, held)] {
                    for nth in 1...events.count {
                        let mac = FakeMouse(holding: before, change: (.sending(nth), after))
                        let result = await mac.perform(command)
                        #expect(throws: Never.self) { try result.get() }
                        #expect(
                            mac.sent == Self.holding(before, then: after, from: nth, events), "\(command.verb), \(nth)")
                    }
                }
            }
        }
    }

    @Test("A stopped drag goes back with the modifiers held by then", arguments: 0...12)
    func modifiersGoingBack(steps: Int) async {
        let events = [Self.move, Self.press] + Self.path.prefix(steps) + Self.back
        for held in Self.modifiers {
            for (before, after) in [(held, FakeMouse.idle), (FakeMouse.idle, held)] {
                // As the last event before it goes back goes out, or between the two that do.
                for nth in [steps + 2, steps + 3] {
                    let mac = FakeMouse(
                        .stop, during: .sending(steps + 2), holding: before, change: (.sending(nth), after))
                    expect(await mac.perform(Self.drag), endedBy: .stop, "\(nth)")
                    #expect(mac.sent == Self.holding(before, then: after, from: nth, events), "\(nth)")
                }
            }
        }
    }

    private static func holding(
        _ before: CGEventFlags, then after: CGEventFlags, from nth: Int, _ events: [Step]
    ) -> [Step] {
        events.enumerated().map { index, event in
            var event = event
            event.flags = index < nth ? before : after
            return event
        }
    }

    @Test("An interruption while the modifiers are read still counts", arguments: Interruption.allCases)
    func readingModifiers(_ interruption: Interruption) async {
        for command in [Self.click, .double(Self.from), Self.drag] {
            let mac = FakeMouse(interruption, during: .reading(1))
            expect(await mac.perform(command), endedBy: interruption, "\(command.verb)")
            #expect(mac.sent == [Self.move], "\(command.verb)")
        }
    }

    @Test("Once under way, a stop while the modifiers are read keeps back the event they were for")
    func readingModifiersUnderWay() async {
        // The second click's press is the third read. The drag reads for its press, 12 steps and drop.
        let double = FakeMouse(.stop, during: .reading(3))
        expect(await double.perform(.double(Self.from)), endedBy: .stop, "double")
        #expect(double.sent == Self.events(Self.once))
        for nth in 2...14 {
            let mac = FakeMouse(.stop, during: .reading(nth))
            expect(await mac.perform(Self.drag), endedBy: .stop, "\(nth)")
            #expect(mac.sent == [Self.move, Self.press] + Self.path.prefix(nth - 2) + Self.back, "\(nth)")
        }
    }

    @Test("Keys and typing never take the modifiers the user holds")
    func keys() async throws {
        let sent = Mutex<[CGEventFlags]>([])
        let input = DriveInput(
            calls: DriveCalls(
                key: { CGEvent(keyboardEventSource: nil, virtualKey: $0, keyDown: $1) }, flags: { .maskControl },
                pause: { _ in }, post: { event, _ in sent.withLock { $0.append(event.flags) } }))
        try await input.press(KeyChord([.command], "s"), pid: 42)
        try await input.type("a", pid: 42)
        #expect(sent.withLock { $0 } == [.maskCommand, .maskCommand, [], []])
    }

    @Test("macOS reports the held modifiers exactly as it puts them on an event")
    func systemFlags() throws {
        let calls = DriveCalls()
        // The user may press one in between: then it's read again.
        for _ in 1...100 {
            let before = calls.flags()
            let made = try #require(calls.mouse(.leftMouseDown, .zero, .left)).flags
            guard calls.flags() == before else { continue }
            #expect(made == before)
            return
        }
        Issue.record("the modifiers never held still")
    }

    private static func planner(_ line: String) -> ScriptedPlanner {
        ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : line + "\npress cmd+s\n")
                output.finish()
            }
        }
    }

    @Test("A reply as the pointer moves: the run doesn't click, looks again and tells the planner")
    func correctedRun() async throws {
        let (mac, planner) = (FakeMouse(.reply, during: .pausing(1)), Self.planner("click 20 40"))
        let observer = FixedObserver(FakeMouse.sight)
        let run = AgentRun(task: "Pick it", planner: planner, observer: observer, executor: mac.executor, turns: 2)
        let outcome = try await RunReplies.$current.withValue(RunReplies()) { try await run.run { _ in } }
        #expect(outcome == .done(nil))
        #expect(mac.sent == [Self.move])
        #expect(observer.looks.withLock { $0 } == 2)
        let told = try #require(planner.asked.withLock { $0.last })
        #expect(told.text.contains("(refused: \(Self.changed.reason))"))
    }

    @Test("A stop mid-drag ends the run as stopped, without reporting the drag done or refused")
    func stoppedRun() async {
        let (mac, planner) = (FakeMouse(.stop, during: .pausing(6)), Self.planner("drag 20 40 212 136"))
        let run = AgentRun(
            task: "File it", planner: planner, observer: FixedObserver(FakeMouse.sight), executor: mac.executor,
            turns: 2)
        let steps = Mutex(0)
        let result = await Task {
            try await run.run { event in
                switch event {
                case .ran, .refused: steps.withLock { $0 += 1 }
                default: break
                }
            }
        }.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(steps.withLock { $0 } == 0)
        #expect(mac.sent == [Self.move, Self.press] + Self.path.prefix(5) + Self.back)
    }
}
