import CoreGraphics
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// Notes in front, with a Subject field holding "Hi" (#1) that takes no value and no selection
/// through Accessibility, so ⌘A and typing stand in. It stands in for macOS only: the gate, the
/// executor and `DriveInput` are real, and the events it's given are written down, never posted.
private final class FakeMac: TargetReader, WindowFinder, ControlActing {
    /// What was sent, as the app would get it.
    struct Sent: Equatable {
        var down: Bool
        var key: CGKeyCode
        var flags: CGEventFlags = []
        /// The text a key event carries when it's typing, not a key pressed.
        var text: String?
        var pid: Int32? = 42
        var tag = morseInputTag
    }
    enum Moment: Equatable {
        /// While the executor reads which app is in front.
        case front
        /// While it reads the focused field after that: the last read before input.
        case focus
        /// While macOS makes the `n`th event.
        case making(Int)
        /// While the `n`th event goes out.
        case sending(Int)
    }

    private let interruption: Interruption?
    private let moment: Moment?
    private let failing: Int?
    private let state = Mutex((made: 0, sent: [Sent](), at: [ContinuousClock.Instant](), frontRead: false))

    /// `interruption` arrives during `moment`. macOS refuses to make the `failing`th event.
    init(_ interruption: Interruption? = nil, during moment: Moment? = nil, failing: Int? = nil) {
        self.interruption = interruption
        self.moment = moment
        self.failing = failing
    }

    var sent: [Sent] { state.withLock { $0.sent } }
    var times: [ContinuousClock.Instant] { state.withLock { $0.at } }

    private func now(_ moment: Moment) { if moment == self.moment { interruption?.arrive() } }

    private var input: DriveInput {
        DriveInput(
            calls: DriveCalls(
                key: { code, down in
                    let nth = self.state.withLock { state in
                        state.made += 1
                        return state.made
                    }
                    self.now(.making(nth))
                    guard nth != self.failing else { return nil }
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                    event?.flags = .maskShift  // As if the user holds it.
                    return event
                },
                post: { event, pid in
                    let nth = self.state.withLock { state in
                        state.sent.append(Self.read(event, pid))
                        state.at.append(.now)
                        return state.sent.count
                    }
                    self.now(.sending(nth))
                }),
            feedback: { _ in Issue.record("keys draw nothing") })
    }

    private static func read(_ event: CGEvent, _ pid: Int32?) -> Sent {
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        // Bits below the modifiers say which side a key is on. None of them is a modifier.
        let flags = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn])
        var units = [UniChar](repeating: 0, count: 40)
        var count = 0
        event.keyboardGetUnicodeString(maxStringLength: 40, actualStringLength: &count, unicodeString: &units)
        return Sent(
            down: event.type == .keyDown, key: key, flags: flags,
            text: key == 0 && flags.isEmpty ? String(decoding: units.prefix(count), as: UTF16.self) : nil,
            pid: pid, tag: event.getIntegerValueField(.eventSourceUserData))
    }

    var executor: GatedExecutor {
        let mac = MacExecutor(
            input: input, controls: self, windows: self, targets: self,
            front: {
                self.state.withLock { $0.frontRead = true }
                self.now(.front)
                return 42
            }, prompted: { false }, say: { _ in })
        return GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: self)) { _ in true }
    }

    static let sight = Sight(
        app: "Notes", pid: 42,
        controls: [
            AppControl(
                number: 1, role: "text field", label: "Subject", value: "Hi",
                frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        ])

    /// Runs one step the way a run does, in a task of its own for a stop to cancel.
    func perform(_ command: AgentCommand) async -> Result<String, any Error> {
        await Task {
            await RunReplies.$current.withValue(RunReplies()) {
                do { return .success(try await executor.perform(command, on: Self.sight)) } catch {
                    return .failure(error)
                }
            }
        }.value
    }

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        // The gate reads the focus too, before the app in front is read.
        if state.withLock({ $0.frontRead }) { now(.focus) }
        return ScreenReader.Hit(role: "AXTextField", label: "Subject", window: "", pid: 42)
    }

    func window(at point: CGPoint) -> CuaWindowRef? { nil }
    func topmost(at point: CGPoint) -> CuaWindowRef? { nil }
    func front(of pid: Int32) -> CuaWindowRef? { nil }

    func press(_ number: Int, in observation: Sight) async throws -> Bool { false }
    func focus(_ number: Int, in observation: Sight) async throws {}
    func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome { .refused }
    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool { false }
    func canType(_ number: Int, in observation: Sight, requireSelection: Bool) throws -> Bool { true }
    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool { true }
    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool { false }
}

