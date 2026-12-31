import Foundation
import Security

extension ProviderSettings {
    static let claudeChoiceKey = "claudePolishChoice"
    /// Where earlier versions saved it, when Claude Code answered for the Assistant too.
    static let sharedClaudeChoiceKey = "verifiedClaudeChoice"

    public var canRememberClaude: Bool { accounts.providers.claudeCLI?.routeID != nil }

    /// Off when `model` is empty. Claude is only ever used from a past dictation's menu.
    @discardableResult
    public func selectClaude(_ model: String) -> Bool {
        guard model.isEmpty || canUseClaude(model) else { return false }
        accounts.claudeModel = model
        issues[.claudeCLI] = nil
        rememberClaudeChoice()
        return true
    }

    public func canUseClaude(_ model: String) -> Bool {
        accounts.claudeCodePath != nil && models(.claudeCLI, for: .polish).contains { $0.id == model }
    }

    /// Why the sign-in Claude Code reported can't polish. Nil when it can, or before it's checked.
    public var claudeSignInProblem: String? {
        guard let method = claudeSignInMethod, method != "Claude.ai" else { return nil }
        return "Claude Code is using: \(method). Polish with Claude only works with a Claude.ai sign-in. "
            + "Any other sign-in would bill, or send your words, somewhere else."
    }

    private func rememberClaudeChoice() {
        forgetClaudeChoice()
        guard !accounts.claudeModel.isEmpty, let client = accounts.providers.claudeCLI,
            let installation = client.installationID, let route = client.routeID
        else { return }
        defaults.set(
            ["installation": installation, "route": route, "model": Data(accounts.claudeModel.utf8)],
            forKey: Self.claudeChoiceKey)
    }

    func forgetClaudeChoice() {
        defaults.removeObject(forKey: Self.claudeChoiceKey)
        defaults.removeObject(forKey: Self.sharedClaudeChoiceKey)
    }

    /// A choice made for the Assistant counts only if it was still on: a paused one never
    /// launched Claude Code.
    private var savedClaudeChoice: [String: Data]? {
        let shared = defaults.string(forKey: "assistantBrain") == "claudeCLI" ? Self.sharedClaudeChoiceKey : nil
        return [Self.claudeChoiceKey, shared].compactMap { $0 }
            .compactMap { defaults.dictionary(forKey: $0) as? [String: Data] }.first
    }

    /// No CLI launch for a new installation or a previous build's unverified choice.
    public func restoreClaudeChoice() async {
        guard accounts.claudeModel.isEmpty, let client = accounts.providers.claudeCLI,
            let installation = client.installationID, let saved = savedClaudeChoice,
            saved["installation"] == installation, let model = saved["model"], requests[.claudeCLI] == nil
        else { return }
        let revision = accounts.claudeRevision
        do { try await load(.claudeCLI) } catch { return }
        guard accounts.claudeRevision == revision, accounts.providers.claudeCLI === client,
            let route = client.routeID, route == saved["route"], savedClaudeChoice == saved
        else { return }
        selectClaude(String(decoding: model, as: UTF8.self))
    }

    public func needsClaudeLogin(_ error: any Error) -> Bool {
        error as? AssistantError == CLIError.signIn
    }

    public func loginToClaude() async throws {
        guard offersClaudeSetup, let client = accounts.providers.claudeCLI else { throw CancellationError() }
        try await client.login()
        try Task.checkCancellation()
        guard accounts.providers.claudeCLI === client else { throw CancellationError() }
        // They chose to sign in again. With no model picked, nothing depends on the old account.
        guard accounts.claudeModel.isEmpty else { return }
        client.forgetAccount()
        catalogs[.claudeCLI] = nil
    }

    public func installClaude() async throws {
        guard offersClaudeSetup, accounts.installationTask == nil, accounts.claudeCodePath == nil else {
            throw CancellationError()
        }
        let task = Task.detached { try await ClaudeInstaller.install() }
        accounts.installationTask = task
        defer { accounts.installationTask = nil }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        guard offersClaudeSetup, !task.isCancelled else { throw CancellationError() }
        setClaudeCodeAvailable(true)
        guard accounts.claudeCodePath != nil else { throw CLIError.configuration }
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
