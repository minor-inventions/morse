import Foundation
import MorseCore

/// A user-approved local check, independent of the assistant and its tools.
/// No text from the model or the user is parsed as a command or argument.
public struct ProjectCheck: Sendable {
    public let project: URL
    public let command: String
    private let executable: URL
    private let arguments: [String]
    private let manifest: URL

    public init?(project: URL) {
        self.init(project: project, just: AgentProcess.executable(named: "just", mise: "just"))
    }

    init?(project: URL, just: URL?) {
        guard project.isFileURL else { return nil }
        let root = project.standardizedFileURL.resolvingSymlinksInPath()
        self.project = root
        if let recipe = ["justfile", "Justfile", ".justfile"].map({ root.appendingPathComponent($0) })
            .first(where: Self.regular)
        {
            guard let just else { return nil }
            manifest = recipe
            executable = just
            arguments = ["test"]
            command = "just test"
        } else {
            manifest = root.appendingPathComponent("Package.swift")
            guard Self.regular(manifest) else { return nil }
            executable = URL(fileURLWithPath: "/usr/bin/xcrun")
            let pinned = Self.regular(root.appendingPathComponent("Package.resolved"))
            arguments = ["swift", "test"] + (pinned ? ["--force-resolved-versions"] : [])
            command = "xcrun " + arguments.joined(separator: " ")
        }
    }

    private static func regular(_ url: URL) -> Bool {
        url.resolvingSymlinksInPath().path == url.path
            && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    public func run() async throws -> TestReport {
        let task = Task.detached(priority: .userInitiated) { try execute() }
        return try await withTaskCancellationHandler {
            let report = try await task.value
            try Task.checkCancellation()
            return report
        } onCancel: {
            task.cancel()
        }
    }

    /// Drain both streams even when a test writes more than a pipe can hold.
    /// Keep only the tail in memory. Never retain logs or launch a login shell.
    private func execute() throws -> TestReport {
        try Task.checkCancellation()
        guard Self.regular(manifest), AgentProcess.isExecutable(executable) else { throw CodingError.stale }
        let process = Process()
        let output = Pipe()
        process.currentDirectoryURL = project
        process.executableURL = executable
        process.arguments = arguments
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "LANG": "en_US.UTF-8", "TERM": "dumb", "NO_COLOR": "1",
            "TMPDIR": FileManager.default.temporaryDirectory.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        let fd = output.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw CheckError.output }
        try process.run()
        let pid = process.processIdentifier
        let ownsGroup = pid > 0 && getpgid(pid) == pid
        defer {
            try? output.fileHandleForReading.close()
            if process.isRunning || (Task.isCancelled && ownsGroup) { Self.stop(process, group: ownsGroup) }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(900))
        var results = TestReport.Output()
        var bytes = [UInt8](repeating: 0, count: 16_384)
        while true {
            try Task.checkCancellation()
            guard .now < deadline else { throw CheckError.timeout }
            let running = process.isRunning
            let amount = read(fd, &bytes, bytes.count)
            if amount > 0 {
                results.append(Data(bytes.prefix(amount)))
                continue
            }
            if amount < 0 && errno != EAGAIN && errno != EINTR { throw CheckError.output }
            if !running { break }
            // A process can close its streams before it finishes.
            if amount == 0 {
                Thread.sleep(forTimeInterval: 0.04)
            } else {
                var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                _ = poll(&item, 1, 50)
            }
        }
        try Task.checkCancellation()
        return results.finish(exit: process.terminationStatus)
    }

    private static func stop(_ process: Process, group: Bool) {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        // A test runner can exit on TERM before a test child. Check the group
        // itself through the grace period only if this launch owned that group.
        let target = group ? -pid : pid
        func alive() -> Bool { group ? kill(target, 0) == 0 : process.isRunning }
        kill(target, SIGTERM)
        for _ in 0..<25 {
            guard alive() else { return }
            Thread.sleep(forTimeInterval: 0.01)
        }
        if alive() { kill(target, SIGKILL) }
    }

    private enum CheckError: LocalizedError {
        case output, timeout
        var errorDescription: String? {
            switch self {
            case .output: "Couldn’t read test output."
            case .timeout: "The test run stopped after 15 minutes."
            }
        }
    }
}
