import ApplicationServices
import MorseCore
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

/// Time as it goes on a Mac that's too busy: each pause takes `pause` however short it was meant
/// to be, and each read an app answers takes `read`. It passes at once.
final class SlowClock: Sleeper {
    private let pause: Duration
    private let read: Duration
    private let elapsed = Mutex(Duration.zero)
    private let start = ContinuousClock.now
    init(pause: Duration = .milliseconds(10), read: Duration = .zero) {
        self.pause = pause
        self.read = read
    }
    var now: ContinuousClock.Instant { start + elapsed.withLock { $0 } }
    func answer() { elapsed.withLock { $0 += read } }
    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        elapsed.withLock { $0 += pause }
    }
}

/// An app with a Delete button (#1), a Subject field holding "Hi" (#2), an empty To field (#3) and
/// a password field (#4). It stands in for macOS only: the gate, the executor and
/// `AccessibilityControls` are real.
final class FakeApp: InputDriver, TargetReader, WindowFinder, Observer {
    enum Call: Equatable {
        case activeField, frame, label, value, count, focused, selection, window, cover, keys
        case press, focus, setValue, select
        case look, settle, countdown
    }
    /// `late(n)` still reads "Hi" `n` times after taking the new value.
    enum Setting: Equatable { case late(Int), ignored, refused }
    /// What becomes of typed text: `lost` never shows, and the driver can refuse it.
    enum Typing { case shown, lost, refused(StepRefusal) }

    var reachesBehind: Bool { behind }
    private let behind: Bool
    private let pressable: Bool
    private let offersPress: Bool?
    private let covered: Bool
    private let textAreaNumber: Int?
    private let setting: Setting
    private let countable: Bool
    private let renamedAt: Int?
    private let typing: Typing
    private let answers: [Call: AXError]
    private let dropped: Set<Call>
    private let silent: [Call: Int]
    private let grows: Call?
    private let clock: SlowClock?
    private let interruption: Interruption?
    private let moment: (call: Call, nth: Int)
    private let state = Mutex(State())
    private struct State {
        var calls: [Call] = []
        var posted: [String] = []
        var landed: [Call] = []
        var values = [2: "Hi"]
        var readsUntilSet = 0
        var focused: Int?
        var selection = CFRange()
    }

    /// The label changes from the `renamedAt`th read of it. `interruption` arrives during the
    /// `nth` system call of the kind `call`. `answers` are what writes answer in place of success,
    /// landed or not; the ones in `dropped` don't land. A read in `silent` answers nothing from
    /// that time on. The user adds to the Subject during the first call of the kind `grows`.
    /// Real time passes unless there's a `clock`.
    init(
        behind: Bool = false, pressable: Bool = true, offersPress: Bool? = true, covered: Bool = false,
        setting: Setting = .late(0), textAreaNumber: Int? = nil,
        countable: Bool = true,
        renamedAt: Int? = nil, typing: Typing = .shown, answers: [Call: AXError] = [:], dropped: Set<Call> = [],
        silent: [Call: Int] = [:], grows: Call? = nil, clock: SlowClock? = nil,
        _ interruption: Interruption? = nil,
        during call: Call = .label, nth: Int = 1
    ) {
        self.behind = behind
        self.pressable = pressable
        self.offersPress = offersPress
        self.covered = covered
        self.textAreaNumber = textAreaNumber
        self.setting = setting
        self.countable = countable
        self.renamedAt = renamedAt
        self.typing = typing
        self.answers = answers
        self.dropped = dropped
        self.silent = silent
        self.grows = grows
        self.clock = clock
        self.interruption = interruption
        moment = (call, nth)
    }

    /// Everything sent to the app, in order.
    var posted: [String] { state.withLock { $0.posted } }
    /// The writes the app carried out, whatever it answered.
    var landed: [Call] { state.withLock { $0.landed } }
    /// The calls of these kinds, in order.
    func calls(_ kinds: Set<Call>) -> [Call] { state.withLock { $0.calls.filter(kinds.contains) } }

    @discardableResult
    private func note(_ call: Call, posts: String? = nil) -> Int {
        let nth = state.withLock { state in
            state.calls.append(call)
            if let posts { state.posted.append(posts) }
            let nth = state.calls.count { $0 == call }
            if call == grows, nth == 1 { state.values[2, default: ""] += " Sam" }
            return nth
        }
        if call == moment.call, nth == moment.nth { interruption?.arrive() }
        return nth
    }

    /// A read the app may leave unanswered.
    private func reads<Value>(_ call: Call, _ value: () -> Value?) -> Value? {
        clock?.answer()
        return note(call) < silent[call] ?? .max ? value() : nil
    }

