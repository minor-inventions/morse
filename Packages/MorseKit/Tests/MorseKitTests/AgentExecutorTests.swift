import CoreGraphics
import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

/// Input that's written down instead of posted.
private final class RecordedInput: InputDriver, Sendable {
    let calls = Mutex<[String]>([])

    private func note(_ call: String) { calls.withLock { $0.append(call) } }

    func move(to point: CGPoint) async throws { note("move \(point.x),\(point.y)") }
    func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        note("click \(point.x),\(point.y) \(button.rawValue) \(count)")
    }
    func drag(from start: CGPoint, to end: CGPoint) async throws {
        note("drag \(start.x),\(start.y) \(end.x),\(end.y)")
    }
    func scroll(at point: CGPoint, dx: Int, dy: Int) async throws { note("scroll \(point.x),\(point.y) \(dx) \(dy)") }
    func type(_ text: String, pid: Int32?) async throws { note("type \(text) to \(pid ?? -1)") }
    func press(_ chord: KeyChord, pid: Int32?) async throws { note("press \(chord.written) to \(pid ?? -1)") }
}

private final class RecordedControls: ControlActing, Sendable {
    let calls = Mutex<[String]>([])
    let presses: Bool
    let sets: Bool
    let selects: Bool
    let holds: Bool

    init(presses: Bool = true, sets: Bool = true, selects: Bool = false, holds: Bool = false) {
        self.presses = presses
        self.sets = sets
        self.selects = selects
        self.holds = holds
    }

    func press(_ number: Int, in observation: Sight) async throws -> Bool {
        calls.withLock { $0.append("press #\(number)") }
        return presses
    }

    func focus(_ number: Int, in observation: Sight) async throws {
        calls.withLock { $0.append("focus #\(number)") }
    }

    func set(_ number: Int, to text: String, in observation: Sight) async throws -> SetOutcome {
        calls.withLock { $0.append("set #\(number) \(text)") }
        return sets ? .kept : .refused
    }

    func selectAll(_ number: Int, in observation: Sight) async throws -> Bool {
        calls.withLock { $0.append("select all #\(number)") }
        return selects
    }

    func readyForTyping(_ number: Int, in observation: Sight) async throws -> Bool {
        Issue.record("Drive mode should not use the Background field check")
        return false
    }

    func holds(_ number: Int, _ text: String, in observation: Sight) async throws -> Bool {
        calls.withLock { $0.append("read #\(number)") }
        return holds
    }
}

final class FakeWorkspace: Workspace, Sendable {
    let opened = Mutex<[String]>([])
    let apps: [String: URL]

    let inventory: [InstalledApp]

    init(apps: [String: URL] = [:], inventory: [InstalledApp]? = nil) {
        self.apps = apps
        self.inventory = inventory ?? apps.values.map { InstalledApp(url: $0, info: [:]) }
    }

    func installedApps() async -> [InstalledApp] { inventory }

    func open(_ url: URL) async throws { opened.withLock { $0.append(url.absoluteString) } }
    func application(named name: String) async -> URL? { apps[name.lowercased()] }
    func openClaudeCode(in app: URL) async throws { opened.withLock { $0.append(app.path + " (Code)") } }
    func launch(_ app: URL) async throws { opened.withLock { $0.append(app.path) } }
}

/// The window list: by default one window of the app worked in, filling the display.
private struct FakeWindows: WindowFinder {
    var windows = [CuaWindowRef(pid: 42, id: 1, bounds: CGRect(x: 0, y: 0, width: 2000, height: 1000))]
    /// Above the ordinary windows: menus, the Dock, panels.
    var above: [CuaWindowRef] = []

    func window(at point: CGPoint) -> CuaWindowRef? { windows.first { $0.bounds.contains(point) } }
    func topmost(at point: CGPoint) -> CuaWindowRef? {
        above.first { $0.bounds.contains(point) } ?? window(at: point)
    }
    func front(of pid: Int32) -> CuaWindowRef? { windows.first { $0.pid == pid } }
}

