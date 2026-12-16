import Foundation
import MorseContext
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

/// A planner that writes what the test scripts, and keeps every turn it was asked.
final class ScriptedPlanner: Planner {
    let reply: @Sendable (PlannerTurn) -> AsyncThrowingStream<String, any Error>
    let asked = Mutex<[PlannerTurn]>([])
    var provider: String { "Test" }
    var model: String { "scripted" }

    init(_ reply: @escaping @Sendable (PlannerTurn) -> AsyncThrowingStream<String, any Error>) {
        self.reply = reply
    }

    /// Writes `pieces` in order, then ends.
    convenience init(pieces: [String]) {
        self.init { _ in
            AsyncThrowingStream { output in
                for piece in pieces { output.yield(piece) }
                output.finish()
            }
        }
    }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        asked.withLock { $0.append(turn) }
        return reply(turn)
    }
}

final class FixedObserver: Observer {
    let observation: Observation
    let refuse: Bool
    let looks = Mutex(0)

    init(_ observation: Observation = AgentFixtures.observation, refuse: Bool = false) {
        self.observation = observation
        self.refuse = refuse
    }

    func observe() async throws -> Observation {
        looks.withLock { $0 += 1 }
        if refuse { throw AgentError.privateScreen }
        return observation
    }
}

/// The dry run, calling `performed` after each command.
struct WatchedExecutor: CommandExecutor {
    let performed: @Sendable (AgentCommand) -> Void
    var isLive: Bool { false }

    func perform(_ command: AgentCommand, on observation: Observation) async throws -> String {
        defer { performed(command) }
        return try await DryRunExecutor().perform(command, on: observation)
    }
}

enum AgentFixtures {
    static let geometry = FrameGeometry(
        pixels: CGSize(width: 1280, height: 800), display: CGRect(x: 0, y: 0, width: 1440, height: 900))
    static let observation = Observation(
        app: "Safari", picture: Observation.Picture(jpeg: Data([1, 2, 3]), geometry: geometry),
        controls: [
            AppControl(
                number: 1, role: "text field", label: "Address", value: "apple.com",
                frame: CGRect(
                    x: 360, y: 45, width: 720, height: 27)),
            AppControl(
                number: 2, role: "button", label: "Back", value: nil, frame: CGRect(x: 90, y: 45, width: 18, height: 18)
            ),
            AppControl(
                number: 3, role: "secure text field", label: nil, value: nil,
                frame: CGRect(
                    x: 500, y: 400, width: 200, height: 24), secure: true),
        ])
}

final class Events: Sendable {
    let list = Mutex<[String]>([])
    let moments = Mutex<[Int]>([])

    func add(_ event: AgentRun.Event) {
        let (text, at): (String, Int)
        switch event {
        case .observed(_, let turn, let moment, _): (text, at) = ("observed \(turn)", moment)
        case .requested(let turn, let moment): (text, at) = ("requested \(turn)", moment)
        case .firstText(let turn, let moment): (text, at) = ("first text \(turn)", moment)
        case .ran(_, let line, let effect, let moment): (text, at) = ("ran \(line) → \(effect)", moment)
        case .refused(_, let line, let refusal, let moment): (text, at) = ("refused \(line): \(refusal.reason)", moment)
        case .unreadable(let line, let error, let moment): (text, at) = ("unreadable \(line): \(error.reason)", moment)
        case .replyEnded(let turn, let moment): (text, at) = ("ended \(turn)", moment)
        }
        list.withLock { $0.append(text) }
        moments.withLock { $0.append(at) }
    }

    var all: [String] { list.withLock { $0 } }
}

