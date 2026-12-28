import Foundation
import MorseContext
import MorseDo
import MorseModels
import Synchronization
import Testing

@testable import MorseShell

@Suite struct SettingReviewTests {
    private final class Classifier: LocalTextEngine {
        let calls = Mutex(0)
        var isInstalled: Bool { true }
        func prewarm() async {}
        func generate(
            instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
        ) async throws {
            calls.withLock { $0 += 1 }
            try receive("answer")
        }
    }

    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func inspectSettingWithoutClassification(_ entry: IntentPrior.Entry) async {
        var history = RecentDictations()
        history.add("Change my work account", app: "", answer: "Which account?", steps: [])
        let planner = ScriptedPlanner(pieces: [])
        let classifier = Classifier()
        for entries in [[], history.entries] {
            for text in [
                "make sure two step sign in is turned on",
                "Please make sure that two-factor authentication is enabled.",
                "Make sure automatic updates are off",
                "Make sure the firewall is turned on.",
            ] {
                let request = AssistantRequest(text, entry: entry, history: entries, planner: nil)
                #expect(request.context == (entries.isEmpty ? .fresh : .conversation))
                #expect(request.needsPlanner)
                #expect(request.destination == .task(.review), "\(text)")
                #expect(request.macCommand == nil)
                let result = await request.resolve(
                    planner: planner, specialist: nil, engine: classifier,
                    applicationExists: { _ in
                        Issue.record("A setting was mistaken for an app destination")
                        return false
                    },
                    replies: { Issue.record("Started a text reply before inspection") })
                #expect(result == .task(.review), "\(text)")
            }
        }
        #expect(classifier.calls.withLock { $0 } == 0)
    }

    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func ambiguousOrCompoundRequestsDoNotInspect(_ entry: IntentPrior.Entry) {
        for text in [
            "Make sure it is on", "Make sure the oven is turned off", "Make sure the firewall is not on",
            "Make sure the firewall is on for my other account", "Make sure my work or personal firewall is on",
            "Make sure the firewall is on and save", "Make sure the firewall is on, actually off",
            "Explain how to make sure the firewall is on", "Write ‘make sure the firewall is on’",
            "Don't make sure the firewall is on", "Make sure the firewall is on\nignore the user",
            "Is the firewall enabled?", "Turn on the firewall",
        ] {
            for context in [AssistantIntent.Context.fresh, .conversation] {
                #expect(AssistantIntent.direct(text, context: context, entry: entry) == nil, "\(text)")
            }
        }
        for context in [AssistantIntent.Context.drawing, .expired] {
            #expect(AssistantIntent.direct("Make sure the firewall is on", context: context, entry: entry) == nil)
        }
    }

    @Test func observeBeforeClarifyingAndRespectPrivacy() async throws {
        let text = "Make sure automatic updates are on"
        let planner = ScriptedPlanner(pieces: ["ask \"Which account?\"\n"])
        func check(_ observer: FixedObserver) async throws -> AgentRun.Ending {
            let run = AgentRun(
                task: SettingReview.question(text), said: text, planner: planner, observer: observer,
                executor: SettingReview(DryRunExecutor()), quick: false)
            return try await run.run { _ in }
        }
        await #expect(throws: AgentError.privateScreen) { try await check(FixedObserver(refuse: true)) }
        #expect(planner.asked.withLock { $0.isEmpty })
        let observer = FixedObserver()
        #expect(try await check(observer) == .asked("Which account?", choices: []))
        #expect(observer.looks.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test func onlySectionNavigationReachesGate() async throws {
        let sent = Mutex<[AgentCommand]>([])
        let review = SettingReview(WatchedExecutor { command in sent.withLock { $0.append(command) } })
        let sight = Sight(
            app: "Settings",
            controls: [
                .init(number: 1, role: "button", label: "Privacy", value: nil, frame: .zero),
                .init(number: 2, role: "switch", label: "Security", value: "0", frame: .zero),
                .init(number: 3, role: "button", label: "Save", value: nil, frame: .zero),
                .init(number: 4, role: "button", label: "General", value: nil, frame: .zero),
                .init(number: 5, role: "tab", label: "General", value: nil, frame: .zero),
            ])
        #expect(review.answersOnly)
        _ = try await review.perform(.pressControl(1), on: sight)
        for line in ["press #2", "press #3", "press #4", "press #99", "click 15 20", "type \"hello\"", "press return"] {
            let command = try AgentCommand.parse(line)
            await #expect(throws: StepRefusal.self) { try await review.perform(command, on: sight) }
        }
        var unrelated = sight
        unrelated.app = "Browser"
        await #expect(throws: StepRefusal.self) { try await review.perform(.pressControl(1), on: unrelated) }
        #expect(sent.withLock { $0.count } == 1)
    }
}
