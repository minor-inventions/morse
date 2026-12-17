import Foundation
import Testing

@testable import MorseDo

@Suite struct QuickCommandTests {
    @Test("A whole request to open a site, an address or an app needs no model")
    func opens() {
        #expect(QuickCommand.target("Open Gmail.") == .web(URL(string: "https://mail.google.com")!))
        #expect(QuickCommand.target("please go to example.com") == .web(URL(string: "https://example.com")!))
        #expect(QuickCommand.target("open my google calendar") == .web(URL(string: "https://calendar.google.com")!))
        #expect(QuickCommand.target("open Safari") == .app("Safari"))
        #expect(QuickCommand.target("launch the calculator app") == .app("Calculator"))
    }

    @Test("A web search said as one goes straight to the browser; a plain search goes to the planner")
    func searches() {
        let pizza = URL(string: "https://www.google.com/search?q=the%20best%20pizza%20in%20chicago")!
        #expect(QuickCommand.target("Search for the best pizza in Chicago in the browser") == .web(pizza))
        #expect(QuickCommand.target("search the web for the best pizza in chicago") == .web(pizza))
        #expect(QuickCommand.target("search for invoices") == nil)
    }

    @Test("Anything more than one open goes to the planner")
    func planner() {
        for request in [
            "open gmail and reply to Ana", "open gmail then search for flights", "reply to this email",
            "find flights to Tokyo", "open the second link on this page", "open ~/Downloads/x.command",
            "open", "start a timer for five minutes",
        ] {
            #expect(QuickCommand.target(request) == nil, "\(request)")
        }
    }

    @Test("A quick command runs as an open line would, without a look or the planner")
    func runs() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let observer = FixedObserver()
        let events = Events()
        let run = AgentRun(task: "open gmail", planner: planner, observer: observer, executor: DryRunExecutor())
        #expect(try await run.run(events.add) == .done(nil))
        #expect(planner.asked.withLock { $0 }.isEmpty && observer.looks.withLock { $0 } == 0)
        #expect(events.all.count == 1 && events.all[0].hasPrefix("ran open \"https://mail.google.com\""))
    }

    @Test("An app that isn't there leaves the request to the planner")
    func noSuchApp() async throws {
        struct Refusing: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                if case .open = command { throw StepRefusal("there's no app named Door") }
                return "ran"
            }
        }
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(task: "open the door", planner: planner, observer: FixedObserver(), executor: Refusing())
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0 }.count == 1)
    }
}
