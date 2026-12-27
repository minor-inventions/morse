import Foundation

/// What `morse-notify` makes of one hook call: its arguments, the JSON the agent wrote to
/// its stdin and its environment, reduced to an `AgentSignal`, or nil when there's nothing
/// to send.
///
/// The hook's JSON carries far more than Morse may see: Claude Code's and Codex's Stop
/// payloads hold the last reply (`last_assistant_message`) and the transcript's path, a
/// notification's `message`, a permission request's `tool_input`. Only `hook_event_name`,
/// `notification_type`, `session_id` and `cwd` are read, plus whether `agent_id` is there (a
/// subagent's call); nothing else is copied anywhere, and the transcript is never opened. A
/// PostToolUse payload holds the tool's whole input and output: none of it is read either.
public enum HookInput {
    /// Largest stdin read. A bigger payload (a very long last reply) isn't parsed: the
    /// arguments alone decide.
    public static let maxStdin = 4 * 1024 * 1024

    /// `arguments` without the program's name. Flags: `--tool <name>` (required),
    /// `--state done|needsYou|clear|ended|answered` (overrides the event), `--session <id>`, `--folder <path>`.
    public static func signal(
        arguments: [String], stdin: Data?, environment: [String: String], workingFolder: String?
    ) -> AgentSignal? {
        // Morse's own agent runs. Their hooks are off already (ClaudeCLI); this is the backstop.
        guard environment[AgentSignal.ownRunVariable] == nil, let flags = flags(arguments),
            let tool = flags["tool"]
        else { return nil }
        let payload = stdin.flatMap { $0.isEmpty ? nil : try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let state: AgentSignal.State
        if let override = flags["state"] {
            guard let named = AgentSignal.State(rawValue: override) else { return nil }
            state = named
        } else {
            guard let event = payload?["hook_event_name"] as? String,
                let named = Self.state(
                    event: event, notification: payload?["notification_type"] as? String,
                    subagent: payload?["agent_id"] != nil)
            else { return nil }
            state = named
        }
        let session = flags["session"] ?? (payload?["session_id"] as? String)
        let folder = flags["folder"] ?? (payload?["cwd"] as? String) ?? workingFolder
        let app =
            environment["__CFBundleIdentifier"].flatMap(AgentSignal.KnownApp.init(rawValue:))
            ?? environment["TERM_PROGRAM"].flatMap(AgentSignal.KnownApp.terminalProgram)
        let destination = AgentSignal.Destination(app: app, t3Thread: environment["T3CODE_THREAD_ID"], folder: folder)
        // A session id that fails its check is dropped; the folder then keys the session.
        return AgentSignal(tool: tool, session: session, state: state, destination: destination)
            ?? AgentSignal(tool: tool, session: nil, state: state, destination: destination)
    }

    /// Hook events, named alike by Claude Code and Codex. Anything unlisted (SubagentStop
    /// included: a subagent finishing inside a session isn't the session waiting) sends nothing.
    static func state(event: String, notification: String?, subagent: Bool = false) -> AgentSignal.State? {
        switch event {
        // A tool ran, so a prompt about it was answered. Not a subagent's tool: a subagent
        // working in the background mustn't clear a question the main agent is still asking.
        case "PostToolUse": subagent ? nil : .answered
        case "Stop": .done
        case "PermissionRequest": .needsYou
        case "Notification":
            switch notification {
            // Older Claude Codes sent no type; those notifications were all prompts.
            case nil, "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                .needsYou
            // idle_prompt repeats a Stop a minute later; the rest aren't about waiting.
            default: nil
            }
        case "UserPromptSubmit": .clear
        case "SessionEnd": .ended
        default: nil
        }
    }

    /// Each flag once, each with a value; an unknown flag or a stray word makes the call
    /// invalid, so a typo in a hook never sends something half-understood.
    static func flags(_ arguments: [String]) -> [String: String]? {
        let known: Set<String> = ["tool", "state", "session", "folder"]
        var flags: [String: String] = [:]
        var rest = arguments[...]
        while let flag = rest.popFirst() {
            guard flag.hasPrefix("--"), case let name = String(flag.dropFirst(2)), known.contains(name),
                flags[name] == nil, let value = rest.popFirst()
            else { return nil }
            flags[name] = value
        }
        return flags
    }
}

extension HookInput {
    /// Reads `fd` (the hook's stdin) to its end, for at most `timeout`. Nil when it's a
    /// terminal (someone typed the command), longer than `maxStdin`, or still open at the
    /// deadline: the arguments alone then decide. Never blocks past the deadline.
    public static func read(_ fd: Int32 = STDIN_FILENO, timeout: Duration = .milliseconds(500)) -> Data? {
        read(fd, timeout: timeout, willWait: {})
    }

    /// `read`, calling `willWait` each time the pipe is drained and the read is about to wait,
    /// so a test can close the writer exactly then instead of guessing with a sleep.
    static func read(_ fd: Int32, timeout: Duration, willWait: () -> Void) -> Data? {
        guard isatty(fd) == 0 else { return nil }
        let deadline = ContinuousClock.now + timeout
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return nil }
        defer { _ = fcntl(fd, F_SETFL, flags) }
        var data = Data()
        var tooLong = false
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                // Past the limit, keep reading and drop it: closing early would hand the
                // agent a broken pipe.
                if !tooLong { data.append(contentsOf: buffer[..<count]) }
                if data.count > maxStdin {
                    tooLong = true
                    data = Data()
                }
            } else if count == 0 {
                return tooLong ? nil : data
            } else if errno == EAGAIN || errno == EINTR {
                // Wakes on hangup too: the next read then returns 0 and what came is kept.
                willWait()
                guard SignalSocket.wait(fd, for: Int16(POLLIN), until: deadline) else { return nil }
            } else {
                return nil
            }
        }
    }
}
