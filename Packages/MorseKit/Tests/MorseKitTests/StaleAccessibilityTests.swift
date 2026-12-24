import ApplicationServices
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// What the user does while Morse is in the middle of a step.
enum Interruption: CaseIterable {
    case stop, reply

    /// From inside a system call, so it always arrives before that call answers.
    func arrive() {
        switch self {
        case .stop: withUnsafeCurrentTask { $0?.cancel() }
        case .reply: #expect(RunReplies.current?.submit("not yet") == true)
        }
    }
}

/// An app with a Send button (#1), a Subject field holding "Hi" (#2), an empty To field (#3) and
/// a password field (#4). It stands in for macOS only: the gate, the executor and
/// `AccessibilityControls` are real.
final class FakeApp: InputDriver, TargetReader, WindowFinder {
    enum Call: Equatable {
        case frame, label, value, count, window, keys
        case press, focus, setValue, select
    }
    /// `late(n)` still reads "Hi" `n` times after taking the new value.
    enum Setting: Equatable { case late(Int), ignored, refused }
    /// What becomes of typed text: `lost` never shows, and the driver can refuse it.
    enum Typing { case shown, lost, refused(StepRefusal) }

    var reachesBehind: Bool { behind }
    private let behind: Bool
    private let pressable: Bool
    private let setting: Setting
    private let countable: Bool
    private let renamedAt: Int?
    private let typing: Typing
    private let interruption: Interruption?
    private let moment: (call: Call, nth: Int)
    private let state = Mutex((calls: [Call](), posted: [String](), values: [2: "Hi"], readsUntilSet: 0))

    /// The label changes from the `renamedAt`th read of it. `interruption` arrives during the
    /// `nth` system call of the kind `call`.
    init(
        behind: Bool = false, pressable: Bool = true, setting: Setting = .late(0), countable: Bool = true,
        renamedAt: Int? = nil, typing: Typing = .shown, _ interruption: Interruption? = nil, during call: Call = .label,
        nth: Int = 1
    ) {
        self.behind = behind
        self.pressable = pressable
        self.setting = setting
        self.countable = countable
        self.renamedAt = renamedAt
        self.typing = typing
        self.interruption = interruption
        moment = (call, nth)
    }

    /// Everything sent to the app, in order.
    var posted: [String] { state.withLock { $0.posted } }

    @discardableResult
    private func note(_ call: Call, posts: String? = nil) -> Int {
        let nth = state.withLock { state in
            state.calls.append(call)
            if let posts { state.posted.append(posts) }
            return state.calls.count { $0 == call }
        }
        if call == moment.call, nth == moment.nth { interruption?.arrive() }
        return nth
    }

    static let controls = [
        AppControl(number: 1, role: "button", label: "Send", value: nil, frame: frame(1)),
        AppControl(number: 2, role: "text field", label: "Subject", value: "Hi", frame: frame(2)),
        AppControl(number: 3, role: "text field", label: "To", value: nil, frame: frame(3)),
        AppControl(number: 4, role: "secure text field", label: nil, value: nil, frame: frame(4), secure: true),
    ]
    private static func frame(_ number: Int) -> CGRect { CGRect(x: 0, y: number * 40, width: 100, height: 20) }

    /// Only a name here: past any real process, and nothing is ever asked of it.
    private static func handle(_ number: Int) -> AXUIElement { AXUIElementCreateApplication(1_000_000 + Int32(number)) }
    private static func number(_ element: AXUIElement) -> Int { (1...4).first { CFEqual(handle($0), element) }! }

    static func sight() -> Sight {
        let kept = AppControls.Handles()
        for control in controls { kept.keep(handle(control.number), as: control.number, pid: 42) }
        return Sight(app: "Mail", pid: 42, controls: controls, handles: kept)
    }

    private var system: AccessibilityCalls {
        AccessibilityCalls(
            frame: {
                self.note(.frame)
                return Self.frame(Self.number($0))
            },
            label: {
                let nth = self.note(.label)
                return nth >= self.renamedAt ?? .max ? "Pay" : Self.controls[Self.number($0) - 1].label
            },
            kind: { _ in (kAXTextFieldRole, false) },
            focused: { _ in true },
            value: { element, attribute in
                if attribute == kAXNumberOfCharactersAttribute {
                    self.note(.count)
                    return self.countable ? 2 as CFNumber : nil
                }
                self.note(.value)
                return self.read(Self.number(element)) as CFString
            },
            set: { element, attribute, value in
                switch attribute {
                case kAXFocusedAttribute: self.note(.focus, posts: "focus")
                case kAXSelectedTextRangeAttribute: self.note(.select, posts: "select")
                default:
                    self.note(.setValue, posts: "set \(value)")
                    guard self.setting != .refused else { return .attributeUnsupported }
                    let number = Self.number(element)
                    self.state.withLock { state in
                        if self.setting != .ignored { state.values[number] = value as? String }
                        if case .late(let reads) = self.setting { state.readsUntilSet = reads }
                    }
                }
                return .success
            },
            perform: { _, _ in
                self.note(.press, posts: "press")
                return self.pressable ? .success : .actionUnsupported
            })
    }

