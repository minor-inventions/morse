import ApplicationServices
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// A background form with real command parsing and gating. Only the two field handles
/// and the delivery of keys are simulated.
private final class Form: InputDriver, ControlActing, TargetReader {
    let reachesBehind = true
    let focused = Mutex(0)
    let values = Mutex<[Int: String]>([:])
    let writes = Mutex<[Int]>([])
    let drop: Int?
    let unreadable = Mutex(false)
    let loseFocus = Mutex(false)

    init(drop: Int? = nil) { self.drop = drop }

    func isOnTop(_ number: Int, in observation: Sight) async throws -> Bool { true }
    func focus(_ number: Int, in observation: Sight) async throws { focused.withLock { $0 = number } }
    func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func text(pid: Int32) async -> String? {
        let n = focused.withLock { $0 }
        return values.withLock { $0[n] }
    }
    func type(_ text: String, pid: Int32?) async throws {
        let n = focused.withLock { $0 }
        writes.withLock { $0.append(n) }
        if n != drop { values.withLock { $0[n, default: ""] += text } }
    }
    func canType(_ number: Int, in observation: Sight, requireSelection: Bool) throws -> Bool {
        !loseFocus.withLock { $0 } && focused.withLock { $0 } == number && values.withLock { $0[number] == nil }
    }
    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool {
        !loseFocus.withLock { $0 } && focused.withLock { $0 } == number && values.withLock { $0[number] == nil }
    }
    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
        if unreadable.withLock({ $0 }) { throw StepRefusal("No AX value") }
        return values.withLock { $0[number, default: ""] == text }
    }

    func press(_ number: Int, in observation: Sight) async throws -> Bool { throw StepRefusal("press") }
    func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome {
        throw StepRefusal("set")
    }
    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool { throw StepRefusal("select") }
    func move(to point: CGPoint) async throws { throw StepRefusal("move") }
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws { throw StepRefusal("click") }
    func drag(from start: CGPoint, to end: CGPoint) async throws { throw StepRefusal("drag") }
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { throw StepRefusal("scroll") }
    func press(_ chord: KeyChord, pid: Int32?) async throws { throw StepRefusal("key") }
}

@Suite struct FieldBatchTests {
    private enum Change: CaseIterable {
        case none, occupied, whitespace, unreadable, duplicate, replaced, lostFocus, lostWrite, covered, background,
            switched, clickThrough, interactive, foreign
    }

    private struct Page: Observer {
        let form: Form
        let change: Change

        func observe() async throws -> Sight { sight(fresh: false) }
        func observeControls() async throws -> Sight { sight(fresh: true) }

        private func sight(fresh: Bool) -> Sight {
            let handles = AppControls.Handles { _ in true }
            let element = AXUIElementCreateApplication(fresh && change == .replaced ? 900002 : 900001)
            handles.keep(element, as: 1, pid: 42)
            // The AX summary omits empty strings. Only the raw read distinguishes them.
            let field = AppControl(
                number: 1, role: "text field", label: "City", value: form.values.withLock { $0[1] },
                frame: CGRect(x: 10, y: 10, width: 100, height: 30))
            return Sight(
                app: "Test", pid: 42, windowFrame: FakeWindows().windows[0].bounds,
                controls: fresh && change == .duplicate ? [field, field] : [field], handles: handles)
        }
    }

