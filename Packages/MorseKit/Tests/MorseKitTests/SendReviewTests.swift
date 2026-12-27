import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

@Suite struct SendReviewTests {
    private final class Composer: CommandExecutor, DraftDestination, TargetReader {
        let isLive = true
        let attempts = Mutex<[SendReview.Draft]>([])
        let current: Mutex<SendReview.Draft?>
        let sight: Sight
        let uncertain: Bool

        init(_ app: String = "Mail", uncertain: Bool = false) {
            self.uncertain = uncertain
            let box = CGRect(x: 0, y: 0, width: 100, height: 100)
            let button = AppControl(number: 1, role: "button", label: "Send", value: nil, frame: box)
            sight = Sight(
                app: app, pid: 42, window: "Compose", windowFrame: box,
                picture: .init(jpeg: Data(), geometry: .init(pixels: box.size, display: box)), controls: [button])
            current = Mutex(
                SendReview.Draft(
                    app: app, account: "me@example.com", recipients: "ana@example.com",
                    subject: app == "Mail" ? "Lunch" : nil, body: "Friday at noon works.", attachments: "None",
                    window: .init(pid: 42, id: 7, bounds: box), button: button))
        }

        func hit(at point: CGPoint) async -> ScreenReader.Hit? {
            .init(role: "AXButton", label: "Send", window: "Compose", pid: 42)
        }

        func focus(pid: Int32) async -> ScreenReader.Hit? {
            .init(role: "AXTextArea", label: "Message", window: "Compose", pid: pid)
        }

        func draft(for command: AgentCommand, on sight: Sight) async -> SendReview.Draft? {
            guard MacExecutor.sendButton(for: command, on: sight) != nil else { return nil }
            return current.withLock { $0 }
        }

        func submit(_ draft: SendReview.Draft, on sight: Sight) throws -> SendResult {
            LiveTrace.current?.delivery("attempt")
            attempts.withLock { $0.append(draft) }
            if uncertain { throw StepRefusal("lost the reply", inputPosted: true) }
            return .sent
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            Issue.record("A delivery reached the ordinary input driver")
            return "unexpected"
        }

        func run(_ line: String, trace: LiveTrace? = nil, answer: @escaping @Sendable (SendReview) -> Bool)
            async throws -> AgentRun.Ending
        {
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: self)
            let executor = GatedExecutor(self, gate: gate) { question in
                guard let review = question.review else { Issue.record("Unexpected countdown"); return false }
                return answer(review)
            }
            let planner = ScriptedPlanner(pieces: [line + "\npress #1\ndone \"sent\"\n"])
            let run = AgentRun(
                task: "reply and send it", planner: planner, observer: FixedObserver(sight),
                executor: executor, turns: 3, trace: trace)
            defer { #expect(planner.asked.withLock { $0.count } == 1) }
            return try await run.run { _ in }
        }
    }

    @Test(
        "Mail and Messages require a fresh review on every path",
        arguments: ["Mail", "Messages"],
        [
            "press #1", "click 5 5", "press return", "press cmd+return",
            "press ctrl+return", "press cmd+shift+d",
        ])
    func review(app: String, line: String) async throws {
        let composer = Composer(app)
        await #expect(throws: AgentError.stopped) { try await composer.run(line) { _ in false } }
        #expect(composer.attempts.withLock { $0.isEmpty })
        let result = try await composer.run(line) { review in
            #expect(review.draft.recipients == "ana@example.com")
            #expect(review.draft.body == "Friday at noon works.")
            #expect(composer.attempts.withLock { $0.isEmpty })
            return true
        }
        #expect(result == .done("Message sent."))
        #expect(composer.attempts.withLock { $0.count } == 1)
    }

    @Test(
        "An edit, a different account, a new target or an incomplete read invalidates consent",
        arguments: ["app", "account", "recipient", "subject", "body", "attachment", "window", "button", "missing"])
    func changes(field: String) async throws {
        let composer = Composer()
        let result = try await composer.run("press #1") { _ in
            composer.current.withLock { draft in
                switch field {
                case "app": draft?.app = "Messages"
                case "account": draft?.account = "work@example.com"
                case "recipient": draft?.recipients = "sam@example.com"
                case "subject": draft?.subject = "Tomorrow"
                case "body": draft?.body += " Or Thursday?"
                case "attachment": draft?.attachments = "note.txt"
                case "window": draft?.window.id = 9
                case "button": draft?.button = .init(number: 2, role: "button", label: "Send", value: nil, frame: .zero)
                default: draft = nil
                }
            }
            return true
        }
        #expect(result == .done(SendResult.changed.summary))
        #expect(composer.attempts.withLock { $0.isEmpty })
    }

    @Test(
        "Never ask about an unverifiable message or blindly replay compound input",
        arguments: ["press #1", "press return", #"type "hi\n""#, #"type "hi\t ""#, "double 5 5"])
    func manual(line: String) async throws {
        let composer = Composer()
        composer.current.withLock { $0 = nil }
        let result = try await composer.run(line) { _ in
            Issue.record("Asked without proof"); return true
        }
        #expect(result == .done(SendResult.manual.summary))
        #expect(composer.attempts.withLock { $0.isEmpty })
    }

    @Test("An uncertain acknowledgment ends the run and the trace records only the order of consent")
    func unknown() async throws {
        let composer = Composer(uncertain: true)
        let trace = LiveTrace(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: trace.url) }
        await #expect(throws: AgentError.sendUnknown) {
            try await composer.run("press cmd+return", trace: trace) { _ in true }
        }
        #expect(composer.attempts.withLock { $0.count } == 1)
        let events = trace.load().map(\.step).filter { ["review", "approved", "attempt"].contains($0) }
        #expect(events == ["review", "approved", "attempt"])
        let raw = try String(contentsOf: trace.url, encoding: .utf8)
        #expect(!raw.contains("example.com") && !raw.contains("Friday"))
    }
}
