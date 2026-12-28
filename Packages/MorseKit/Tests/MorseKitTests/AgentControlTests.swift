import ApplicationServices
import Foundation
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

@Suite struct AgentControlTests {
    private static let question = "Is the Alerts checkbox checked?"
    private static let edit = #"Set the Name field to "Ada""#

    private enum Change: CaseIterable {
        case none, partial, duplicate, secure, covered, replaced, moved, background, wrongValue, missing, differentApp
    }

    private final class Fixture: Observer, CommandExecutor {
        let isLive = true
        let reachesBehind = true
        let writes = Mutex(0)
        let captures = Mutex(0)
        let looks = Mutex(0)
        let box: String?
        let change: Change
        let verified: Bool
        let answersOnly: Bool
        let interrupt: @Sendable () -> Void
        init(
            _ box: String? = nil, _ change: Change = .none, verified: Bool = true, answersOnly: Bool = false,
            interrupt: @escaping @Sendable () -> Void = {}
        ) {
            self.answersOnly = answersOnly
            self.verified = verified
            self.box = box
            self.change = change
            self.interrupt = interrupt
        }

        func observe() async throws -> Sight {
            captures.withLock { $0 += 1 }
            return sight(.none)
        }

        func observeControls() async throws -> Sight {
            interrupt()
            let first = looks.withLock { count in
                count += 1; return count == 1
            }
            return sight(first && box != nil ? .none : change)
        }

        private func sight(_ change: Change) -> Sight {
            let handles = AppControls.Handles { _ in true }
            handles.keep(AXUIElementCreateApplication(change == .replaced ? 900002 : 900001), as: 1, pid: 42)
            let value = box ?? (writes.withLock { $0 } == 0 ? "" : "Ada")
            let control = AppControl(
                number: 1, role: box == nil ? "text field" : "checkbox", label: box == nil ? "Name" : "Alerts",
                value: change == .wrongValue ? "2" : value,
                frame: CGRect(x: change == .moved ? 30 : 10, y: 10, width: 80, height: 30), secure: change == .secure)
            return Sight(
                app: "Test", pid: change == .differentApp ? 43 : 42,
                windowFrame: CGRect(x: 0, y: 0, width: 500, height: 300),
                front: change == .background ? "Other" : nil,
                controls: change == .missing ? [] : change == .duplicate ? [control, control] : [control],
                partial: change == .partial, handles: handles)
        }

