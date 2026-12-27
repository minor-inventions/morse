import Foundation
import Testing

@testable import MorseAgentWaiting

@Suite("Going back to a waiting session")
struct GoingBackTests {
    let environment = "012388bc-f163-42f2-885b-8d0a28053c58"
    typealias Destination = AgentSignal.Destination

    @Test("A T3 Code thread opens with T3 Code's own link, built by Morse")
    func t3Thread() {
        let route = GoingBack.route(
            .init(app: .t3Code, t3Thread: "6b0f3c2e-9a4d-4f1e-8c2b-7d5e1a3f9b10", folder: "/Users/someone/atlas"),
            t3Environment: environment)
        #expect(
            route
                == .t3Thread(
                    URL(
                        string:
                            "t3code://threads/012388bc-f163-42f2-885b-8d0a28053c58/6b0f3c2e-9a4d-4f1e-8c2b-7d5e1a3f9b10"
                    )!
                ))
        // A delegated thread's id holds `:` and `%XX`: escaped as one path segment.
        let delegated = GoingBack.t3Link(environment: environment, thread: "thread:task:command%3Amcp%3A2b54")
        #expect(delegated?.absoluteString == "t3code://threads/\(environment)/thread%3Atask%3Acommand%253Amcp%253A2b54")
        #expect(delegated?.host == "threads" && delegated?.pathComponents.count == 3 && delegated?.query == nil)
    }

    @Test("Without T3 Code's environment id, or with a thread that fails the strict check, T3 Code just comes forward")
    func t3Fallback() {
        let destination = Destination(app: .t3Code, t3Thread: "6b0f3c2e", folder: "/p")
        #expect(GoingBack.route(destination, t3Environment: nil) == .app(.t3Code, folder: nil))
        #expect(GoingBack.route(destination, t3Environment: "not-a-uuid") == .app(.t3Code, folder: nil))
        // Passes the wire's check, fails the link's: a bare or broken escape, a leading dot.
        for thread in ["a%", "a%2", "a%zz", "%2e%2e", ".hidden", "..", "%", "a%2F..%2F..", "a%2fb"] {
            #expect(Destination.isThread(thread))
            #expect(GoingBack.t3Link(environment: environment, thread: thread) == nil, "\(thread)")
            #expect(GoingBack.route(.init(t3Thread: thread), t3Environment: environment) == .app(.t3Code, folder: nil))
        }
        #expect(GoingBack.t3Link(environment: "../../x/0123-4567-89ab-cdef-0123456789ab", thread: "a") == nil)
    }

    @Test("A spoofed destination can't open anything off the list: no URL, no command, no other app")
    func spoofed() throws {
        // Every way a message could carry somewhere to go is refused before Morse sees it.
        for wire in [
            #"{"v":1,"tool":"claude","state":"done","app":"com.evil.Stealer"}"#,
            #"{"v":1,"tool":"claude","state":"done","t3":"https://evil.example/x"}"#,
            #"{"v":1,"tool":"claude","state":"done","t3":"x/../../settings"}"#,
            #"{"v":1,"tool":"claude","state":"done","t3":"a?b=c"}"#,
            #"{"v":1,"tool":"claude","state":"done","url":"t3code://threads/x/y"}"#,
            #"{"v":1,"tool":"claude","state":"done","command":"open -a Calculator"}"#,
            #"{"v":1,"tool":"claude","state":"done","folder":"file:///etc"}"#,
        ] {
            #expect(AgentSignal(wire: Data(wire.utf8)) == nil, "\(wire)")
        }
        // What does get through goes only to a T3 Code link Morse built, or an app on the list.
        let escaped = try #require(
            AgentSignal(
                wire: Data(#"{"v":1,"tool":"claude","state":"done","t3":"a%2F..%2F..","folder":"/etc"}"#.utf8)))
        #expect(GoingBack.route(escaped.destination, t3Environment: environment) == .app(.t3Code, folder: nil))
        let plain = try #require(
            AgentSignal(wire: Data(#"{"v":1,"tool":"claude","state":"done","t3":"x:y%3Az","folder":"/etc"}"#.utf8)))
        let route = GoingBack.route(plain.destination, t3Environment: environment)
        guard case .t3Thread(let link) = route else {
            Issue.record("expected a thread link: \(String(describing: route))")
            return
        }
        #expect(link.scheme == "t3code" && link.host == "threads" && link.pathComponents.count == 3)
        #expect(link.query == nil && link.fragment == nil && link.lastPathComponent == "x:y%3Az")
        for app in AgentSignal.KnownApp.allCases {
            guard case .app(let routed, _) = GoingBack.route(.init(app: app), t3Environment: environment) else {
                Issue.record("\(app)")
                continue
            }
            #expect(routed == app)
        }
        // No app and no thread: nowhere to go, whatever the folder says.
        #expect(GoingBack.route(.init(folder: "/Applications/Calculator.app"), t3Environment: environment) == nil)
    }

    @Test("Terminals and editors come forward with the window showing the session's folder")
    func apps() {
        #expect(
            GoingBack.route(.init(app: .terminal, folder: "/Users/someone/atlas"), t3Environment: environment)
                == .app(.terminal, folder: "/Users/someone/atlas"))
        // Codex in T3 Code has no thread id: T3 Code comes forward.
        #expect(
            GoingBack.route(.init(app: .t3Code, folder: "/p"), t3Environment: environment)
                == .app(.t3Code, folder: "/p"))
    }

    @Test("T3 Code's environment id is read from its own file and checked")
    func environmentFile() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("going-back-\(UUID().uuidString)")
        let folder = home.appendingPathComponent(".t3/userdata")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = folder.appendingPathComponent("environment-id")
        #expect(GoingBack.t3Environment(home: home) == nil)
        try Data("\(environment)\n".utf8).write(to: file)
        #expect(GoingBack.t3Environment(home: home) == environment)
        try Data("../../evil".utf8).write(to: file)
        #expect(GoingBack.t3Environment(home: home) == nil)
    }

    @Test("Picking the window: its document in the folder first, else its title naming the folder")
    func windows() {
        let folder = "/Users/someone/atlas"
        let windows = [
            AgentWindow(title: "atlas-site — zsh — 80×24", document: URL(fileURLWithPath: "/Users/someone/atlas-site")),
            AgentWindow(title: "✳ Fix the login bug", document: URL(fileURLWithPath: "/Users/someone/atlas/App")),
            AgentWindow(title: "atlas — claude", document: nil),
        ]
        #expect(AgentWindow.pick(windows, folder: folder) == 1)
        #expect(AgentWindow.pick(Array(windows[0...0] + windows[2...2]), folder: folder) == 1)
        #expect(AgentWindow.pick(Array(windows[0...0]), folder: folder) == nil)
        #expect(AgentWindow.pick(windows, folder: nil) == nil)
        // Whole names only.
        #expect(AgentWindow(title: "App.swift — atlas", document: nil).shows(folder: folder))
        #expect(AgentWindow(title: "~/atlas (zsh)", document: nil).shows(folder: folder))
        #expect(!AgentWindow(title: "atlas2 — zsh", document: nil).shows(folder: folder))
        #expect(!AgentWindow(title: "my-atlas", document: nil).shows(folder: folder))
        #expect(
            !AgentWindow(title: nil, document: URL(string: "https://example.com/Users/someone/atlas")).shows(
                folder: folder))
    }
}