    /// A write: carried out by `land` unless dropped, then answered.
    private func writes(_ call: Call, _ posts: String, _ land: (inout State) -> Void = { _ in }) -> AXError {
        note(call, posts: posts)
        if !dropped.contains(call) {
            state.withLock {
                $0.landed.append(call)
                land(&$0)
            }
        }
        return answers[call] ?? .success
    }

    static let controls = [
        AppControl(number: 1, role: "button", label: "Delete", value: nil, frame: frame(1)),
        AppControl(number: 2, role: "text field", label: "Subject", value: "Hi", frame: frame(2)),
        AppControl(number: 3, role: "text field", label: "To", value: nil, frame: frame(3)),
        AppControl(number: 4, role: "secure text field", label: nil, value: nil, frame: frame(4), secure: true),
    ]
    private static func frame(_ number: Int) -> CGRect { CGRect(x: 0, y: number * 40, width: 100, height: 20) }

    /// Only a name here: past any real process, and nothing is ever asked of it.
    private static func handle(_ number: Int) -> AXUIElement { AXUIElementCreateApplication(1_000_000 + Int32(number)) }
    static func number(_ element: AXUIElement) -> Int { (1...4).first { CFEqual(handle($0), element) }! }

    static func sight() -> Sight {
        let kept = AppControls.Handles()
        for control in controls { kept.keep(handle(control.number), as: control.number, pid: 42) }
        return Sight(app: "Notes", pid: 42, controls: controls, handles: kept)
    }

    var system: AccessibilityCalls {
        AccessibilityCalls(
            frame: { element in self.reads(.frame) { Self.frame(Self.number(element)) } },
            label: { element in
                let nth = self.note(.label)
                guard nth < self.silent[.label] ?? .max else { return nil }
                return nth >= self.renamedAt ?? .max ? "Pay" : Self.controls[Self.number(element) - 1].label
            },
            kind: { element in
                (self.textAreaNumber == Self.number(element) ? kAXTextAreaRole : kAXTextFieldRole, false)
            },
            focusedElement: { pid in
                guard pid == 42 else { return nil }
                return self.reads(.activeField) { self.state.withLock { $0.focused.map(Self.handle) } }
            },
            focused: { element in
                self.reads(.focused) { self.state.withLock { $0.focused == Self.number(element) } }
            },
            value: { element, attribute in
                switch attribute {
                case kAXNumberOfCharactersAttribute:
                    return self.reads(.count) {
                        self.countable ? self.read(Self.number(element)).utf16.count as CFNumber : nil
                    }
                case kAXSelectedTextRangeAttribute:
                    return self.reads(.selection) {
                        var range = self.state.withLock { $0.selection }
                        return AXValueCreate(.cfRange, &range)
                    }
                default: return self.reads(.value) { self.read(Self.number(element)) as CFString }
                }
            },
            set: { element, attribute, value in
                let number = Self.number(element)
                switch attribute {
                case kAXFocusedAttribute: return self.writes(.focus, "focus") { $0.focused = number }
                case kAXSelectedTextRangeAttribute:
                    return self.writes(.select, "select") {
                        _ = AXValueGetValue(value as! AXValue, .cfRange, &$0.selection)
                    }
                default:
                    guard self.setting != .refused else {
                        self.note(.setValue, posts: "set \(value)")
                        return .attributeUnsupported
                    }
                    return self.writes(.setValue, "set \(value)") { state in
                        if self.setting != .ignored { state.values[number] = value as? String }
                        if case .late(let reads) = self.setting { state.readsUntilSet = reads }
                    }
                }
            },
            offers: { _, _ in self.offersPress },
            covered: { _, _, _ in
                self.note(.cover)
                return self.covered
            },
            perform: { _, _ in
                guard self.pressable else {
                    self.note(.press, posts: "press")
                    return .actionUnsupported
                }
                return self.writes(.press, "press")
            },
            clock: clock ?? RealSleeper())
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
            front: { 42 }, prompted: { false }, say: { _ in })
        return GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: self)) { _ in
            self.note(.countdown)
            return true
        }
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

    func observe() async throws -> Sight {
        note(.look)
        return Self.sight()
    }
    func settle(after seen: Sight) async { note(.settle) }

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
        case .shown:
            state.withLock { state in
                if let focused = state.focused { state.values[focused] = text }
            }
        case .lost: break
        case .refused(let refusal): throw refusal
        }
    }
    func press(_ chord: KeyChord, pid: Int32?) async throws {
        try post(chord.written)
        if chord.written == "cmd+a" {
            state.withLock { state in
                guard let number = state.focused else { return }
                state.selection = CFRange(location: 0, length: state.values[number, default: ""].utf16.count)
            }
        }
    }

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
