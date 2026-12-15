import Foundation
import MorseCore
import Synchronization

private final class AgentJob: Sendable {
    private let stopped = Atomic(false)
    func cancel() { stopped.store(true, ordering: .relaxed) }
    func check() throws {
        if stopped.load(ordering: .relaxed) { throw CancellationError() }
    }
}

/// All blocking I/O runs on the agent's serial dispatch queue. Neither a line of
/// agent output nor the command line should ever appear in the app log.
package final class AgentProcess {
    static func executable(named name: String, mise: String) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        // Finder launches with a minimal PATH. Never search the foreground project or invoke a login shell.
        let paths = [
            home.appending(path: ".local/bin/\(name)"),
            URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"),
            URL(fileURLWithPath: "/usr/local/bin/\(name)"),
            home.appending(path: ".local/share/mise/installs/\(mise)/latest/\(name)"),
        ]
        return paths.first(where: isExecutable)
    }

    static func isExecutable(_ url: URL) -> Bool {
        let file = url.resolvingSymlinksInPath()
        return FileManager.default.isExecutableFile(atPath: file.path)
            && (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    package static func run<Result: Sendable>(
        on queue: DispatchQueue, timeout: TimeInterval, statusOnStandardError: Bool = false,
        launch: @escaping @Sendable (URL) throws -> Process,
        _ action: @escaping @Sendable (AgentProcess, URL) throws -> Result
    ) async throws -> Result {
        let job = AgentJob()
        let result: Result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(
                        with: Swift.Result {
                            try job.check()
                            let manager = FileManager.default
                            let workspace = manager.temporaryDirectory.appending(path: UUID().uuidString)
                            do {
                                try manager.createDirectory(
                                    at: workspace, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
                                defer { try? manager.removeItem(at: workspace) }
                                let process = try launch(workspace)
                                let pipe = try AgentProcess(
                                    process, job: job, timeout: timeout, statusOnStandardError: statusOnStandardError)
                                defer { pipe.close() }
                                return try action(pipe, workspace)
                            } catch {
                                if error is AgentSetupError || error is AssistantError || error is CancellationError
                                    || error is CodingError
                                {
                                    throw error
                                }
                                throw AssistantError.unreachable
                            }
                        })
                }
            }
        } onCancel: {
            job.cancel()
        }
        try job.check()
        return result
    }

    private let child: Process
    private let input = Pipe()
    private let output = Pipe()
    private let job: AgentJob
    private var deadline: ContinuousClock.Instant
    private var pending = Data()

    private init(_ child: Process, job: AgentJob, timeout: TimeInterval, statusOnStandardError: Bool = false) throws {
        self.child = child
        self.job = job
        deadline = .now + .seconds(timeout)
        child.standardInput = input
        child.standardOutput = output
        if statusOnStandardError {
            child.standardError = output
        } else {
            child.standardError = FileHandle.nullDevice
        }
        let writer = input.fileHandleForWriting.fileDescriptor
        #if os(macOS)
            guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0 else { throw AssistantError.unreachable }
        #endif
        guard fcntl(writer, F_SETFL, O_NONBLOCK) == 0 else { throw AssistantError.unreachable }
        try job.check()
        try child.run()
    }

    /// A long-lived local helper has one serial owner and a separate deadline
    /// per transaction. No change to the lifetime of a single provider request.
    package convenience init(helper: Process, timeout: TimeInterval) throws {
        try self.init(helper, job: AgentJob(), timeout: timeout)
    }

    package var interrupt: @Sendable () -> Void { { [job] in job.cancel() } }
    package func beginRequest(timeout: TimeInterval) throws {
        try job.check()
        guard child.isRunning else { throw AssistantError.cutOff }
        deadline = .now + .seconds(timeout)
    }

    /// Login probes use the exit status and, for Codex, the authentication method.
    func exitedSuccessfully() throws -> Bool {
        try? input.fileHandleForWriting.close()
        while child.isRunning {
            try job.check()
            guard ContinuousClock.now < deadline else { throw AssistantError.timeout }
            Thread.sleep(forTimeInterval: 0.04)
        }
        guard child.terminationReason == .exit, (0...1).contains(child.terminationStatus) else {
            throw AssistantError.unreachable
        }
        return child.terminationStatus == 0
    }

    package func close() {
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
    func cancel(_ message: [String: Any]) {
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

    package func send(_ message: [String: Any]) throws {
        var frame = try JSONSerialization.data(withJSONObject: message)
        frame.append(10)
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

    package func line(limit: Int = 2 * 1024 * 1024) throws -> Data {
        let file = output.fileHandleForReading.fileDescriptor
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
