import ApplicationServices
import Foundation
import MorseContext
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

@Suite struct BrowserShortcutTests {
    private struct Browser: Observer, BrowserReading {
        var states: [BrowserState] = []
        func browserState(_ shortcut: BrowserShortcut, target: BrowserShortcut.Target, baseline: BrowserState?)
            -> BrowserState?
        {
            baseline == nil ? states.first : states.last
        }
        let sight: Sight
        func observeBrowser() async throws -> Sight { sight }
        func observe() async throws -> Sight {
            Issue.record("Unexpected display capture")
            return sight
        }
    }

    private struct Nothing: TargetReader {
        func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
        func focus(pid: Int32) async -> ScreenReader.Hit? { nil }
    }

    private func sight(_ id: String? = "com.apple.Safari", secure: Bool = false, element: Int32 = 7) -> Sight {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        var sight = Sight(app: "Safari", pid: 7, windowFrame: frame)
        sight.browser = .init(
            app: FrontApp(name: "Safari", bundleID: id, pid: 7),
            focus: .init(AXUIElementCreateApplication(element), secure: secure, window: frame))
        return sight
    }

    private func run(
        _ text: String, on first: Sight, then fresh: Sight, expected: KeyChord?,
        states: [BrowserState] = [], outcome: BrowserOutcome = .unknown, message: String? = nil
    ) async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let posts = Mutex<[Int32?]>([])
        var calls = DriveCalls()
        calls.post = { _, pid in posts.withLock { $0.append(pid) } }
        var mac = MacExecutor(
            input: DriveInput(calls: calls), targets: Nothing(), front: { 7 }, prompted: { false }, say: { _ in })
        mac.browserObserver = Browser(sight: fresh)
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: Nothing())
        let executor = GatedExecutor(mac, gate: gate) { _ in
            Issue.record("Unexpected confirmation")
            return false
        }
        let commands = Mutex<[AgentCommand]>([])
        let folder = TestFolder()
        let trace = LiveTrace(url: try folder.write("browser.jsonl"))
        let result = try await AgentRun(
            task: text, planner: planner, observer: Browser(states: states, sight: first), executor: executor,
            trace: trace
        ).run { event in
            if case .ran(let command, _, _, _) = event { commands.withLock { $0.append(command) } }
        }
        #expect(trace.load().contains { $0.step == "browser_blocked" } == (expected == nil))
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(commands.withLock { $0 } == (expected.map { [AgentCommand.press($0)] } ?? []))
        #expect(posts.withLock { $0 } == (expected == nil ? [] : [7, 7]))
        if let expected {
            #expect(result == .done(message ?? "Pressed \(expected.written)."))
            let read = trace.load().first { $0.step == "browser_outcome" }
            #expect(read?.result == outcome.rawValue)
            if !states.isEmpty { print("Browser fixture \(outcome.rawValue) after \(read?.took ?? -1) ms") }
        }
        if expected == nil, case .done = result { Issue.record("Claimed success") }
    }

    @Test("A blocked browser request cannot fall through to opening an app or asking the planner")
    func blockedFindBar() async throws {
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let browser = Browser(sight: sight())
        let run = AgentRun(
            task: "Open the find bar", said: "Open it", planner: planner, observer: browser, executor: DryRunExecutor())
        let review = AgentRun(
            task: "Open the find bar", planner: planner, observer: browser, executor: SettingReview(DryRunExecutor()))
        for request in [run, review] {
            let events = Events()
            let ending = try await request.run(events.add)
            #expect(ending == .asked("Please ask for a browser action on its own.", choices: []))
            #expect(events.all.isEmpty)
        }
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func verificationNeverDispatchesAgain() async throws {
        let first = sight("com.google.Chrome")
        let initial = BrowserState(
            window: AXUIElementCreateApplication(1), focus: AXUIElementCreateApplication(2),
            strip: AXUIElementCreateApplication(3), tabs: [4, 5, 6].map(AXUIElementCreateApplication), selected: 0)
        var after = initial
        after.selected = 2
        let chord = BrowserShortcut.previous.chord
        try await run(
            "previous tab", on: first, then: first, expected: chord, states: [initial, after],
            outcome: .confirmed, message: "Switched to the previous tab.")
        try await run(
            "previous tab", on: first, then: first, expected: chord, states: [initial, initial],
            outcome: .contradicted)
        after.tabs.swapAt(0, 1)
        try await run("previous tab", on: first, then: first, expected: chord, states: [initial, after])
        let safari = sight()
        var field = initial
        field.findFocused = false
        after = BrowserState(window: initial.window, focus: AXUIElementCreateApplication(8), findFocused: true)
        try await run(
            "find on page", on: safari, then: safari, expected: BrowserShortcut.find.chord,
            states: [field, after], outcome: .confirmed, message: "The Find field has focus.")
    }

    @Test func shortcuts() async throws {
        for (text, chord) in [
            ("Next tab.", KeyChord([.control], "tab")),
            ("Select the next browser tab.", KeyChord([.control], "tab")),
            ("Select the previous browser tab", KeyChord([.control, .shift], "tab")),
            ("Please switch to the previous tab", KeyChord([.control, .shift], "tab")),
            ("Open the find bar", KeyChord([.command], "f")),
            ("Find on this page", KeyChord([.command], "f")),
        ] {
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                let request = AssistantRequest(text, entry: entry, history: [], planner: nil)
                #expect(request.macCommand == .browser)
                #expect(!request.needsPlanner)
            }
            let first = sight()
            try await run(text, on: first, then: first, expected: chord)
        }
    }

    @Test func firstTab() async throws {
        let chrome = sight("com.google.Chrome")
        for text in ["first tab", "Please switch to the first tab.", "go to first tab", "Select the first browser tab"]
        {
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                let request = AssistantRequest(text, entry: entry, history: [], planner: nil)
                #expect(request.macCommand == .browser)
                #expect(!request.needsPlanner)
            }
            try await run(text, on: chrome, then: chrome, expected: KeyChord([.command], "1"))
        }
    }

    @Test func firstTabRefusals() async throws {
        let chrome = sight("com.google.Chrome")
        for other in [sight(), sight("com.google.Chrome", secure: true), sight("com.google.Chrome", element: 8)] {
            try await run("first tab", on: chrome, then: other, expected: nil)
        }
        try await run("first tab", on: sight(), then: sight(), expected: nil)
        for text in [
            "first tab and close it", "what's in the first tab?", "first tab in Safari", "don't go to first tab",
        ] {
            #expect(BrowserShortcut.parse(text) == nil)
        }
    }

    @Test func refuses() async throws {
        let first = sight()
        var behind = first
        behind.front = "Mail"
        for invalid in [sight(nil), sight("org.example.fake"), behind, sight(secure: true), Sight(app: nil)] {
            try await run("next tab", on: invalid, then: invalid, expected: nil)
        }
        for changed in [sight(element: 8), sight("com.google.Chrome"), Sight(app: nil)] {
            try await run("previous tab", on: first, then: changed, expected: nil)
        }
    }

    @Test func cancelled() async {
        let first = sight()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await run("next tab", on: first, then: first, expected: nil)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func corrected() async throws {
        let replies = RunReplies()
        _ = replies.submit("stop")
        let first = sight()
        try await RunReplies.$current.withValue(replies) {
            try await run("next tab", on: first, then: first, expected: nil)
        }
    }

    @Test func abstains() {
        for text in [
            "next tab and close it", "previous tab twice", "don't switch to the next tab", "find on page invoices",
            "find the next tab", "how do I open the find bar?", "close tab", "next tab in Safari",
        ] {
            #expect(BrowserShortcut.parse(text) == nil)
        }
    }
}

