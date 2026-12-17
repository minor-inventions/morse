import Foundation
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
        /// Types the first text, then says the second was only partly typed.
        case partly
        /// Exits without answering a key press: the key may or may not have landed.
        case lost
    }

    /// The stand-in driver in a fresh folder, and the file it creates once it's running.
    static func driver(_ mode: Mode) throws -> (CuaHelper, URL, URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cua-wire-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let started = folder.appending(path: "started")
        let script = folder.appending(path: "cua-driver")
        let source = """
            #!/usr/bin/python3
            import json, sys, time
            mode, typed = "\(mode.rawValue)", 0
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
                    version = "0.0.0" if mode == "old" else "\(CuaHelper.version)"
                    result = {"serverInfo": {"name": "cua-driver", "version": version}}
                else:
                    name = message["params"]["name"]
                    if mode == "lost" and name == "press_key":
                        sys.exit(0)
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

    @Test("A driver that answers well takes keys and text")
    func fine() async throws {
        let (helper, _, folder) = try Self.driver(.fine)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper)
        try await input.press(KeyChord([.command], "l"), pid: 42)
        try await input.type("hello\nthere", pid: 42)
        await input.stop()
    }

    @Test("A driver of another version is never used")
    func otherVersion() async throws {
        let (helper, _, folder) = try Self.driver(.old)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper)
        await #expect(throws: StepRefusal("Cua Driver isn't the version Morse checked")) {
            try await input.press(KeyChord([], "escape"), pid: 42)
        }
        await input.stop()
    }

    @Test("Stopping while the driver starts cuts it short, and nothing starts it again", .timeLimit(.minutes(1)))
    func stopWhileStarting() async throws {
        let (helper, started, folder) = try Self.driver(.slow)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper)
        let pressing = Task { try await input.press(KeyChord([], "escape"), pid: 42) }
        // Waits on the stand-in, not the clock: its file says it's running.
        while !FileManager.default.fileExists(atPath: started.path) { await Task.yield() }
        await input.stop()
        await #expect(throws: CancellationError.self) { try await pressing.value }
        await #expect(throws: CancellationError.self) { try await input.press(KeyChord([], "escape"), pid: 42) }
    }

    @Test("Text typed only in part says so, and is never typed again whole")
    func partlyTyped() async throws {
        let (helper, _, folder) = try Self.driver(.partly)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper)
        await #expect {
            try await input.type("hello\nthere", pid: 42)
        } throws: { error in
            (error as? StepRefusal)?.reason.hasPrefix(CuaInput.partly) == true
        }
        await input.stop()
    }

    @Test("A key press the driver never answers ends the run: it may have landed")
    func lostReply() async throws {
        let (helper, _, folder) = try Self.driver(.lost)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = CuaInput(helper: helper)
        await #expect(throws: AgentError.inputUnconfirmed) { try await input.press(KeyChord([], "return"), pid: 42) }
        await input.stop()
    }
}
