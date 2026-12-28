import Foundation
import MorseDecide
import MorseShell
import Synchronization
import Testing

@testable import MorseDo

@Suite struct MenuCommandTests {
    @Test func explicitOnly() {
        for item in MenuCommand.supported {
            let name = item.title.replacingOccurrences(of: "…", with: "")
            let request = "Click \(name) in the \(item.menu) menu."
            #expect(MenuCommand.parse(request) == item)
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                let incoming = AssistantRequest(request, entry: entry, history: [], planner: nil)
                #expect(incoming.macCommand == .press)
            }
        }
        #expect(MenuCommand.parse("Click Zoom In from the View menu")?.title == "Zoom In")
        for text in [
            "Click Delete in the File menu", "Click Zoom In", "Click Zoom In in the File menu",
            "Click Zoom In in the View menu then send", "Don't click Zoom In in the View menu",
        ] {
            #expect(MenuCommand.parse(text) == nil)
        }
    }

    @Test func paths() throws {
        let item = try #require(MenuCommand.parse("Click Export as PDF in the File menu"))
        func match(_ names: [String?], heading: String = "File") -> Int? {
            item.resolve(
                0,
                children: { node in
                    switch node {
                    case 0: [1]
                    case 1: [2]
                    case 2: Array(3..<(3 + names.count))
                    default: nil
                    }
                }, name: { $0 == 1 ? heading : names[$0 - 3] })
        }
        #expect(match(["Save", "Export as PDF..."]) == 4)
        #expect(match(["Export as PDF…", "Export as PDF..."]) == nil)
        #expect(match(["Export as PDF…", nil]) == nil)
        #expect(match(["Export as PDF…"], heading: "Edit") == nil)
        #expect(match(["Export as PDF"]) == nil)
    }

    struct MenuObserver: Observer {
        let sight: Sight
        func observeControls() async throws -> Sight { sight }
        func observe() async throws -> Sight {
            Issue.record("Unexpected screen capture")
            throw AgentError.privateScreen
        }
    }

    final class Recorder: CommandExecutor {
        let isLive = true
        let attempts = Mutex(0)
        let uncertain: Bool
        init(uncertain: Bool) { self.uncertain = uncertain }
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            attempts.withLock { $0 += 1 }
            #expect(observation.menuCommand?.title == "Zoom In")
            #expect(observation.control(1)?.label == "Zoom In")
            if uncertain { throw StepRefusal("timeout", inputPosted: true) }
            return "pressed View > Zoom In"
        }
    }

    @Test func frontAppChanged() async throws {
        let app = FakeApp()
        let inner = MacExecutor(input: app, targets: app, front: { 91 }, prompted: { false }, say: { _ in })
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: app)
        let executor = GatedExecutor(inner, gate: gate) { _ in true }
        let sight = Sight(app: "Preview", pid: 8, windowFrame: CGRect(x: 1, y: 2, width: 100, height: 80))
        let result = try await AgentRun(
            task: "Click Zoom In in the View menu", planner: nil,
            observer: MenuObserver(sight: sight), executor: executor
        ).run { _ in }
        #expect(result == .asked("The front window changed.", choices: []))
    }

    @Test(arguments: [true, false])
    func onlyOnePress(uncertain: Bool) async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let executor = Recorder(uncertain: uncertain)
        let sight = Sight(app: "Preview", pid: 8, windowFrame: CGRect(x: 1, y: 2, width: 100, height: 80))
        let result = try await AgentRun(
            task: "Click Zoom In in the View menu", planner: planner,
            observer: MenuObserver(sight: sight), executor: executor
        ).run { _ in }
        #expect(executor.attempts.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.isEmpty })
        if uncertain {
            #expect(result == .done("Check the app before trying again. It didn’t confirm the press."))
        } else {
            #expect(result == .done("Pressed “Zoom In”."))
        }
    }
}