extension BrowserShortcutTests {
    private struct Replay: Observer {
        let sight: Sight
        func observeBrowser() async throws -> Sight { sight }
        func observe() async throws -> Sight { sight }
    }

    // Copy this test file to the base revision for the comparison. Force the same local
    // classification on a miss. Time routing alone, then count planner turns separately.
    @Test func tabRouting() async throws {
        let rows = [
            ("Select the next browser tab.", KeyChord([.control], "tab")),
            ("Select the previous browser tab", KeyChord([.control, .shift], "tab")),
            ("Select the first browser tab", KeyChord([.command], "1")),
        ]
        let observer = Replay(sight: sight("com.google.Chrome"))
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            var times: [Duration] = []
            var classified = 0
            var calls = 0
            for iteration in 0...10 {
                for (raw, chord) in rows {
                    let text = entry == .shortcut ? SpokenTask.correctedOpen(raw) : raw
                    let planner = ScriptedPlanner(pieces: ["press \(chord.written)\ndone\n"])
                    let start = ContinuousClock.now
                    let request = AssistantRequest(text, entry: entry, history: [], planner: nil)
                    let command = request.macCommand
                    let destination = await request.resolve(
                        planner: planner, specialist: nil, engine: AssistantIntentTests.Fake(label: "act"),
                        applicationExists: { _ in false }, replies: nil)
                    let elapsed = start.duration(to: .now)
                    if iteration > 0 { times.append(elapsed) }
                    guard iteration == 1 else { continue }
                    #expect(destination == .task(.act))
                    if request.destination == .classify { classified += 1 }
                    let actions = Mutex<[AgentCommand]>([])
                    let executor = WatchedExecutor { command in
                        if command.acts { actions.withLock { $0.append(command) } }
                    }
                    let run = AgentRun(
                        task: text, planner: command == nil ? planner : nil, observer: observer, executor: executor)
                    _ = try await run.run { _ in }
                    #expect(actions.withLock { $0 } == [.press(chord)])
                    calls += planner.asked.withLock { $0.count }
                }
            }
            print(
                "\(entry) median \(times.sorted()[times.count / 2]), classifications \(classified), planner calls \(calls)"
            )
            #expect(classified == 0 && calls == 0)
        }
    }

    @Test func tabBoundaries() {
        var history = RecentDictations()
        history.add("Select the next browser tab", app: "Chrome", answer: "Done", steps: [])
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            func request(_ text: String, replying: Bool = false) -> AssistantRequest {
                AssistantRequest(text, entry: entry, history: history.entries, planner: nil, replying: replying)
            }
            for text in [
                "Select the next browser tab?", "Can you select the next browser tab?",
                "How do I select the next browser tab?", "Don't select the next browser tab",
                "Select the next browser tab then close it", "Select the next browser tab, actually the first",
                "Select the next browser tab in Safari", "Select that one", "Do it again",
            ] {
                #expect(request(text).macCommand == nil, "\(text)")
                #expect(BrowserShortcut.parse(text) == nil, "\(text)")
            }
            let standalone = request("Select the next browser tab")
            #expect(standalone.macCommand == .browser && !standalone.needsPlanner)
            #expect(request("Review my computer screen").destination == .task(.review))
            #expect(request("Select the next browser tab", replying: true).destination == .correction)
        }
    }
}
