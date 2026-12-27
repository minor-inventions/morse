import CryptoKit
import Foundation
import Synchronization

final class ClaudeCLI: Sendable {
    /// Only inspect known installation paths. Discovery never runs a shell or the CLI.
    static func installed(home: URL, systemRoot: URL, environment: [String: String]) -> ClaudeCLI? {
        let candidates = [
            home.appending(path: ".local/bin/claude"),
            systemRoot.appending(path: "opt/homebrew/bin/claude"),
            systemRoot.appending(path: "usr/local/bin/claude"),
            home.appending(path: ".local/share/mise/installs/claude/latest/claude"),
        ]
        for path in candidates {
            if let cli = try? ClaudeCLI(executable: path, home: home, environment: environment) { return cli }
        }
        return nil
    }

    let installationURL: URL
    let executable: URL
    private let installed: Installation

    /// Resolve the chosen installation once. An update requires fresh discovery.
    private struct Installation: Equatable, Encodable {
        let device: UInt64
        let file: UInt64
        let modified: Date

        init(_ url: URL) throws {
            let files = FileManager.default
            guard let attributes = try? files.attributesOfItem(atPath: url.path),
                attributes[.type] as? FileAttributeType == .typeRegular, files.isExecutableFile(atPath: url.path),
                let device = attributes[.systemNumber] as? NSNumber,
                let file = attributes[.systemFileNumber] as? NSNumber,
                let date = attributes[.modificationDate] as? Date
            else { throw CLIError.configuration }
            self.device = device.uint64Value
            self.file = file.uint64Value
            modified = date
        }
    }

    fileprivate let queue = DispatchSerialQueue(label: "fyi.savi.morse.claude", qos: .userInitiated)
    private let environment: [String: String]
    fileprivate let timeout: TimeInterval
    private let account = Mutex<ClaudeRoute?>(nil)
    var signInMethod: String? { account.withLock { $0?.label } }

    init(executable: URL, home: URL, timeout: TimeInterval = 90, environment: [String: String]) throws {
        guard executable.isFileURL, executable.baseURL == nil, executable.lastPathComponent == "claude" else {
            throw CLIError.configuration
        }
        installationURL = executable
        self.executable = executable.resolvingSymlinksInPath()
        installed = try Installation(self.executable)
        // The launch context comes from the caller. Never source a shell, read credential
        // files, change HOME to the task directory or inherit a parent agent session.
        // Another host's provider lock is incompatible with a standalone connection.
        guard environment["CLAUDE_CODE_PROVIDER_MANAGED_BY_HOST"] == nil else { throw CLIError.configuration }
        var context = environment.filter { Self.launchVariable($0.key) }
        context["HOME"] = home.path
        context["PATH"] = context["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        self.environment = context
        self.timeout = timeout
    }

    private static func launchVariable(_ key: String) -> Bool {
        let names = [
            // Without USER, Claude Code on macOS can report a saved login as signed out.
            "USER",
            "CLAUDE_CODE_SKIP_AWS_CRED_CACHE", "CLAUDE_CODE_PROXY_RESOLVES_HOSTS",
            "PATH", "CLAUDE_CONFIG_DIR", "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_API_KEY_HELPER_TTL_MS",
            "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "no_proxy",
            "SSL_CERT_FILE", "SSL_CERT_DIR", "NODE_EXTRA_CA_CERTS", "XDG_CONFIG_HOME", "XDG_DATA_HOME",
        ]
        let prefixes = [
            "CLAUDE_CODE_CLIENT_", "ANTHROPIC_", "AWS_",
            "GOOGLE_", "CLOUDSDK_", "AZURE_", "VERTEX_REGION_",
        ]
        return names.contains(key) || prefixes.contains(where: key.hasPrefix)
            || ClaudeRoute.clouds.keys.contains {
                key == "CLAUDE_CODE_USE_" + $0 || key == "CLAUDE_CODE_SKIP_" + $0 + "_AUTH"
            }
    }

    var installationID: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(installed) else { return nil }
        return Data(SHA256.hash(data: data + Data(executable.path.utf8)))
    }

    var routeID: Data? {
        guard let route = account.withLock({ $0 }), route.canRemember else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(route) else { return nil }
        return Data(SHA256.hash(data: data))
    }

