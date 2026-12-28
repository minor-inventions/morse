import ApplicationServices
import Foundation
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

struct ControlEffectTests {
    /// Only the first handle is targeted. A second control always reads as the desired value.
    private final class Box: Sendable {
        let writes = Mutex(0)
        let reads = Mutex(0)
        let before: Int
        let after: Int?
        let renamed: Bool
        let delayed: Bool

        init(_ before: Int, _ after: Int?, renamed: Bool = false, delayed: Bool = false) {
            self.before = before
            self.after = after
            self.renamed = renamed
            self.delayed = delayed
        }

        var sight: Sight {
            var sight = FakeApp.sight()
            sight.controls[0] = AppControl(
                number: 1, role: "checkbox", label: "Updates", value: String(before), frame: sight.controls[0].frame)
            return sight
        }

        var executor: MacExecutor {
            var calls = FakeApp().system
            calls.label = { _ in self.renamed && self.writes.withLock { $0 > 0 } ? "Other" : "Updates" }
            calls.kind = { _ in (kAXCheckBoxRole, false) }
            calls.value = { element, _ in
                guard FakeApp.number(element) == 1 else { return 1 as CFNumber }
                if self.writes.withLock({ $0 == 0 }) { return self.before as CFNumber }
                let count = self.reads.withLock {
                    $0 += 1
                    return $0
                }
                if self.delayed && count == 1 { return self.before as CFNumber }
                return self.after.map { $0 as CFNumber }
            }
            calls.perform = { _, _ in
                self.writes.withLock { $0 += 1 }
                return .success
            }
            return MacExecutor(
                input: RecordedInput(), controls: AccessibilityControls(calls: calls), prompted: { false },
                say: { _ in })
        }
    }

    @Test func binaryTransitions() async throws {
        for box in [Box(0, 1), Box(1, 0), Box(0, 1, delayed: true)] {
            _ = try await box.executor.perform(.pressControl(1), on: box.sight)
            #expect(box.writes.withLock { $0 } == 1)
        }
    }

    @Test func checkboxEvidence() async throws {
        for box in [Box(0, 0), Box(0, nil), Box(0, 2), Box(0, 1, renamed: true)] {
            let refusal = try await #require(throws: StepRefusal.self) {
                try await box.executor.perform(.pressControl(1), on: box.sight)
            }
            #expect(refusal.inputPosted)
            #expect(refusal.reason.contains("didn't match") == (box.after == 0))
            #expect(box.writes.withLock { $0 } == 1)
        }
    }

    @Test func staleBaseline() async {
        let box = Box(1, 0)
        await #expect(throws: StepRefusal.self) {
            try await box.executor.perform(.pressControl(1), on: Box(0, 1).sight)
        }
        #expect(box.writes.withLock { $0 } == 0)
    }

    @Test func noSecondPressOrSuccess() async throws {
        let box = Box(0, nil)
        let planner = ScriptedPlanner(pieces: ["press #1\npress #1\ndone \"Saved\"\n"])
        let run = AgentRun(
            task: "Toggle updates", planner: planner, observer: FixedObserver(box.sight), executor: box.executor,
            turns: 3)
        let result = try await run.run { _ in }
        guard case .asked = result else {
            Issue.record("Expected a question")
            return
        }
        #expect(box.writes.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    /// Six successful synthetic writes. Two apps publish no readable identity/value afterward.
    @Test func correctButUnknown() async throws {
        var unknown = 0
        for box in [Box(0, 1), Box(1, 0), Box(0, 1, renamed: true)] {
            do {
                _ = try await box.executor.perform(.pressControl(1), on: box.sight)
            } catch let refusal as StepRefusal {
                #expect(refusal.inputPosted && refusal.reason.contains("couldn't read"))
                unknown += 1
            }
            #expect(box.writes.withLock { $0 } == 1)
        }
        for app in [FakeApp(), FakeApp(setting: .late(2)), FakeApp(silent: [.value: 1])] {
            do {
                _ = try await app.perform(.typeInto(2, "Lunch")).get()
            } catch let refusal as StepRefusal {
                #expect(refusal.inputPosted && refusal.reason.contains("couldn't read"))
                unknown += 1
            }
            #expect(app.posted == ["set Lunch"])
            #expect(app.landed == [.setValue])
        }
        #expect(unknown == 2)
    }

    @Test func exactFieldEvidence() async throws {
        let sight = FakeApp.sight()
        for value in ["Lunch", " Lunch ", "Lunch twice", nil] {
            var calls = FakeApp().system
            calls.value = { element, _ in
                if FakeApp.number(element) == 2 { return value as CFString? }
                return "Lunch" as CFString
            }
            let controls = AccessibilityControls(calls: calls)
            if let value {
                #expect(try await controls.holds(2, "Lunch", in: sight) == (value == "Lunch"))
            } else {
                await #expect(throws: StepRefusal.self) { try await controls.holds(2, "Lunch", in: sight) }
            }
        }
        #expect(try await !AccessibilityControls.settles("", tries: 1) { nil })
    }
}
