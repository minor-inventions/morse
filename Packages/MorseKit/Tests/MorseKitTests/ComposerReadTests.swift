import ApplicationServices
import Foundation
import MorseDecide
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

@Suite struct ComposerReadTests {
    private static func handle(_ n: Int) -> AXUIElement { AXUIElementCreateApplication(1_000_000 + Int32(n)) }

    private func read(
        _ changes: [String: String] = [:], mail: Bool = true, focused: Bool = true,
        moved: Bool = false
    ) -> SendReview.Draft? {
        var values = [
            "From": "alex@example.com", "To": "priya@example.com", "Body": "Friday works.",
            "Attachments": "None",
        ]
        if mail {
            values["Cc"] = ""
            values["Bcc"] = ""
            values["Subject"] = "Lunch"
        }
        values.merge(changes) { _, value in value }
        let button = AppControl(number: 1, role: "button", label: "Send", value: nil, frame: .zero)
        let fields = values.sorted { $0.key < $1.key }
        let controls =
            [button]
            + fields.enumerated().map { i, field in
                AppControl(number: i + 2, role: "text field", label: field.key, value: nil, frame: .zero)
            }
        let original = AppControls.Handles()
        let fresh = AppControls.Handles()
        for control in controls {
            original.keep(Self.handle(control.number), as: control.number, pid: 42)
            fresh.keep(Self.handle(moved && control.label == "To" ? 99 : control.number), as: control.number, pid: 42)
        }
        let calls = AccessibilityCalls(
            kind: { _ in (kAXTextFieldRole, false) }, focused: { _ in focused },
            value: { element, key in
                guard key == kAXValueAttribute,
                    let index = fields.indices.first(where: {
                        CFEqual(element, Self.handle($0 + 2))
                    })
                else { return nil }
                return fields[index].value as CFString
            })
        return MacExecutor.readDraft(
            for: .press(KeyChord([], "return")),
            bundle: mail ? "com.apple.mail" : "com.apple.MobileSMS", window: .init(pid: 42, id: 7, bounds: .zero),
            button: button, controls: controls, handles: original, fresh: fresh, calls: calls)
    }

    @Test("A display name, hidden attachment or replaced control cannot identify a message", arguments: [true, false])
    func identity(mail: Bool) throws {
        let draft = try #require(read(mail: mail))
        #expect(draft.recipients == "priya@example.com")
        #expect(read(["To": "Priya"], mail: mail) == nil)
        #expect(read(["From": "Alex"], mail: mail) == nil)
        #expect(read(["To": "priya@example.com, Priya"], mail: mail) == nil)
        #expect(read(["To": "priya@work.example"], mail: mail) != draft)
        #expect(read(["Attachments": "1"], mail: mail) == nil)
        #expect(read(["Body": "clipped…"], mail: mail) == nil)
        #expect(read(mail: mail, focused: false) == nil)
        #expect(read(mail: mail, moved: true) == nil)
        #expect((read(["To": "+12125550100"], mail: mail) != nil) == !mail)
        if mail {
            #expect(read(["Bcc": "Priya"]) == nil)
            #expect(read(["Cc": "Priya"]) == nil)
            #expect(read(["Cc": "priya@example.com"]) != draft)
        }
    }

    @Test("One injected native press records an attempt without claiming delivery", arguments: [true, false])
    func native(acknowledged: Bool) throws {
        let draft = try #require(read())
        let presses = Mutex(0)
        let calls = AccessibilityCalls(perform: { element, action in
            #expect(action == kAXPressAction && CFEqual(element, Self.handle(1)))
            presses.withLock { $0 += 1 }
            return acknowledged ? .success : .cannotComplete
        })
        let replies = RunReplies()
        let trace = LiveTrace(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: trace.url) }
        let result = try RunReplies.$current.withValue(replies) {
            try LiveTrace.$current.withValue(trace) {
                try MacExecutor.pressSend(Self.handle(1), draft: draft, calls: calls)
            }
        }
        #expect(result == .unknown)
        #expect(presses.withLock { $0 } == 1)
        #expect(replies.attempted == "Mail")
        #expect(trace.load().map(\.step) == ["attempt"])
    }

    @Test(
        "Drive has no verified destination and never reaches the keyboard or pointer",
        arguments: ["press #1", "press return", "press cmd+return", "press cmd+shift+d"])
    func drive(line: String) async throws {
        let fake = FakeApp()
        let mac = MacExecutor(input: fake, windows: fake, targets: fake, prompted: { false }, say: { _ in })
        let executor = GatedExecutor(mac, gate: SafetyGate(decisions: Decisions(model: nil), targets: fake)) { _ in
            Issue.record("No timed approval")
            return true
        }
        let button = AppControl(number: 1, role: "button", label: "Send", value: nil, frame: .zero)
        let sight = Sight(app: "Mail", pid: 42, controls: [button])
        await #expect(throws: SendResult.manual) {
            try await executor.perform(AgentCommand.parse(line), on: sight)
        }
    }
}

extension ComposerReadTests {
    @Test("Incomplete browser mail and ambiguous links cannot use a countdown")
    func browser() async throws {
        let fake = FakeApp()
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: fake)
        let links = ["Send this message", "Submit reply", "Resend"].enumerated().map { index, text in
            AppControl(number: index + 1, role: "link", label: text, value: nil, frame: .zero)
        }
        var sight = Sight(
            app: "Safari", pid: 42, window: "Test Mail",
            picture: .init(jpeg: Data(), geometry: AgentFixtures.geometry), partial: true)
        #expect(await gate.check(.click(PixelPoint(1, 1), button: .left, count: 1), on: sight) == .review)
        sight.controls = links
        let mac = MacExecutor(input: fake, windows: fake, targets: fake, prompted: { false }, say: { _ in })
        var readOnly = GatedExecutor(mac, gate: gate) { _ in
            Issue.record("Timed a send"); return true
        }
        readOnly.answersOnly = true
        for link in links {
            #expect(await gate.check(.pressControl(link.number), on: sight) == .review)
            await #expect(throws: StepRefusal.self) {
                try await readOnly.perform(.pressControl(link.number), on: sight)
            }
        }
    }

    @Test("A multiline Notes edit still goes through ordinary checks")
    func editing() async {
        let gate = SafetyGate(decisions: Decisions(model: nil), targets: FakeApp())
        let notes = Sight(
            app: "Notes",
            controls: [
                .init(
                    number: 1, role: "text area", label: "Body",
                    value: "Old text", frame: .zero)
            ])
        guard case .confirm = await gate.check(.typeInto(1, "one\ntwo"), on: notes) else {
            Issue.record("Expected ordinary replacement confirmation")
            return
        }
    }
}
