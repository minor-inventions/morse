import Foundation
import MorseContext
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

@Suite struct AgentPromptTests {
    @Test("The planner gets the instructions, the frame, and the controls in picture pixels")
    func turn() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "check my gmail", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        _ = try await run.run { _ in }
        let turn = try #require(planner.asked.withLock { $0 }.first)
        #expect(turn.instructions == PlannerPrompt.instructions)
        #expect(turn.frame == Data([1, 2, 3]))
        let lines = turn.text.split(separator: "\n").map(String.init)
        #expect(lines.first == "Task: check my gmail")
        #expect(lines.contains("The picture is the whole display, 1280×800 pixels."))
        #expect(lines.contains("Working in: Safari, in front."))
        #expect(lines.contains("Controls of Safari (where: x,y width×height in picture pixels):"))
        #expect(lines.contains(#"#1 text field "Address" = "apple.com" at 320,40 640×24"#))
        #expect(lines.contains(#"#2 button "Back" at 80,40 16×16"#))
        #expect(lines.contains("#3 secure text field at 444,356 178×21"))
        #expect(lines.contains("No steps taken yet."))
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
        #expect(!text.contains("go to Terminal"))
    }
}