    private func read(_ number: Int) -> String {
        state.withLock { state in
            if state.readsUntilSet > 0 {
                state.readsUntilSet -= 1
                return "Hi"
            }
            return state.values[number] ?? ""
        }
    }

    var executor: GatedExecutor {
        let mac = MacExecutor(
            input: self, controls: AccessibilityControls(calls: system), windows: self, targets: self,
            front: { 42 }, say: { _ in })
        return GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: self)) { _ in true }
    }

    /// Runs one step the way a run does, in a task of its own for a stop to cancel.
    func perform(_ command: AgentCommand) async -> Result<String, any Error> {
        await Task {
            await RunReplies.$current.withValue(RunReplies()) {
                do { return .success(try await executor.perform(command, on: Self.sight())) } catch {
                    return .failure(error)
                }
            }
        }.value
    }

    // Keys and clicks, refused after a stop as `DriveInput` does. It doesn't look for replies.
    private func post(_ input: String) throws {
        try Task.checkCancellation()
        state.withLock { $0.posted.append(input) }
    }
    func move(to point: CGPoint) async throws { try post("move") }
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws { try post("click") }
    func drag(from start: CGPoint, to end: CGPoint) async throws { try post("drag") }
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { try post("scroll") }
    func type(_ text: String, pid: Int32?) async throws {
        try post("type \(text)")
        switch typing {
        case .shown: state.withLock { $0.values[3] = text }
        case .lost: break
        case .refused(let refusal): throw refusal
        }
    }
    func press(_ chord: KeyChord, pid: Int32?) async throws { try post(chord.written) }

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? {
        note(.keys)
        return nil
    }

    func window(at point: CGPoint) -> CuaWindowRef? { topmost(at: point) }
    func topmost(at point: CGPoint) -> CuaWindowRef? {
        note(.window)
        return CuaWindowRef(pid: 42, id: 1, bounds: CGRect(x: 0, y: 0, width: 1000, height: 1000))
    }
    func front(of pid: Int32) -> CuaWindowRef? { nil }
}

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
        // Missed by the 30 reads after the set, seen by the one after the focus.
        let late = FakeApp(setting: .late(30), .reply, during: .value, nth: 31)
        #expect(try await late.perform(.typeInto(2, "Lunch")).get() == "set #2 to 5 characters")
        #expect(late.posted == ["set Lunch", "focus"])
    }

    @Test("Any later refusal says what had landed, and only that")
    func laterRefusals() async {
        let changed = "changed since the picture: look again"
        let held = FakeApp(setting: .ignored, renamedAt: 2)
        await #expect(throws: StepRefusal("#2 \(changed) (\(Self.held))", inputPosted: true)) {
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

    @Test("Focus and selection after a set that may have landed don't hide that it may have")
    func heldThroughSelection() async {
        let app = FakeApp(setting: .ignored, .reply, during: .keys)
        expect(await app.perform(.typeInto(2, "Lunch")), endedBy: .reply, landed: Self.held)
        #expect(app.posted == ["set Lunch", "focus", "select"])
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

    @Test("After a set that may have landed, the run waits for the screen and tells the planner")
    func planner() async throws {
        final class Watching: Observer {
            let events = Mutex<[String]>([])
            func observe() async throws -> Sight {
                events.withLock { $0.append("look") }
                return FakeApp.sight()
            }
            func settle(after seen: Sight) async { events.withLock { $0.append("settle") } }
        }
        let app = FakeApp(setting: .ignored, .reply, during: .value)
        let observer = Watching()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : "type #2 \"Lunch\"\npress #1\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Subject Lunch", planner: planner, observer: observer, executor: app.executor)
        let ending = try await RunReplies.$current.withValue(RunReplies()) { try await run.run { _ in } }
        #expect(ending == .done(nil))
        #expect(app.posted == ["set Lunch"])
        #expect(observer.events.withLock { $0 } == ["look", "settle", "look"])
        let told = try #require(planner.asked.withLock { $0.last })
        #expect(told.text.contains(Self.held) && told.corrections == ["not yet"])
    }
}
