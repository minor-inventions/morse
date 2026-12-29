import Foundation
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

@Suite struct QuickCommandTests {
    @Test("A whole request to open a site, an address or an app needs no model")
    func opens() {
        #expect(QuickCommand.target("Open Gmail.") == .web(URL(string: "https://mail.google.com")!))
        #expect(QuickCommand.target("please go to example.com") == .web(URL(string: "https://example.com")!))
        #expect(QuickCommand.target("open my google calendar") == .web(URL(string: "https://calendar.google.com")!))
        #expect(QuickCommand.target("open Safari") == .app("Safari"))
        #expect(QuickCommand.target("launch the calculator app") == .app("Calculator"))
        // Said as an app, it's the app, though a website has that name.
        #expect(QuickCommand.target("open the Outlook app") == .app("Microsoft Outlook"))
    }

    @Test func descriptionsOfDrawingAppsRemainAppSearches() {
        for (request, expected) in [
            ("open the app for drawing", "App For Drawing"),
            ("open my app for drawing", "App For Drawing"),
            ("open the app for animation", "App For Animation"),
            ("open the tool for drawing", "Tool For Drawing"),
        ] {
            #expect(QuickCommand.reference(request) == nil)
            guard case .description(let query, let name) = QuickCommand.parse(request) else {
                Issue.record("Lost the app description in \(request)")
                continue
            }
            #expect(query == request && name == expected)
        }
        #expect(QuickCommand.reference("Open the drawing") == .drawing)
        #expect(QuickCommand.reference("Open the second drawing") == .qualified)
        #expect(QuickCommand.reference("Open the drawing in an image viewer") == .qualified)
        #expect(QuickCommand.reference("Open it") == .item)
    }

    @Test func referencesAreNeverAppNames() {
        for request in [
            "Open my drawing", "Open it up", "Open the first", "Open the chart", "Open it.", "Please open that one",
            "Open this",
            "Open the second one", "Open the other one",
            "Launch that app", "Go to it", "Open it in Figma", "Open the drawing", "Open that result, please",
        ] {
            #expect(QuickCommand.parse(request) == nil, "\(request)")
        }
        #expect(QuickCommand.reference("Show me how the diagram works") == nil)
        #expect(QuickCommand.target("Open the Visual Studio Code app") == .app("Visual Studio Code"))
        #expect(QuickCommand.target("Open the Visual Studio Code") == .app("Visual Studio Code"))
        #expect(QuickCommand.target("Open this.com") == .web(URL(string: "https://this.com")!))
        #expect(QuickCommand.target("Open Things") == .app("Things"))
        #expect(QuickCommand.target("Open Draw") == .app("Draw"))
        #expect(QuickCommand.target("Open OneNote") == .app("Onenote"))
        #expect(QuickCommand.target("Open It Takes Two") == .app("It Takes Two"))
    }

    @Test("A web search said as one goes straight to the browser; a plain search goes to the planner")
    func searches() {
        let pizza = URL(string: "https://www.google.com/search?q=the%20best%20pizza%20in%20chicago")!
        #expect(QuickCommand.target("Search for the best pizza in Chicago in the browser") == .web(pizza))
        #expect(QuickCommand.target("search the web for the best pizza in chicago") == .web(pizza))
        #expect(QuickCommand.target("search for invoices") == nil)
        let plus = URL(string: "https://www.google.com/search?q=c%2B%2B%20tutorials")!
        #expect(QuickCommand.target("google C++ tutorials") == .web(plus))
    }

    @Test func namedSearchesOpenOnceWithoutPlanning() async throws {
        for (request, address) in [
            ("Please search GitHub for C++ &x=1#%20", "https://github.com/search?q=C%2B%2B%20%26x%3D1%23%2520"),
            ("SEARCH YouTube FOR Björk", "https://www.youtube.com/results?search_query=Bj%C3%B6rk"),
            ("Search Wikipedia for AC/DC", "https://en.wikipedia.org/wiki/Special:Search?search=AC%2FDC"),
        ] {
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                #expect(AssistantIntent.direct(request, context: .fresh, entry: entry) == .local)
            }
            let planner = ScriptedPlanner(pieces: ["done\n"])
            let observer = FixedObserver()
            let events = Events()
            let run = AgentRun(task: request, planner: planner, observer: observer, executor: DryRunExecutor())
            #expect(try await run.run(events.add) == .done(nil))
            #expect(planner.asked.withLock { $0 }.isEmpty)
            #expect(observer.looks.withLock { $0 } == 0)
            #expect(events.all.count == 1 && events.all[0].hasPrefix("ran open \"\(address)\""))
        }
    }

    @Test func namedSearchRequiresOneExplicitDestinationAndQuery() {
        for request in [
            "search GitHub", "search GitHub for ...", "search GitHub for it", "search GitHub.com for Swift",
            "search example.org for Swift", "search YouTube for jazz and play the first result",
            "search YouTube for jazz, play it", "search Wikipedia for Mars THEN open Notes",
            "search GitHub for Swift; send the link", "search GitHub for Swift\nopen Mail",
            "search GitHub for Swift on Google", "search Wikipedia for Mars in Safari",
        ] {
            #expect(QuickCommand.parse(request) == nil, "\(request)")
        }
    }

    @Test func secondStepReachesPlannerBeforeOpening() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "Search YouTube for jazz and play the first result", planner: planner,
            observer: FixedObserver(), executor: DryRunExecutor())
        let events = Events()
        #expect(try await run.run(events.add) == .done(nil))
        #expect(planner.asked.withLock { $0 }.count == 1)
        #expect(!events.all.contains { $0.hasPrefix("ran open") })
    }

    @Test("A search with more to do, or a Google product named, is more than a search")
    func notSearches() {
        for request in [
            "search the web for pizza then text Ana the address", "google drive, find my tax returns",
            "google drive find my tax returns", "search the web for pizza, then call them",
            "google photos find my passport", "google keep add milk", "google meet with Ana at 3",
            "Google Drive—find my tax returns", "google photos' best of 2025",
        ] {
            #expect(QuickCommand.target(request) == nil, "\(request)")
        }
    }

    @Test("A file's or an app bundle's name is never opened as a website")
    func notWebsites() {
        #expect(QuickCommand.target("open Safari.app") == nil)
        #expect(QuickCommand.target("open my tax.pdf") == nil)
        // A path or a query would lose its case: the planner writes it as said.
        #expect(QuickCommand.target("go to example.com/AbC?foo=XYZ") == nil)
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
