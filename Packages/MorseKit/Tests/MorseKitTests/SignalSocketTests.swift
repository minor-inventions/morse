import Darwin
import Foundation
import MorseAgentWaiting
import MorseCore
import Testing

/// A short private folder for a test's socket: a socket's path must fit in 104 bytes, more
/// than the test runner's temporary folder leaves room for.
final class SocketFolder: Sendable {
    let url = URL(fileURLWithPath: "/tmp/morse-\(UUID().uuidString.prefix(8))", isDirectory: true)
    var socket: URL { url.appending(path: "Agents/waiting.sock") }
    deinit { try? FileManager.default.removeItem(at: url) }
}

@Suite("The socket and the helper, end to end", .serialized)
struct SignalSocketTests {
    let folder = SocketFolder()

    /// The SwiftPM-built helper, beside the test bundle.
    static var helper: URL {
        Bundle(for: NotifyHelperMarker.self).bundleURL.deletingLastPathComponent().appending(path: "morse-notify")
    }

    @MainActor
    final class Inbox {
        var signals: [AgentSignal] = []
    }

    @MainActor
    func listen() throws -> (SignalListener, Inbox) {
        let inbox = Inbox()
        let listener = try SignalListener(url: folder.socket) { inbox.signals.append($0) }
        return (listener, inbox)
    }

    @MainActor
    func arrivals(_ inbox: Inbox, count: Int) async -> [AgentSignal] {
        // timing-ok: a capped poll (2 s) for a message from another process; it ends as soon as it lands.
        for _ in 0..<200 where inbox.signals.count < count { try? await Task.sleep(for: .milliseconds(10)) }
        return inbox.signals
    }

    /// Runs the helper, returning its exit status, output and time taken.
    func run(_ args: [String], stdin: Data?, closeStdin: Bool = true) throws -> (Int32, Data, Duration) {
        let process = Process()
        process.executableURL = Self.helper
        process.arguments = args
        process.environment = ["MORSE_NOTIFY_SOCKET": folder.socket.path, "__CFBundleIdentifier": "com.apple.Terminal"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        // Small payloads fit the pipe's buffer, so they're all there before the helper starts.
        if let stdin, stdin.count < 32 * 1024 { input.fileHandleForWriting.write(stdin) }
        let start = ContinuousClock.now
        try process.run()
        if let stdin, stdin.count >= 32 * 1024 { try input.fileHandleForWriting.write(contentsOf: stdin) }
        if closeStdin { try input.fileHandleForWriting.close() }
        process.waitUntilExit()
        let took = start.duration(to: .now)
        if !closeStdin { try input.fileHandleForWriting.close() }
        return (process.terminationStatus, output.fileHandleForReading.readDataToEndOfFile(), took)
    }

    @Test("The socket is the user's alone: a 0700 folder and a 0600 socket")
    @MainActor
    func permissions() throws {
        let (listener, _) = try listen()
        defer { listener.stop() }
        let folderMode = try FileManager.default.attributesOfItem(
            atPath: folder.socket.deletingLastPathComponent().path)
        let socketMode = try FileManager.default.attributesOfItem(atPath: folder.socket.path)
        #expect((folderMode[.posixPermissions] as? Int) == 0o700)
        #expect((socketMode[.posixPermissions] as? Int) == 0o600)
        #expect(throws: SignalListener.Failure.inUse) { try SignalListener(url: folder.socket) { _ in } }
        listener.stop()
        #expect(!FileManager.default.fileExists(atPath: folder.socket.path))
    }

    @Test("A real Claude Code Stop payload reaches the app as tool, session, state and folder only")
    @MainActor
    func endToEnd() async throws {
        let (listener, inbox) = try listen()
        defer { listener.stop() }
        let (status, output, _) = try run(["--tool", "claude"], stdin: HookPayload.claudeStop)
        #expect(status == 0 && output.isEmpty)
        let got = await arrivals(inbox, count: 1)
        #expect(
            got == [
                AgentSignal(
                    tool: "claude", session: "8e1c2f4a-7b55-4d0e-9a51-2f7c0e7d1b3a", state: .done,
                    destination: .init(app: .terminal, folder: "/Users/someone/atlas"))
            ])
    }

    @Test("Malformed, oversized or slow callers are dropped; the next good one still gets through")
    @MainActor
    func hostileCallers() async throws {
        let (listener, inbox) = try listen()
        defer { listener.stop() }
        #expect(
            SignalSocket.send(
                Data("{\"v\":1,\"tool\":\"x\",\"state\":\"done\",\"app\":\"com.evil\"}\n".utf8), to: folder.socket))
        #expect(!SignalSocket.send(Data(repeating: 0x41, count: 5000), to: folder.socket))
        // A caller that connects and never writes is cut off after the read timeout.
        let idle = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(idle) }
        _ = withUnsafePointer(to: socketAddress(folder.socket.path)) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(idle, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        let (status, output, _) = try run(["--tool", "codex"], stdin: HookPayload.codexPermission)
        #expect(status == 0 && output.isEmpty)
        let got = await arrivals(inbox, count: 1)
        #expect(got.map(\.tool) == ["codex"] && got.first?.state == .needsYou)
    }

    @Test("With Morse not running the helper exits 0 at once and prints nothing")
    func notRunning() throws {
        var times: [Duration] = []
        for _ in 0..<5 {
            let (status, output, took) = try run(["--tool", "claude"], stdin: HookPayload.claudeStop)
            #expect(status == 0 && output.isEmpty)
            times.append(took)
        }
        // Typically ~5 ms; the bound is loose for a busy CI runner.
        #expect(times.sorted()[2] < .milliseconds(250))
    }

    @Test("Bad input still exits 0 with no output, and a stdin that never closes doesn't hold it up")
    func neverBlocks() throws {
        for args in [[], ["--nope"], ["--tool", "claude"]] {
            let (status, output, _) = try run(args, stdin: Data("{garbage".utf8))
            #expect(status == 0 && output.isEmpty)
        }
        let big = Data(repeating: 0x20, count: HookInput.maxStdin + 10)
        let (bigStatus, _, _) = try run(["--tool", "claude"], stdin: big)
        #expect(bigStatus == 0)
        let (status, output, took) = try run(["--tool", "claude"], stdin: Data("{".utf8), closeStdin: false)
        #expect(status == 0 && output.isEmpty)
        #expect(took < .seconds(2))
    }
}

final class NotifyHelperMarker {}

func socketAddress(_ path: String) -> sockaddr_un {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
    return address
}
