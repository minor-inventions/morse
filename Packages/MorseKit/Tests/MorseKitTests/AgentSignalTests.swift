import Foundation
import MorseAgentWaiting
import MorseCore
import Testing

/// Payloads shaped like the ones Claude Code 2.1.350 and Codex 0.178 write to a hook's stdin,
/// with the private parts marked so a leak is easy to spot.
enum HookPayload {
    static let secret = "SECRET-REPLY-sk-ant-123"
    static let transcript = "/Users/someone/.claude/projects/-Users-someone-atlas/8e1c.jsonl"

    static func json(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    static let claudeStop = json([
        "session_id": "8e1c2f4a-7b55-4d0e-9a51-2f7c0e7d1b3a", "transcript_path": transcript,
        "cwd": "/Users/someone/atlas", "permission_mode": "default", "hook_event_name": "Stop",
        "stop_hook_active": false, "last_assistant_message": "Done. I put \(secret) in .env for you.",
        "prompt_id": "p-1", "background_tasks": [] as [Any],
    ])
    static let claudePermission = json([
        "session_id": "8e1c2f4a-7b55-4d0e-9a51-2f7c0e7d1b3a", "transcript_path": transcript,
        "cwd": "/Users/someone/atlas", "hook_event_name": "Notification",
        "message": "Claude needs your permission to use Bash: cat \(secret)", "notification_type": "permission_prompt",
    ])
    static let codexPermission = json([
        "session_id": "019b5a7e-codex", "transcript_path": transcript, "cwd": "/Users/someone/atlas",
        "hook_event_name": "PermissionRequest", "model": "gpt-5.5", "turn_id": "t-9", "tool_name": "Bash",
        "tool_input": ["command": "echo \(secret)", "description": secret],
    ])
}

@Suite("morse-notify: what a hook sends")
struct HookInputTests {
    let terminal = ["__CFBundleIdentifier": "com.apple.Terminal"]

    func signal(_ args: [String], _ stdin: Data?, env: [String: String] = [:]) -> AgentSignal? {
        HookInput.signal(arguments: args, stdin: stdin, environment: env, workingFolder: "/Users/someone/elsewhere")
    }

    @Test("Only the tool, session, state and destination leave the hook: never the reply, message, tool input or transcript path")
    func dropsPrivateFields() throws {
        for (payload, state) in [
            (HookPayload.claudeStop, AgentSignal.State.done), (HookPayload.claudePermission, .needsYou),
            (HookPayload.codexPermission, .needsYou),
        ] {
            let sent = try #require(signal(["--tool", "claude"], payload, env: terminal))
            #expect(sent.state == state)
            #expect(sent.destination == .init(app: .terminal, folder: "/Users/someone/atlas"))
            let wire = String(decoding: sent.encoded(), as: UTF8.self)
            #expect(!wire.contains("SECRET") && !wire.contains(".jsonl") && !wire.contains("Bash"))
            let keys = try #require(try JSONSerialization.jsonObject(with: sent.encoded()) as? [String: Any]).keys
            #expect(Set(keys).isSubset(of: ["v", "tool", "session", "state", "app", "t3", "folder"]))
        }
    }

    @Test("Hook events map to states; a subagent finishing, an idle reminder or an unknown event sends nothing")
    func events() {
        func event(_ name: String, _ type: String? = nil) -> AgentSignal.State? {
            var payload: [String: Any] = ["hook_event_name": name, "session_id": "s"]
            payload["notification_type"] = type
            return signal(["--tool", "codex"], HookPayload.json(payload))?.state
        }
        #expect(event("Stop") == .done)
        #expect(event("PermissionRequest") == .needsYou)
        #expect(event("Notification", "permission_prompt") == .needsYou)
        #expect(event("Notification", "elicitation_dialog") == .needsYou)
        #expect(event("Notification") == .needsYou)
        #expect(event("UserPromptSubmit") == .clear)
        #expect(event("SessionEnd") == .ended)
        #expect(event("SubagentStop") == nil)
        #expect(event("Notification", "idle_prompt") == nil)
        #expect(event("Notification", "auth_success") == nil)
        #expect(event("PreToolUse") == nil)
        // Without a payload, only an explicit state sends anything.
        #expect(signal(["--tool", "cursor"], nil) == nil)
        #expect(signal(["--tool", "cursor", "--state", "done"], nil)?.destination.folder == "/Users/someone/elsewhere")
    }

    @Test("Bad arguments send nothing, so a typo in a hook never sends something half-understood")
    func arguments() {
        let stop = HookPayload.claudeStop
        #expect(signal([], stop) == nil)
        #expect(signal(["--tool"], stop) == nil)
        #expect(signal(["--tool", "claude", "--colour", "red"], stop) == nil)
        #expect(signal(["--tool", "claude", "--tool", "codex"], stop) == nil)
        #expect(signal(["--tool", "claude", "extra"], stop) == nil)
        #expect(signal(["--tool", "Claude Code"], stop) == nil)
        #expect(signal(["--tool", "claude", "--state", "urgent"], stop) == nil)
        #expect(signal(["--tool", "claude", "--state", "needsYou"], stop)?.state == .needsYou)
    }

    @Test("Morse's own agent runs are skipped")
    func ownRuns() {
        // ClaudeCLI sets this name on every run it starts (ClaudeCLIConnectionTests checks it).
        #expect(AgentSignal.ownRunVariable == "MORSE_AGENT_RUN")
        #expect(signal(["--tool", "claude"], HookPayload.claudeStop, env: [AgentSignal.ownRunVariable: "1"]) == nil)
    }

