import ApplicationServices
import Foundation
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// Only the system calls are synthetic. The real matcher, gate, window checks and AX executor run.
@Suite struct LocalPressTests {
    enum Change: CaseIterable, Sendable {
        case none, covered, replaced, disabled, unknown, duplicate, hidden, noAction, unknownAction, privateApp,
            compose, newSend
    }

    private static let window = CGRect(x: 0, y: 0, width: 500, height: 300)
    private static let frame = CGRect(x: 10, y: 10, width: 80, height: 30)

    private final class Screen: Observer {
        let change: Change
        let reads = Mutex(0)
        let hits = Mutex(0)
        var approvalChanges: Bool { change == .compose || change == .newSend }
        var label: String { approvalChanges ? "Submit" : "Reply" }
        init(_ change: Change) { self.change = change }

        func observe() async throws -> Sight {
            Issue.record("Unexpected screen capture")
            throw AgentError.privateScreen
        }

        func check() async throws {
            if change == .privateApp { throw AgentError.privateScreen }
        }

        func observeControls() async throws -> Sight {
            try await check()
            let late = reads.withLock { count in
                count += 1; return count >= 3
            }
            let changed = approvalChanges ? hits.withLock { $0 >= 2 } : late
            let change = changed ? self.change : .none
            let handles = AppControls.Handles { _ in change == .unknown ? nil : change != .disabled }
            var controls = (1...(change == .duplicate ? 2 : 1)).map { number in
                let id = change == .replaced ? 99 : number
                handles.keep(AXUIElementCreateApplication(Int32(1_000_000 + id)), as: number, pid: 42)
                return AppControl(number: number, role: "button", label: label, value: nil, frame: frame)
            }
            if change == .newSend {
                controls.append(AppControl(number: 2, role: "button", label: "Send", value: nil, frame: frame))
            }
            return Sight(
                app: "Test", pid: 42, window: change == .compose ? "Compose" : nil,
                windowFrame: window, controls: controls, handles: handles)
        }
    }

    @Test(arguments: Change.allCases)
    func recheck(_ change: Change) async throws {
        let screen = Screen(change)
        let posted = Mutex(0)
        let windows = FakeWindows(
            windows: [.init(pid: 42, id: 1, bounds: Self.window)],
            above: change == .covered ? [.init(pid: 77, id: 2, bounds: Self.window)] : [])
        let calls = AccessibilityCalls(
            frame: { _ in Self.frame }, label: { _ in screen.label },
            offers: { _, _ in change == .unknownAction ? nil : change != .noAction },
            isOnTop: { _, _ in
                screen.hits.withLock { $0 += 1 }
                return change != .hidden
            },
            perform: { _, _ in
                posted.withLock { $0 += 1 }; return .success
            })
        let inner = MacExecutor(
            input: ControlsOnly(reachesBehind: true), controls: AccessibilityControls(calls: calls),
            windows: windows, front: { 42 }, prompted: { false }, say: { _ in })
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: FakeApp())
        let confirmations = Mutex(0)
        let executor = GatedExecutor(inner, gate: gate) { _ in
            confirmations.withLock { $0 += 1 }
            return screen.approvalChanges
        }
        let run = AgentRun(task: "Click " + screen.label, planner: nil, observer: screen, executor: executor)
        do {
            let ending = try await run.run { _ in }
            if change == .none {
                #expect(screen.reads.withLock { $0 } == 3)
                #expect(ending == .done("Pressed “Reply”."))
            } else if case .asked = ending {
                #expect(change != .privateApp)
            } else {
                Issue.record("Expected clarification")
            }
        } catch AgentError.privateScreen {
            #expect(change == .privateApp)
        }
        #expect(confirmations.withLock { $0 } == (screen.approvalChanges ? 1 : 0))
        #expect(posted.withLock { $0 } == (change == .none ? 1 : 0))
    }
}
