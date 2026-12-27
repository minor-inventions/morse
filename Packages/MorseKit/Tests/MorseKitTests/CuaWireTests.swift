import ApplicationServices
import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

/// Background mode's wire to Cua Driver, against a stand-in driver: a short Python script
/// speaking the same JSON-RPC over stdio, told how to misbehave.
@Suite struct CuaWireTests {
    /// How the stand-in behaves.
    enum Mode: String {
        case fine
        /// Answers `initialize` with another version.
        case old
        /// Never answers `initialize`.
        case slow
        /// Types the first text, then says the second was only partly typed. Scrolls down, not right.
        case partly
        /// Exits without answering a key press: the key may or may not have landed.
        case lost
        /// Waits for `release(_:)` before it answers `initialize`.
        case heldStart
        /// Waits for `release(_:)` before it answers its first tool call.
        case heldCall
        /// Waits for `release(_:)` before it answers its first scroll.
        case heldScroll
        /// Refuses keys and text that don't name their window. Its calls list the ones that do as `tool 7`.
        case unsure
    }

    /// The stand-in driver in a fresh folder, and the file it creates once it's running. It
    /// writes each tool it's called with, one per line, to `calls` in that folder, across launches.
    static func driver(_ mode: Mode) throws -> (CuaHelper, URL, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cua-wire-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let started = folder.appending(path: "started")
        let script = folder.appending(path: "cua-driver")
        let source = """
            #!/usr/bin/python3
            import json, os, sys, time
            mode, typed = "\(mode.rawValue)", 0
            def held():
                while not os.path.exists("\(folder.appending(path: "released").path)"):
                    time.sleep(0.005)
            open("\(started.path)", "w").close()
            while True:
                raw = sys.stdin.readline()
                if not raw:
                    break
                message = json.loads(raw)
                if "id" not in message:
                    continue
                result = {"structuredContent": {}}
                if message["method"] == "initialize":
                    if mode == "slow":
                        time.sleep(60)
                    if mode == "heldStart":
                        held()
                    version = "0.0.0" if mode == "old" else "\(CuaHelper.version)"
                    result = {"serverInfo": {"name": "cua-driver", "version": version}}
                else:
                    name = message["params"]["name"]
                    window = message["params"]["arguments"].get("window_id") if mode == "unsure" else None
                    with open("\(folder.appending(path: "calls").path)", "a") as calls:
                        calls.write(name + (f" {window}" if window else "") + "\\n")
                    if mode == "unsure" and not window:
                        result = {"isError": True, "structuredContent": {"code": "ambiguous_window_target"}}
                    if mode == "lost" and name == "press_key":
                        sys.exit(0)
                    if mode == "partly" and name == "scroll" and message["params"]["arguments"]["direction"] == "right":
                        result = {"isError": True, "structuredContent": {"code": "window_gone"}}
                    if mode == "heldCall" or (mode == "heldScroll" and name == "scroll"):
                        held()
                    if name == "get_window_state":
                        size = {"screenshot_width": 1000, "screenshot_height": 500}
                        result = {"structuredContent": size}
                    if name == "type_text":
                        typed += 1
                        if mode == "partly" and typed == 2:
                            result = {"isError": True, "structuredContent": {"code": "type_text_incomplete"}}
                print(json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}), flush=True)

            """
        try Data(source.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return (CuaHelper(testing: script), started, folder)
    }

    /// Input through the stand-in. It gets 60 s to start, not the bundled driver's 4: Python
    /// starting on a busy test runner is slow. A stand-in that never starts still fails the test.
    static func input(_ helper: CuaHelper) -> CuaInput { CuaInput(helper: helper, startTimeout: 60) }

    /// The tools the stand-in was called with, in order.
    static func calls(in folder: URL) -> [String] {
        let text = (try? String(contentsOf: folder.appending(path: "calls"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// Lets a held stand-in answer.
    static func release(_ folder: URL) throws { try Data().write(to: folder.appending(path: "released")) }

    /// One window of another app, over the whole display.
    private struct OneWindow: WindowFinder {
        let ref = CuaWindowRef(pid: 42, id: 7, bounds: CGRect(x: 0, y: 0, width: 1000, height: 500))
        func window(at point: CGPoint) -> CuaWindowRef? { ref }
        func topmost(at point: CGPoint) -> CuaWindowRef? { ref }
        func front(of pid: Int32) -> CuaWindowRef? { ref }
    }

    /// Runs `act`, and sends `reply` (if any) while the stand-in is held: it has started, and
    /// has been called with `tools` so far. Returns what `act` threw and every tool called.
    private static func whileHeld(
        _ mode: Mode, after tools: [String], reply: String?,
        _ act: @escaping @Sendable (CuaInput) async throws -> Void
    ) async throws -> (thrown: (any Error)?, calls: [String]) {
        let (helper, started, folder) = try driver(mode)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(), calls: .init(caret: { _, _ in .notText }))
        let replies = RunReplies()
        let acting = Task { try await RunReplies.$current.withValue(replies) { try await act(input) } }
        // The driver's ten-second input deadline keeps running even when other tests
        // occupy every Swift task thread. Submit the reply and release it on one thread of our own.
        let deadline = ContinuousClock.now + .seconds(30)
        @Sendable func answer() throws -> Bool? {
            while !FileManager.default.fileExists(atPath: started.path) || calls(in: folder) != tools {
                guard ContinuousClock.now < deadline else { return nil }
                // timing-ok: the files determine when to reply, with a deadline for a stuck driver.
                Thread.sleep(forTimeInterval: 0.005)
            }
            let accepted = reply.map(replies.submit) ?? true
            try release(folder)
            return accepted
        }
        let result: Bool? = try await withCheckedThrowingContinuation { continuation in
            Thread { continuation.resume(with: Result { try answer() }) }.start()
        }
        let accepted = try #require(result as Bool?, "the stand-in driver never got there")
        #expect(accepted)
        var thrown: (any Error)?
        do { try await acting.value } catch { thrown = error }
        await input.stop()
        return (thrown, calls(in: folder))
    }

    private static let changed = StepRefusal("the user changed the request")

    @Test("A reply while the driver reads the window drops the click", .timeLimit(.minutes(1)))
    func replyWhileReading() async throws {
        let click: @Sendable (CuaInput) async throws -> Void = {
            try await $0.click(at: CGPoint(x: 10, y: 10), button: .left, count: 1)
        }
        let kept = try await Self.whileHeld(.heldCall, after: ["get_window_state"], reply: nil, click)
        #expect(kept.thrown == nil)
        #expect(kept.calls == ["get_window_state", "click"])
        let dropped = try await Self.whileHeld(.heldCall, after: ["get_window_state"], reply: "not yet", click)
        #expect(dropped.thrown as? StepRefusal == Self.changed)
        #expect(dropped.calls == ["get_window_state"])
    }

    @Test("A reply while the driver starts drops the key press", .timeLimit(.minutes(1)))
    func replyWhileStarting() async throws {
        let result = try await Self.whileHeld(.heldStart, after: [], reply: "not yet") {
            try await $0.press(KeyChord([], "return"), pid: 42)
        }
        #expect(result.thrown as? StepRefusal == Self.changed)
        #expect(result.calls.isEmpty)
    }

    @Test("A reply never cuts short typing or a two-way scroll already under way", .timeLimit(.minutes(1)))
    func replyUnderWay() async throws {
        let typing = try await Self.whileHeld(.heldCall, after: ["type_text"], reply: "not yet") {
            try await $0.type("hello\nthere", pid: 42)
        }
        #expect(typing.thrown == nil)
        #expect(typing.calls == ["type_text", "press_key", "type_text"])
        let scrolling = try await Self.whileHeld(
            .heldScroll, after: ["get_window_state", "scroll"], reply: "not yet"
        ) {
            try await $0.scroll(at: CGPoint(x: 10, y: 10), dx: 3, dy: 5)
        }
        #expect(scrolling.thrown == nil)
        #expect(scrolling.calls == ["get_window_state", "scroll", "scroll"])
    }

    @Test("A two-way scroll refused halfway says some of it landed")
    func partlyScrolled() async throws {
        let (helper, _, folder) = try Self.driver(.partly)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper, startTimeout: 60, windows: OneWindow())
        await #expect {
            try await input.scroll(at: CGPoint(x: 10, y: 10), dx: 3, dy: 5)
        } throws: { error in
            (error as? StepRefusal)?.inputPosted == true
        }
        await input.stop()
        #expect(Self.calls(in: folder) == ["get_window_state", "scroll", "scroll"])
    }

    /// Takes keys as the app in front does.
    private final class Keys: InputDriver {
        let sent = Mutex<[String]>([])
        func move(to point: CGPoint) async throws {}
        func click(at point: CGPoint, button: MouseButton, count: Int) async throws {}
        func drag(from start: CGPoint, to end: CGPoint) async throws {}
        func scroll(at point: CGPoint, dx: Int, dy: Int) async throws {}
        func type(_ text: String, pid: Int32?) async throws { sent.withLock { $0.append(text) } }
        func press(_ chord: KeyChord, pid: Int32?) async throws { sent.withLock { $0.append(chord.written) } }
    }

    @Test(
        "When the driver can't tell which window takes keys, the app in front gets them as they are, and one behind in its front window",
        arguments: [true, false])
    func unsure(_ inFront: Bool) async throws {
        let (helper, _, folder) = try Self.driver(.unsure)
        defer { try? FileManager.default.removeItem(at: folder) }
        let keys = Keys()
        let field = ScreenReader.Focus(
            AXUIElementCreateApplication(1_000_042), secure: false, window: CGRect(x: 0, y: 0, width: 1000, height: 500)
        )
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(),
            calls: .init(front: { inFront ? 42 : 1 }, keys: keys, focus: { _ in field }, prompted: { false }))
        try await input.type("receipts\n", pid: 42)
        try await input.press(KeyChord([.command], "s"), pid: 42)
        await input.stop()
        let refused = ["type_text", "press_key", "hotkey"]
        #expect(keys.sent.withLock { $0 } == (inFront ? ["receipts", "return", "cmd+s"] : []))
        #expect(Self.calls(in: folder) == (inFront ? refused : refused.flatMap { [$0, $0 + " 7"] }))
    }

    @Test("A click in native text puts the cursor there without the driver, but only a single left click")
    func caret() async throws {
        let (helper, _, folder) = try Self.driver(.fine)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(),
            calls: .init(caret: { _, pid in pid == 42 ? .placed : .notText }))
        try await input.click(at: CGPoint(x: 10, y: 10), button: .left, count: 1)
        #expect(Self.calls(in: folder).isEmpty)
        try await input.click(at: CGPoint(x: 10, y: 10), button: .left, count: 2)
        try await input.click(at: CGPoint(x: 10, y: 10), button: .right, count: 1)
        await input.stop()
        #expect(Self.calls(in: folder) == ["get_window_state", "click", "click"])
    }

