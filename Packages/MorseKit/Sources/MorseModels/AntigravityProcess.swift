import Foundation
import Synchronization

/// One operation per process. The CLI may keep a conversation, but the next
/// question never resumes a session belonging to an earlier job (ADR 0053).
struct AntigravityInstallation: Sendable {
    var executable: URL?
    var profile: URL
    var timeout: TimeInterval?

    private static func isExecutable(_ url: URL) -> Bool {
        let file = url.resolvingSymlinksInPath()
        return FileManager.default.isExecutableFile(atPath: file.path)
            && (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    static var standard: Self {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        // Finder launches with a minimal PATH. Never search the foreground project or invoke a login shell.
        let paths = [
            home.appending(path: ".local/bin/agy"),
            URL(fileURLWithPath: "/opt/homebrew/bin/agy"),
            URL(fileURLWithPath: "/usr/local/bin/agy"),
            home.appending(path: ".local/share/mise/installs/antigravity-cli/latest/agy"),
        ]
        return Self(
            executable: paths.first(where: isExecutable),
            profile: manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(
                path: "Morse/Antigravity"))
    }

    func launch(in workspace: URL) throws -> Process {
        guard let executable, Self.isExecutable(executable) else { throw AntigravityError.missing }
        let gemini = profile.appending(path: ".gemini")
        let config = gemini.appending(path: "config")
        let agents = config.appending(path: "agents")
        let data = gemini.appending(path: "morse-ask")
        let manager = FileManager.default
        for folder in [profile, gemini, config, agents, data] {
            try manager.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        // Hooks and MCP servers can run before an ACP client sees a permission request.
        for file in ["hooks.json", "mcp_config.json"] {
            let url = config.appending(path: file)
            if manager.fileExists(atPath: url.path), !(try Data(contentsOf: url)).isEmpty {
                throw AntigravityError.customizations
            }
        }
        // These files belong to Morse. Never read or change the user's normal CLI settings.
        let permissions = ["read_file", "write_file", "read_url", "execute_url", "command", "unsandboxed", "mcp"]
        let settings: [String: Any] = [
            "auth": ["type": "oauth-personal"], "permissions": ["deny": permissions.map { $0 + "(*)" }],
        ]
        try JSONSerialization.data(withJSONObject: settings).write(
            to: data.appending(path: "settings.json"), options: .atomic)
        let definition = """
            ---
            name: morse-ask
            description: Answer spoken questions in Morse.
            tools: []
            mainAgent: true
            subagent: false
            commandExecutionPolicy: "off"
            ---
            Answer in a few short, plain spoken sentences. Use only the conversation provided.
            Do not use tools, access files, run commands or perform actions. You cannot see the screen.
            If the words clearly weren’t meant for you, say only [[pass]]. Never say the wake phrase.
            """
        try Data(definition.utf8).write(to: agents.appending(path: "morse-ask.md"), options: .atomic)
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = [
            "HOME": profile.path, "GEMINI_HOME": gemini.path, "AGY_CLI_DISABLE_AUTO_UPDATE": "true",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
        ]
        process.arguments = [
            "acp", "--gemini-dir", gemini.path, "--app-data-dir", "morse-ask",
            "--agent", "morse-ask", "--sandbox", "--disable-telemetry", "--log-file", "/dev/null",
        ]
        return process
    }
}

final class AntigravityJob: Sendable {
    private let stopped = Atomic(false)
    func cancel() { stopped.store(true, ordering: .relaxed) }
    func check() throws {
        if stopped.load(ordering: .relaxed) { throw CancellationError() }
    }
}

/// All blocking I/O runs on the profile's serial dispatch queue. Neither a line of
/// agent output nor the command line should ever appear in the app log.
final class AntigravityProcess {
    private let child: Process
    private let input = Pipe()
    private let output = Pipe()
    private let job: AntigravityJob
    private let deadline: ContinuousClock.Instant
    private var pending = Data()

    init(_ child: Process, job: AntigravityJob, timeout: TimeInterval) throws {
        self.child = child
        self.job = job
        deadline = .now + .seconds(timeout)
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting.fileDescriptor
        #if os(macOS)
            guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0 else { throw AntigravityError.launch }
        #endif
        guard fcntl(writer, F_SETFL, O_NONBLOCK) == 0 else { throw AntigravityError.launch }
        try job.check()
        try child.run()
    }

    func close() {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        // EOF lets the CLI finish its own storage. An unresponsive agent must
        // not keep listening or block the next question.
        for i in 0..<30 where child.isRunning {
            if i == 10 { child.terminate() }
            Thread.sleep(forTimeInterval: 0.01)
        }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }

    /// The request deadline may have passed. Give the agent one nonblocking
    /// cancellation notification, then close its input even if it stopped reading.
    func cancel(session: String) {
        let message: [String: Any] = [
            "jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": session],
        ]
        guard var frame = try? JSONSerialization.data(withJSONObject: message) else { return }
        frame.append(10)
        let file = input.fileHandleForWriting.fileDescriptor
        var item = pollfd(fd: file, events: Int16(POLLOUT), revents: 0)
        guard poll(&item, 1, 0) == 1, item.revents == item.events else { return }
        _ = frame.withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
    }

    private func wait(_ file: Int32, for events: Int32) throws {
        var item = pollfd(fd: file, events: Int16(events), revents: 0)
        while true {
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            let count = poll(&item, 1, 50)
            if count == 0 || (count < 0 && errno == EINTR) { continue }
            guard count > 0, item.revents & item.events != 0 else { throw AssistantError.cutOff }
            return
        }
    }

    func send(_ frame: Data) throws {
        let file = input.fileHandleForWriting.fileDescriptor
        try frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                try wait(file, for: POLLOUT)
                let count = write(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EAGAIN || errno == EINTR { continue }
                guard count > 0 else { throw AssistantError.cutOff }
                offset += count
            }
        }
    }

    func line() throws -> Data {
        let file = output.fileHandleForReading.fileDescriptor
        let limit = 2 * 1024 * 1024
        while true {
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            if let end = pending.firstIndex(of: 10) {
                guard end - pending.startIndex <= limit else { throw AssistantError.cutOff }
                let frame = pending[..<end]
                pending.removeSubrange(...end)
                return frame
            }
            guard pending.count < limit else { throw AssistantError.cutOff }
            try wait(file, for: POLLIN)
            var bytes = [UInt8](repeating: 0, count: 16_384)
            let count = read(file, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw AssistantError.cutOff }
            pending.append(contentsOf: bytes.prefix(count))
        }
    }
}
