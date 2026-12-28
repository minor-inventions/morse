import Foundation
import MorseContext
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

@Suite struct AgentPromptTests {
    @Test("The calculation reminder follows an empty amount field and ignores unrelated or private inputs")
    func basisCheck() {
        func prompt(_ label: String, value: String? = nil, secure: Bool = false) -> String {
            let control = AppControl(
                number: 7, role: "text field", label: label, value: value, frame: .zero, secure: secure)
            return PlannerPrompt.turn(
                task: "Fill the form", observation: Sight(app: "Forms", controls: [control]), steps: [])
        }
        #expect(prompt("Estimated TOTAL ($)").contains("Before filling #7"))
        #expect(prompt("Hours", value: "").contains("Before filling #7"))
        #expect(!prompt("Gross amount", value: "172").contains("Before filling"))
        #expect(!prompt("Balance", secure: true).contains("Before filling"))
        #expect(!prompt("Street address").contains("Before filling"))
    }

    @Test("The clarification cue covers all relevant fields")
    func multipleAmounts() {
        let fields = ["Total", "City", "Estimated hours"].enumerated().map { i, label in
            AppControl(number: i + 1, role: "text field", label: label, value: "", frame: .zero)
        }
        let prompt = PlannerPrompt.turn(task: "Fill both", observation: Sight(app: "Test", controls: fields), steps: [])
        #expect(prompt.contains("Before filling #1, #3"))
    }

    @Test("The planner gets the instructions, the frame, and the controls in picture pixels")
    func turn() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "check my gmail", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        _ = try await run.run { _ in }
        let turn = try #require(planner.asked.withLock { $0 }.first)
        // The dry run reaches no calendar, so its lines are left out.
        #expect(turn.instructions == PlannerPrompt.calendar(PlannerPrompt.instructions, nil))
        #expect(turn.frame == Data([1, 2, 3]))
        let lines = turn.text.split(separator: "\n").map(String.init)
        #expect(lines.first == "Task: check my gmail")
        #expect(lines.contains("The picture is the whole display, 1280×800 pixels."))
        #expect(lines.contains("Working in: Safari, in front."))
        #expect(lines.contains("Current controls (x,y width×height in picture pixels):"))
        #expect(lines.contains(#"#1 text field "Address" = "apple.com" at 320,40 640×24"#))
        #expect(lines.contains(#"#2 button "Back" at 80,40 16×16"#))
        #expect(lines.contains("#3 secure text field at 444,356 178×21"))
        #expect(lines.contains("No steps taken yet."))
    }

    @Test("Growing history preserves the screen prefix and keeps old targets separate")
    func historyPrefix() throws {
        let steps = [
            #"turn 1: press #2 (target "Back")"#,
            "turn 2: type #1 (input may have landed in whole or in part, check before repeating)",
        ]
        let first = PlannerPrompt.turn(task: "Find the order", observation: AgentFixtures.observation, steps: steps)
        let next = PlannerPrompt.turn(
            task: "Find the order",
            observation: Sight(
                app: "Orders",
                controls: [AppControl(number: 2, role: "button", label: "Save", value: nil, frame: .zero)]),
            steps: steps + ["turn 3: open Orders"])
        let initial = PlannerPrompt.turn(task: "Find the order", observation: AgentFixtures.observation, steps: [])
        let prefix = try #require(initial.range(of: "No steps taken yet."))
        #expect(first.hasPrefix(initial[..<prefix.lowerBound]))
        let more = PlannerPrompt.turn(
            task: "Find the order", observation: AgentFixtures.observation, steps: steps + ["turn 3: wait"])
        let end = try #require(first.range(of: steps.joined(separator: "\n"))?.upperBound)
        #expect(more.hasPrefix(first[..<end] + "\nturn 3: wait"))
        #expect(next.contains(steps.joined(separator: "\n")))
        #expect(next.contains("Current controls:\n#2 button \"Save\""))
        #expect(!next.contains("picture pixels"))
    }

    @Test("Without a picture the planner is told to use controls and keys")
    func noPicture() {
        let text = PlannerPrompt.turn(task: "go", observation: Sight(app: nil), steps: [])
        #expect(text.contains("There is no picture this turn"))
        #expect(text.contains("Working in: an unknown app, in front."))
        #expect(text.contains("No controls of an unknown app could be read."))
    }

    @Test("In Drive mode, working in an app that isn't in front, the planner learns keys wait for it")
    func background() {
        var observation = AgentFixtures.observation
        observation.front = "Terminal"
        let text = PlannerPrompt.turn(task: "go", observation: observation, steps: [])
        #expect(
            text.contains(
                "Working in: Safari, which is not in front (Terminal is): keys, shortcuts and typing are refused "
                    + "until Safari is in front, so open \"Safari\" first to use them. #N reaches Safari's controls "
                    + "without that; some may be hidden behind Terminal."))
    }

    @Test("In Background mode the planner learns its keys reach the app behind", .timeLimit(.minutes(1)))
    func reachesBehind() async throws {
        struct Behind: CommandExecutor {
            var isLive: Bool { false }
            var reachesBehind: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "" }
        }
        var observation = AgentFixtures.observation
        observation.front = "Terminal"
        let planner = ScriptedPlanner(pieces: ["done\n"])
        _ = try await AgentRun(task: "go", planner: planner, observer: FixedObserver(observation), executor: Behind())
            .run { _ in }
        let text = try #require(planner.asked.withLock { $0.first }).text
        #expect(
            text.contains(
                "Working in: Safari, behind Terminal. Morse acts on Safari in the background without bringing it "
                    + "forward: keys, shortcuts, typing and #N all reach Safari. Pixels in the picture reach Safari "
                    + "only where it's visible, and the picture may not show it at all: then work from its #N "
                    + "controls, never ask for it to come forward."))
    }
}