    func login(console: Bool) async throws {
        try await ClaudeTask(client: self).login(console: console)
    }

    func models() async throws -> [ProviderModel] {
        try await ClaudeTask(client: self).models()
    }

    // The app can quit while a catalog loads or between observations. Close admission
    // first, then interrupt all readers before awaiting any on their shared serial queue.
    fileprivate let active = Mutex<[ClaudeTask]?>([])

    func stop(after previous: Task<Void, Never>? = nil) -> Task<Void, Never> {
        let tasks = active.withLock { active in
            defer { active = nil }
            return active ?? []
        }
        for task in tasks { task.interrupt() }
        return Task {
            for task in tasks { await task.shutdown() }
            await previous?.value
        }
    }

    /// Pin only the reported account metadata in memory. A refresh must never silently
    /// rebind a selected model to an API key, another workspace or a different backend.
    fileprivate func session(_ pipe: AgentProcess, signIn: ClaudeSignIn, discovering: Bool) throws -> ClaudeSession {
        let session = try ClaudeSession(pipe: pipe, signIn: signIn, environment: environment)
        try account.withLock { pinned in
            if pinned != session.route && (pinned != nil || !discovering) {
                throw CLIError.changed
            }
            pinned = session.route
        }
        return session
    }

    /// Ask the installed binary in the same launch context as print mode. Never
    /// inspect its credentials, infer a login from files or launch a login prompt.
    fileprivate func status(in workspace: URL, job: AgentJob) throws -> ClaudeSignIn {
        let child = try process(in: workspace)
        child.arguments = ["auth", "status"]
        let probe = try AgentProcess(child, job: job, timeout: min(timeout, 5))
        defer { probe.close() }
        let result = try probe.response(limit: 64 * 1024)
        guard result.status == 0 else { throw CLIError.signIn }
        guard let status = try? JSONDecoder().decode(ClaudeSignIn.self, from: result.data) else {
            throw CLIError.incompatible
        }
        guard status.loggedIn else { throw CLIError.signIn }
        guard account.withLock({ $0 == nil || $0?.signIn == status }) else { throw CLIError.changed }
        return status
    }

    fileprivate func process(in workspace: URL) throws -> Process {
        guard installationURL.resolvingSymlinksInPath() == executable, (try? Installation(executable)) == installed
        else { throw CLIError.installationChanged }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = workspace
        process.environment = environment.merging([
            "TMPDIR": workspace.path, "LANG": "en_US.UTF-8", "CLAUDE_CODE_SAFE_MODE": "1",
            "TERM": "dumb", "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
            "CLAUDE_CODE_STARTUP_FAILURE_RESULTS": "1", "CLAUDE_CODE_SKIP_PROMPT_HISTORY": "1",
            "CLAUDE_CODE_DISABLE_AGENT_VIEW": "1", "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "1",
            "CLAUDE_CODE_DISABLE_ATTACHMENTS": "1", "CLAUDE_CODE_DISABLE_REFUSAL_FALLBACK": "1",
            "CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK": "1", "CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK": "1",
            // Marks Morse's own run, so a hook that still fires here isn't shown as a session
            // waiting for you (`AgentSignal.ownRunVariable`; hooks are off below anyway).
            "MORSE_AGENT_RUN": "1",
        ]) { _, fixed in fixed }
        return process
    }

    fileprivate func launch(in workspace: URL, instructions: String?) throws -> Process {
        let process = try process(in: workspace)
        // Safe mode keeps sign-in and built-ins. Check hook policy before sending
        // input and the active capabilities before passing text to the planner.
        // The CLI can expand file mentions even with no tools. Disable attachments separately.
        // Request no fallback and independently reject any reported change of model.
        process.arguments = [
            "-p", "--safe-mode", "--no-chrome", "--no-session-persistence",
            "--tools", "", "--strict-mcp-config", "--disallowedTools", "*", "--disable-slash-commands",
            "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--permission-prompts", "none", "--setting-sources", "user",
            "--fallback-model=", "--settings",
            """
            {"disableAllHooks":true,"autoMemoryEnabled":false,"switchModelsOnFlag":false,\
            "disableClaudeAiConnectors":true,"remoteControlAtStartup":false}
            """,
            "--system-prompt-snapshot", "off",
        ]
        // Only the fixed grammar goes on argv. The entire task, screen and corrections use stdin.
        if let instructions { process.arguments?.append(contentsOf: ["--system-prompt", instructions]) }
        return process
    }
}

