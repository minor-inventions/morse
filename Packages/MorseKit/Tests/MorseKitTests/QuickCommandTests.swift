import Foundation
import Synchronization
import Testing

@testable import MorseDo

/// Opening the page at `address`.
private func web(_ address: String) -> AgentCommand { .open(.web(URL(string: address)!)) }

@Suite struct QuickCommandTests {
    @Test("A whole request to open a site, an address or an app needs no model")
    func opens() {
        #expect(QuickCommand.command("Open Gmail.") == web("https://mail.google.com"))
        #expect(QuickCommand.command("please go to example.com") == web("https://example.com"))
        #expect(QuickCommand.command("open my google calendar") == web("https://calendar.google.com"))
        #expect(QuickCommand.command("open Safari") == .open(.app("Safari")))
        #expect(QuickCommand.command("launch the calculator app") == .open(.app("Calculator")))
        // Said as an app, it's the app, though a website has that name.
        #expect(QuickCommand.command("open the Outlook app") == .open(.app("Outlook")))
    }

    @Test("A web search goes to the browser's own search engine; Google only when the user names it")
    func searches() throws {
        // No engine named: the browser's own, in a new tab.
        let pizza = AgentCommand.search("the best pizza in chicago")
        #expect(QuickCommand.command("Search for the best pizza in Chicago in the browser") == pizza)
        #expect(QuickCommand.command("search the web for the best pizza in chicago") == pizza)
        #expect(QuickCommand.command("search online for the best pizza in chicago") == pizza)
        // Google named: Google.
        let google = web("https://www.google.com/search?q=best%20pizza")
        #expect(QuickCommand.command("google best pizza") == google)
        #expect(QuickCommand.command("search google for best pizza") == google)
        #expect(QuickCommand.command("search for best pizza on google") == google)
        #expect(QuickCommand.command("search the web for best pizza on google") == google)
        // Its line reads back as the same search, quotes and backslashes too.
        let quoted = AgentCommand.search("\"best pizza\" in c:\\")
        #expect(try AgentCommand.parse(QuickCommand.line(quoted)) == quoted)
        let plus = web("https://www.google.com/search?q=c%2B%2B%20tutorials")
        #expect(QuickCommand.command("google C++ tutorials") == plus)
        // A plain search could mean the app in front.
        #expect(QuickCommand.command("search for invoices") == nil)
    }

    @Test("A search with more to do, or a Google product named, is more than a search")
    func notSearches() {
        for request in [
            "search the web for pizza then text Ana the address", "google drive, find my tax returns",
            "google drive find my tax returns", "search the web for pizza, then call them",
            "google photos find my passport", "google keep add milk", "google meet with Ana at 3",
            "Google Drive—find my tax returns", "google photos' best of 2025",
        ] {
            #expect(QuickCommand.command(request) == nil, "\(request)")
        }
    }

    @Test("A file's or an app bundle's name is never opened as a website")
    func notWebsites() {
        #expect(QuickCommand.command("open Safari.app") == nil)
        #expect(QuickCommand.command("open my tax.pdf") == nil)
        // A path or a query would lose its case: the planner writes it as said.
        #expect(QuickCommand.command("go to example.com/AbC?foo=XYZ") == nil)
    }

    @Test("Anything more than one open goes to the planner")
    func planner() {
        for request in [
            "open gmail and reply to Ana", "open gmail then search for flights", "reply to this email",
            "find flights to Tokyo", "open the second link on this page", "open ~/Downloads/x.command",
            "open", "start a timer for five minutes",
        ] {
            #expect(QuickCommand.command(request) == nil, "\(request)")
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

    @Test("While a password shows, a quick command opens nothing")
    func privateScreen() async {
        let run = AgentRun(
            task: "open gmail", planner: ScriptedPlanner(pieces: ["done\n"]), observer: FixedObserver(refuse: true),
            executor: DryRunExecutor())
        let events = Events()
        await #expect(throws: AgentError.privateScreen) { _ = try await run.run(events.add) }
        #expect(events.all.isEmpty)
    }

    @Test("The early look a quick command never needed is cancelled", .timeLimit(.minutes(1)))
    func dropsEarlyLook() async throws {
        final class Held: Observer {
            let ended = Mutex(false)
            func observe() async throws -> Sight {
                defer { ended.withLock { $0 = true } }
                // timing-ok: never waited out; only cancelling the look ends it.
                try await Task.sleep(for: .seconds(3600))
                return AgentFixtures.observation
            }
        }
        let held = Held()
        let run = AgentRun(
            task: "open gmail", planner: ScriptedPlanner(pieces: ["done\n"]), observer: LookAhead(held),
            executor: DryRunExecutor())
        #expect(try await run.run { _ in } == .done(nil))
        while !held.ended.withLock({ $0 }) {
            // timing-ok: a poll on the look ending; the time limit fails it, never the pace.
            try await Task.sleep(for: .milliseconds(10))
        }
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
