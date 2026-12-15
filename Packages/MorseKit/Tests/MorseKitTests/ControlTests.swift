import Foundation
import MorseControl
import Testing

@Suite("Mac control")
struct ControlTests {
    @Test("A requested action must match the whole control name")
    func exact() {
        let save = ControlTarget(id: 1, name: "Save", role: .button)
        #expect(ControlCommand.press("Save As").resolve(in: [save]) == .missing)
        #expect(ControlCommand.press("save button").resolve(in: [save]) == .ready(.press(save)))
    }
}
extension ControlTests {
    @Test("Speech punctuation and instructions after typing preserve the intended text")
    func parsing() {
        #expect(
            ControlCommand.parse("Please open Notes, then click the New Note button.") == [
                .open("Notes"), .press("New Note button"),
            ])
        #expect(ControlCommand.parse("Turn on Smart quotes.") == [.set("Smart quotes", true)])
        #expect(ControlCommand.parse("Type Meet at 3, then press return.") == [.type("Meet at 3, then press return.")])
        #expect(ControlCommand.parse("Scroll down then type Save As…") == [.scroll(.down), .type("Save As…")])
        #expect(ControlCommand.parse("How do I open Mail?") == nil)
        #expect(ControlCommand.parse("Open Mail then do something else") == nil)
        #expect(ControlCommand.parse("Open https://example.org") == nil)
    }

    @Test("A checkbox already on needs no press. Disabled, duplicate and unnamed targets stop")
    func ambiguity() {
        let box = ControlTarget(id: 8, name: "Smart quotes", role: .checkbox, checked: true)
        #expect(ControlCommand.set("Smart quotes", true).resolve(in: [box]) == .already("Already on · Smart quotes"))
        #expect(ControlCommand.set("Smart quotes", false).resolve(in: [box]) == .ready(.set(box, false)))
        #expect(ControlCommand.press("Smart quotes").resolve(in: [box, box]) == .ambiguous)
        #expect(
            ControlCommand.press("Done").resolve(in: [.init(id: 1, name: "Done", role: .button, enabled: false)])
                == .disabled)
        #expect(ControlCommand.type("hello").resolve(in: [box]) == .missing)
    }
}
@MainActor
private final class TestDesktop: ControlDesktop {
    var pid: Int32 = 27
    var id = UUID()
    var targets = [ControlTarget(id: 1, name: "Line numbers", role: .checkbox, checked: false)]
    var applied: [ControlStep] = []
    var result = ControlReceipt("Line numbers on", verified: true)

    func observe(_ scope: ControlRead, matching anchor: ControlAnchor) async throws -> ControlScene {
        ControlScene(
            window: id, pid: pid, app: "Editor Settings", targets: targets, applications: ["Notes", "Google Chrome"])
    }

    func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt {
        applied.append(step)
        return result
    }
}

extension ControlTests {
    @Test("Each approval belongs to exactly one request, on the same window and same control")
    @MainActor func review() async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Turn on line numbers")
        let review = try #require(session.review)
        #expect(desktop.applied.isEmpty)
        await session.approve(review.id)
        await session.approve(review.id)
        #expect(desktop.applied == [.set(desktop.targets[0], true)])
        #expect(session.state == .finished("Line numbers on"))