        func emptyField(_ number: Int, on observation: Sight) async throws -> Bool {
            observation.control(number)?.value == ""
        }
        func shows(_ number: Int, on observation: Sight) async throws -> Bool { change != .covered }
        func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
            if case .typeInto = command { return verified }
            return false
        }
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            switch command {
            case .typeInto: writes.withLock { $0 += 1 }
            case .done, .ask: break
            default: Issue.record("Unexpected action")
            }
            return "ran"
        }
    }

    private func run(_ task: String, _ fixture: Fixture, quick: Bool = true, tail: String = "") async throws
        -> (AgentRun.Ending, Int)
    {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                if fixture.box != nil {
                    output.yield("done \"Yes, it’s checked.\"\n")
                } else if turn.text.contains("turn 1:") {
                    output.yield("done \"Entered the text.\"\n")
                } else {
                    output.yield("type #1 \"Ada\"\n" + tail)
                }
                output.finish()
            }
        }
        let run = AgentRun(task: task, planner: planner, observer: fixture, executor: fixture, turns: 2, quick: quick)
        let ending = try await run.run { _ in }
        return (ending, planner.asked.withLock { $0.count })
    }

    @Test(arguments: [false, true])
    func matchedCalls(quick: Bool) async throws {
        let box = Fixture("1")
        let (answer, reads) = try await run(Self.question, box, quick: quick)
        #expect(answer == .done("Yes, it’s checked."))
        #expect(reads == (quick ? 0 : 1))
        #expect(box.captures.withLock { $0 } == (quick ? 0 : 1))
        #expect(box.writes.withLock { $0 } == 0)
        let field = Fixture()
        let (result, edits) = try await run(Self.edit, field, quick: quick)
        #expect(result == .done("Entered the text."))
        #expect(edits == (quick ? 0 : 2))
        #expect(field.writes.withLock { $0 } == 1)
    }

    @Test(arguments: [false, true])
    func oneReplyBaseline(quick: Bool) async throws {
        let field = Fixture()
        let (result, calls) = try await run(Self.edit, field, quick: quick, tail: "done \"Entered the text.\"\n")
        #expect(result == .done("Entered the text."))
        #expect(calls == (quick ? 0 : 1))
        #expect(field.writes.withLock { $0 } == 1)
    }

    @Test func review() async throws {
        let box = Fixture("0", answersOnly: true)
        let (answer, calls) = try await run(Self.question, box, quick: false)
        #expect(answer == .done("No, it’s unchecked."))
        #expect(calls == 0)
        #expect(box.writes.withLock { $0 } == 0)
    }

    @Test func binaryOnly() async throws {
        #expect(try await run(Self.question, Fixture("0")).0 == .done("No, it’s unchecked."))
        for value in ["", "mixed", "2", "yes"] {
            let (answer, calls) = try await run(Self.question, Fixture(value))
            guard case .asked = answer else { Issue.record("Guessed a state"); continue }
            #expect(calls == 0)
        }
    }

    @Test(arguments: Array(Change.allCases.dropFirst()))
    private func uncertain(_ change: Change) async throws {
        for task in [Self.question, Self.edit] {
            let fixture = Fixture(task == Self.question ? "1" : nil, change)
            let (result, calls) = try await run(task, fixture)
            guard case .asked = result else { Issue.record("False success"); continue }
            #expect(calls == 0)
            #expect(fixture.writes.withLock { $0 } == (task == Self.question ? 0 : 1))
        }
    }

    @Test func noExtraAction() async throws {
        let field = Fixture()
        let (result, _) = try await run(Self.edit, field, tail: "press return\ndone \"Saved\"\n")
        #expect(result == .done("Entered the text."))
        #expect(field.writes.withLock { $0 } == 1)
    }

    @Test func otherRequests() async throws {
        for task in [#"Set the City field to "Ada""#, #"Set the Name field to " ""#] {
            let field = Fixture()
            let (result, _) = try await run(task, field)
            guard case .asked = result else { Issue.record("Conflicting write"); continue }
            #expect(field.writes.withLock { $0 } == 0)
        }
        for task in [Self.edit + " and save", Self.edit + " then send"] {
            #expect(try await run(task, Fixture()).1 == 2)
        }
        #expect(try await run(Self.question + " Then send it", Fixture("1")).1 == 1)
    }

    @Test func proofRequired() async throws {
        let field = Fixture(verified: false)
        #expect(try await run(Self.edit, field).1 == 0)
        #expect(field.writes.withLock { $0 } == 0)
        #expect(field.looks.withLock { $0 } == 0)
    }

    @Test func pendingQuestion() async throws {
        let replies = RunReplies()
        let box = Fixture("0") { _ = replies.submit("Actually, explain it") }
        let (_, calls) = try await RunReplies.$current.withValue(replies) { try await run(Self.question, box) }
        #expect(calls == 1)
        #expect(replies.take().isEmpty)
    }

    @Test func correction() async throws {
        let replies = RunReplies()
        let field = Fixture { _ = replies.submit("Wait, check again") }
        let (result, calls) = try await RunReplies.$current.withValue(replies) { try await run(Self.edit, field) }
        guard case .asked = result else { Issue.record("Ignored correction"); return }
        #expect(calls == 0)
        #expect(field.writes.withLock { $0 } == 1)
    }

    @Test func cancelled() async throws {
        let field = Fixture { withUnsafeCurrentTask { $0?.cancel() } }
        let work = Task { try await run(Self.edit, field) }
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(field.writes.withLock { $0 } == 1)
    }
}
