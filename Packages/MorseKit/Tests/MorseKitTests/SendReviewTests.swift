import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseDo

@Suite struct SendReviewTests {
    final class Composer: CommandExecutor, DraftDestination, TargetReader {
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
            if let replies = RunReplies.current { try #require(replies.claimAttempt(app: draft.app)) }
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

extension SendReviewTests {
    @Test("Stopping before a press prevents it and stopping afterwards keeps recovery")
    func stopBoundary() {
        let early = RunReplies()
        #expect(early.stop() == nil)
        #expect(!early.claimAttempt(app: "Mail"))
        let late = RunReplies()
        #expect(late.claimAttempt(app: "Mail"))
        #expect(late.stop() == "Mail")
        #expect(!late.claimAttempt(app: "Mail"))
        #expect(SendReview.report("private planner text") == "done.")
    }

    @Test("A new draft or unreadable field blocks a multiline edit without a write", arguments: [true, false])
    func staleEdit(unreadable: Bool) async throws {
        let fake = FakeApp(textAreaNumber: 2, silent: unreadable ? [.value: 1] : [:])
        var sight = FakeApp.sight()
        sight.app = "Mail"
        let field = sight.controls[1]
        sight.controls[1] = .init(number: 2, role: "text area", label: field.label, value: nil, frame: field.frame)
        await #expect(throws: StepRefusal.self) {
            try await fake.executor.perform(.typeInto(2, "Hello,\nFriday works."), on: sight)
        }
        #expect(fake.posted.isEmpty)
    }

    @Test("A multiline draft is set once, with no Return or fallback", arguments: [true, false])
    func body(accepted: Bool) async throws {
        let fake = FakeApp(setting: accepted ? .late(0) : .refused, textAreaNumber: 3)
        var sight = FakeApp.sight()
        sight.app = "Mail"
        let field = sight.controls[2]
        sight.controls[2] = .init(number: 3, role: "text area", label: field.label, value: nil, frame: field.frame)
        let text = "Hi Ana,\nFriday works."
        let edit = AgentCommand.typeInto(3, text)
        if accepted {
            let result = try await fake.executor.perform(edit, on: sight)
            #expect(result == "set #3 to \(text.count) characters")
        } else {
            await #expect(throws: SendResult.unwritten) { try await fake.executor.perform(edit, on: sight) }
        }
        #expect(fake.posted == ["set " + text])
    }
}

extension SendReviewTests {
    @Test(
        "A browser composer cannot submit with focus keys, even with a permissive model",
        arguments: [true, false])
    func browserKeys(model: Bool) async throws {
        let fake = FakeApp()
        let sight = Sight(app: "Safari", pid: 42, window: "Priya", partial: true)
        for (role, label, keys) in [
            ("AXButton", "", ["press return", "press space", #"type " ""#]),
            ("AXButton", "Submit", ["press space", #"type " ""#]),
            ("AXTextField", "Type here", ["press return", #"type "ok\n""#]),
        ] {
            let focus = ScreenReader.Hit(role: role, label: label, window: "", pid: 42)
            let gate = SafetyGate(
                decisions: Decisions(model: model ? RiskModel([1, 0, 0, 0, 0]) : nil),
                targets: FakeTargets(hits: { _ in nil }, focused: focus))
            let executor = GatedExecutor(fake.executor.inner, gate: gate) { _ in
                Issue.record("Timed approval"); return true
            }
            for line in keys {
                await #expect(throws: SendResult.manual) {
                    try await executor.perform(AgentCommand.parse(line), on: sight)
                }
            }
        }
        #expect(fake.posted.isEmpty)
    }

    @Test("A disappearing delivery link is refused on the first hit", arguments: ["Send this message", "Deliver"])
    func questionLink(label: String) async throws {
        let fake = FakeApp()
        let hits = Mutex(0)
        let reader = FakeTargets(hits: { _ in
            guard
                hits.withLock({
                    $0 += 1; return $0
                }) == 1
            else { return nil }
            return ScreenReader.Hit(role: "AXLink", label: label, window: "Chat", pid: 42)
        })
        var executor = GatedExecutor(
            fake.executor.inner, gate: SafetyGate(decisions: Decisions(model: nil), targets: reader)
        ) { _ in
            Issue.record("Timed a Send link"); return true
        }
        executor.answersOnly = true
        await #expect(throws: StepRefusal.self) {
            try await executor.perform(.click(PixelPoint(1, 1), button: .left, count: 1), on: AgentFixtures.observation)
        }
        #expect(hits.withLock { $0 } == 1 && fake.posted.isEmpty)
    }
}
