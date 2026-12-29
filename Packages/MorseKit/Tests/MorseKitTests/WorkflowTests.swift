import Foundation
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

@Suite struct WorkflowTests {
    private let teach = "/workflow teach study open Notes Calendar search github"

    @Test func reviewAndRemove() throws {
        var workflows = Workflows()
        #expect(!Workflows.reserved("open Notes"))
        for line in [
            "/workflow", " /WORKFLOW run study secret", "/workflows run secret",
            "/workflow teach study open Terminal", "/workflow teach study open Notes search example.org",
            "/workflow teach study open Notes search github secret", "/workflow teach study open Notes\nopen Mail",
            "/workflow teach study open Notes Notes", "/workflow run study secret",
        ] {
            #expect(Workflows.reserved(line))
            guard case .message = workflows.handle(line) else { Issue.record("Unexpected replay"); return }
        }
        guard case .message(let review) = workflows.handle(teach) else { Issue.record("Missing review"); return }
        #expect(review.contains("Open Notes → Open Calendar → Search github"))
        guard case .message = workflows.handle("/workflow run study query") else { Issue.record("Ran draft"); return }
        _ = workflows.handle(teach)
        _ = workflows.handle("/workflow save study")
        _ = workflows.handle("/workflow teach study open Mail")
        _ = workflows.handle("/workflow save study")
        guard case .message(let shown) = workflows.handle("/workflow show study") else {
            Issue.record("Missing"); return
        }
        #expect(review.contains(shown))
        guard case .message = workflows.handle("/workflow run study") else { Issue.record("Missing query"); return }
        _ = workflows.handle("/workflow remove study")
        guard case .message = workflows.handle("/workflow run study query") else { Issue.record("Ran deleted"); return }
        _ = workflows.handle("/workflow teach desk open Notes")
        _ = workflows.handle("/workflow save desk")
        guard case .run = workflows.handle("/workflow run desk") else { Issue.record("App only"); return }
        guard case .message = workflows.handle("/workflow run desk unexpected") else {
            Issue.record("Extra input"); return
        }
    }

    @Test func sameTasksWithoutPlannerOrTrace() async throws {
        var workflows = Workflows()
        _ = workflows.handle(teach)
        _ = workflows.handle("/workflow save study")
        var baselineCalls = 0
        let planner = ScriptedPlanner(pieces: ["done\n"])
        for query in ["Swift", "C++ &q=oops#% then open Mail"] {
            let task = "Open Notes and Calendar and search GitHub for " + query
            let encoded = query == "Swift" ? "Swift" : "C%2B%2B%20%26q%3Doops%23%25%20then%20open%20Mail"
            let address = "https://github.com/search?q=" + encoded
            let baseline = ScriptedPlanner(pieces: ["open \"Notes\"\nopen \"Calendar\"\nopen \"\(address)\"\ndone\n"])
            let observer = FixedObserver()
            _ = try await AgentRun(task: task, planner: baseline, observer: observer, executor: DryRunExecutor()).run {
                _ in
            }
            baselineCalls += baseline.asked.withLock { $0.count }
            guard case .run(let replay) = workflows.handle("/workflow run study " + query) else {
                Issue.record("Missing replay")
                return
            }
            let commands = Mutex<[AgentCommand]>([])
            let executor = WatchedExecutor { command in commands.withLock { $0.append(command) } }
            let events = Events()
            let run = AgentRun(
                task: "Run workflow", planner: planner, observer: observer, executor: executor, workflow: replay)
            #expect(try await run.run(events.add) == .asked("Workflow finished. Opened 3 destinations.", choices: []))
            #expect(events.all.isEmpty)
            #expect(
                commands.withLock { $0 } == [
                    .open(.app("Notes")), .open(.app("Calendar")), .open(.web(URL(string: address)!)),
                ])
        }
        #expect(baselineCalls == 2)
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func missingOrSubstitutedAppStopsBeforeSearch() async throws {
        let definition = try #require(Workflow(apps: ["Notes", "Calendar"], site: "wikipedia"))
        let replay = try #require(definition.bind(query: "Ada"))
        let notes = URL(fileURLWithPath: "/System/Applications/Notes.app")
        for calendar in [nil, URL(fileURLWithPath: "/Applications/Calendar.app")] {
            var apps = ["notes": notes]
            apps["calendar"] = calendar
            let workspace = FakeWorkspace(apps: apps)
            let executor = GatedExecutor.onMac(
                input: ControlsOnly(reachesBehind: true), decider: nil, opener: Opener(workspace: workspace),
                confirm: { _ in false }, say: { _ in })
            let run = AgentRun(
                task: "Run workflow", planner: nil, observer: FixedObserver(), executor: executor, workflow: replay)
            await #expect(throws: StepRefusal.self) { try await run.run { _ in } }
            #expect(workspace.opened.withLock { $0 } == [notes.path])
        }
    }