struct ClaudeCLIPlanner: SessionPlanner {
    let client: ClaudeCLI
    let model: String
    let provider = "Claude Code"

    func task(_ request: String, withHistory: @autoclosure () -> String) -> String { request }

    func openSession() -> any PlannerSession { ClaudeTask(client: client, model: model) }

    func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        ClaudeTask(client: client, model: model).stream(turn, once: true)
    }
}

/// One explicit foreground task, started lazily on its first observation. A failed or
/// interrupted conversation cannot silently restart or replay a request.
private actor ClaudeTask: PlannerSession {
    nonisolated var unownedExecutor: UnownedSerialExecutor { client.queue.asUnownedSerialExecutor() }
    private let client: ClaudeCLI
    private let model: String?
    private let job = AgentJob()
    private var workspace: URL?
    private var pipe: AgentProcess?
    private var session: ClaudeSession?

    init(client: ClaudeCLI, model: String? = nil) {
        self.client = client
        self.model = model
    }

    nonisolated func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
        stream(turn, once: false)
    }

    nonisolated func stream(_ turn: PlannerTurn, once: Bool) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { output in
            let reading = Task {
                do {
                    try await reply(turn, once: once) { output.yield($0) }
                    output.finish()
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { reason in
                if case .cancelled = reason { reading.cancel() }
            }
        }
    }

    func models() async throws -> [ProviderModel] {
        defer { shutdown() }
        return try await withTaskCancellationHandler {
            try connect(instructions: nil).models
        } onCancel: {
            job.cancel()
        }
    }

    func reply(_ turn: PlannerTurn, once: Bool, receive: @Sendable (String) -> Void) async throws {
        guard let model, client.signInMethod != nil else { throw CLIError.configuration }
        try await withTaskCancellationHandler {
            do {
                let connection = try connect(instructions: turn.instructions)
                try connection.plan(turn, model: model, receive: receive)
                if once { shutdown() }
            } catch {
                shutdown()
                throw error
            }
        } onCancel: {
            job.cancel()
        }
    }

    private func prepare() throws -> URL {
        try client.active.withLock { active in
            guard active != nil else { throw CancellationError() }
            active?.append(self)
        }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString)
        try manager.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        workspace = folder
        return folder
    }

    func login(console: Bool) async throws {
        defer { shutdown() }
        try await withTaskCancellationHandler {
            let folder = try prepare()
            let child = try client.process(in: folder)
            child.arguments = ["auth", "login", console ? "--console" : "--claudeai"]
            let login = try AgentProcess(child, job: job, timeout: 180)
            defer { login.close() }
            guard try login.response(limit: 256 * 1024, keepInputOpen: true).status == 0 else { throw CLIError.signIn }
        } onCancel: {
            job.cancel()
        }
    }

    private func connect(instructions: String?) throws -> ClaudeSession {
        try job.check()
        do {
            if let session, let workspace {
                _ = try client.status(in: workspace, job: job)
                try session.pipe.beginRequest(timeout: client.timeout)
                return session
            }
            let folder = try prepare()
            let signIn = try client.status(in: folder, job: job)
            let child = try client.launch(in: folder, instructions: instructions)
            let started = try AgentProcess(
                child, job: job, timeout: model == nil ? min(client.timeout, 20) : client.timeout)
            pipe = started
            let connected = try client.session(started, signIn: signIn, discovering: model == nil)
            if let model { try connected.select(model) }
            session = connected
            return connected
        } catch let error as AssistantError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AssistantError.unreachable
        }
    }

    nonisolated func interrupt() { job.cancel() }

    nonisolated func close() async {
        interrupt()
        await shutdown()
    }

    fileprivate func shutdown() {
        job.cancel()
        session = nil
        pipe?.close()
        pipe = nil
        if let workspace { try? FileManager.default.removeItem(at: workspace) }
        workspace = nil
        client.active.withLock { $0?.removeAll { $0 === self } }
    }
}