/// What has focus where keys go.
private struct FocusTargets: TargetReader {
    var focused: ScreenReader.Hit?

    func hit(at point: CGPoint) async -> ScreenReader.Hit? { nil }
    func focus(pid: Int32) async -> ScreenReader.Hit? { focused }
}

private let geometry = FrameGeometry(
    pixels: CGSize(width: 1000, height: 500), display: CGRect(x: 0, y: 0, width: 2000, height: 1000))
private let field = AppControl(
    number: 2, role: "text field", label: "To", value: nil, frame: CGRect(x: 100, y: 40, width: 200, height: 20))
private let filled = AppControl(
    number: 5, role: "text field", label: "Subject", value: "Hi", frame: CGRect(x: 100, y: 80, width: 200, height: 20))
private let password = AppControl(
    number: 6, role: "secure text field", label: nil, value: nil, frame: CGRect(x: 100, y: 120, width: 200, height: 20),
    secure: true)
private let link = AppControl(
    number: 7, role: "link", label: "Inbox", value: nil, frame: CGRect(x: 10, y: 200, width: 40, height: 10))

private func observation() -> Sight {
    Sight(
        app: "Mail", pid: 42, picture: Sight.Picture(jpeg: Data(), geometry: geometry),
        controls: [field, filled, password, link])
}

@Suite struct AgentExecutorTests {
    private func executor(
        _ input: RecordedInput, controls: RecordedControls = RecordedControls(),
        workspace: FakeWorkspace = FakeWorkspace(), windows: FakeWindows = FakeWindows(),
        focused: ScreenReader.Hit? = nil, front: Int32? = 42,
        prompted: @escaping @Sendable () -> Bool = { false },
        pause: @escaping @Sendable () async throws -> Void = {}
    ) -> MacExecutor {
        MacExecutor(
            input: input, opener: Opener(workspace: workspace), controls: controls, windows: windows,
            targets: FocusTargets(focused: focused), front: { front }, prompted: prompted, pause: pause, say: { _ in })
    }

