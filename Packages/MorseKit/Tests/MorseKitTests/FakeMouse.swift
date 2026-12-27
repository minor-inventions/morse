import CoreGraphics
import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

/// A Mac showing one window everywhere. It stands in for macOS only: the gate, the executor and
/// `DriveInput` are real, and the events it's given are written down, never posted.
final class FakeMouse: TargetReader, WindowFinder {
    enum Moment: Equatable {
        /// While the executor looks up the window under a point, the `n`th time.
        case window(Int)
        /// While macOS makes the `n`th event.
        case making(Int)
        /// While the `n`th event goes out.
        case sending(Int)
        /// During the `n`th pause.
        case pausing(Int)
        /// While the modifiers are read the `n`th time.
        case reading(Int)
    }
    /// An event as the app would get it, or a pause.
    struct Step: Equatable {
        var type = CGEventType.null
        var at = CGPoint.zero
        var button: Int64 = 0
        var clicks: Int64 = 0
        /// Wheel lines, up and left.
        var wheel: [Int64] = [0, 0]
        var flags = FakeMouse.idle
        var pid: Int32?
        var tag = morseInputTag
        var pause: Duration?
    }
    struct Drawn: Equatable {
        var kind: DriveFeedback.Kind
        var at: CGPoint
    }

    /// No modifier held. macOS sets other bits too, and they have to survive.
    static let idle = CGEventFlags.maskNonCoalesced

    private let interruption: Interruption?
    private let moment: Moment?
    private let failing: Int?
    private let change: (during: Moment, to: CGEventFlags)?
    private let state: Mutex<State>
    private struct State {
        var looked = 0
        var made = 0
        var paused = 0
        var read = 0
        var steps: [Step] = []
        var drawn: [Drawn] = []
        var flags: CGEventFlags
    }

    /// `interruption` arrives during `moment`. macOS refuses to make the `failing`th event. The
    /// user holds `flags` until the `change`.
    init(
        _ interruption: Interruption? = nil, during moment: Moment? = nil, failing: Int? = nil,
        holding flags: CGEventFlags = idle, change: (during: Moment, to: CGEventFlags)? = nil
    ) {
        self.interruption = interruption
        self.moment = moment
        self.failing = failing
        self.change = change
        state = Mutex(State(flags: flags))
    }

    /// Everything done, in order.
    var steps: [Step] { state.withLock { $0.steps } }
    var sent: [Step] { steps.filter { $0.pause == nil } }
    var drawn: [Drawn] { state.withLock { $0.drawn } }
    var made: Int { state.withLock { $0.made } }
    /// How many buttons went down and never came up.
    var held: Int {
        let types = sent.map(\.type)
        return types.count { [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains($0) }
            - types.count { [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains($0) }
    }

    private func now(_ moment: Moment) {
        if moment == self.moment { interruption?.arrive() }
        if let change, moment == change.during { state.withLock { $0.flags = change.to } }
    }

    private func make(_ event: () -> CGEvent?) -> CGEvent? {
        let nth = state.withLock { state in
            state.made += 1
            return state.made
        }
        now(.making(nth))
        let made = nth == failing ? nil : event()
        made?.flags = state.withLock { $0.flags }
        return made
    }

    private var input: DriveInput {
        DriveInput(
            calls: DriveCalls(
                key: { _, _ in
                    Issue.record("the mouse presses no keys")
                    return nil
                },
                mouse: { type, at, button in
                    self.make {
                        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: button)
                    }
                },
                scroll: { up, left in
                    self.make {
                        let event = CGEvent(
                            scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: up, wheel2: left,
                            wheel3: 0)
                        // macOS puts it where the pointer is by now.
                        event?.location = self.sent.last?.at ?? .zero
                        return event
                    }
                },
                flags: {
                    let (nth, flags) = self.state.withLock { state in
                        state.read += 1
                        return (state.read, state.flags)
                    }
                    self.now(.reading(nth))
                    return flags
                },
                pause: { duration in
                    let nth = self.state.withLock { state in
                        state.paused += 1
                        state.steps.append(Step(pause: duration))
                        return state.paused
                    }
                    self.now(.pausing(nth))
                },
                post: { event, pid in
                    self.state.withLock { $0.steps.append(Self.read(event, pid)) }
                    self.now(.sending(self.sent.count))
                }),
            feedback: { drawn in self.state.withLock { $0.drawn.append(Drawn(kind: drawn.kind, at: drawn.point)) } })
    }

    private static func read(_ event: CGEvent, _ pid: Int32?) -> Step {
        Step(
            type: event.type, at: event.location, button: event.getIntegerValueField(.mouseEventButtonNumber),
            clicks: event.getIntegerValueField(.mouseEventClickState),
            wheel: [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2].map(event.getIntegerValueField),
            flags: event.flags, pid: pid, tag: event.getIntegerValueField(.eventSourceUserData))
    }

    var executor: GatedExecutor {
        let mac = MacExecutor(
            input: input, windows: self, targets: self, front: { 42 }, prompted: { false }, say: { _ in })
        return GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: self)) { _ in true }
    }

    /// Two pixels a point, on a display that doesn't start at zero.
    static let sight = Sight(
        app: "Notes", pid: 42,
        picture: Sight.Picture(
            jpeg: Data(),
            geometry: FrameGeometry(
                pixels: CGSize(width: 400, height: 400), display: CGRect(x: 100, y: 50, width: 200, height: 200))))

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
    func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    func window(at point: CGPoint) -> CuaWindowRef? { nil }
    func front(of pid: Int32) -> CuaWindowRef? { nil }
    func topmost(at point: CGPoint) -> CuaWindowRef? {
        let nth = state.withLock { state in
            state.looked += 1
            return state.looked
        }
        now(.window(nth))
        return CuaWindowRef(pid: 42, id: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 900))
    }
}