@Suite("Clearing a waiting session")
struct ClearingTests {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let terminal = AgentSignal.KnownApp.terminal.rawValue

    func signal(
        _ session: String, _ state: AgentSignal.State, app: AgentSignal.KnownApp? = .terminal,
        thread: String? = nil, folder: String? = "/Users/someone/atlas"
    ) -> AgentSignal {
        AgentSignal(
            tool: "claude", session: session, state: state,
            destination: .init(app: app, t3Thread: thread, folder: folder))!
    }

    @Test(
        "Bringing the session's window forward clears a finished session; a different window, app or a needs-you doesn't"
    )
    func cameForward() {
        var list = Waiting()
        list.receive(signal("a", .done), at: start)
        list.receive(signal("b", .needsYou), at: start)
        list.receive(signal("c", .done, folder: "/Users/someone/other"), at: start)
        list.receive(signal("d", .done, app: .iTerm), at: start)
        #expect(list.waits(in: terminal) && !list.waits(in: "com.apple.Safari"))

        let other = AgentWindow(title: "other — zsh", document: nil)
        let changed1 = list.cameForward(app: "com.apple.Safari", window: other)
        #expect(!changed1)
        let changed2 = list.cameForward(app: terminal, window: nil)
        #expect(!changed2)
        let changed3 = list.cameForward(
            app: terminal,
            window: AgentWindow(title: "✳ Claude", document: URL(fileURLWithPath: "/Users/someone/atlas")))
        #expect(changed3)
        #expect(Set(list.items.map(\.key.session)) == ["id:b", "id:c", "id:d"])
        let changed4 = list.cameForward(app: terminal, window: other)
        #expect(changed4)
        #expect(Set(list.items.map(\.key.session)) == ["id:b", "id:d"])
        #expect(!list.waits(in: terminal))
    }

