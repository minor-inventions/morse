import Foundation
import MorseSearch
import MorseShell
import Synchronization
import Testing

@testable import MorseDo

@Suite struct AppSearchTests {
    private struct Executor: CommandExecutor {
        let workspace: FakeWorkspace
        var isLive: Bool { true }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            guard case .open(let target) = command else { return "ran" }
            return try await Opener(workspace: workspace).open(target)
        }
    }

    private func run(
        _ task: String, _ workspace: FakeWorkspace, askOnMiss: Bool = false, scores: AppSearch.Scores? = nil
    ) async throws
        -> AgentRun.Ending
    {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let observer = FixedObserver()
        let run = AgentRun(
            task: task, planner: planner, observer: observer, executor: Executor(workspace: workspace),
            appSearch: AppSearch(workspace: workspace, askOnMiss: askOnMiss, scores: scores),
            showFiles: { _ in Issue.record("Unexpected file search") })
        let result = try await run.run { _ in }
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(observer.looks.withLock { $0 } == 0)
        return result
    }

    @Test("An app or file lookup completes without an observer turn or a provider")
    func macCommands() async throws {
        let calculator = URL(fileURLWithPath: "/Applications/Calculator.app")
        let workspace = FakeWorkspace(apps: ["calculator": calculator])
        let observer = FixedObserver()
        let searches = Mutex<[String]>([])
        for task in [
            "Open Calculator", "Search my files for receipts", "Open MissingApp",
            "Open PDF Expert", "Search my files for Calculator",
        ] {
            let run = AgentRun(
                task: task, planner: nil, observer: observer, executor: Executor(workspace: workspace),
                appSearch: AppSearch(workspace: workspace),
                showFiles: { request in searches.withLock { $0.append(request.text) } })
            let ending = try await run.run { _ in }
            if task == "Open MissingApp" {
                guard case .asked = ending else { Issue.record("Missing app was not clarified"); return }
            } else {
                #expect(ending == .done(nil))
            }
        }
        #expect(workspace.opened.withLock { $0 } == [calculator.path])
        #expect(searches.withLock { $0 } == ["receipts", "pdf expert", "calculator"])
        #expect(observer.looks.withLock { $0 } == 0)
    }

    @Test("A running app is not a tie-breaker for two apps with the same name")
    func duplicateNames() async throws {
        let first = URL(fileURLWithPath: "/Applications/Example.app")
        let other = URL(fileURLWithPath: "/Users/test/Applications/Example.app")
        let workspace = FakeWorkspace(
            apps: ["example": first],
            inventory: [InstalledApp(url: first, info: [:], running: true), InstalledApp(url: other, info: [:])])
        let run = AgentRun(
            task: "open Example", planner: nil, observer: FixedObserver(), executor: Executor(workspace: workspace),
            appSearch: AppSearch(workspace: workspace))
        guard case .asked = try await run.run({ _ in }) else { Issue.record("Did not ask"); return }
        #expect(workspace.opened.withLock { $0.isEmpty })
    }

    @Test("Claude Code opens the native Code composer, even when the browser is the alternative")
    func claude() async throws {
        let app = URL(fileURLWithPath: "/Applications/Claude.app")
        let installed = InstalledApp(url: app, info: ["CFBundleIdentifier": Opener.claudeID])
        let workspace = FakeWorkspace(
            apps: [Opener.claudeID: app, "claude": app], inventory: [installed, installed])
        for task in ["Open Claude Code.", "launch the Claude Code app", "open Claude Code in the desktop app"] {
            #expect(try await run(task, workspace) == .done(nil))
        }
        _ = try await run("open Claude", workspace)
        _ = try await run("open Claude Code in my browser", workspace)
        _ = try await run("open the Claude website", workspace)
        #expect(
            workspace.opened.withLock { $0 } == Array(repeating: app.path + " (Code)", count: 3)
                + [app.path, "https://claude.ai/code", "https://claude.ai"])
        #expect(throws: LineError.self) { try AgentCommand.parse("open \"claude://code/new?q=hello\"") }
    }

    @Test("Launch Services cannot choose between two copies of Claude Desktop")
    func duplicateComposer() async throws {
        let apps = ["/Applications/Claude.app", "/Users/test/Applications/Claude Beta.app"].map {
            InstalledApp(url: URL(fileURLWithPath: $0), info: ["CFBundleIdentifier": Opener.claudeID])
        }
        let workspace = FakeWorkspace(apps: [Opener.claudeID: apps[0].url], inventory: apps)
        guard case .asked = try await run("open Claude Code", workspace) else {
            Issue.record("Ambiguous composer opened"); return
        }
        #expect(workspace.opened.withLock { $0.isEmpty })
    }

    @Test("An unavailable explicit app asks instead of silently opening a website")
    func absent() async throws {
        let workspace = FakeWorkspace()
        for task in ["open Claude Code", "open the Outlook app"] {
            guard case .asked = try await run(task, workspace) else { Issue.record("Expected a question"); return }
        }
        #expect(workspace.opened.withLock { $0.isEmpty })
    }

    @Test("Prefer installed apps, preserve web requests, and bypass embeddings for exact names")
    func preference() async throws {
        let apps = ["ChatGPT", "Microsoft Outlook", "Script Editor", "Visual Studio Code"]
        let workspace = FakeWorkspace(
            apps: Dictionary(
                uniqueKeysWithValues: apps.map {
                    ($0.lowercased(), URL(fileURLWithPath: "/Applications/" + $0 + ".app"))
                }))
        for task in [
            "launch ChatGPT", "open Outlook", "open Script Editor", "open VS Code",
            "open ChatGPT on the web", "go to gmail", "open example.com",
        ] {
            _ = try await run(task, workspace) { _, _ in
                Issue.record("Unexpected embedding request")
                return []
            }
        }
        #expect(
            workspace.opened.withLock { $0 } == apps.map { "/Applications/" + $0 + ".app" }
                + ["https://chatgpt.com", "https://mail.google.com", "https://example.com"])
    }

    @Test("App names can include file types and spoken aliases preserve website fallback")
    func names() async throws {
        for name in ["PDF Expert", "Android File Transfer"] {
            let app = URL(fileURLWithPath: "/Applications/" + name + ".app")
            let workspace = FakeWorkspace(apps: [name.lowercased(): app])
            _ = try await run("open " + name, workspace)
            _ = try await run("open " + name + " please", workspace)
            #expect(workspace.opened.withLock { $0 } == [app.path, app.path])
        }
        let empty = FakeWorkspace()
        for task in ["open chat g p t", "open chat gpt on the web", "open chat gpt"] {
            _ = try await run(task, empty)
        }
        #expect(empty.opened.withLock { $0 } == Array(repeating: "https://chatgpt.com", count: 3))
    }

    @Test("Specific browsers, terminals, paths and additional actions stay with the planner")
    func exclusions() {
        for task in [
            "open Claude Code in Terminal", "open ChatGPT in Chrome", "launch Claude Code in Safari",
            "open the app for photos and delete the first one", "open ~/my editor", "open my tax.pdf",
            "open the app for slides then send it", "open claude://code/new",
        ] {
            #expect(QuickCommand.parse(task) == nil, "\(task)")
        }
    }

    @Test("Candidate names from a local tie stay out of the next conversation")
    @MainActor func localTie() async throws {
        let apps = ["PrivateSlides", "SecretDeck"]
        let workspace = FakeWorkspace(
            apps: Dictionary(
                uniqueKeysWithValues: apps.map {
                    ($0.lowercased(), URL(fileURLWithPath: "/Applications/" + $0 + ".app"))
                }))
        let task = "open the app for making slide decks"
        let run = AgentRun(
            task: task, planner: nil, observer: FixedObserver(), executor: Executor(workspace: workspace),
            appSearch: AppSearch(workspace: workspace) { _, _ in [0.81, 0.81] })
        guard case .asked(let question, let choices) = try await run.run({ _ in }) else {
            Issue.record("Expected a local question"); return
        }
        #expect(choices.isEmpty && workspace.opened.withLock { $0.isEmpty })
        var request = Chat.Request(.task, task, id: 1, generation: 1)
        let followed = request.follow(.finished(question), cardOpen: true)
        let save = try #require(followed)
        var history = RecentDictations()
        _ = save.add(to: &history)
        let next = Chat.task("Tell me more", history: history.entries)
        for name in apps {
            #expect(!save.reply.contains(name) && !next.contains(name))
        }
    }

    @Test("Only a clear, installed match opens. Missing apps, bad scores and ties ask locally.")
    func descriptions() async throws {
        let url = URL(fileURLWithPath: "/Applications/TablePlus.app")
        let apps = FakeWorkspace(apps: ["tableplus": url, "preview": URL(fileURLWithPath: "/Applications/Preview.app")])
        let request = "launch my database manager"
        let strong: AppSearch.Scores = { query, descriptions in
            #expect(query == request)
            return descriptions.map { $0.hasPrefix("TablePlus") ? 0.81 : 0.65 }
        }
        #expect(try await run(request, apps, scores: strong) == .done(nil))
        let missing = FakeWorkspace()
        guard case .asked = try await run(request, missing, scores: strong) else { Issue.record("Missing app"); return }
        for value: Float in [.nan, 0.42] {
            guard
                case .asked = try await run(
                    request, apps, scores: { _, docs in Array(repeating: value, count: docs.count) })
            else { Issue.record("Unreliable scores"); return }
        }
        let tied = try await run("open the app for making slide decks", apps) { _, docs in
            docs.map { $0.hasPrefix("Preview") ? 0.81 : $0.hasPrefix("TablePlus") ? 0.80 : 0.55 }
        }
        #expect(tied == .asked("Which app should I open?", choices: ["Preview", "TablePlus"]))
        #expect(apps.opened.withLock { $0 } == [url.path])
        #expect(missing.opened.withLock { $0.isEmpty })
    }

    @Test("A direct file lookup checks privacy and never consults a planner or launches an app")
    func localFiles() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let searches = Mutex<[String]>([])
        let workspace = FakeWorkspace()
        for privateScreen in [true, false] {
            let observer = FixedObserver(refuse: privateScreen)
            let run = AgentRun(
                task: "Find my invoice from last month", planner: planner, observer: observer,
                executor: Executor(workspace: workspace),
                showFiles: { request in
                    searches.withLock { $0.append(request.text) }
                })
            if privateScreen {
                await #expect(throws: AgentError.privateScreen) { try await run.run { _ in } }
                #expect(searches.withLock { $0.isEmpty })
            } else {
                #expect(try await run.run { _ in } == .done(nil))
            }
            #expect(observer.looks.withLock { $0 } == 0)
        }
        #expect(searches.withLock { $0 } == ["my invoice from last month"])
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(workspace.opened.withLock { $0.isEmpty })
    }

    @Test("A project lookup stays local while a multi-step task sends only its own request and observation")
    func projectPrivacy() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let observer = FixedObserver()
        let searches = Mutex<[String]>([])
        let task = "Find my project and summarize the README"
        for request in [
            "Find my Atlas project", "Find a photo of a cat", "Show me the screenshot with payment declined",
            "Find the video of a dog", "Find my recording about pricing", "Search my files for tax and income",
            "Search my files for 2026/2027", "Open the PDF from last month", "Open the file named Tax Returns",
            "Open Meeting Notes.pdf", "Open the PDF named Meeting Notes", task,
        ] {
            let run = AgentRun(
                task: request, planner: planner, observer: observer,
                executor: Executor(workspace: FakeWorkspace()), appSearch: AppSearch(workspace: FakeWorkspace()),
                showFiles: { lookup in searches.withLock { $0.append(lookup.text) } })
            _ = try await run.run { _ in }
        }
        #expect(
            searches.withLock { $0 } == [
                "my atlas project", "a photo of a cat", "the screenshot with payment declined", "the video of a dog",
                "my recording about pricing", "tax and income", "2026/2027", "the pdf from last month",
                "the file named tax returns", "meeting notes.pdf", "the pdf named meeting notes",
            ])
        #expect(observer.looks.withLock { $0 } == 1)
        let turns = planner.asked.withLock { $0 }
        try #require(turns.count == 1)
        #expect(turns[0].text.contains(task))
        #expect(!turns[0].text.localizedCaseInsensitiveContains("Atlas"))
        #expect(turns[0].frame == Data([1, 2, 3]))
    }

    @Test("With local search disabled, a known name still opens and a description asks locally")
    func disabled() async throws {
        let url = URL(fileURLWithPath: "/Applications/Database Manager.app")
        let request = "launch my database manager"
        guard case .asked = try await run(request, FakeWorkspace(), askOnMiss: true) else {
            Issue.record("Expected a local question")
            return
        }
        let installed = FakeWorkspace(apps: ["database manager": url])
        #expect(try await run(request, installed, askOnMiss: true) == .done(nil))
    }

    @Test("No model installed leaves descriptions to the planner")
    func noModel() async throws {
        let search = AppSearch(workspace: FakeWorkspace())
        let command = try #require(QuickCommand.parse("open the app where I mock up screens"))
        #expect(try await search.resolve(command) == .plan)
    }
}