    @Test("Nothing lands on a private window, in a password field, or (in Drive mode) in an app behind")
    func refusals() async throws {
        let input = RecordedInput()
        var vault = FakeWindows()
        vault.windows.insert(
            CuaWindowRef(pid: 7, id: 2, bounds: CGRect(x: 0, y: 0, width: 500, height: 500), isPrivate: true), at: 0)
        await #expect(throws: StepRefusal("that point is on a password manager or on Morse: the user does that")) {
            _ = try await executor(input, windows: vault).perform(
                .click(PixelPoint(10, 10), button: .left, count: 1), on: observation())
        }
        await #expect(throws: StepRefusal("#6 is a password field: the user types those")) {
            _ = try await executor(input).perform(.focus(6), on: observation())
        }
        let secret = ScreenReader.Hit(role: "AXSecureTextField", label: "", window: "Sign in", pid: 42)
        await #expect(throws: StepRefusal("a password field has focus: the user types those")) {
            _ = try await executor(input, focused: secret).perform(.type("hunter2"), on: observation())
        }
        await #expect(throws: StepRefusal("in Drive mode keys go to the app in front, and Mail isn't")) {
            _ = try await executor(input, front: 7).perform(.type("hi"), on: observation())
        }
        // Into a field by number, it took focus first.
        await #expect(
            throws: StepRefusal(
                "in Drive mode keys go to the app in front, and Mail isn't "
                    + "(the focus or selection already changed in #2)", inputPosted: true, selectionOnly: true)
        ) {
            _ = try await executor(input, front: 7).perform(.typeInto(2, "hi"), on: observation())
        }
        // A control that won't take a press isn't clicked through another app's window.
        var covered = FakeWindows()
        covered.windows.insert(
            CuaWindowRef(pid: 9, id: 3, bounds: CGRect(x: 0, y: 150, width: 100, height: 100)), at: 0)
        await #expect(throws: StepRefusal("#7 doesn't take a press, and another window covers it")) {
            _ = try await executor(input, controls: RecordedControls(presses: false), windows: covered)
                .perform(.pressControl(7), on: observation())
        }
        await #expect(throws: StepRefusal("#7 isn't a text field: press it, or type into a field")) {
            _ = try await executor(input).perform(.typeInto(7, " "), on: observation())
        }
        await #expect(throws: StepRefusal("there's no window at that point")) {
            _ = try await executor(input, windows: FakeWindows(windows: []))
                .perform(.click(PixelPoint(10, 10), button: .left, count: 1), on: observation())
        }
        // Drive's real input lands on whatever is on top: a private panel over the app refuses it.
        var panel = FakeWindows()
        panel.above = [CuaWindowRef(pid: 7, id: 4, bounds: CGRect(x: 0, y: 0, width: 50, height: 50), isPrivate: true)]
        await #expect(throws: StepRefusal("that point is on a password manager or on Morse: the user does that")) {
            _ = try await executor(input, windows: panel)
                .perform(.click(PixelPoint(10, 10), button: .left, count: 1), on: observation())
        }
        // So does a menu on top of a control that won't take a press: its click would land there.
        var menu = FakeWindows()
        menu.above = [CuaWindowRef(pid: 8, id: 5, bounds: CGRect(x: 0, y: 150, width: 100, height: 100))]
        await #expect(throws: StepRefusal("#7 doesn't take a press, and another window covers it")) {
            _ = try await executor(input, controls: RecordedControls(presses: false), windows: menu)
                .perform(.pressControl(7), on: observation())
        }
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("While macOS shows a prompt, every step that acts ends the run with nothing sent; the rest still work")
    func systemPrompt() async throws {
        let input = RecordedInput()
        let controls = RecordedControls()
        let mac = executor(input, controls: controls, prompted: { true })
        let spot = PixelPoint(10, 10)
        let acting: [AgentCommand] = [
            .move(spot), .click(spot, button: .left, count: 1), .double(spot), .drag(from: spot, to: spot),
            .scroll(at: spot, dx: 0, dy: 3), .type("hi"), .press(KeyChord([], "return")), .pressControl(7), .focus(2),
            .typeInto(2, "hi"),
        ]
        for command in acting {
            await #expect(throws: AgentError.systemPrompt, "\(command.verb)") {
                _ = try await mac.perform(command, on: observation())
            }
        }
        #expect(controls.calls.withLock { $0 }.isEmpty)
        _ = try await mac.perform(.done("Stopped there"), on: observation())
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("A prompt that comes up during a step stops its next input")
    func systemPromptMidStep() async throws {
        let input = RecordedInput()
        let controls = RecordedControls(presses: false)
        let calls: @Sendable () -> Bool = { !controls.calls.withLock { $0 }.isEmpty }
        let mac = executor(input, controls: controls, prompted: calls)
        // The press brought it up: no click follows.
        await #expect(throws: AgentError.systemPrompt) {
            _ = try await mac.perform(.pressControl(7), on: observation())
        }
        controls.calls.withLock { $0 = [] }
        // Taking focus did: nothing is typed.
        await #expect(throws: AgentError.systemPrompt) {
            _ = try await mac.perform(.typeInto(2, "hi"), on: observation())
        }
        #expect(controls.calls.withLock { $0 } == ["focus #2"])
        // Replacing a field's text: what follows the set, or the focus, is not sent.
        for sent in [["set #5 Hello"], ["set #5 Hello", "focus #5", "read #5"]] {
            let filling = RecordedControls(sets: false)
            let mac = executor(
                input, controls: filling, prompted: { filling.calls.withLock { $0.count } >= sent.count })
            await #expect(throws: AgentError.systemPrompt) {
                _ = try await mac.perform(.typeInto(5, "Hello"), on: observation())
            }
            #expect(filling.calls.withLock { $0 } == sent)
        }
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("A change to the request while a prompt is up isn't lost: the run looks again with it")
    func systemPromptCorrected() async throws {
        let replies = RunReplies()
        let mac = executor(RecordedInput(), prompted: { true }, pause: { _ = replies.submit("the other window") })
        await #expect(throws: StepRefusal("the user changed the request")) {
            _ = try await RunReplies.$current.withValue(replies) {
                try await mac.perform(.type("hi"), on: observation())
            }
        }
    }

    @Test("A prompt that goes by itself drops the step for a fresh look, not the run")
    func systemPromptGone() async throws {
        let input = RecordedInput()
        let looks = Mutex(0)
        let mac = executor(
            input,
            prompted: {
                looks.withLock {
                    $0 += 1
                    return $0 < 4
                }
            })
        await #expect(throws: StepRefusal("a macOS prompt was in the way and has gone: look again")) {
            _ = try await mac.perform(.type("hi"), on: observation())
        }
        #expect(input.calls.withLock { $0 }.isEmpty)
    }

    @Test("Pointer commands land on the screen point under the planner's pixel; keys go to the app worked in")
    func pointer() async throws {
        let input = RecordedInput()
        let run = executor(input)
        _ = try await run.perform(.click(PixelPoint(100, 50), button: .right, count: 1), on: observation())
        _ = try await run.perform(.double(PixelPoint(10, 10)), on: observation())
        _ = try await run.perform(.drag(from: PixelPoint(0, 0), to: PixelPoint(500, 250)), on: observation())
        _ = try await run.perform(.scroll(at: PixelPoint(500, 250), dx: 0, dy: 4), on: observation())
        _ = try await run.perform(.type("hi"), on: observation())
        _ = try await run.perform(.press(KeyChord([.command], "l")), on: observation())
        #expect(
            input.calls.withLock { $0 } == [
                "click 200.0,100.0 right 1", "click 20.0,20.0 left 2", "drag 0.0,0.0 1000.0,500.0",
                "scroll 1000.0,500.0 0 4", "type hi to 42", "press cmd+l to 42",
            ])
        await #expect(throws: StepRefusal("that point is outside the picture")) {
            _ = try await run.perform(.click(PixelPoint(1000, 10), button: .left, count: 1), on: observation())
        }
    }

    @Test("#N goes through Accessibility; a control that won't take a press is clicked in its middle")
    func controls() async throws {
        let input = RecordedInput()
        let pressing = RecordedControls()
        _ = try await executor(input, controls: pressing).perform(.pressControl(7), on: observation())
        #expect(pressing.calls.withLock { $0 } == ["press #7"] && input.calls.withLock { $0 }.isEmpty)
        let stubborn = RecordedControls(presses: false)
        _ = try await executor(input, controls: stubborn).perform(.pressControl(7), on: observation())
        #expect(input.calls.withLock { $0 } == ["click 30.0,205.0 left 1"])
        await #expect(throws: StepRefusal("there's no control #9")) {
            _ = try await executor(input).perform(.pressControl(9), on: observation())
        }
    }

    @Test("Typing into a field: an empty one gets real keys, a full one is set whole, a password field never")
    func typeInto() async throws {
        let input = RecordedInput()
        let controls = RecordedControls()
        _ = try await executor(input, controls: controls).perform(.typeInto(2, "sam@example.com"), on: observation())
        _ = try await executor(input, controls: controls).perform(.typeInto(5, "Lunch"), on: observation())
        #expect(controls.calls.withLock { $0 } == ["focus #2", "set #5 Lunch"])
        #expect(input.calls.withLock { $0 } == ["type sam@example.com to 42"])

        let refusing = RecordedControls(sets: false)
        let keys = RecordedInput()
        _ = try await executor(keys, controls: refusing).perform(.typeInto(5, "Lunch"), on: observation())
        #expect(refusing.calls.withLock { $0 } == ["set #5 Lunch", "focus #5", "read #5", "select all #5"])
        #expect(keys.calls.withLock { $0 } == ["press cmd+a to 42", "type Lunch to 42"])
        // Selected through Accessibility, which works behind other windows, where ⌘A doesn't.
        let selecting = RecordedControls(sets: false, selects: true)
        let typed = RecordedInput()
        _ = try await executor(typed, controls: selecting).perform(.typeInto(5, "Lunch"), on: observation())
        #expect(selecting.calls.withLock { $0 } == ["set #5 Lunch", "focus #5", "read #5", "select all #5"])
        #expect(typed.calls.withLock { $0 } == ["type Lunch to 42"])
        // A set that landed after its check: typing the same text again would blank the field.
        let late = RecordedControls(sets: false, holds: true)
        let untouched = RecordedInput()
        let effect = try await executor(untouched, controls: late).perform(.typeInto(5, "Lunch"), on: observation())
        #expect(effect == "set #5 to 5 characters" && untouched.calls.withLock { $0 }.isEmpty)

        await #expect(throws: StepRefusal("#6 is a password field: the user types those")) {
            _ = try await executor(input, controls: controls).perform(.typeInto(6, "hunter2"), on: observation())
        }
    }

    @Test("A set value is read again until it shows: Chrome takes one a few milliseconds late")
    func settles() async throws {
        var reads = ["Hi Sam", "Hi Sam", "C U"]
        let landed = try await AccessibilityControls.settles("C U", tries: 5, every: .zero) {
            reads.isEmpty ? nil : reads.removeFirst()
        }
        #expect(landed && reads.isEmpty)
        var count = 0
        let stale = try await AccessibilityControls.settles("C U", tries: 5, every: .zero) {
            count += 1
            return "Hi Sam"
        }
        #expect(!stale && count == 5)
    }

    @Test("Opening checks for a live composer at each step")
    @MainActor func activation() {
        let composing = Mutex(false)
        let workspace = MacWorkspace { direct in direct || !composing.withLock { $0 } }
        #expect(workspace.configuration().activates)
        composing.withLock { $0 = true }
        QuickCommand.$opening.withValue(true) {
            #expect(workspace.configuration().activates)
        }
        #expect(!workspace.configuration().activates)
        composing.withLock { $0 = false }
        #expect(workspace.configuration().activates)
    }

    @Test("open reaches web pages, mail drafts and installed apps, and refuses a path without touching it (W2-F3)")
    func open() async throws {
        let safari = URL(fileURLWithPath: "/Applications/Safari.app")
        let workspace = FakeWorkspace(apps: ["safari": safari])
        let opener = Opener(workspace: workspace)
        #expect(try await opener.open(.web(URL(string: "https://mail.google.com")!)).contains("mail.google.com"))
        _ = try await opener.open(.mail(URL(string: "mailto:sam@example.com?subject=Hi")!))
        #expect(try await opener.open(.app("Safari.app")) == "opened Safari")
        for path in ["~/Downloads/x.command", "/bin/sh", "./run", "Downloads/notes", "file:report"] {
            await #expect(throws: StepRefusal.self, "\(path)") { _ = try await opener.open(.app(path)) }
        }
        await #expect(throws: StepRefusal("there's no app named Gmail; for a website, open its address")) {
            _ = try await opener.open(.app("Gmail"))
        }
        #expect(
            workspace.opened.withLock { $0 } == [
                "https://mail.google.com", "mailto:sam@example.com?subject=Hi", "/Applications/Safari.app",
            ])
    }

    @Test("Text is typed in chunks a key event can carry, with returns and tabs as keys")
    func pieces() {
        #expect(DriveInput.pieces("on my way\n") == [.text("on my way"), .key("return")])
        #expect(DriveInput.pieces("a\tb") == [.text("a"), .key("tab"), .text("b")])
        let long = String(repeating: "x", count: 45)
        #expect(DriveInput.pieces(long).map { if case .text(let t) = $0 { t.count } else { 0 } } == [20, 20, 5])
        #expect(DriveInput.pieces(long, longest: 2000) == [.text(long)])
        #expect(DriveInput.pieces("").isEmpty)
    }

    @Test("Background mode clicks in the window under the point, converted into the driver's picture of it")
    func background() {
        let frame = CuaFrame(
            bounds: CGRect(x: 100, y: 50, width: 800, height: 600), pixels: CGSize(width: 1568, height: 1176))
        #expect(frame.pixel(CGPoint(x: 100, y: 50)) == CGPoint(x: 0, y: 0))
        #expect(frame.pixel(CGPoint(x: 500, y: 350)) == CGPoint(x: 784, y: 588))
        #expect(frame.pixel(CGPoint(x: 900, y: 50)) == nil)

        func window(
            _ pid: Int32, _ id: Int, _ rect: CGRect, layer: Int = 0, alpha: Double = 1, sharing: Int = 1
        ) -> [String: Any] {
            [
                "kCGWindowLayer": layer, "kCGWindowOwnerPID": NSNumber(value: pid), "kCGWindowNumber": id,
                "kCGWindowBounds": rect.dictionaryRepresentation as NSDictionary, "kCGWindowAlpha": alpha,
                "kCGWindowSharingState": sharing,
            ]
        }
        let list = [
            window(1, 10, CGRect(x: 0, y: 0, width: 2000, height: 30), layer: 25),  // the menu bar
            window(99, 16, CGRect(x: 0, y: 900, width: 520, height: 64), layer: 25, sharing: 0),  // the capsule
            window(99, 11, CGRect(x: 0, y: 0, width: 400, height: 400)),  // Morse's own
            window(5, 14, CGRect(x: 0, y: 0, width: 600, height: 600), alpha: 0),  // a clear helper window
            window(5, 15, CGRect(x: 10, y: 10, width: 1, height: 1)),  // an empty one
            window(7, 12, CGRect(x: 0, y: 0, width: 1000, height: 800)),
            window(8, 13, CGRect(x: 0, y: 0, width: 2000, height: 1000)),
        ]
        #expect(MacWindows.window(at: CGPoint(x: 10, y: 10), in: list, ours: 99)?.id == 12)
        #expect(MacWindows.window(at: CGPoint(x: 1500, y: 900), in: list, ours: 99)?.id == 13)
        #expect(MacWindows.window(at: CGPoint(x: 2500, y: 10), in: list, ours: 99) == nil)
        // An app's front window, for reading it ahead of the first click: never Morse's own.
        #expect(MacWindows.windows(in: list, ours: 99).map(\.id) == [12, 13])
        // Where Drive's real clicks land, Morse's own windows block as private, but for the
        // capsule, kept out of captures, which takes no clicks.
        let top = MacWindows.windows(in: list, ours: 99, anyLayer: true)
        #expect(top.map(\.id) == [10, 11, 12, 13])
        #expect(top.map(\.isPrivate) == [false, true, false, false])

        #expect(KeyChord([.shift, .command], "t").parts == ["cmd", "shift", "t"])
        #expect(KeyChord([], "return").parts == ["return"])
        let arguments = CuaWindowRef(pid: 7, id: 12, bounds: .zero).arguments(["x": 1])
        #expect(arguments["delivery_mode"] as? String == "background" && arguments["window_id"] as? Int == 12)
        #expect(arguments["post_action_wait"] as? String == "none" && arguments["pid"] as? Int32 == 7)
    }

    @Test("A driver refusal names its reason code only, never the text it was given")
    func refusalCode() {
        #expect(CuaWire.code(["code": "screenshot_context_missing"]) == "screenshot_context_missing")
        #expect(CuaWire.code(["error": ["code": "window_not_key"] as [String: Any]]) == "window_not_key")
        #expect(CuaWire.code(["code": "typed \"my secret\" into the field"]) == "error")
        #expect(CuaWire.code([:]) == "error")
    }
}