@Suite struct AgentRunTests {
    @Test("The first command runs while the planner is still writing the rest", .timeLimit(.minutes(1)))
    func streams() async throws {
        let (performed, signal) = AsyncStream<Void>.makeStream()
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                Task {
                    output.yield("open gmail.com\nwa")
                    // Writes the rest only after the open ran: a run that waited for the whole
                    // reply would never get it.
                    for await _ in performed { break }
                    output.yield("it 300\ndone \"Opened Gmail\"\n")
                    output.finish()
                }
            }
        }
        let events = Events()
        let run = AgentRun(
            task: "open gmail", planner: planner, observer: FixedObserver(),
            executor: WatchedExecutor { _ in signal.yield() })
        let ending = try await run.run(events.add)
        #expect(ending == .done("Opened Gmail"))
        #expect(
            events.all == [
                "observed 1", "requested 1", "first text 1",
                "ran open gmail.com → would open https://gmail.com in the default browser",
                "ran wait 300 → would wait 300 ms", "ran done \"Opened Gmail\" → finished: Opened Gmail",
            ])
    }

    @Test("A reply cut off mid-line throws, and its half-written last line never runs")
    func cutOff() async throws {
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                output.yield("press cmd+l\ntype \"flights to S")
                output.finish(throwing: AssistantError.cutOff)
            }
        }
        let events = Events()
        let run = AgentRun(task: "search", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AssistantError.cutOff) { try await run.run(events.add) }
        #expect(
            events.all.filter { $0.hasPrefix("ran") } == [
                "ran press cmd+l → would press key code 37 (l) with command held"
            ])
    }

    @Test("A last line without a newline runs once the planner says the reply is complete")
    func lastLine() async throws {
        let events = Events()
        let run = AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: ["press return\n", "done"]), observer: FixedObserver(),
            executor: DryRunExecutor())
        #expect(try await run.run(events.add) == .done(nil))
        #expect(events.all.last == "ran done → finished")
    }

    @Test("Unreadable and refused lines are reported, remembered, and the next turn looks again")
    func nextTurn() async throws {
        let planner = ScriptedPlanner(pieces: ["Let me help.\npress #9\nclick 2000 10\npress #2\n"])
        let observer = FixedObserver()
        let events = Events()
        let run = AgentRun(task: "go back", planner: planner, observer: observer, executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .outOfTurns)
        #expect(observer.looks.withLock { $0 } == 2)
        #expect(events.all.contains("unreadable Let me help.: unknown command"))
        #expect(events.all.contains("refused press #9: there's no control #9"))
        #expect(events.all.contains("refused click 2000 10: that point is outside the picture"))
        #expect(events.all.contains("ran press #2 → would AXPress #2 (button \"Back\" at (99, 54) pt)"))
        let second = try #require(planner.asked.withLock { $0 }.last?.text)
        #expect(second.contains("turn 1: (skipped an unreadable line: unknown command)"))
        #expect(second.contains("turn 1: press #9 (refused: there's no control #9)"))
        #expect(second.contains("turn 1: press #2 (dry run: not performed)"))
    }

    @Test("A turn with no command it could run ends the run")
    func nothing() async throws {
        let run = AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: ["I can't do that.\n"]), observer: FixedObserver(),
            executor: DryRunExecutor())
        await #expect(throws: AgentError.nothingPlanned) { try await run.run { _ in } }
    }

    @Test("An empty reply after earlier steps finishes the run")
    func emptyLater() async throws {
        let replies = Mutex(["open gmail.com\n", ""])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                if !reply.isEmpty { output.yield(reply) }
                output.finish()
            }
        }
        let run = AgentRun(
            task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0 }.count == 2)
    }

    @Test("With a password in front nothing is asked")
    func privateScreen() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "go", planner: planner, observer: FixedObserver(refuse: true), executor: DryRunExecutor())
        await #expect(throws: AgentError.privateScreen) { try await run.run { _ in } }
        #expect(planner.asked.withLock { $0 }.isEmpty)
    }

    @Test("A cancelled run stops before its next look and never asks again")
    func cancelled() async throws {
        let planner = ScriptedPlanner(pieces: ["wait 1\n"])
        let observer = FixedObserver()
        let run = AgentRun(task: "go", planner: planner, observer: observer, executor: DryRunExecutor(), turns: 3)
        await #expect(throws: CancellationError.self) {
            try await run.run { event in
                // As if the person stopped it once the first reply ended.
                if case .replyEnded = event { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        #expect(observer.looks.withLock { $0 } == 1 && planner.asked.withLock { $0 }.count == 1)
    }

    @Test("A reply that runs on is stopped after the most lines one turn may hold")
    func runaway() async throws {
        let planner = ScriptedPlanner(pieces: Array(repeating: "wait 1\n", count: AgentRun.mostLines + 10))
        let events = Events()
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AgentError.runaway) { try await run.run(events.add) }
        #expect(events.all.filter { $0.hasPrefix("ran ") }.count == AgentRun.mostLines)
    }

    @Test("A reply that never ends a line is stopped too, and its stream is ended", .timeLimit(.minutes(1)))
    func endless() async throws {
        let (stopped, signal) = AsyncStream<Void>.makeStream()
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                let writing = Task {
                    while !Task.isCancelled {
                        output.yield("type \"" + String(repeating: "la", count: 500))
                        await Task.yield()
                    }
                }
                output.onTermination = { _ in
                    writing.cancel()
                    signal.yield()
                }
            }
        }
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AgentError.runaway) { try await run.run { _ in } }
        // Only an ended stream gets here: a reply still running would hold the test to its limit.
        for await _ in stopped { break }
    }

    @Test("The planner gets the instructions, the frame, and the controls in picture pixels")
    func turn() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(task: "open gmail", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        _ = try await run.run { _ in }
        let turn = try #require(planner.asked.withLock { $0 }.first)
        #expect(turn.instructions == PlannerPrompt.instructions)
        #expect(turn.frame == Data([1, 2, 3]))
        let lines = turn.text.split(separator: "\n").map(String.init)
        #expect(lines.first == "Task: open gmail")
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
        let text = PlannerPrompt.turn(task: "go", observation: Observation(app: nil), steps: [])
        #expect(text.contains("There is no picture this turn"))
        #expect(text.contains("Working in: an unknown app, in front."))
        #expect(text.contains("No controls of an unknown app could be read."))
    }

    @Test("Timings name steps and verbs only: never the task, a command's text or the screen")
    func timings() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        let run = AgentRun(
            task: "email my landlord",
            planner: ScriptedPlanner(pieces: ["type #1 \"rent is late\"\nopen \"mailto:x@y.z\"\ndone \"Sent\"\n"]),
            observer: FixedObserver(), executor: DryRunExecutor(), log: log)
        let events = Events()
        _ = try await run.run(events.add)
        let steps = log.load()
        // One clock reading each: what's printed and what's kept never disagree.
        #expect(Array(events.moments.withLock { $0 }.prefix(steps.count)) == steps.map(\.at))
        #expect(steps.map(\.step) == [.observe, .request, .firstToken, .command, .command, .command])
        #expect(steps.compactMap(\.verb) == ["type", "open", "done"])
        #expect(Set(steps.map(\.run)).count == 1 && steps.allSatisfy { !$0.live && $0.model == "scripted" })
        let text = try String(contentsOf: log.url, encoding: .utf8)
        for secret in ["landlord", "rent", "x@y.z", "Sent", "Safari", "Address", "apple.com"] {
            #expect(!text.contains(secret), "\(secret)")
        }
        let mode = try FileManager.default.attributesOfItem(atPath: log.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("Working in an app that isn't in front, the planner learns where keys and typing go")
    func background() {
        var observation = AgentFixtures.observation
        observation.front = "Terminal"
        let text = PlannerPrompt.turn(task: "go", observation: observation, steps: [])
        #expect(
            text.contains(
                "Working in: Safari, which is not in front (Terminal is): keys, shortcuts and typing without #N go to "
                    + "Terminal. Use #N for Safari's controls; some may be hidden behind Terminal."))
    }

    @Test("In Background mode the planner learns its keys reach the app behind", .timeLimit(.minutes(1)))
    func reachesBehind() async throws {
        struct Behind: CommandExecutor {
            var isLive: Bool { false }
            var reachesBehind: Bool { true }
            func perform(_ command: AgentCommand, on observation: Observation) async throws -> String { "" }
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
                    + "only where it's visible."))
        #expect(!text.contains("go to Terminal"))
    }
}

