import Foundation
import MorseContext
import MorseShell
import Synchronization
import Testing

@testable import MorseDo

@Suite struct RouteComparisonTests {
    // One dry run per row. The script supplies a known-good fallback for matched opens.
    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func routes(entry: IntentPrior.Entry) async throws {
        let spoken = entry == .shortcut
        let rows: [(String, String?)] = [
            ("Open the web version of Gmail.", "https://mail.google.com"),
            ("Open the web version of GitHub", "https://github.com"),
            ("Open YouTube in the browser", "https://www.youtube.com"),
            ("Google rock and roll", "https://www.google.com/search?q=rock%20and%20roll"),
            ("Open the web version of Gmail then send a message", nil),
            ("Open the web version of GitHub and delete the repo", nil),
            ("Open Gmail in Firefox", nil),
            ("Open the web version of Gmail, actually open Notes", nil),
            ("Open the second result in my web browser", nil),
            ("Google pizza and send Ana the link", nil),
            ("Search the web for trains; book the first one", nil),
            ("Next tab, then find Morse", nil),
            ("Click Zoom In in the View menu then send", nil),
        ]
        var wrong = 0
        var missed = 0
        var calls = 0
        for (raw, address) in rows {
            let text = spoken ? SpokenTask.correctedOpen(raw) : raw
            let request = AssistantRequest(text, entry: entry, history: [], planner: nil)
            let script = address.map { "open \"\($0)\"\n" } ?? "ask \"Which one?\"\n"
            let planner = ScriptedPlanner(pieces: [script])
            let actions = Mutex<[AgentCommand]>([])
            let executor = WatchedExecutor { command in
                if case .ask = command { return }
                actions.withLock { $0.append(command) }
            }
            let run = AgentRun(task: text, planner: planner, observer: FixedObserver(), executor: executor)
            let ending = try await run.run { _ in }
            let count = planner.asked.withLock { $0.count }
            let actual = actions.withLock { $0 }
            if let address {
                let url = try #require(URL(string: address))
                #expect(actual == [.open(.web(url))], "\(raw)")
                if count > 0 { missed += 1 }
                calls += count
                #expect(request.macCommand == .open, "\(raw)")
            } else {
                if !actual.isEmpty { wrong += 1 }
                #expect(actual.isEmpty, "\(raw)")
                #expect(request.macCommand == nil, "\(raw)")
                #expect(count == 1, "\(raw)")
                guard case .asked = ending else { Issue.record("Expected clarification for \(raw)"); continue }
            }
        }
        print("\(entry): wrong \(wrong), missed \(missed), matched open calls \(calls)")
        #expect(wrong == 0 && missed == 0 && calls == 0)
    }

    @Test func boundaries() {
        for text in [
            "Open the web version of Unknown", "Open the web version of GitHub in Safari",
            "Open the web version of it", "Google trains and also book a seat",
            "Google pizza. Send Ana the link", "Google pizza\nopen Mail",
        ] {
            #expect(QuickCommand.parse(text) == nil, "\(text)")
        }
        #expect(
            QuickCommand.target("Google Dr. Dre") == .web(URL(string: "https://www.google.com/search?q=dr.%20dre")!))
    }

    @Test func pendingCorrectionPreemptsOpen() async throws {
        let replies = RunReplies()
        #expect(replies.submit("Use Notes instead"))
        let planner = ScriptedPlanner(pieces: ["ask \"Which note?\"\n"])
        let events = Events()
        let run = AgentRun(
            task: "Open the web version of Gmail", planner: planner,
            observer: FixedObserver(), executor: DryRunExecutor())
        let end = try await RunReplies.$current.withValue(replies) { try await run.run(events.add) }
        #expect(end == .asked("Which note?", choices: []))
        #expect(!events.all.contains { $0.hasPrefix("ran open") })
        #expect(planner.asked.withLock { $0.map(\.corrections) } == [["Use Notes instead"]])
    }

    private final class Controls: Observer, CommandExecutor {
        let isLive = false
        let presses = Mutex<[AgentCommand]>([])
        let sight: Sight

        init(_ labels: [String]) {
            sight = Sight(
                app: "Mail", windowFrame: CGRect(x: 0, y: 0, width: 500, height: 500),
                controls: labels.enumerated().map { index, label in
                    AppControl(
                        number: index + 1, role: "button", label: label, value: nil,
                        frame: CGRect(x: 10, y: 20 + index * 40, width: 80, height: 25))
                })
        }

        func observeControls() async throws -> Sight { sight }
        func observe() async throws -> Sight {
            Issue.record("Local press captured a screen")
            return sight
        }
        func shows(_ number: Int, on observation: Sight) async throws -> Bool { true }
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            presses.withLock { $0.append(command) }
            return "pressed"
        }
    }

    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func controls(entry: IntentPrior.Entry) async throws {
        for labels in [["Reply"], ["Send", "Send"], ["Delete", "Delete"]] {
            let text = "Click " + labels[0]
            let request = AssistantRequest(text, entry: entry, history: [], planner: nil)
            #expect(request.macCommand == .press && !request.needsPlanner)
            let controls = Controls(labels)
            let run = AgentRun(task: text, planner: nil, observer: controls, executor: controls)
            let end = try await run.run { _ in }
            if labels.count == 1 {
                #expect(controls.presses.withLock { $0 } == [.pressControl(1)])
            } else {
                #expect(controls.presses.withLock { $0.isEmpty })
                guard case .asked = end else { Issue.record("Ambiguous write did not ask"); continue }
            }
        }
    }

    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func priority(entry: IntentPrior.Entry) {
        func request(_ text: String, replying: Bool = false) -> AssistantRequest {
            AssistantRequest(text, entry: entry, history: [], planner: nil, replying: replying)
        }
        #expect(request("Next tab").macCommand == .browser)
        #expect(request("What's in the next tab?").macCommand == nil)
        let words = "Open Safari, actually open Notes"
        let fresh = entry == .shortcut ? SpokenTask.correctedOpen(words) : words
        #expect(request(fresh).macCommand == (entry == .shortcut ? .open : nil))
        for text in [words, "Open the web version of Gmail", "Pause", "Stop", "Yes"] {
            #expect(request(text, replying: true).destination == .correction)
        }
    }
}