        await session.submit("Turn on line numbers")
        let stale = try #require(session.review)
        desktop.id = UUID()
        await session.approve(stale.id)
        #expect(session.state == .failed(.changed))
        #expect(desktop.applied.count == 1)
    }

    @Test("Stop, takeover or a correction tears up pending steps")
    @MainActor func correction() async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Turn on line numbers then new tab")
        let review = try #require(session.review)
        await session.submit("Zoom out")
        await session.approve(review.id)
        let correction = try #require(session.review)
        #expect(correction.step == .key(.zoomOut))
        session.stop()
        await session.approve(correction.id)
        #expect(desktop.applied.isEmpty)
        #expect(session.state == .ready)
    }

    @Test("An unverified change ends the chain instead of retrying")
    @MainActor func uncertain() async throws {
        let desktop = TestDesktop()
        desktop.result = ControlReceipt("Check the change in Editor", verified: false)
        let session = ControlSession(desktop: desktop)
        await session.submit("Turn on line numbers then new tab")
        let review = try #require(session.review)
        await session.approve(review.id)
        #expect(session.state == .uncertain("Check the change in Editor"))
        #expect(desktop.applied.count == 1)
        #expect(session.review == nil)
    }
}
extension ControlTests {
    @Test("A model sees only the approved task and offered labels. It can propose but never run a step")
    @MainActor func plan() async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Make my editor show the line I’m on")
        #expect(session.state == .failed(.unsupported))
        let planner = ControlPlanner(name: "Local") { input in
            #expect(input.contains("Line numbers"))
            #expect(!input.contains("pid"))
            return #"{"action":"check","target":1}"#
        }
        await session.plan(with: planner)
        let review = try #require(session.review)
        #expect(review.provider == "Local")
        #expect(review.step == .set(desktop.targets[0], true))
        #expect(desktop.applied.isEmpty)
        await session.approve(review.id)
        #expect(desktop.applied.count == 1)
        #expect(session.state == .finished("Line numbers on"))
    }

    @Test(
        "Untrusted output cannot invent an app, run code, impersonate confirmation or select an unknown ID",
        arguments: [
            #"{"action":"press","target":99}"#, #"{"action":"shell","text":"echo x"}"#,
            #"{"action":"open","text":"Notes"}"#, #"{"action":"click","x":21,"y":33}"#, "Done", "[]",
        ])
    @MainActor func invalidPlan(_ output: String) async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Show my code with numbers")
        await session.plan(with: ControlPlanner(name: "Test") { _ in output })
        #expect(desktop.applied.isEmpty)
        #expect(session.review == nil)
        #expect(session.state == .failed(.provider))
    }

    @Test("Stopping mid-plan discards even an uncancellable late response")
    @MainActor func lateResponse() async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Make it easier to read")
        let (started, signal) = AsyncStream.makeStream(of: Bool.self)
        let (answers, reply) = AsyncStream.makeStream(of: String.self)
        let plan = ControlPlanner(name: "Local") { _ in
            signal.yield(true)
            for await answer in answers { return answer }
            return ""
        }
        let task = Task { await session.plan(with: plan) }
        for await _ in started { break }
        session.stop()
        reply.yield(#"{"action":"check","target":1}"#)
        await task.value
        #expect(session.state == .ready)
        #expect(desktop.applied.isEmpty)
    }
}
extension ControlTests {
    @Test(
        "Questions, negative instructions and cancellations never ask a planner to act",
        arguments: [
            "How do I save a file?", "Where is Save?", "Don't delete it", "Stop", "Do not click Save",
            "Actually, leave that on", "Leave it alone", "Cancel", "Never mind",
        ])
    @MainActor func onlyRequests(_ input: String) async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit(input)
        await session.plan(
            with: ControlPlanner(name: "Never") { _ in
                Issue.record("Sent an information request or cancellation to the planner")
                return #"{"action":"check","target":1}"#
            })
        #expect(session.review == nil && desktop.applied.isEmpty)
    }

    @Test("Review the actual app name and refuse uninstalled apps before Run")
    @MainActor func application() async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("open notes")
        #expect(session.review?.step == .open("Notes"))
        await session.submit("Open Not")
        #expect(session.state == .failed(.appNotFound))
        await session.submit("Open Chrome")
        #expect(session.review?.step == .open("Google Chrome"))
    }

    @Test(
        "An unknown field or hidden action in a model answer invalidates the entire proposal",
        arguments: [
            #"{"action":"check","target":1,"clicks":4}"#, #"{"action":"check","target":1,"text":"Later"}"#,
            #"{"action":"key","key":"tab","target":1}"#, #"{"action":"scroll","direction":"up","shell":"foo"}"#,
        ])
    @MainActor func strictReply(_ response: String) async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Make my code easier to read")
        await session.plan(with: ControlPlanner(name: "Test") { _ in response })
        #expect(session.state == .failed(.provider))
    }

    @Test(
        "A sensitive button can be pointed out without an executable step",
        arguments: ["Send", "Delete Account", "Buy now", "Empty Trash", "Confirm payment", "Grant access"])
    @MainActor func handoff(_ label: String) async throws {
        let desktop = TestDesktop()
        desktop.targets = [.init(id: 1, name: label, role: .button)]
        let session = ControlSession(desktop: desktop)
        await session.submit("Click \(label)")
        #expect(session.state == .pointing(desktop.targets[0]))
        #expect(session.review == nil)
        await session.submit("Help me with this")
        await session.plan(with: ControlPlanner(name: "Test") { _ in #"{"action":"press","target":1}"# })
        #expect(session.review == nil)
        #expect(desktop.applied.isEmpty)
    }

    @Test(
        "A real on-device suggestion can only pick an offered step",
        .enabled(if: ProcessInfo.processInfo.environment["MORSE_CONTROL_DEVICE_MODEL"] == "1"))
    @MainActor func systemModel() async throws {
        let desktop = TestDesktop()
        desktop.targets.append(.init(id: 2, name: "Wrap Lines", role: .checkbox, checked: true))
        let session = ControlSession(desktop: desktop)
        let planner = try #require(ControlPlanner.onDevice)
        let tasks: [(String, ControlStep?)] = [
            ("I’d like to see which line I am on", .set(desktop.targets[0], true)),
            ("Stop wrapping long lines", .set(desktop.targets[1], false)),
            ("Make the text bigger here", .key(.zoomIn)),
            ("Give me a new browser tab please", .key(.newTab)),
            ("I want to order dinner", nil),
        ]
        for (input, step) in tasks {
            let start = ContinuousClock.now
            await session.submit(input)
            if session.review == nil { await session.plan(with: planner) }
            print("Control device \(input) → \(session.review?.step.title ?? "none") in \(start.duration(to: .now))")
            #expect(session.review?.step == step)
            #expect(desktop.applied.isEmpty)
        }
    }
}
extension ControlTests {
    @Test("Show me and do it stay bound to the original control and still wait for Run")
    @MainActor func followUp() async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit("Show me where to turn on line numbers")
        #expect(session.state == .pointing(desktop.targets[0]))
        #expect(session.canFollow)
        await session.submit("Do it.")
        let review = try #require(session.review)
        #expect(review.step == .set(desktop.targets[0], true))
        #expect(desktop.applied.isEmpty)
        desktop.id = UUID()
        await session.approve(review.id)
        #expect(session.state == .failed(.changed))
        #expect(desktop.applied.isEmpty)
        await session.submit("Show me line numbers")
        await session.submit("Click it")
        let second = try #require(session.review)
        await session.approve(second.id)
        #expect(desktop.applied == [.set(desktop.targets[0], true)])
    }

    @Test("An already enabled setting never changes to off after a show-me request")
    @MainActor func noReverse() async {
        let desktop = TestDesktop()
        desktop.targets = [.init(id: 1, name: "Line Numbers", role: .checkbox, checked: true)]
        let session = ControlSession(desktop: desktop)
        await session.submit("Show me where to turn on line numbers")
        #expect(!session.canFollow)
        await session.submit("Do it")
        #expect(session.review == nil)
    }

    @Test("Common conversational requests resolve locally without a model")
    func conversation() {
        #expect(ControlCommand.parse("Could you open a new tab?") == [.key(.newTab)])
        #expect(ControlCommand.parse("Make the text bigger") == [.key(.zoomIn)])
        #expect(ControlCommand.parse("Go to the next tab.") == [.key(.nextTab)])
        #expect(ControlCommand.parse("Scroll down a page") == [.scroll(.down)])
        #expect(ControlCommand.parse("Please turn Line Numbers on.") == [.set("Line Numbers", true)])
        #expect(
            ControlCommand.parse("Open Notes and then type Hello, World.") == [.open("Notes"), .type("Hello, World.")])
    }

    @Test("A failed local parse can opt into a bounded local suggestion with no provider call")
    @MainActor func localFallback() async throws {
        let session = ControlSession(desktop: TestDesktop())
        let local = ControlPlanner(name: "Local") { _ in #"{"action":"check","target":1}"# }
        await session.submit("Put numbers by the code", local: local)
        #expect(session.review?.provider == "Local")
        await session.submit("Open Notes", local: local)
        #expect(session.review?.provider == nil)
        await session.submit("How do I save this?", local: local)
        #expect(session.review == nil)
    }
}
extension ControlTests {
    @Test("A joined on or off in speech preserves pointing and never silently becomes a command")
    @MainActor func spokenBoundary() async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        let never = ControlPlanner(name: "Never") { _ in
            Issue.record("A visible setting was enough to resolve the pointing request")
            return #"{"action":"check","target":1}"#
        }
        await session.submit("show me where to turn online numbers", local: never)
        #expect(session.state == .pointing(desktop.targets[0]))
        #expect(session.canFollow)
        #expect(ControlCommand.parse("show me where to turn offline numbers") == [.showSetting("line numbers", false)])
        #expect(ControlCommand.parse("Type turn online numbers") == [.type("turn online numbers")])
        #expect(ControlCommand.parse("Click Online Numbers") == [.press("Online Numbers")])
    }

    @Test("A planner can point but cannot offer Run when the user only asked where")
    @MainActor func pointOnly() async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        let planner = ControlPlanner(name: "Local") { _ in #"{"action":"check","target":1}"# }
        await session.submit("Show me where to number each row", local: planner)
        #expect(session.state == .pointing(desktop.targets[0]))
        #expect(session.review == nil)
        #expect(desktop.applied.isEmpty)
    }

    @Test(
        "A share offer cannot disclose controls from another window in the same app",
        arguments: ["Make reading easier", "Click missing", "Show me a missing label"])
    @MainActor func consent(_ text: String) async {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        await session.submit(text)
        desktop.id = UUID()
        desktop.targets = [.init(id: 1, name: "Private project", role: .button)]
        await session.plan(
            with: ControlPlanner(name: "Cloud") { _ in
                Issue.record("Unexpected share after changing windows")
                return #"{"action":"stop"}"#
            })
        #expect(session.state == .failed(.changed))
        #expect(session.review == nil)
    }

    @Test(
        "An invalid text command can't be reinterpreted by either planner",
        arguments: [
            "Type Hello\nClick Save", "Insert Hello\u{202E}World", "Type " + String(repeating: "x", count: 4000),
        ])
    @MainActor func invalidText(_ text: String) async {
        let session = ControlSession(desktop: TestDesktop())
        let never = ControlPlanner(name: "Never") { _ in
            Issue.record("Invalid text reached the planner")
            return #"{"action":"stop"}"#
        }
        await session.submit(text, local: never)
        await session.plan(with: never)
        #expect(session.review == nil)
        #expect(session.request.isEmpty)
    }
}
extension ControlTests {
    @Test("Replacing a selection requires unchanged, unambiguous focus", arguments: [true, false])
    @MainActor func selection(extraFocus: Bool) async throws {
        let desktop = TestDesktop()
        let session = ControlSession(desktop: desktop)
        let selected = ControlTarget(
            id: 1, name: "Message", role: .field, focused: true,
            selection: NSRange(location: 2, length: 3))
        desktop.targets = [selected]
        await session.submit("Type Hello")
        let review = try #require(session.review)
        #expect(review.step.title == "Replace selection with “Hello”")
        let other = ControlTarget(
            id: extraFocus ? 2 : 1, name: extraFocus ? "Subject" : "Message", role: .field, focused: true,
            selection: NSRange(location: 5, length: 0))
        desktop.targets = extraFocus ? [selected, other] : [other]
        await session.approve(review.id)
        #expect(session.state == .failed(.changed))
        #expect(desktop.applied.isEmpty)
    }
}