/// Drive's typing and keys are real events. None goes out once a stop or a reply arrived before
/// the first, a key that went down comes up, and a refusal is honest about what already went out.
@Suite struct DriveKeysTests {
    private static let refused = "macOS refused the input event"
    private static let partly = StepRefusal(
        "only part of it was typed (\(refused)): look before typing it again", inputPosted: true)
    private static let changed = "the user changed the request"
    private static let moved = "(the focus or selection already changed in #1)"

    /// Six events: a piece of text, the return key and another piece.
    private static let text = "one\ntwo"
    private static let typed = typing("one") + pressing(36) + typing("two")
    private static let all = pressing(0, .maskCommand)

    private static func typing(_ text: String) -> [FakeMac.Sent] {
        [true, false].map { FakeMac.Sent(down: $0, key: 0, text: text) }
    }
    private static func pressing(_ key: CGKeyCode, _ flags: CGEventFlags = []) -> [FakeMac.Sent] {
        [true, false].map { FakeMac.Sent(down: $0, key: key, flags: flags) }
    }

    /// A stop ends the run. A reply refuses the step with `refusal`.
    private func expect(
        _ result: Result<String, any Error>, endedBy interruption: Interruption,
        _ refusal: StepRefusal = StepRefusal(changed), sourceLocation: SourceLocation = #_sourceLocation
    ) {
        switch interruption {
        case .stop: #expect(throws: CancellationError.self, sourceLocation: sourceLocation) { try result.get() }
        case .reply: #expect(throws: refusal, sourceLocation: sourceLocation) { try result.get() }
        }
    }