    @Test("A session without a folder clears when its app comes forward; a T3 Code thread waits for its click")
    func noFolderAndThreads() {
        var list = Waiting()
        list.receive(signal("a", .done, folder: nil), at: start)
        list.receive(signal("t", .done, app: .t3Code, thread: "6b0f3c2e"), at: start)
        list.receive(signal("x", .done, app: .t3Code), at: start)
        let changed5 = list.cameForward(app: terminal, window: nil)
        #expect(changed5)
        #expect(!list.waits(in: terminal))
        let t3 = AgentSignal.KnownApp.t3Code.rawValue
        let changed6 = list.cameForward(app: t3, window: AgentWindow(title: "atlas / Fix login", document: nil))
        #expect(changed6)
        #expect(list.items.map(\.key.session) == ["id:t"])
        #expect(!list.waits(in: t3))
        let changed7 = list.clear(list.items[0].key)
        #expect(changed7)
    }

    @Test("An approved prompt clears its needs-you; a done stays, and other sessions are untouched")
    func answered() {
        var list = Waiting()
        list.receive(signal("a", .needsYou), at: start)
        list.receive(signal("b", .needsYou), at: start)
        list.receive(signal("c", .done), at: start)
        let changed8 = list.receive(signal("a", .answered), at: start + 5)
        #expect(changed8)
        let changed9 = list.receive(signal("c", .answered), at: start + 5)
        #expect(!changed9)
        let changed10 = list.receive(signal("z", .answered), at: start + 5)
        #expect(!changed10)
        #expect(Set(list.items.map(\.key.session)) == ["id:b", "id:c"])
        #expect(list.takeArrival()?.item.key.session == "id:c")
    }
}

@Suite("morse-notify: PostToolUse")
struct PostToolUseTests {
    static let secret = "SECRET-sk-ant-999"
    // Shaped like Claude Code 2.1.358's PostToolUse payload on this Mac (field names checked 2026-12-26).
    static func payload(subagent: Bool = false, output: Int = 0) -> Data {
        var object: [String: Any] = [
            "session_id": "6cb4739b-5cfe-4c1c-899c-1f0a34321fd8", "transcript_path": "/Users/someone/.claude/x.jsonl",
            "cwd": "/Users/someone/atlas", "scratchpad_dir": "/tmp/x", "prompt_id": "p", "permission_mode": "default",
            "effort": ["level": "high"], "model": "claude", "context_window": ["used": 1],
            "hook_event_name": "PostToolUse", "tool_name": "Bash",
            "tool_input": ["command": "cat \(secret)", "description": secret],
            "tool_response": [
                "stdout": secret + String(repeating: "x", count: output), "stderr": "", "interrupted": false,
            ],
            "tool_use_id": "toolu_01", "duration_ms": 12,
        ]
        if subagent {
            object["agent_id"] = "a04a479d639422aee"
            object["agent_type"] = "general-purpose"
        }
        return try! JSONSerialization.data(withJSONObject: object)
    }

    func signal(_ stdin: Data) -> AgentSignal? {
        HookInput.signal(
            arguments: ["--tool", "claude"], stdin: stdin, environment: ["__CFBundleIdentifier": "com.apple.Terminal"],
            workingFolder: nil)
    }

    @Test("A tool that ran sends `answered`, with the tool's input and output dropped")
    func answered() throws {
        let sent = try #require(signal(Self.payload()))
        #expect(sent.state == .answered && sent.session == "6cb4739b-5cfe-4c1c-899c-1f0a34321fd8")
        let wire = String(decoding: sent.encoded(), as: UTF8.self)
        #expect(
            !wire.contains("SECRET") && !wire.contains("Bash") && !wire.contains("toolu") && !wire.contains(".jsonl"))
        #expect(AgentSignal(wire: sent.encoded()) == sent)
    }

    @Test("A subagent's tool sends nothing: it mustn't clear a question the main agent is still asking")
    func subagent() {
        #expect(signal(Self.payload(subagent: true)) == nil)
    }
}
