import Foundation

extension ProviderSettings {
    enum Presence: Sendable { case missing, installed, signedIn }

    /// Only while Settings is open. Use the CLI's status command, never its login files or models API.
    public func discover() async {
        await discover { await Self.presence(of: $0) }
    }

    /// A local status check can establish a login without fetching a model list.
    public func hasAgentLogin(_ item: ProviderItem) -> Bool {
        detected[item] == .signedIn && issues[item] != "Sign in again" && issues[item] != "Not installed"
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
                guard discovery == token, !Task.isCancelled, !ignored(agent),
                    before[agent] == requests[agent], let source = connection(agent)
                else { continue }
                detected[agent] = status
                // Antigravity only reports installation here. Its account check is explicit.
                if status == .missing || (agent != .antigravity && status != .signedIn) {
                    catalogs[source] = nil
                    if !assistant.model(for: source).isEmpty {
                        catalogs[source] = []
                        issues[agent] = status == .missing ? "Not installed" : "Sign in again"
                    }
                } else if issues[agent] == "Not installed" || (status == .signedIn && issues[agent] == "Sign in again")
                {
                    issues[agent] = nil
                    catalogs[source] = nil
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
            let signedIn = try? await AgentProcess.run(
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
                // login status also succeeds for API keys. The CLI prints the
                // authentication method to stderr. Keep no account details.
                if item == .codex, try pipe.line(limit: 4096) != Data("Logged in using ChatGPT".utf8) { return false }
                return try pipe.exitedSuccessfully()
            }
            return signedIn == true ? .signedIn : .installed
        default: return .missing
        }
    }

    public var configured: [ProviderItem] {
        all.filter { item in
            if item == .local { return assistant.hasLocalChoice }
            if item == .onDevice || item == .chatGPT(nil) { return false }
            if case .chatGPT = item { return true }
            if item.agent, let source = connection(item) {
                return detected[item] == .signedIn || catalogs[source] != nil
                    || !assistant.model(for: source).isEmpty || issues[item] != nil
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
