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
    let patience: Duration
    var provider: String { "Test" }
    var model: String { "scripted" }

    init(
        patience: Duration = .seconds(86_400),  // Never, however slow the Mac: a test of silence sets its own.
        _ reply: @escaping @Sendable (PlannerTurn) -> AsyncThrowingStream<String, any Error>
    ) {
        self.patience = patience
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
    let observation: Sight
    let refuse: Bool
    let looks = Mutex(0)

    init(_ observation: Sight = AgentFixtures.observation, refuse: Bool = false) {
        self.observation = observation
        self.refuse = refuse
    }

    func observe() async throws -> Sight {
        looks.withLock { $0 += 1 }
        if refuse { throw AgentError.privateScreen }
        return observation
    }

    func check() async throws {
        if refuse { throw AgentError.privateScreen }
    }
}

/// The dry run, calling `performed` after each command.
struct WatchedExecutor: CommandExecutor {
    let performed: @Sendable (AgentCommand) -> Void
    var isLive: Bool { false }

    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        defer { performed(command) }
        return try await DryRunExecutor().perform(command, on: observation)
    }
}

enum AgentFixtures {
    static let geometry = FrameGeometry(
        pixels: CGSize(width: 1280, height: 800), display: CGRect(x: 0, y: 0, width: 1440, height: 900))
    static let observation = Sight(
        app: "Safari", picture: Sight.Picture(jpeg: Data([1, 2, 3]), geometry: geometry),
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
                    output.yield("open gmail.com\npre")
                    // Writes the rest only after the open ran: a run that waited for the whole
                    // reply would never get it.
                    for await _ in performed { break }
                    output.yield("ss cmd+l\ndone \"Opened Gmail\"\n")
                    output.finish()
                }
            }
        }
        let events = Events()
        let run = AgentRun(
            task: "check my gmail", planner: planner, observer: FixedObserver(),
            executor: WatchedExecutor { _ in signal.yield() })
        let ending = try await run.run(events.add)
        #expect(ending == .done("Opened Gmail"))
        #expect(
            events.all == [
                "observed 1", "requested 1", "first text 1",
                "ran open gmail.com → would open https://gmail.com in the default browser",
                "ran press cmd+l → would press key code 37 (l) with command held",
                "ran done \"Opened Gmail\" → finished: Opened Gmail",
            ])
    }

    @Test("A reply cut off mid-line ends its turn after the steps that ran; its half-written last line never runs")
    func cutOff() async throws {
        // The last line reads as a whole command, but nothing said it ended.
        let replies = Mutex(["press cmd+l\npress return", "done\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                if reply.hasSuffix("\n") { output.finish() } else { output.finish(throwing: AssistantError.cutOff) }
            }
        }
        let events = Events()
        let observer = FixedObserver()
        let run = AgentRun(task: "search", planner: planner, observer: observer, executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .done(nil))
        #expect(
            events.all.filter { $0.hasPrefix("ran") } == [
                "ran press cmd+l → would press key code 37 (l) with command held", "ran done → finished",
            ])
        // Morse looked again after the cut.
        #expect(observer.looks.withLock { $0 } == 2)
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

    @Test("An unreadable line is skipped; a refused one ends the reply, and the next turn looks again")
    func nextTurn() async throws {
        let replies = Mutex(["Let me help.\npress #9\npress #2\n", "click 2000 10\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let observer = FixedObserver()
        let events = Events()
        let run = AgentRun(task: "go back", planner: planner, observer: observer, executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .outOfTurns)
        #expect(observer.looks.withLock { $0 } == 2)
        #expect(events.all.contains("unreadable Let me help.: unknown command"))
        #expect(events.all.contains("refused press #9: there's no control #9"))
        // The line after a refused one may count on it, so it never runs.
        #expect(!events.all.contains { $0.hasPrefix("ran press #2") })
        #expect(events.all.contains("refused click 2000 10: that point is outside the picture"))
        let second = try #require(planner.asked.withLock { $0 }.last?.text)
        #expect(second.contains("turn 1: (skipped an unreadable line: unknown command)"))
        #expect(second.contains("turn 1: press #9 (refused: there's no control #9)"))
    }

    @Test("After a live open, later looks follow the app it opened in")
    func follows() async throws {
        final class Following: Observer {
            let opened = Mutex<[OpenTarget]>([])
            func observe() async throws -> Sight { AgentFixtures.observation }
            func follow(_ target: OpenTarget) async { opened.withLock { $0.append(target) } }
        }
        struct Live: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "" }
        }
        let cases: [(any CommandExecutor, Int)] = [(Live(), 1), (DryRunExecutor(), 0)]
        for (executor, follows) in cases {
            let observer = Following()
            let run = AgentRun(
                task: "go", planner: ScriptedPlanner(pieces: ["open example.com\ndone\n"]), observer: observer,
                executor: executor)
            #expect(try await run.run { _ in } == .done(nil))
            #expect(observer.opened.withLock { $0 }.count == follows)
        }
    }

    @Test("After a live open, a step planned from the old picture is held back and the run looks again")
    func afterOpen() async throws {
        final class Live: CommandExecutor {
            let ran = Mutex<[String]>([])
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                ran.withLock { $0.append(command.verb) }
                return ""
            }
        }
        let replies = Mutex(["open example.com\nwait 300\nclick 1 1\ntype \"hi\"\n", "click 1 1\ndone\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let executor = Live()
        let events = Events()
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: executor, turns: 2)
        #expect(try await run.run(events.add) == .done(nil))
        #expect(executor.ran.withLock { $0 } == ["open", "wait", "click", "done"])
        #expect(
            events.all.contains("refused click 1 1: held back: open changed the screen, so Morse looks again first"))
    }

    @Test("A done after a wait isn't believed: the reply stops there and the run looks again")
    func doneAfterWait() async throws {
        let replies = Mutex(["open gmail.com\nwait 300\ndone \"Opened\"\nsay \"never\"\n", "done \"Opened Gmail\"\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let events = Events()
        let run = AgentRun(
            task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .done("Opened Gmail"))
        #expect(
            events.all.contains(
                "refused done \"Opened\": held back: it came after a wait, so Morse looks again first"))
        #expect(!events.all.contains { $0.hasPrefix("ran say") })
        let second = try #require(planner.asked.withLock { $0 }.last?.text)
        #expect(second.contains("turn 1: done \"Opened\" (held back: it came after a wait;"))
    }

    @Test("A done after a line that couldn't be read or was refused isn't believed either")
    func doneAfterFailure() async throws {
        for reply in ["click 2000 10\ndone\npress return\n", "Let me help.\ndone\npress return\n"] {
            let events = Events()
            let run = AgentRun(
                task: "go", planner: ScriptedPlanner(pieces: [reply]), observer: FixedObserver(),
                executor: DryRunExecutor())
            #expect(try await run.run(events.add) == .outOfTurns, "\(reply)")
            #expect(!events.all.contains { $0.hasPrefix("ran") }, "\(reply)")
        }
    }

    @Test("A reply with no command it could run is asked again once, with a note; twice ends the run")
    func nothing() async throws {
        let planner = ScriptedPlanner(pieces: ["I can't do that.\n"])
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AgentError.nothingPlanned) { try await run.run { _ in } }
        let asked = planner.asked.withLock { $0 }
        #expect(asked.count == 2 && asked[1].text.contains("your reply had no command"))
    }

    @Test("An empty reply after earlier steps is asked again once, using no turn; a second fails the run")
    func emptyLater() async throws {
        let replies = Mutex(["open gmail.com\n", "", ""])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                if !reply.isEmpty { output.yield(reply) }
                output.finish()
            }
        }
        let run = AgentRun(
            task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 2)
        await #expect(throws: AgentError.plannerStopped) { try await run.run { _ in } }
        let asked = planner.asked.withLock { $0 }
        #expect(asked.count == 3 && asked[2].text.contains("your reply was empty"))
        #expect(AgentError.plannerStopped.description.hasPrefix("The planner stopped replying"))
    }

    @Test("A step that runs earns another retry")
    func emptyTwiceWithAStepBetween() async throws {
        let replies = Mutex(["Let me look.\n", "open gmail.com\n", "", "done\n"])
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
    }

    @Test("An empty reply after steps that were only refused isn't a finish")
    func emptyAfterRefused() async throws {
        let replies = Mutex(["click 2000 10\n", "", ""])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                if !reply.isEmpty { output.yield(reply) }
                output.finish()
            }
        }
        let run = AgentRun(
            task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 3)
        await #expect(throws: AgentError.nothingPlanned) { try await run.run { _ in } }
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
}
