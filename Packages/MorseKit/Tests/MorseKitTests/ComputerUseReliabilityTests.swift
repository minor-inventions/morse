import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

@Suite struct ComputerUseReliabilityTests {
    /// Only a dispatched action advances the view. Looking again alone can't make progress.
    private final class Reader: Observer, CommandExecutor {
        let isLive = true  // Exercise live step rules, with no input driver.
        let labels: [String]
        let pictures: Bool
        let stopAt: Int?
        let actions = Mutex<[AgentCommand]>([])

        init(_ labels: [String], pictures: Bool = true, stopAt: Int? = nil) {
            self.labels = labels
            self.pictures = pictures
            self.stopAt = stopAt
        }

        func observe() async throws -> Sight {
            let page = actions.withLock { $0.count }
            let button = AppControl(
                number: 1, role: "button", label: labels[min(page, labels.count - 1)], value: nil,
                frame: CGRect(x: 20, y: 20, width: 80, height: 30))
            return Sight(
                app: "Reader",
                picture: pictures ? Sight.Picture(jpeg: Data([UInt8(page)]), geometry: AgentFixtures.geometry) : nil,
                controls: [button])
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if command.acts {
                let page = actions.withLock { actions in
                    actions.append(command)
                    return actions.count - 1
                }
                if pictures { #expect(observation.picture?.jpeg == Data([UInt8(page)])) }
                #expect(observation.controls.first?.label == labels[min(page, labels.count - 1)])
                if page + 1 == stopAt { Interruption.stop.arrive() }
            }
            return "ran"
        }
    }

    /// Each picture selects its own reply, so a stale picture cannot produce a scripted success.
    private func script(_ replies: [String]) -> ScriptedPlanner {
        ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                if let page = turn.frame?.first, replies.indices.contains(Int(page)) {
                    output.yield(replies[Int(page)] + "\n")
                } else {
                    Issue.record("Unexpected picture")
                }
                output.finish()
            }
        }
    }

    @Test(
        "Identical actions on successive pictures keep advancing even when the controls stay the same",
        arguments: ["scroll 640 400 0 5", "press #1"])
    func advance(_ line: String) async throws {
        let reader = Reader(["Next"])
        let planner = script(Array(repeating: line, count: 4) + [#"done "Found the appendix""#])
        let run = AgentRun(
            task: "Find the appendix", planner: planner, observer: reader, executor: reader, turns: 6)
        let ending = try await run.run { _ in }
        #expect(ending == .done("Found the appendix"))
        let action = try AgentCommand.parse(line)
        #expect(reader.actions.withLock { $0 } == Array(repeating: action, count: 4))
        #expect(planner.asked.withLock { $0.map { $0.frame?.first } } == [0, 1, 2, 3, 4])
    }

    @Test("Navigation, scrolling and opening a chapter each use the next view")
    func findChapter() async throws {
        let reader = Reader(["Contents", "Preface", "Index", "Back"])
        let planner = script(["press #1", "scroll 640 400 0 5", "press #1", #"done "Index open""#])
        let run = AgentRun(
            task: "Find and open the index", planner: planner, observer: reader, executor: reader, turns: 5)
        let ending = try await run.run { _ in }
        #expect(ending == .done("Index open"))
        #expect(
            reader.actions.withLock { $0 } == [
                .pressControl(1), .scroll(at: PixelPoint(640, 400), dx: 0, dy: 5), .pressControl(1),
            ])
        #expect(planner.asked.withLock { $0.count } == 4)
    }

    @Test("The same button number can mean a different action on each new view")
    func changedControls() async throws {
        let reader = Reader(["Library", "Atlas", "Contents", "Close"], pictures: false)
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains(#"#1 button "Close""#) ? "done \"Contents open\"\n" : "press #1\n")
                output.finish()
            }
        }
        let run = AgentRun(
            task: "Show the contents of the atlas", planner: planner, observer: reader, executor: reader, turns: 5)
        let ending = try await run.run { _ in }
        #expect(ending == .done("Contents open"))
        #expect(reader.actions.withLock { $0 } == [.pressControl(1), .pressControl(1), .pressControl(1)])
        let calls = planner.asked.withLock { $0 }
        #expect(calls.count == reader.labels.count)
        for (call, label) in zip(calls, reader.labels) {
            #expect(call.text.contains("#1 button \"\(label)\""))
        }
    }

    @Test("Stopping during the second action drops buffered input and prevents another planner call")
    func stopMidReply() async throws {
        let reader = Reader(["Library", "Atlas"], stopAt: 2)
        let planner = script(["press #1", "press #1\npress return\ndone", "done"])
        let run = AgentRun(
            task: "Open the atlas and start reading", planner: planner, observer: reader, executor: reader, turns: 3)
        let task = Task { try await run.run { _ in } }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(reader.actions.withLock { $0 } == [.pressControl(1), .pressControl(1)])
        #expect(planner.asked.withLock { $0.count } == 2)
    }
}