    @Test(arguments: Change.allCases)
    private func directEdit(_ change: Change) async throws {
        let form = Form(drop: change == .lostWrite ? 1 : nil)
        form.unreadable.withLock { $0 = change == .unreadable }
        form.loseFocus.withLock { $0 = change == .lostFocus }
        if change == .occupied || change == .whitespace {
            form.values.withLock { $0[1] = change == .occupied ? "Existing" : " " }
        }
        var windows = FakeWindows()
        if [.clickThrough, .interactive, .foreign].contains(change) {
            let pid: Int32 = change == .foreign ? 43 : getpid()
            windows.above = [CuaWindowRef(pid: pid, id: 2, bounds: windows.windows[0].bounds, isPrivate: true)]
            windows.clickThrough = change != .interactive
        }
        if change == .covered {
            windows.above = [CuaWindowRef(pid: 43, id: 2, bounds: windows.windows[0].bounds)]
        }
        let mac = MacExecutor(
            input: form, controls: form, windows: windows, targets: form,
            front: {
                let switched = change == .switched && form.focused.withLock { $0 } != 0
                return change == .background || switched ? 43 : 42
            },
            prompted: { false }, say: { _ in })
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: form)
        let executor = GatedExecutor(mac, gate: gate, confirm: { _ in false })
        let planner = ScriptedPlanner(pieces: ["type #1 \"NY 12\"\ndone\n"])
        let run = AgentRun(
            task: #"Set the City field to "NY 12""#, planner: planner, observer: Page(form: form, change: change),
            executor: executor, turns: 3)
        let ending = try await run.run { _ in }
        #expect(planner.asked.withLock { $0.isEmpty })
        let succeeds = change == .none || change == .clickThrough
        #expect(form.writes.withLock { $0 } == (succeeds || change == .lostWrite ? [1] : []))
        if succeeds {
            #expect(ending == .done("Entered the text."))
            #expect(form.values.withLock { $0[1] } == "NY 12")
        } else {
            guard case .asked = ending else { Issue.record("False success"); return }
        }
    }

    @Test func blankField() throws {
        #expect(try AccessibilityControls.isBlank("\n "))
        #expect(try AccessibilityControls.isBlank(""))
        #expect(try !AccessibilityControls.isBlank(" 1 "))
        #expect(throws: StepRefusal.self) { try AccessibilityControls.isBlank(nil) }
    }

    private func run(_ form: Form) async throws -> AgentRun.Ending {
        let fields = ["City", "State"].enumerated().map { index, label in
            AppControl(number: index + 1, role: "text field", label: label, value: nil, frame: .zero)
        }
        let observer = FixedObserver(Sight(app: "Test", pid: 42, controls: fields))
        let planner = ScriptedPlanner(pieces: ["type #1 \"Albany\"\n", "type #2 \"NY\"\ndone\n"])
        let mac = MacExecutor(input: form, controls: form, targets: form, prompted: { false }, say: { _ in })
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: form)
        let executor = GatedExecutor(mac, gate: gate, confirm: { _ in false })
        let run = AgentRun(task: "Fill Albany NY", planner: planner, observer: observer, executor: executor)
        let result = try await run.run { _ in }
        #expect(observer.looks.withLock { $0 } == (form.drop == nil ? 1 : 2))
        // Its executor reaches no calendar, so the calendar lines are left out.
        #expect(
            planner.asked.withLock { $0.map(\.instructions) } == [
                PlannerPrompt.calendar(PlannerPrompt.backgroundInstructions, nil)
            ])
        return result
    }

    @Test("A verified edit cannot clear an unverified selection in the same reply")
    func mixed() {
        let form = Form()
        let mac = MacExecutor(input: form, controls: form, targets: form, prompted: { false }, say: { _ in })
        let fields = [AppControl(number: 1, role: "text field", label: "City", value: nil, frame: .zero)]
        let sight = Sight(app: "Test", pid: 42, controls: fields)
        var tally = ReplyTally()
        tally.ran(.pressControl(2), by: mac, on: sight)
        tally.ran(.typeInto(1, "Albany"), by: mac, on: sight)
        #expect(tally.held(.done(nil)) != nil)
        #expect(tally.held(.ask("Which state?", choices: [])) == nil)
    }

    @Test("Two independent edits finish in one reply")
    func verified() async throws {
        let form = Form()
        #expect(try await run(form) == .done(nil))
        #expect(form.values.withLock { $0 } == [1: "Albany", 2: "NY"])
        #expect(form.writes.withLock { $0 } == [1, 2])
    }

    @Test("A missing edit drops the rest of the batch, including done, without retyping", arguments: [1, 2])
    func missing(_ number: Int) async throws {
        let form = Form(drop: number)
        guard case .asked = try await run(form) else {
            Issue.record("Expected a question after an unverified write")
            return
        }
        #expect(form.writes.withLock { $0 } == Array(1...number))
    }

    @Test("Posted text that could not be read back settles before the next look")
    func unverified() async throws {
        final class Watching: Observer {
            let events = Mutex<[String]>([])
            func observe() async throws -> Sight {
                events.withLock { $0.append("look") }
                let field = AppControl(number: 1, role: "text field", label: "City", value: nil, frame: .zero)
                return Sight(app: "Test", pid: 42, controls: [field])
            }
            func check() async throws {}
            func settle(after seen: Sight) async { events.withLock { $0.append("settle") } }
        }
        let form = Form(drop: 1)
        let observer = Watching()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(
                    turn.text.contains("turn 1:") ? "ask \"Check the field?\"\n" : "type #1 \"Albany\"\ndone\n")
                output.finish()
            }
        }
        let mac = MacExecutor(input: form, controls: form, targets: form, prompted: { false }, say: { _ in })
        let run = AgentRun(task: "Fill city", planner: planner, observer: observer, executor: mac, turns: 2)
        _ = try await run.run { _ in }
        #expect(form.writes.withLock { $0 } == [1])
        #expect(observer.events.withLock { $0 } == ["look", "settle", "look"])
    }

    @Test("A spoken success waits for verification just like done")
    func prematureSpeech() async throws {
        let form = Form()
        let speech = Mutex<[String]>([])
        let mac = MacExecutor(
            input: form, controls: form, targets: form, prompted: { false },
            say: { text in
                speech.withLock { $0.append(text) }
            })
        let field = AppControl(number: 1, role: "text field", label: "City", value: nil, frame: .zero)
        let planner = ScriptedPlanner(pieces: ["focus #1\nsay \"Ready\"\ndone\n"])
        let observer = FixedObserver(Sight(app: "Test", pid: 42, controls: [field]))
        let run = AgentRun(task: "Focus", planner: planner, observer: observer, executor: mac)
        #expect(try await run.run { _ in } == .outOfTurns)
        #expect(speech.withLock { $0.isEmpty })
    }

    @Test("A field that lost focus never gets keys")
    func focusChanged() async throws {
        let form = Form()
        form.loseFocus.withLock { $0 = true }
        #expect(try await run(form) == .outOfTurns)
        #expect(form.writes.withLock { $0 }.isEmpty)
    }

    @Test("A field filled since the last look keeps its value")
    func autofill() async throws {
        let form = Form()
        form.values.withLock { $0[2] = "CA" }
        #expect(try await run(form) == .outOfTurns)
        #expect(form.writes.withLock { $0 } == [1])
        #expect(form.values.withLock { $0[2] } == "CA")
    }
}