    @Test("Keys the driver refused go nowhere once focus moved, is a password's or can't be read, or a prompt is up")
    func unsureElsewhere() async throws {
        let one = AXUIElementCreateApplication(1_000_042), other = AXUIElementCreateApplication(1_000_043)
        let cases: [([ScreenReader.Focus?], Bool)] = [
            ([.init(one, secure: false), .init(other, secure: false)], false),
            ([.init(one, secure: false), .init(one, secure: true)], false),
            ([.init(one, secure: true), .init(one, secure: true)], false), ([nil, nil], false),
            ([.init(one, secure: false), .init(one, secure: false)], true),
        ]
        for (focuses, prompted) in cases {
            let (helper, _, folder) = try Self.driver(.unsure)
            defer { try? FileManager.default.removeItem(at: folder) }
            let keys = Keys(), looked = Mutex(0)
            let input = CuaInput(
                helper: helper, startTimeout: 60, windows: OneWindow(),
                calls: .init(
                    front: { 42 }, keys: keys,
                    focus: { _ in
                        looked.withLock { looked in
                            defer { looked += 1 }
                            return focuses[looked]
                        }
                    }, prompted: { prompted }))
            await #expect(throws: StepRefusal("Cua Driver refused it (ambiguous_window_target): look again")) {
                try await input.type("receipts", pid: 42)
            }
            await input.stop()
            #expect(keys.sent.withLock { $0.isEmpty } && Self.calls(in: folder) == ["type_text"])
        }
    }

    @Test("Text sent without the driver stops once focus moves, and says part of it went in")
    func unsureMidway() async throws {
        let (helper, _, folder) = try Self.driver(.unsure)
        defer { try? FileManager.default.removeItem(at: folder) }
        let field = ScreenReader.Focus(AXUIElementCreateApplication(1_000_042), secure: false)
        let password = ScreenReader.Focus(AXUIElementCreateApplication(1_000_043), secure: true)
        let keys = Keys()
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(),
            calls: .init(
                front: { 42 }, keys: keys, focus: { _ in keys.sent.withLock { $0.isEmpty } ? field : password },
                prompted: { false }))
        await #expect {
            try await input.type(String(repeating: "a", count: 50), pid: 42)
        } throws: { error in
            (error as? StepRefusal)?.inputPosted == true
        }
        await input.stop()
        #expect(keys.sent.withLock { $0 } == [String(repeating: "a", count: 20)])
    }

    @Test("Behind other apps, keys for a panel never go to the document under it")
    func unsurePanel() async throws {
        let (helper, _, folder) = try Self.driver(.unsure)
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = ScreenReader.Focus(
            AXUIElementCreateApplication(1_000_042), secure: false, window: CGRect(x: 40, y: 40, width: 200, height: 90)
        )
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(),
            calls: .init(front: { 1 }, focus: { _ in panel }, prompted: { false }))
        await #expect(throws: StepRefusal.self) { try await input.type("receipts", pid: 42) }
        await input.stop()
        #expect(Self.calls(in: folder) == ["type_text"])
    }

    @Test("A cursor that may not be where it was wanted is never followed by a click")
    func unsureCaret() async throws {
        let (helper, _, folder) = try Self.driver(.fine)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(
            helper: helper, startTimeout: 60, windows: OneWindow(), calls: .init(caret: { _, _ in .unsure }))
        await #expect(throws: StepRefusal.self) {
            try await input.click(at: CGPoint(x: 10, y: 10), button: .left, count: 1)
        }
        await input.stop()
        #expect(Self.calls(in: folder).isEmpty)
    }

    @Test("A driver that answers well takes keys and text")
    func fine() async throws {
        let (helper, _, folder) = try Self.driver(.fine)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Self.input(helper)
        try await input.press(KeyChord([.command], "l"), pid: 42)
        try await input.type("hello\nthere", pid: 42)
        await input.stop()
    }

    @Test("A driver of another version is never used")
    func otherVersion() async throws {
        let (helper, _, folder) = try Self.driver(.old)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Self.input(helper)
        await #expect(throws: StepRefusal("Cua Driver isn't the version Morse checked")) {
            try await input.press(KeyChord([], "escape"), pid: 42)
        }
        await input.stop()
    }

    @Test("Stopping while the driver starts cuts it short, and nothing starts it again", .timeLimit(.minutes(1)))
    func stopWhileStarting() async throws {
        let (helper, started, folder) = try Self.driver(.slow)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Self.input(helper)
        let pressing = Task { try await input.press(KeyChord([], "escape"), pid: 42) }
        // Waits on the stand-in, not the clock: its file says it's running.
        let deadline = ContinuousClock.now + .seconds(30)
        while !FileManager.default.fileExists(atPath: started.path) {
            try #require(ContinuousClock.now < deadline, "the stand-in driver never started")
            // timing-ok: a capped poll on a file; the deadline above fails it, never the pace.
            try await Task.sleep(for: .milliseconds(10))
        }
        await input.stop()
        await #expect(throws: CancellationError.self) { try await pressing.value }
        await #expect(throws: CancellationError.self) { try await input.press(KeyChord([], "escape"), pid: 42) }
    }

    @Test("Text typed only in part says so, and is never typed again whole")
    func partlyTyped() async throws {
        let (helper, _, folder) = try Self.driver(.partly)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Self.input(helper)
        await #expect {
            try await input.type("hello\nthere", pid: 42)
        } throws: { error in
            (error as? StepRefusal)?.reason.hasPrefix(CuaInput.partly) == true
        }
        await input.stop()
        // Hello, the return, then "there" in part: nothing after, nothing again.
        #expect(Self.calls(in: folder) == ["type_text", "press_key", "type_text"])
    }

    @Test("A key press the driver never answers ends the run: it may have landed")
    func lostReply() async throws {
        let (helper, _, folder) = try Self.driver(.lost)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = Self.input(helper)
        await #expect(throws: AgentError.inputUnconfirmed) { try await input.press(KeyChord([], "return"), pid: 42) }
        await input.stop()
        // Sent once, never again on a new driver.
        #expect(Self.calls(in: folder) == ["press_key"])
    }
}
