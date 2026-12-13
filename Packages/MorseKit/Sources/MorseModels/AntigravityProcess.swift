import Foundation

/// One operation per process. The CLI may keep a conversation, but the next
/// question never resumes a session belonging to an earlier job (ADR 0053).
struct AntigravityInstallation: Sendable {
    var executable: URL?
    var profile: URL
    var timeout: TimeInterval?

    static var standard: Self {
        let manager = FileManager.default
        return Self(
            executable: AgentProcess.executable(named: "agy", mise: "antigravity-cli"),
            profile: manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(
                path: "Morse/Antigravity"))
    }

    func launch(in workspace: URL) throws -> Process {
        guard let executable, AgentProcess.isExecutable(executable) else { throw AntigravityError.missing }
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