    @Test("Undisturbed, each event goes out once, in order, to the app in front")
    func undisturbed() async throws {
        let type = FakeMac()
        #expect(try await type.perform(.type("A text of twenty-five ch.\n\tend")).get() == "typed 30 characters")
        #expect(
            type.sent == Self.typing("A text of twenty-fiv") + Self.typing("e ch.") + Self.pressing(36)
                + Self.pressing(48) + Self.typing("end"))
        // A key is held for the gap, and every piece is followed by one.
        let at = type.times
        for (before, after) in [(1, 2), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8)] {
            #expect(at[after] - at[before] >= DriveInput.gap, "\(before)")
        }
        let press = FakeMac()
        #expect(try await press.perform(.press(KeyChord([.command, .shift], "t"))).get() == "pressed cmd+shift+t")
        #expect(press.sent == Self.pressing(17, [.maskCommand, .maskShift]))
        #expect(press.times[1] - press.times[0] >= DriveInput.gap)
        let into = FakeMac()
        #expect(try await into.perform(.typeInto(1, Self.text)).get() == "typed 7 characters into #1")
        #expect(into.sent == Self.all + Self.typed)
    }

    @Test("Nothing goes out once interrupted before the first event", arguments: Interruption.allCases)
    fileprivate func before(_ interruption: Interruption) async {
        for moment in [FakeMac.Moment.front, .focus, .making(1), .making(2)] {
            let type = FakeMac(interruption, during: moment)
            expect(await type.perform(.type(Self.text)), endedBy: interruption)
            #expect(type.sent.isEmpty, "type, \(moment)")
            let press = FakeMac(interruption, during: moment)
            expect(await press.perform(.press(KeyChord([.command], "s"))), endedBy: interruption)
            #expect(press.sent.isEmpty, "press, \(moment)")
            let into = FakeMac(interruption, during: moment)
            expect(
                await into.perform(.typeInto(1, Self.text)), endedBy: interruption,
                StepRefusal("\(Self.changed) \(Self.moved)", inputPosted: true, selectionOnly: true))
            #expect(into.sent.isEmpty, "type into, \(moment)")
        }
    }

    @Test("A reply leaves typing under way to finish, also across a return", arguments: 1...6)
    func replyUnderWay(nth: Int) async throws {
        let app = FakeMac(.reply, during: .sending(nth))
        #expect(try await app.perform(.type(Self.text)).get() == "typed 7 characters")
        #expect(app.sent == Self.typed)
        let made = FakeMac(.reply, during: .making(min(nth + 2, 6)))
        #expect(try await made.perform(.type(Self.text)).get() == "typed 7 characters")
        #expect(made.sent == Self.typed)
    }

    @Test("A stop ends typing after the piece under way, and never claims the rest", arguments: 1...6)
    func stopUnderWay(nth: Int) async throws {
        let app = FakeMac(.stop, during: .sending(nth))
        let result = await app.perform(.type(Self.text))
        let piece = (nth + 1) / 2
        #expect(app.sent == Array(Self.typed.prefix(piece * 2)))
        // By the last piece it's all typed.
        if piece == 3 {
            #expect(try result.get() == "typed 7 characters")
        } else {
            #expect(throws: CancellationError.self) { try result.get() }
        }
    }

    @Test("A stop while macOS makes a later piece keeps that piece from going out", arguments: 3...6)
    func stopMakingLater(nth: Int) async {
        // The return, which could send, is the 3rd and 4th event made: ⌘A makes two before that.
        let whole = Self.typed.prefix((nth - 1) / 2 * 2)
        let type = FakeMac(.stop, during: .making(nth))
        let typed = await type.perform(.type(Self.text))
        #expect(throws: CancellationError.self) { try typed.get() }
        #expect(type.sent == Array(whole))
        let into = FakeMac(.stop, during: .making(nth + 2))
        let filled = await into.perform(.typeInto(1, Self.text))
        #expect(throws: CancellationError.self) { try filled.get() }
        #expect(into.sent == Self.all + whole)
    }

    @Test("A key that went down comes up, whatever arrives meanwhile", arguments: Interruption.allCases)
    fileprivate func pressUnderWay(_ interruption: Interruption) async throws {
        for nth in 1...2 {
            let app = FakeMac(interruption, during: .sending(nth))
            #expect(try await app.perform(.press(KeyChord([.command], "a"))).get() == "pressed cmd+a")
            #expect(app.sent == Self.all)
        }
    }

    @Test("Typing macOS refuses partway says part of it went out, and never leaves a key down", arguments: 1...6)
    func typeFails(nth: Int) async {
        let app = FakeMac(failing: nth)
        let whole = (nth - 1) / 2
        await #expect(throws: whole == 0 ? StepRefusal(Self.refused) : Self.partly) {
            try await app.perform(.type(Self.text)).get()
        }
        #expect(app.sent == Array(Self.typed.prefix(whole * 2)))
    }

    @Test("A key macOS refuses to make either event for is never pressed", arguments: 1...2)
    func pressFails(nth: Int) async {
        let app = FakeMac(failing: nth)
        await #expect(throws: StepRefusal(Self.refused)) {
            try await app.perform(.press(KeyChord([.command], "s"))).get()
        }
        #expect(app.sent.isEmpty)
    }

    @Test("⌘A before typing into a field: the first piece failing means no text landed", arguments: 1...8)
    func typeIntoFails(nth: Int) async {
        let app = FakeMac(failing: nth)
        let selection = StepRefusal("\(Self.refused) \(Self.moved)", inputPosted: true, selectionOnly: true)
        await #expect(throws: nth <= 4 ? selection : Self.partly) {
            try await app.perform(.typeInto(1, Self.text)).get()
        }
        #expect(app.sent == Array((Self.all + Self.typed).prefix((nth - 1) / 2 * 2)))
    }

    @Test("Interrupted during ⌘A, nothing is typed over the selection", arguments: Interruption.allCases)
    fileprivate func selecting(_ interruption: Interruption) async {
        let changed = StepRefusal("\(Self.changed) \(Self.moved)", inputPosted: true, selectionOnly: true)
        for moment in [FakeMac.Moment.sending(1), .sending(2), .making(3), .making(4)] {
            let app = FakeMac(interruption, during: moment)
            expect(await app.perform(.typeInto(1, Self.text)), endedBy: interruption, changed)
            #expect(app.sent == Self.all, "\(moment)")
        }
    }

    @Test("Interrupted while typing after ⌘A, a reply lets it finish and a stop ends it")
    func typingInto() async throws {
        let replied = FakeMac(.reply, during: .sending(3))
        #expect(try await replied.perform(.typeInto(1, Self.text)).get() == "typed 7 characters into #1")
        #expect(replied.sent == Self.all + Self.typed)
        let stopped = FakeMac(.stop, during: .sending(3))
        let result = await stopped.perform(.typeInto(1, Self.text))
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(stopped.sent == Self.all + Self.typing("one"))
    }

    private final class Watching: Observer {
        let events = Mutex<[String]>([])
        func observe() async throws -> Sight {
            events.withLock { $0.append("look") }
            return FakeMac.sight
        }
        func settle(after seen: Sight) async { events.withLock { $0.append("settle") } }
    }

    private static func planner() -> ScriptedPlanner {
        ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : "type \"one\\ntwo\"\npress cmd+s\n")
                output.finish()
            }
        }
    }

    @Test("Typing that failed partway isn't repeated: the run settles, looks and tells the planner")
    func partlyTypedRun() async throws {
        let app = FakeMac(failing: 3)
        let (observer, planner) = (Watching(), Self.planner())
        let run = AgentRun(task: "Two lines", planner: planner, observer: observer, executor: app.executor, turns: 2)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(app.sent == Self.typing("one"))
        #expect(observer.events.withLock { $0 } == ["look", "settle", "look"])
        let told = try #require(planner.asked.withLock { $0.last })
        #expect(told.text.contains(Self.partly.reason))
    }

    @Test("A stop mid-typing ends the run as stopped, without reporting the step done or refused")
    func stoppedRun() async {
        let app = FakeMac(.stop, during: .sending(1))
        let (observer, planner) = (Watching(), Self.planner())
        let run = AgentRun(task: "Two lines", planner: planner, observer: observer, executor: app.executor, turns: 2)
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
        #expect(app.sent == Self.typing("one"))
        #expect(steps.withLock { $0 } == 0)
        #expect(observer.events.withLock { $0 } == ["look"])
    }

    @Test("Clicks, drags and scrolls still go through the system, tagged, in the same order")
    func pointer() async throws {
        let sent = Mutex<[CGEventType]>([])
        let drawn = Mutex<[DriveFeedback.Kind]>([])
        let input = DriveInput(
            calls: DriveCalls(post: { event, pid in
                #expect(pid == nil && event.getIntegerValueField(.eventSourceUserData) == morseInputTag)
                sent.withLock { $0.append(event.type) }
            }), feedback: { sample in drawn.withLock { $0.append(sample.kind) } })
        try await input.click(at: .zero, button: .left, count: 2)
        try await input.scroll(at: .zero, dx: 0, dy: 3)
        try await input.drag(from: .zero, to: CGPoint(x: 9, y: 9))
        let clicks: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp]
        let dragged = [CGEventType](repeating: .leftMouseDragged, count: 12)
        #expect(
            sent.withLock { $0 } == clicks + [.mouseMoved, .scrollWheel, .mouseMoved, .leftMouseDown] + dragged
                + [.leftMouseUp])
        #expect(drawn.withLock { $0 } == [.tap, .tap] + [DriveFeedback.Kind](repeating: .drag, count: 12) + [.drop])
    }
}
