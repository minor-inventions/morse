import Foundation
import Synchronization
import Testing

@testable import MorseDo

/// Runs every step, writing down its command.
private final class Live: CommandExecutor {
    let ran = Mutex<[String]>([])
    var isLive: Bool { true }
    func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
        ran.withLock { $0.append(command.verb) }
        return ""
    }
}

/// A planner that writes `replies` in turn.
private func planner(_ replies: [String]) -> ScriptedPlanner {
    let replies = Mutex(replies)
    return ScriptedPlanner { _ in
        let reply = replies.withLock { $0.removeFirst() }
        return AsyncThrowingStream { output in
            output.yield(reply)
            output.finish()
        }
    }
}

@Suite struct AgentLineTests {
    @Test("A step line that can't be read holds back the steps after it: the run looks again first")
    func brokenStep() async throws {
        // A control with its command left out, and a stray word after a click.
        for (first, reason) in [
            ("#2", "a line starts with its command, as in click #N"), ("click #2 now", "too many arguments"),
            ("click#2", "unknown command"),
        ] {
            let executor = Live()
            let events = Events()
            let scripted = planner([first + "\ntype \"hi\"\n", "done\n"])
            let run = AgentRun(
                task: "reply", planner: scripted, observer: FixedObserver(), executor: executor, turns: 2)
            #expect(try await run.run(events.add) == .done(nil))
            #expect(executor.ran.withLock { $0 } == ["done"])
            #expect(events.all.contains("unreadable \(first): \(reason)"))
            #expect(
                events.all.contains(
                    "refused type \"hi\": held back: a step before it couldn't be read, so Morse looks again first"))
            let second = try #require(scripted.asked.withLock { $0 }.last?.text)
            #expect(second.contains("turn 1: (skipped an unreadable line: \(reason))"))
        }
    }

    @Test("A line of prose is only skipped: the steps after it run")
    func prose() async throws {
        let executor = Live()
        let run = AgentRun(
            task: "reply", planner: planner(["Sure, here you go.\ntype \"hi\"\n"]), observer: FixedObserver(),
            executor: executor)
        _ = try await run.run { _ in }
        #expect(executor.ran.withLock { $0 } == ["type"])
    }

    @Test("A line is a step that went wrong when it starts with a command or a control's number")
    func meant() throws {
        #expect(AgentCommand.meant("#39") && AgentCommand.meant("Click #2 now") && AgentCommand.meant("type hi"))
        #expect(AgentCommand.meant("click#39") && AgentCommand.meant("focus#3"))
        #expect(!AgentCommand.meant("Sure! Here's the plan:") && !AgentCommand.meant("   ") && !AgentCommand.meant(""))
        // A Markdown heading is prose.
        #expect(!AgentCommand.meant("# Plan") && !AgentCommand.meant("#Plan") && !AgentCommand.meant("clicking"))
        #expect(throws: LineError("unknown command")) { try AgentCommand.parse("# Plan") }
        // Every name `meant` knows is a command the grammar reads.
        for name in AgentCommand.names {
            do {
                _ = try AgentCommand.parse(name)
            } catch {
                #expect(error.reason != "unknown command", "\(name)")
            }
        }
    }

    @Test("A quick command's line reads back as the same command, quotes and backslashes too")
    func quickLine() throws {
        let page = try #require(URL(string: "https://example.com/a"))
        for target in [OpenTarget.app("Bob's \"Editor\" \\ 2"), .web(page)] {
            #expect(try AgentCommand.parse(QuickCommand.line(target)) == .open(target))
        }
    }
}