@Suite struct DryRunTests {
    let observation = AgentFixtures.observation

    private func effect(_ line: String) async throws -> String {
        try await DryRunExecutor().perform(try AgentCommand.parse(line), on: observation)
    }

    @Test("Each command says the input it would cause, in screen points and key codes")
    func effects() async throws {
        #expect(try await effect("click 640 400") == "would move the pointer to (720, 450) pt and click left once")
        #expect(
            try await effect("click 1 1 right x2") == "would move the pointer to (1.1, 1.1) pt and click right twice")
        #expect(
            try await effect("drag 0 0 1200 720") == "would press left at (0, 0) pt, drag to (1350, 810) pt and release"
        )
        #expect(try await effect("scroll 640 400 0 5") == "would scroll 5 lines down and 0 right at (720, 450) pt")
        #expect(try await effect("press cmd+shift+t") == "would press key code 17 (t) with command+shift held")
        #expect(try await effect("type \"héllo\"") == "would type 5 characters as key events into the focused element")
        #expect(
            try await effect("type #1 \"gmail.com\"")
                == "would set the value of #1 (text field \"Address\" at (720, 58.5) pt) to 9 characters")
        #expect(try await effect("open \"Notes\"") == "would open the app named \"Notes\", or bring it forward")
        #expect(
            try await effect("open \"mailto:a@b.co?subject=Hi\"")
                == "would start a draft in the default mail app (mailto:…)")
    }

    @Test("A command that doesn't fit what was seen is refused")
    func refusals() async throws {
        await #expect(throws: StepRefusal("#3 is a password field")) { try await effect("type #3 \"hunter2\"") }
        await #expect(throws: StepRefusal("there's no control #4")) { try await effect("focus #4") }
        let blind = Observation(app: "Safari")
        await #expect(throws: StepRefusal("no picture this turn, so no pixels")) {
            try await DryRunExecutor().perform(.click(PixelPoint(1, 1), button: .left, count: 1), on: blind)
        }
    }

    @Test("The dry run refuses a key it has no code for rather than pressing another")
    func unknownKey() async {
        await #expect(throws: StepRefusal("there's no key named hyper")) {
            try await DryRunExecutor().perform(.press(KeyChord([], "hyper")), on: AgentFixtures.observation)
        }
    }
}