    @Test("Destinations: an app on the list, a well-formed T3 thread, a clean absolute folder; anything else dropped")
    func destinations() {
        func destination(_ env: [String: String], cwd: String = "/Users/someone/atlas") -> AgentSignal.Destination? {
            signal(["--tool", "claude"], HookPayload.json(["hook_event_name": "Stop", "cwd": cwd]), env: env)?.destination
        }
        let thread = "thread:delegated-task:command%3Amcp%3A192f-1ad2"
        #expect(destination(["__CFBundleIdentifier": "com.t3tools.t3code", "T3CODE_THREAD_ID": thread]) ==
            .init(app: .t3Code, t3Thread: thread, folder: "/Users/someone/atlas"))
        #expect(destination(["__CFBundleIdentifier": "com.evil.app"])?.app == nil)
        #expect(destination(["TERM_PROGRAM": "iTerm.app"])?.app == .iTerm)
        #expect(destination(["T3CODE_THREAD_ID": "t3code://threads/x/y"])?.t3Thread == nil)
        #expect(destination(["T3CODE_THREAD_ID": "a b"])?.t3Thread == nil)
        #expect(destination([:], cwd: "relative/path")?.folder == nil)
        #expect(destination([:], cwd: "/Users/someone/../../etc")?.folder == "/etc")
        #expect(destination([:], cwd: "/Users/some\none")?.folder == nil)
    }

    @Test("Malformed or oversized stdin sends nothing unless the arguments name a state")
    func malformed() {
        #expect(signal(["--tool", "claude"], Data("{not json".utf8)) == nil)
        #expect(signal(["--tool", "claude"], Data("[1,2]".utf8)) == nil)
        #expect(signal(["--tool", "claude"], Data([0xFF, 0xFE, 0x00])) == nil)
        #expect(signal(["--tool", "claude", "--state", "done"], Data("{not json".utf8))?.state == .done)
        // A session id that fails its check is dropped and the folder keys the session.
        let odd = HookPayload.json(["hook_event_name": "Stop", "session_id": String(repeating: "x", count: 500)])
        #expect(signal(["--tool", "claude"], odd)?.session == nil)
    }
}

@Suite("The message on the socket")
struct AgentSignalWireTests {
    let sample = AgentSignal(
        tool: "claude", session: "8e1c", state: .needsYou,
        destination: .init(app: .t3Code, t3Thread: "thread:abc", folder: "/Users/someone/atlas"))!

    func wire(_ text: String) -> AgentSignal? { AgentSignal(wire: Data(text.utf8)) }

    @Test("Round trip")
    func roundTrip() {
        #expect(AgentSignal(wire: sample.encoded()) == sample)
        #expect(sample.encoded().count < AgentSignal.maxBytes)
    }

    @Test("Refuses unknown fields, unknown apps, links, other versions, wrong types and oversize")
    func refuses() {
        #expect(wire(#"{"v":1,"tool":"claude","state":"done"}"#) != nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","url":"https://x"}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","command":"rm -rf ~"}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","app":"com.evil.app"}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","t3":"t3code://threads/a/b"}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","folder":"~/x"}"#) == nil)
        #expect(wire(#"{"v":2,"tool":"claude","state":"done"}"#) == nil)
        #expect(wire(#"{"v":true,"tool":"claude","state":"done"}"#) == nil)
        #expect(wire(#"{"v":"1","tool":"claude","state":"done"}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","session":7}"#) == nil)
        #expect(wire(#"{"v":1,"tool":"claude","state":"panic"}"#) == nil)
        #expect(wire(#"{"v":1,"state":"done"}"#) == nil)
        #expect(wire("{\"v\":1,\"tool\":\"claude\",\"state\":\"done\"}\n{\"v\":1}") == nil)
        let long = String(repeating: "a", count: 3000)
        #expect(wire(#"{"v":1,"tool":"claude","state":"done","folder":"/\#(long)"}"#) == nil)
        #expect(wire("") == nil)
        #expect(AgentSignal(wire: Data(repeating: 0x7B, count: 10_000)) == nil)
    }

    @Test("The helper finds its own app's socket: Morse's, Morse Dev's, or none in another app")
    func socketPath() throws {
        #expect(SignalSocket.appName(bundleID: AppIdentity.release.bundleID) == AppIdentity.release.name)
        #expect(SignalSocket.appName(bundleID: AppIdentity.dev.bundleID) == AppIdentity.dev.name)
        #expect(SignalSocket.appName(bundleID: "com.evil.app") == nil)
        let url = SignalSocket.url(appName: "Morse")
        #expect(url.path.hasSuffix("/Library/Application Support/Morse/Agents/waiting.sock"))
        // Inside a Morse bundle the environment can't redirect it.
        let folder = TestFolder()
        try folder.write("Fake/Contents/Info.plist", plist("fyi.savi.morse.dev"))
        let helper = try folder.executable("Fake/Contents/Helpers/morse-notify", "")
        #expect(SignalSocket.url(helper: helper, override: "/tmp/elsewhere.sock") == SignalSocket.url(appName: "Morse Dev"))
        try folder.write("Other/Contents/Info.plist", plist("com.other"))
        let other = try folder.executable("Other/Contents/Helpers/morse-notify", "")
        #expect(SignalSocket.url(helper: other, override: "/tmp/elsewhere.sock") == nil)
        let loose = try folder.executable("bin/morse-notify", "")
        #expect(SignalSocket.url(helper: loose, override: "/tmp/x.sock")?.path == "/tmp/x.sock")
    }

    func plist(_ id: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>\
        <key>CFBundleIdentifier</key><string>\(id)</string></dict></plist>
        """
    }
}