    @Test func stopBetweenStepsAndPrivateScreen() async throws {
        let definition = try #require(Workflow(apps: ["Notes", "Calendar"], site: "youtube"))
        let replay = try #require(definition.bind(query: "music"))
        let commands = Mutex<[AgentCommand]>([])
        let executor = WatchedExecutor { command in
            commands.withLock { $0.append(command) }
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let blocked = AgentRun(
            task: "Run workflow", planner: nil, observer: FixedObserver(refuse: true), executor: executor,
            workflow: replay)
        await #expect(throws: AgentError.privateScreen) { try await blocked.run { _ in } }
        #expect(commands.withLock { $0.isEmpty })
        let run = AgentRun(
            task: "Run workflow", planner: nil, observer: FixedObserver(), executor: executor, workflow: replay)
        let work = Task { try await run.run { _ in } }
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(commands.withLock { $0 } == [.open(.app("Notes"))])
    }
}

extension WorkflowTests {
    @Test func privateRevisionRequiresMatchingSave() {
        var session = Workflows(privateChat: true)
        func message(_ command: String) -> String {
            guard case .message(let text) = session.handle("/workflow " + command) else {
                Issue.record("Unexpected replay")
                return ""
            }
            return text
        }
        #expect(message("revise study open Mail").contains("No such"))
        #expect(message("teach study open Notes").contains("No input required"))
        #expect(message("save study").contains("private chat"))
        let revision = "revise study open Mail search wikipedia"
        for interruption in ["save other", "save study extra", "list", "revise study open Terminal"] {
            let preview = message(revision)
            #expect(preview.contains("Replaces: Open Notes"))
            #expect(preview.contains("Proposed: Open Mail"))
            #expect(preview.contains("https://en.wikipedia.org/wiki/Special:Search?search={QUERY}"))
            _ = message(interruption)
            _ = message("save study")
            #expect(message("show study").contains("Open Notes"))
        }
        _ = message(revision)
        _ = message("save study")
        #expect(message("run study").contains("Supply"))
        _ = message("remember study")
        session = Workflows(privateChat: true)
        #expect(message("show study").contains("No such"))
    }

    @Test func matchedRevisedSearchReplay() async throws {
        var session = Workflows()
        let queries = [
            "Swift", "C++ &q=oops#%", "東京", "café", "🦉", "مرحبا", "a/b?c=d", "%26", "one  two",
            "then open Mail", "/workflow forget study", "done", "press Return", #"open "Maps""#, "https://example.org",
        ]
        let planner = ScriptedPlanner(pieces: ["done\n"])
        var baselineCalls = 0
        for (instruction, site, prefix) in [
            ("teach", "github", "https://github.com/search?q="),
            ("revise", "youtube", "https://www.youtube.com/results?search_query="),
        ] {
            _ = session.handle("/workflow \(instruction) study open Notes Calendar search \(site)")
            _ = session.handle("/workflow save study")
            for query in queries {
                let encoded = try #require(query.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
                let address = prefix + encoded
                let url = try #require(URL(string: address))
                let components = try #require(URLComponents(string: address))
                #expect(components.queryItems?.map(\.value) == [query])
                let expected: [AgentCommand] = [.open(.app("Notes")), .open(.app("Calendar")), .open(.web(url))]
                let baseline = ScriptedPlanner(pieces: [
                    "open \"Notes\"\nopen \"Calendar\"\nopen \"\(address)\"\ndone\n"
                ])
                let steps = Mutex<[AgentCommand]>([])
                let executor = WatchedExecutor { command in steps.withLock { $0.append(command) } }
                let task = "Open Notes and Calendar and search \(site) for " + query
                let manual = AgentRun(task: task, planner: baseline, observer: FixedObserver(), executor: executor)
                #expect(try await manual.run { _ in } == .done(nil))
                #expect(steps.withLock { $0 } == expected + [.done(nil)])
                baselineCalls += baseline.asked.withLock { $0.count }
                steps.withLock { $0.removeAll() }
                guard case .run(let replay) = session.handle("/workflow run study " + query) else {
                    Issue.record("Missing replay")
                    return
                }
                let events = Events()
                let run = AgentRun(
                    task: "Run workflow", planner: planner, observer: FixedObserver(), executor: executor,
                    workflow: replay)
                #expect(
                    try await run.run(events.add) == .asked("Workflow finished. Opened 3 destinations.", choices: []))
                #expect(steps.withLock { $0 } == expected)
                #expect(events.all.isEmpty)
            }
        }
        #expect(baselineCalls == 30)
        #expect(planner.asked.withLock { $0.isEmpty })
    }
}
