import Foundation
import Security

extension ProviderSettings {
    static let claudeChoiceKey = "verifiedClaudeChoice"

    public var canRememberClaude: Bool { assistant.providers.claudeCLI?.routeID != nil }

    func rememberClaudeChoice(_ choice: ModelSelection) {
        guard choice.connection == .claudeCLI, let client = assistant.providers.claudeCLI,
            let installation = client.installationID, let route = client.routeID
        else {
            defaults.removeObject(forKey: Self.claudeChoiceKey)
            return
        }
        defaults.set(
            ["installation": installation, "route": route, "model": Data(choice.modelID.utf8)],
            forKey: Self.claudeChoiceKey)
    }

    /// No CLI launch for a new installation, a paused assistant or a previous build's unverified choice.
    public func restoreClaudeChoice() async {
        guard assistant.cloud == .claudeCLI, assistant.brain == .off,
            defaults.string(forKey: "assistantBrain") == AssistantSettings.Cloud.claudeCLI.rawValue,
            let client = assistant.providers.claudeCLI, let installation = client.installationID,
            let saved = defaults.dictionary(forKey: Self.claudeChoiceKey) as? [String: Data],
            saved["installation"] == installation, saved["model"] == Data(assistant.cloudModel.utf8),
            requests[.claudeCLI] == nil
        else { return }
        let revision = assistant.selectionRevision
        do { try await load(.claudeCLI) } catch { return }
        guard assistant.selectionRevision == revision, assistant.providers.claudeCLI === client,
            let route = client.routeID, route == saved["route"],
            defaults.dictionary(forKey: Self.claudeChoiceKey) as? [String: Data] == saved
        else { return }
        select(selection(.claudeCLI, model: assistant.cloudModel))
    }

    public func needsClaudeLogin(_ error: any Error) -> Bool {
        error as? AssistantError == CLIError.signIn
    }

    public func loginToClaude(console: Bool) async throws {
        guard offersClaudeSetup, let client = assistant.providers.claudeCLI else { throw CancellationError() }
        try await client.login(console: console)
        try Task.checkCancellation()
        guard assistant.providers.claudeCLI === client else { throw CancellationError() }
    }

    public func installClaude() async throws {
        guard offersClaudeSetup, assistant.installationTask == nil, assistant.claudeCodePath == nil else {
            throw CancellationError()
        }
        let task = Task.detached { try await ClaudeInstaller.install() }
        assistant.installationTask = task
        defer { assistant.installationTask = nil }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        guard offersClaudeSetup, !task.isCancelled else { throw CancellationError() }
        setClaudeCodeAvailable(true)
        guard assistant.claudeCodePath != nil else { throw CLIError.configuration }
    }
}

enum ClaudeInstaller {
    static func verify(_ file: URL) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let rule = """
            anchor apple generic and identifier "com.anthropic.claude-code" and certificate leaf[subject.OU] = "Q6L2SF6YDW" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists
            """
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
            SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
        else { throw CLIError.incompatible }
    }

    static func install() async throws {
        // Explicit setup downloads the signed native installer directly from Anthropic.
        let base = URL(string: "https://downloads.claude.ai/claude-code-releases/")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, info) = try await session.data(from: base.appending(path: "latest"))
        let version = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (info as? HTTPURLResponse)?.statusCode == 200,
            version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil
        else { throw CLIError.incompatible }
        #if arch(arm64)
            let platform = "darwin-arm64"
        #else
            let platform = "darwin-x64"
        #endif
        let (file, response) = try await session.download(from: base.appending(path: "\(version)/\(platform)/claude"))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CLIError.incompatible }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        let binary = folder.appending(path: "claude")
        try files.moveItem(at: file, to: binary)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        try verify(binary)
        try Task.checkCancellation()
        let child = Process()
        child.executableURL = binary
        child.currentDirectoryURL = folder
        child.environment = [
            "HOME": files.homeDirectoryForCurrentUser.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "USER": NSUserName(), "TMPDIR": folder.path, "TERM": "dumb",
        ]
        child.arguments = ["install"]
        let job = AgentJob()
        try await withTaskCancellationHandler {
            let installer = try AgentProcess(child, job: job, timeout: 180)
            defer { installer.close() }
            guard try installer.response(limit: 1024 * 1024).status == 0 else { throw CLIError.configuration }
        } onCancel: {
            job.cancel()
        }
    }
}
