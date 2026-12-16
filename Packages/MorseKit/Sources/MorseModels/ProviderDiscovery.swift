import Foundation

extension ProviderSettings {
    enum Presence: Sendable { case missing, installed, signedIn, unknown }

    public enum ProviderIssue: Equatable, Sendable {
        case install, signIn, other(String)

        var message: String {
            switch self {
            case .install: "Not installed"
            case .signIn: "Sign in again"
            case .other(let message): message
            }
        }
    }

    public func agentIssue(_ item: ProviderItem) -> ProviderIssue? {
        guard item.agent else { return nil }
        if detected[item] == .missing { return .install }
        return issues[item]
    }

    /// Settings checks installed agents. Assistant checks just its paused agent.
    /// Use local status commands, never login files or a model request.
    public func discover(only item: ProviderItem? = nil) async {
        await discover { agent in
            if let item, agent != item { return .unknown }
            return await Self.presence(of: agent)
        }
    }

    /// A local status check can establish a login without fetching a model list.
    public func hasAgentLogin(_ item: ProviderItem) -> Bool {
        detected[item] == .signedIn && issues[item] != .signIn && issues[item] != .install
    }

    func discover(using probe: @escaping @Sendable (ProviderItem) async -> Presence) async {
        let token = UUID()
        discovery = token
        let before = requests
        let agents = all.filter { $0.agent && !ignored($0) }
        await withTaskGroup(of: (ProviderItem, Presence).self) { group in
            for agent in agents {
                group.addTask { (agent, await probe(agent)) }
            }
            for await (agent, status) in group {
                guard discovery == token, status != .unknown, !Task.isCancelled, !ignored(agent),
                    before[agent] == requests[agent], let source = connection(agent)
                else { continue }
                // Antigravity can only confirm installation here. Keep an explicit account check.
                if agent == .antigravity && status == .installed && detected[agent] == .signedIn { continue }
                detected[agent] = status
                if issues[agent] == .install || (status == .signedIn && issues[agent] == .signIn) {
                    issues[agent] = nil
                    catalogs[source] = nil
                }
                if status == .missing || (agent != .antigravity && status == .installed) {
                    catalogs[source] = nil
                    if !assistant.model(for: source).isEmpty {
                        catalogs[source] = []
                        issues[agent] = status == .missing ? .install : .signIn
                    }
                }
            }
        }
    }

    func ignored(_ item: ProviderItem) -> Bool {
        guard let key = item.cloud?.rawValue else { return false }
        return defaults.bool(forKey: "ignoreLogin." + key)
    }

    func ignore(_ item: ProviderItem, _ value: Bool) {
        guard item.agent, let key = item.cloud?.rawValue else { return }
        defaults.set(value, forKey: "ignoreLogin." + key)
        if value { detected[item] = nil }
    }

    nonisolated static func presence(of item: ProviderItem, executable: URL? = nil) async -> Presence {
        switch item {
        case .antigravity: return AntigravityInstallation.standard.executable == nil ? .missing : .installed
        case .codex, .claudeCode:
            let name = item == .codex ? "codex" : "claude"
            guard let file = executable ?? AgentProcess.executable(named: name, mise: name) else { return .missing }
            let args = item == .codex ? ["login", "status"] : ["auth", "status"]
            let result: Presence? = try? await AgentProcess.run(
                on: DispatchQueue(label: "fyi.savi.morse.login.\(name)", qos: .utility), timeout: 4,
                statusOnStandardError: item == .codex,
                launch: { directory in
                    let process = Process()
                    process.executableURL = file
                    process.arguments = args
                    process.currentDirectoryURL = directory
                    process.environment = [
                        "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
                        "TERM": "dumb", "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
                    ]
                    return process
                }
            ) { pipe, _ in
                guard item == .codex else { return try pipe.exitedSuccessfully() ? .signedIn : .installed }
                return try codexLogin(pipe)
            }
            return result ?? .unknown
        default: return .missing
        }
    }

    /// Read past warnings, without retaining any account details. A successful
    /// status check can also mean an API key, which cannot be used for Codex.
    private nonisolated static func codexLogin(_ pipe: AgentProcess) throws -> Presence {
        do {
            for _ in 0..<32 {
                var line = try pipe.line(limit: 4096)
                if line.last == 13 { line.removeLast() }
                if line == Data("Logged in using ChatGPT".utf8) {
                    return try pipe.exitedSuccessfully() ? .signedIn : .unknown
                }
                if line.starts(with: "Logged in using ".utf8) || line == Data("Not logged in".utf8) {
                    _ = try pipe.exitedSuccessfully()
                    return .installed
                }
            }
        } catch AssistantError.cutOff {
            return try pipe.exitedSuccessfully() ? .installed : .unknown
        }
        return .unknown
    }

    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .local { return assistant.hasLocalChoice }
            if item == .onDevice || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if item.agent, let source = connection(item) {
                return hasAgentLogin(item) || !assistant.model(for: source).isEmpty || assistant.selectedItem == item
            }
            if case .api(let provider) = item, provider.editableAddress {
                // Keys are scoped to a host. An optional localhost key doesn't
                // mean every suggested port on that host is configured.
                return cleanup.hasServer(provider)
            }
            return hasKey(item) || !usedFor(item).isEmpty
        }
    }
}
