import Foundation
import Testing

@testable import MorseShell

@Suite("Settings adds and removes coding agents' hooks")
struct AgentHooksTests {
    let helper = "/Applications/Morse.app/Contents/Helpers/morse-notify"
    var claude: AgentHooks { AgentHooks(tool: .claude, helper: helper) }
    var codex: AgentHooks { AgentHooks(tool: .codex, helper: helper) }

    private func data(_ text: String) -> Data { Data(text.utf8) }
    private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
    private func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// A settings file a person keeps: their own hooks, permissions and env, four-space indent.
    let theirs = """
        {
            "permissions": {
                "allow": ["Bash(git status)"]
            },
            "env": { "FOO": "bar" },
            "hooks": {
                "Stop": [
                    {
                        "matcher": "",
                        "hooks": [{ "type": "command", "command": "say done" }]
                    }
                ],
                "PreToolUse": [{ "matcher": "Bash", "hooks": [{ "type": "command", "command": "./check.sh" }] }]
            },
            "theme": "dark"
        }

        """

    @Test("The command is the guide's, quoted as the guide quotes Morse Dev")
    func command() {
        #expect(
            claude.command
                == "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true"
        )
        let dev = AgentHooks(tool: .codex, helper: "/Applications/Morse Dev.app/Contents/Helpers/morse-notify")
        #expect(dev.command.hasPrefix("m=\"/Applications/Morse Dev.app/Contents/Helpers/morse-notify\"; "))
        #expect(AgentHooks.shellQuoted("/a/it's $HOME") == "'/a/it'\\''s $HOME'")
        #expect(AgentHooks.helperPath(in: dev.command) == "/Applications/Morse Dev.app/Contents/Helpers/morse-notify")
    }

    @Test("A missing or empty file becomes one with Morse's hooks, every event, readable by the tool")
    func missingAndEmpty() throws {
        for contents in [nil, data(""), data("  \n")] {
            #expect(claude.status(contents) == .notConnected)
            let made = try claude.connect(contents)
            #expect(claude.status(made) == .connected)
            let hooks = try #require(object(made)["hooks"] as? [String: [[String: Any]]])
            #expect(Set(hooks.keys) == Set(AgentHooks.Tool.claude.events))
            let first = try #require(hooks["Stop"]?.first?["hooks"] as? [[String: Any]])
            #expect(first.first?["command"] as? String == claude.command)
            #expect(first.first?["timeout"] as? Int == 5)
        }
        let codexFile = try codex.connect(nil)
        let codexHooks = try #require(object(codexFile)["hooks"] as? [String: Any])
        #expect(Set(codexHooks.keys) == ["Stop", "PermissionRequest", "UserPromptSubmit"])
        // Remove leaves Codex's hooks-only file with nothing in it, so it goes.
        #expect(try codex.remove(codexFile) == .delete)
    }

    @Test("An empty object gains hooks and goes back to an empty object")
    func emptyObject() throws {
        let made = try claude.connect(data("{}"))
        #expect(claude.status(made) == .connected)
        #expect(try claude.remove(made) == .write(data("{}")))
    }

    @Test("Other hooks, permissions and env keep their bytes; Remove gives back the file byte for byte")
    func otherHooks() throws {
        let original = data(theirs)
        let connected = try claude.connect(original)
        #expect(claude.status(connected) == .connected)
        let after = object(connected)
        #expect((after["env"] as? [String: String]) == ["FOO": "bar"])
        #expect(after["theme"] as? String == "dark")
        let hooks = try #require(after["hooks"] as? [String: [[String: Any]]])
        // Theirs first, Morse's after it.
        #expect(hooks["Stop"]?.count == 2)
        #expect(((hooks["Stop"]?[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "say done")
        #expect(hooks["PreToolUse"]?.count == 1)
        // The file's own four-space indent.
        #expect(text(connected).contains("\n        \"Notification\": [\n            { \"hooks\": "))
        // Only additions: every line of theirs is still there, in order.
        #expect(text(connected).contains("\"permissions\": {\n        \"allow\": [\"Bash(git status)\"]\n    },"))
        // Connect again changes nothing.
        #expect(try claude.connect(connected) == connected)
        #expect(try claude.remove(connected) == .write(original))
    }

    @Test("A file with no hooks section, as most are, comes back byte for byte")
    func noHooksSection() throws {
        let original = data("{\n  \"theme\": \"dark\",\n  \"enabledPlugins\": {\n    \"a@b\": true\n  }\n}\n")
        let connected = try claude.connect(original)
        #expect(claude.status(connected) == .connected)
        #expect(try claude.remove(connected) == .write(original))
        // On one line too.
        let inline = data(#"{"theme":"dark"}"#)
        let joined = try claude.connect(inline)
        #expect(claude.status(joined) == .connected)
        #expect(try claude.remove(joined) == .write(inline))
    }

    @Test("A hook written for another copy of Morse says so, and Connect points it at this one")
    func movedApp() throws {
        let dev = AgentHooks(tool: .claude, helper: "/Users/someone/Build/Morse Dev.app/Contents/Helpers/morse-notify")
        let elsewhere = try dev.connect(data(theirs))
        #expect(claude.status(elsewhere) == .outdated(movedApp: true))
        let fixed = try claude.connect(elsewhere)
        #expect(claude.status(fixed) == .connected)
        #expect(!text(fixed).contains("Morse Dev"))
        #expect(try claude.remove(fixed) == .write(data(theirs)))
    }

    @Test("Morse's hooks for only some of the events are out of date, not the user's")
    func olderEvents() throws {
        let old = """
            {"hooks": {"Stop": [{ "hooks": [{ "type": "command", "timeout": 5, "command": "\(claude.command.replacingOccurrences(of: "\"", with: "\\\""))" }] }]}}
            """
        #expect(claude.status(data(old)) == .outdated(movedApp: false))
        #expect(claude.status(try claude.connect(data(old))) == .connected)
    }

    @Test("A Morse hook changed by hand isn't replaced or removed without a yes")
    func handEdited() throws {
        let connected = try claude.connect(data(theirs))
        let edited = data(text(connected).replacingOccurrences(of: "\"timeout\": 5", with: "\"timeout\": 30"))
        #expect(claude.status(edited) == .changedByYou)
        #expect(throws: AgentHooks.Failure.needsConfirmation) { try claude.connect(edited) }
        #expect(throws: AgentHooks.Failure.needsConfirmation) { try claude.remove(edited) }
        let replaced = try claude.connect(edited, replacingEdits: true)
        #expect(claude.status(replaced) == .connected)
        #expect(try claude.remove(edited, includingEdits: true) == .write(data(theirs)))
    }

    @Test("A Morse hook added to someone's own group comes out alone; their hook in that group stays")
    func sharedGroup() throws {
        let command = claude.command.replacingOccurrences(of: "\"", with: "\\\"")
        let shared = """
            {"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}, {"type": "command", "command": "\(command)"}]}]}}
            """
        #expect(claude.status(data(shared)) == .changedByYou)
        guard case .write(let left) = try claude.remove(data(shared), includingEdits: true) else {
            Issue.record("expected a write")
            return
        }
        #expect(text(left) == #"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}}"#)
    }

    @Test("A file that isn't valid JSON, or not in the tool's shape, is left alone")
    func invalid() throws {
        for (bad, reason) in [
            ("{ \"hooks\": { \"Stop\": [ } ", "It isn’t valid JSON."),
            ("{ // comment\n}", "It isn’t valid JSON."),
            ("[1, 2]", "It isn’t a JSON object."),
            (#"{"hooks": []}"#, "Its “hooks” isn’t an object."),
            (#"{"hooks": {"Stop": {}}}"#, "Its hooks for Stop aren’t a list."),
        ] {
            #expect(claude.status(data(bad)) == .unreadable(reason))
            #expect(throws: AgentHooks.Failure.unreadable(reason)) { try claude.connect(data(bad)) }
            #expect(throws: AgentHooks.Failure.unreadable(reason)) { try claude.remove(data(bad)) }
        }
    }

    @Test("Remove with nothing of Morse's changes nothing")
    func nothingToRemove() throws {
        #expect(try claude.remove(data(theirs)) == nil)
        #expect(try claude.remove(nil) == nil)
    }

    @Test("Codex's hash for a hook matches the one Codex 0.178 reported for it")
    func codexHash() throws {
        // `codex app-server`'s hooks/list gave sha256:99551a… for this hooks.json entry.
        let file = data(
            #"{"hooks": {"Stop": [{ "hooks": [{ "type": "command", "timeout": 5, "command": "true" }] }]}}"#)
        let found = try AgentHooks.Document(file).morseEntries(events: ["Stop"])
        #expect(found.isEmpty)  // `true` isn't a Morse command
        let entry = AgentHooks.Document.Entry(
            event: "Stop", groupIndex: 0, hookIndex: 0, command: "true",
            hook: ["type": "command", "timeout": 5, "command": "true"],
            groupKeys: ["hooks"], hooksInGroup: 1, matcher: nil)
        #expect(
            AgentHooks.codexHash(entry) == "sha256:99551a51b888f6dc725f1199663b7b1e1ef9bb9b9cab0612d84e5e9218aca6f5")
        #expect(AgentHooks.snakeCase("PermissionRequest") == "permission_request")
        #expect(AgentHooks.snakeCase("UserPromptSubmit") == "user_prompt_submit")
    }

    @Test("Codex trust: none recorded, all recorded, and a stale hash after Morse moved")
    func codexTrust() throws {
        let path = "/Users/someone/.codex/hooks.json"
        let file = try codex.connect(nil)
        #expect(codex.codexTrust(hooks: file, hooksPath: path, config: nil) == .needsTrust)
        let entries = try AgentHooks.Document(file).morseEntries(events: AgentHooks.Tool.codex.events)
        #expect(entries.count == 3)
        var config = "model = \"x\"\nnotify = [\"a\"]\n\n[hooks.state]\n"
        for entry in entries {
            let key = "\(path):\(AgentHooks.snakeCase(entry.event)):\(entry.groupIndex):\(entry.hookIndex)"
            config += "\n[hooks.state.\"\(key)\"]\ntrusted_hash = \"\(AgentHooks.codexHash(entry))\"\n"
        }
        #expect(codex.codexTrust(hooks: file, hooksPath: path, config: config) == .trusted)
        let moved = AgentHooks(tool: .codex, helper: "/Applications/Morse Dev.app/Contents/Helpers/morse-notify")
        let changed = try moved.connect(file)
        #expect(moved.codexTrust(hooks: changed, hooksPath: path, config: config) == .needsTrust)
        // The inline way TOML can write the same table.
        let entry = entries[0]
        let key = "\(path):stop:\(entry.groupIndex):\(entry.hookIndex)"
        #expect(
            CodexConfig.trustedHash(for: key, in: "[hooks.state]\n\"\(key)\" = { trusted_hash = \"sha256:abc\" }\n")
                == "sha256:abc")
    }
}

@Suite("Coding agents' hook files on disk")
struct AgentHookFilesTests {
    let helper = "/Applications/Morse.app/Contents/Helpers/morse-notify"

    private func home() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("morse-hooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    @Test("A missing folder and file are made owner-only")
    func creates() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let files = AgentHookFiles(home: home, helper: helper)
        #expect(files.state(.claude).status == .notConnected)
        try files.connect(.claude)
        #expect(files.state(.claude).status == .connected)
        #expect(mode(home.appendingPathComponent(".claude")) == 0o700)
        #expect(mode(files.url(.claude)) == 0o600)
        // Nothing to back up when there was no file.
        let names = try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(".claude").path)
        #expect(names == ["settings.json"])
    }

    @Test("One dated backup before the first change; Remove restores the bytes and the permissions")
    func backupAndRestore() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(".claude")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = Data("{\n  \"theme\": \"dark\"\n}\n".utf8)
        let file = folder.appendingPathComponent("settings.json")
        try original.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let files = AgentHookFiles(home: home, helper: helper)
        try files.connect(.claude)
        try files.remove(.claude)
        try files.connect(.claude)
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("settings.json.morse-backup-") }
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: folder.appendingPathComponent(backups[0])) == original)
        #expect(mode(folder.appendingPathComponent(backups[0])) == 0o600)
        try files.remove(.claude)
        #expect(try Data(contentsOf: file) == original)
        #expect(mode(file) == 0o644)
    }

    @Test("Codex: hooks.json comes and goes; config.toml, notify line and all, is never written")
    func codexConfigUntouched() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = folder.appendingPathComponent("config.toml")
        let toml = Data(
            "model = \"gpt\"\nnotify = [\"/Applications/Codex.app/Contents/Resources/notify\", \"--computer-use\"]\n"
                .utf8)
        try toml.write(to: config)
        let before = try FileManager.default.attributesOfItem(atPath: config.path)[.modificationDate] as? Date
        let files = AgentHookFiles(home: home, helper: helper)
        try files.connect(.codex)
        let state = files.state(.codex)
        #expect(state.status == .connected && state.trust == .needsTrust)
        try files.remove(.codex)
        #expect(!FileManager.default.fileExists(atPath: files.url(.codex).path))
        #expect(try Data(contentsOf: config) == toml)
        let after = try FileManager.default.attributesOfItem(atPath: config.path)[.modificationDate] as? Date
        #expect(before == after)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["config.toml"])
    }

    @Test("A file that doesn't parse isn't written or backed up")
    func invalidUntouched() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(".claude")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bad = Data("{ \"theme\": ".utf8)
        try bad.write(to: folder.appendingPathComponent("settings.json"))
        let files = AgentHookFiles(home: home, helper: helper)
        #expect(files.state(.claude).status == .unreadable("It isn’t valid JSON."))
        #expect(throws: AgentHookFiles.Failure.unreadable("It isn’t valid JSON.")) { try files.connect(.claude) }
        #expect(try Data(contentsOf: folder.appendingPathComponent("settings.json")) == bad)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
    }

    @Test("A linked settings file is edited where it lives; the link stays")
    func symlink() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let dotfiles = home.appendingPathComponent("dotfiles")
        try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let real = dotfiles.appendingPathComponent("settings.json")
        try Data("{}".utf8).write(to: real)
        let link = home.appendingPathComponent(".claude/settings.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let files = AgentHookFiles(home: home, helper: helper)
        try files.connect(.claude)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(files.state(.claude).status == .connected)
    }

    @Test("Found tools: a home folder or the command where installers put it")
    func installed() throws {
        let home = try home()
        defer { try? FileManager.default.removeItem(at: home) }
        let files = AgentHookFiles(home: home, helper: helper)
        let none = files.installed(path: "")
        #expect(!none.contains(.claude))
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        #expect(files.installed(path: "").contains(.claude))
    }
}