extension AgentPromptTests {
    private struct Background: CommandExecutor {
        let reachesBehind = true
        let isLive = true
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
    }

    @Test(
        "Background input cannot announce success until the planner sees the result",
        arguments: ["press #2", "click 10 10", "press return", "type \"value\"", "type #1 \"replacement\""])
    func checkResult(_ line: String) async throws {
        let observer = FixedObserver()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done \"Checked\"\n" : "\(line)\ndone \"Too soon\"\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Update", planner: planner, observer: observer, executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Checked"))
        #expect(observer.looks.withLock { $0 } == 2)
        #expect(planner.asked.withLock { $0.last?.text.contains("check the result") } == true)
    }

    @Test("A last-turn selection or a blank follow-up never implies success")
    func unconfirmed() async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "  \n" : "press #2\ndone\n")
                output.finish()
            }
        }
        for turns in [1, 2] {
            let run = AgentRun(
                task: "Select", planner: planner, observer: FixedObserver(), executor: Background(), turns: turns)
            if turns == 1 {
                #expect(try await run.run { _ in } == .outOfTurns)
            } else {
                await #expect(throws: AgentError.plannerStopped) { try await run.run { _ in } }
            }
        }
    }

    @Test("A new turn retains the original target label even if the number gets reused")
    func pastTarget() async throws {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done\n" : "press #2\n")
                output.finish()
            }
        }
        let run = AgentRun(
            task: "Go back", planner: planner, observer: FixedObserver(), executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done(nil))
        let text = try #require(planner.asked.withLock { $0.last?.text })
        #expect(text.contains(#"turn 1: press #2 (target "Back")"#))
        let sight = AgentFixtures.observation
        #expect(PlannerPrompt.step("focus #3", .focus(3), sight, Background()) == "focus #3")
        #expect(!PlannerPrompt.step("focus #1", .focus(1), sight, Background()).contains("apple.com"))
    }

    @Test("Duplicate table buttons keep one handle while distinct positions remain addressable")
    func duplicates() throws {
        var sight = AgentFixtures.observation
        let back = try #require(sight.control(2))
        for n in [4, 5] {
            let frame = back.frame.offsetBy(dx: n == 4 ? 0 : 50, dy: 0)
            sight.controls.append(AppControl(number: n, role: "button", label: "Back", value: nil, frame: frame))
        }
        let text = PlannerPrompt.turn(task: "Go back", observation: sight, steps: [], reachesBehind: true)
        #expect(text.contains("#2 button"))
        #expect(!text.contains("#4 button"))
        #expect(text.contains("#5 button"))
    }
}
