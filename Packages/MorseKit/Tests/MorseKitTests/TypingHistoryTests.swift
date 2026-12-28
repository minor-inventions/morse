import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

@Suite struct TypingHistoryTests {
    private final class Form: Observer, CommandExecutor {
        let looks: Mutex<[Sight]>
        let commands = Mutex<[AgentCommand]>([])
        let refusal: StepRefusal?
        let isLive = true

        init(_ sights: [Sight], refusal: StepRefusal?) {
            looks = Mutex(sights)
            self.refusal = refusal
        }

        func observe() async throws -> Sight {
            looks.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
        func check() async throws {}
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            let first = commands.withLock { commands in
                commands.append(command)
                return commands.count == 1
            }
            if first, let refusal { throw refusal }
            return "typed once"
        }
    }

    private func sight(_ number: Int = 1, label: String = "City", window: String = "Order") -> Sight {
        let field = AppControl(
            number: number, role: "text field", label: label, value: nil,
            frame: CGRect(x: 10, y: 10, width: 200, height: 30))
        return Sight(
            app: "Test", pid: 42, window: window, picture: AgentFixtures.observation.picture, controls: [field])
    }

    private func run(
        _ lines: [String], task: String = "Fill the form", next: Sight? = nil,
        refusal: StepRefusal? = nil, correction: Bool = false
    ) async throws -> (AgentRun.Ending, [AgentCommand]) {
        let form = Form([sight(), next ?? sight()], refusal: refusal)
        let script = Mutex(lines)
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                output.yield(script.withLock { $0.isEmpty ? "done" : $0.removeFirst() } + "\n")
                output.finish()
            }
        }
        let agent = AgentRun(
            task: task, planner: planner, observer: form, executor: form, turns: lines.count, quick: false)
        let replies = RunReplies()
        let result = try await RunReplies.$current.withValue(correction ? replies : nil) {
            try await agent.run { event in
                if correction, case .ran(.type("Oak"), _, _, _) = event, !replies.pending {
                    if form.commands.withLock({ $0.count == 1 }) { _ = replies.submit("Type Oak again") }
                }
            }
        }
        return (result, form.commands.withLock { $0 })
    }

    private let type = #"type "Oak""#
    private let numbered = #"type #1 "Oak""#

    @Test func renumbered() async throws {
        let (ending, commands) = try await run([numbered, "type #4 \"Oak\"\npress return\ndone"], next: sight(4))
        guard case .asked(let question, _) = ending else { Issue.record("Expected clarification"); return }
        #expect(!question.contains("Oak"))
        #expect(commands == [.typeInto(1, "Oak")])
    }

    @Test func focusAcrossLooks() async throws {
        for first in [type, "focus #1\n" + type, numbered] {
            let (ending, commands) = try await run([first, type + "\npress return"])
            guard case .asked = ending else { Issue.record("Expected clarification"); return }
            #expect(commands.count == (first.hasPrefix("focus") ? 2 : 1))
        }
    }

    @Test func clickThenRefocus() async throws {
        let (ending, commands) = try await run(["click 20 20\n" + type, "focus #4\n" + type], next: sight(4))
        guard case .asked = ending else { Issue.record("Expected clarification"); return }
        #expect(commands.count == 3)
        #expect(commands.last == .focus(4))
    }

    @Test func changedTarget() async throws {
        let (_, tabbed) = try await run([type, "press tab\n" + type])
        #expect(tabbed == [.type("Oak"), .press(KeyChord([], "tab")), .type("Oak")])
        for next in [sight(label: "State"), sight(window: "Another order")] {
            let (_, commands) = try await run([numbered, numbered], next: next)
            #expect(commands == [.typeInto(1, "Oak"), .typeInto(1, "Oak")])
        }
    }

    @Test func intentional() async throws {
        let (_, twice) = try await run([type, type, type], task: "Type Oak twice")
        #expect(twice == [.type("Oak"), .type("Oak")])
        let (_, replacement) = try await run([type, "press cmd+a\n" + type])
        #expect(replacement == [.type("Oak"), .press(KeyChord([.command], "a")), .type("Oak")])
        let (_, changed) = try await run([numbered, #"type #1 "Elm""#, numbered])
        #expect(changed == [.typeInto(1, "Oak"), .typeInto(1, "Elm"), .typeInto(1, "Oak")])
        let (_, corrected) = try await run([type, type + "\nask \"Continue?\""], correction: true)
        #expect(corrected.prefix(2) == [.type("Oak"), .type("Oak")])
    }

    @Test func uncertain() async throws {
        let (ending, commands) = try await run(
            [numbered, type], task: "Type Oak twice",
            refusal: StepRefusal("unverified", inputPosted: true))
        guard case .asked = ending else { Issue.record("Expected clarification"); return }
        #expect(commands == [.typeInto(1, "Oak")])
        for refusal in [StepRefusal("blocked"), StepRefusal("focus only", inputPosted: true, selectionOnly: true)] {
            let (_, retried) = try await run([numbered, numbered], refusal: refusal)
            #expect(retried.count == 2)
        }
    }
}