/// `MORSE_LIVE_HOOKS=connect|remove MORSE_HELPER=<…/morse-notify> just test --filter LiveAgentHooks`:
/// Connect or Remove on this Mac's real `~/.claude/settings.json` and `~/.codex/hooks.json`, the
/// way Settings does. Back the files up first. Skipped otherwise.
@Suite("Live: this Mac's agent settings")
struct LiveAgentHooksTests {
    @Test func live() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let action = environment["MORSE_LIVE_HOOKS"], let helper = environment["MORSE_HELPER"] else { return }
        let files = AgentHookFiles(helper: helper)
        for tool in files.installed() {
            switch action {
            case "connect": try files.connect(tool)
            case "remove": try files.remove(tool)
            default: break
            }
            print("live hooks: \(tool.rawValue) \(files.state(tool))")
            let contents = try? Data(contentsOf: files.url(tool))
            for entry in (try? AgentHooks.Document(contents).morseEntries(events: tool.events)) ?? [] {
                print(
                    "live hooks: \(tool.rawValue) \(AgentHooks.snakeCase(entry.event)) \(AgentHooks.codexHash(entry))")
            }
        }
    }
}

extension AgentHooksTests {
    @Test(arguments: [
        #"{"hooks":{"Stop":[]},"theme":"dark"}"#,
        #"{"hooks":{"Stop":[  ], "UserPromptSubmit":[]}, "theme":"dark"}"#,
        "{\n  \"hooks\": {\n  },\n  \"theme\":\"dark\"\n}",
        #"{"hooks":{},"theme":"dark"}"#,
    ])
    func retainEmptySections(_ original: String) throws {
        for tool in [claude, codex] {
            let connected = try tool.connect(data(original))
            #expect(try tool.remove(connected) == .write(data(original)))
            let edited = String(decoding: connected, as: UTF8.self).replacingOccurrences(of: "dark", with: "light")
            let expected = original.replacingOccurrences(of: "dark", with: "light")
            #expect(try tool.remove(data(edited)) == .write(data(expected)))
        }
    }
}
