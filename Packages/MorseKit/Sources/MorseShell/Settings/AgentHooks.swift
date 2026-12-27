import Foundation

/// The hooks Settings adds to Claude Code's and Codex's own files so they tell Morse when a
/// session is done or needs you (ADR 0093). Pure: a file's bytes in, its new bytes and a status
/// out. It edits the text in place, so everything around Morse's entries keeps its bytes and
/// spacing, and Remove after Connect gives back the file as it was.
///
/// Morse's entries are the ones whose command calls a `…/Contents/Helpers/morse-notify`. One
/// written exactly as Connect writes it is Morse's own; one that differs was changed by hand and
/// is replaced only when the user says so.
public struct AgentHooks: Sendable {
    public enum Tool: String, CaseIterable, Sendable {
        case claude, codex

        public var name: String {
            switch self {
            case .claude: "Claude Code"
            case .codex: "Codex"
            }
        }

        /// The events Connect adds, in this order (`docs/guide.md`, Agents waiting).
        public var events: [String] {
            switch self {
            case .claude: ["Stop", "Notification", "UserPromptSubmit", "SessionEnd", "PostToolUse"]
            case .codex: ["Stop", "PermissionRequest", "UserPromptSubmit"]
            }
        }

        /// The file Connect edits, from the home folder.
        public var file: String {
            switch self {
            case .claude: ".claude/settings.json"
            case .codex: ".codex/hooks.json"
            }
        }

        /// Codex's hooks file holds nothing but hooks, so one left empty by Remove goes.
        var deletesWhenEmpty: Bool { self == .codex }
    }

    public enum Status: Equatable, Sendable {
        case notConnected
        case connected
        /// Morse's own entries, but for another copy of Morse (`movedApp`) or an older set of
        /// events. Connect brings them up to date without asking.
        case outdated(movedApp: Bool)
        /// A Morse entry differs from what Connect writes. Connect and Remove ask first.
        case changedByYou
        /// The file isn't JSON in the shape the tool reads. Morse leaves it alone.
        case unreadable(String)
    }

    public enum Failure: Error, Equatable, Sendable {
        case unreadable(String)
        /// Morse's entries were changed by hand: ask before replacing or removing them.
        case needsConfirmation
    }

    public enum Change: Equatable, Sendable {
        case write(Data)
        case delete
    }

    public static let helperSuffix = "/Contents/Helpers/morse-notify"

    public let tool: Tool
    /// The running app's helper, absolute.
    public let helper: String

    public init(tool: Tool, helper: String) {
        self.tool = tool
        self.helper = helper
    }

    /// The hook's command: does nothing once Morse is deleted, prints nothing, never fails.
    public var command: String { Self.command(helper: helper, tool: tool) }

    static func command(helper: String, tool: Tool) -> String {
        "m=\(shellQuoted(helper)); [ -x \"$m\" ] && \"$m\" --tool \(tool.rawValue) || true"
    }

    /// Bare when it's plain, in double quotes as the guide writes it (`"/Applications/Morse
    /// Dev.app/…"`), single quotes when it holds something the shell would expand.
    public static func shellQuoted(_ path: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+")
        if path.unicodeScalars.allSatisfy(plain.contains) { return path }
        if !path.contains(where: { "\"$`\\!".contains($0) }) { return "\"\(path)\"" }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: Status

    public func status(_ contents: Data?) -> Status {
        do {
            let document = try Document(contents)
            return try status(of: document)
        } catch let failure {
            if case .unreadable(let reason) = failure { return .unreadable(reason) }
            return .unreadable("Unexpected")
        }
    }

    private func status(of document: Document) throws(Failure) -> Status {
        let found = try document.morseEntries(events: tool.events)
        if found.isEmpty { return .notConnected }
        if found.contains(where: { !isOwn($0) }) { return .changedByYou }
        let mine = found.map(\.event).sorted() == tool.events.sorted()
        let here = found.allSatisfy { $0.command == command }
        if mine && here { return .connected }
        return .outdated(movedApp: !here)
    }

    /// Written exactly as Connect writes it, for any copy of Morse.
    private func isOwn(_ entry: Document.Entry) -> Bool {
        guard entry.groupKeys == ["hooks"], entry.hooksInGroup == 1 else { return false }
        guard let hook = entry.hook, Set(hook.keys) == ["type", "timeout", "command"] else { return false }
        guard hook["type"] as? String == "command", (hook["timeout"] as? NSNumber) == 5 else { return false }
        guard let path = Self.helperPath(in: entry.command) else { return false }
        return entry.command == Self.command(helper: path, tool: tool)
    }

    /// The helper a Morse command calls, if the command is one Connect writes for this tool.
    static func helperPath(in command: String) -> String? {
        let tail = "; [ -x \"$m\" ] && \"$m\" --tool "
        guard command.hasPrefix("m="), let range = command.range(of: tail) else { return nil }
        var quoted = String(command[command.index(command.startIndex, offsetBy: 2)..<range.lowerBound])
        if quoted.hasPrefix("\""), quoted.hasSuffix("\""), quoted.count >= 2 {
            quoted = String(quoted.dropFirst().dropLast())
        } else if quoted.hasPrefix("'"), quoted.hasSuffix("'"), quoted.count >= 2 {
            quoted = String(quoted.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
        }
        return quoted.hasSuffix(helperSuffix) ? quoted : nil
    }

    // MARK: Connect and Remove

    /// The file with Morse's entries for every event, replacing any it had. A missing or empty
    /// file becomes a new one.
    public func connect(_ contents: Data?, replacingEdits: Bool = false) throws(Failure) -> Data {
        var document = try Document(contents)
        let status = try status(of: document)
        if status == .changedByYou && !replacingEdits { throw .needsConfirmation }
        if status == .connected, let contents { return contents }
        try document.removeMorseEntries(events: tool.events)
        let group = Document.group(command: command)
        try document.add(group: group, events: tool.events)
        return Data(document.bytes)
    }

    /// The file without Morse's entries: only those, and the keys that held nothing else.
    public func remove(_ contents: Data?, includingEdits: Bool = false) throws(Failure) -> Change? {
        var document = try Document(contents)
        let status = try status(of: document)
        switch status {
        case .notConnected: return nil
        case .changedByYou where !includingEdits: throw .needsConfirmation
        default: break
        }
        try document.removeMorseEntries(events: tool.events)
        if tool.deletesWhenEmpty, document.isEmptyObject { return .delete }
        return .write(Data(document.bytes))
    }

    // MARK: Codex trust

    public enum Trust: Equatable, Sendable {
        case trusted
        /// Codex skips a new or changed hook, without a word, until the user trusts it once.
        case needsTrust
    }

    /// Whether Codex trusts each of Morse's hooks as they are now. Codex keeps the trust in
    /// `config.toml` as `[hooks.state."<hooks.json>:<event>:<group>:<hook>"]` with
    /// `trusted_hash`, a SHA-256 of the hook's identity (`codex-rs/hooks/src/engine/discovery.rs`).
    /// Morse only reads `config.toml`; it never writes it.
    public func codexTrust(hooks contents: Data?, hooksPath: String, config: String?) -> Trust {
        guard tool == .codex, let document = try? Document(contents),
            let found = try? document.morseEntries(events: tool.events), !found.isEmpty
        else { return .needsTrust }
        let trusted = found.allSatisfy { entry in
            let key = "\(hooksPath):\(Self.snakeCase(entry.event)):\(entry.groupIndex):\(entry.hookIndex)"
            return CodexConfig.trustedHash(for: key, in: config ?? "") == Self.codexHash(entry)
        }
        return trusted ? .trusted : .needsTrust
    }

    /// Codex's `hook_hash`: compact JSON with sorted keys of the event and the group with only
    /// this handler, as Codex normalizes it (a command hook gets `async: false`).
    static func codexHash(_ entry: Document.Entry) -> String {
        var fields = ["\"async\":false", "\"command\":" + JSONText.quoted(entry.command)]
        if let timeout = entry.hook?["timeout"] as? NSNumber { fields.append("\"timeout\":\(timeout.intValue)") }
        fields.append("\"type\":\"command\"")
        var identity = "{\"event_name\":\(JSONText.quoted(snakeCase(entry.event))),\"hooks\":[{"
        identity += fields.joined(separator: ",") + "}]"
        if let matcher = entry.matcher { identity += ",\"matcher\":" + JSONText.quoted(matcher) }
        identity += "}"
        return "sha256:" + SHA256Hex.of(Data(identity.utf8))
    }

    static func snakeCase(_ event: String) -> String {
        var out = ""
        for character in event {
            if character.isUppercase, !out.isEmpty { out += "_" }
            out += character.lowercased()
        }
        return out
    }
}

/// Reads one table's `trusted_hash` out of Codex's `config.toml`, the two ways TOML writes it.
enum CodexConfig {
    static func trustedHash(for key: String, in config: String) -> String? {
        let escaped = key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let headers = ["[hooks.state.\"\(escaped)\"]", "[hooks.state.'\(key)']"]
        var inTable = false
        for raw in config.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inTable = headers.contains(line)
                continue
            }
            if inTable, let value = value(of: "trusted_hash", in: line) { return value }
            // `[hooks.state]` with `"<key>" = { trusted_hash = "…" }`.
            if line.hasPrefix("\"\(escaped)\"") || line.hasPrefix("'\(key)'"), let open = line.firstIndex(of: "{") {
                if let value = value(of: "trusted_hash", in: String(line[line.index(after: open)...])) { return value }
            }
        }
        return nil
    }

    private static func value(of name: String, in line: String) -> String? {
        guard let range = line.range(of: name) else { return nil }
        var rest = line[range.upperBound...].drop(while: { $0 == " " })
        guard rest.first == "=" else { return nil }
        rest = rest.dropFirst().drop(while: { $0 == " " })
        guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
        let body = rest.dropFirst()
        guard let end = body.firstIndex(of: quote) else { return nil }
        return String(body[..<end])
    }
}

/// A JSON string as `serde_json` writes it, which Codex's hash reads; also how Morse writes its
/// commands into files.
enum JSONText {
    static func quoted(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}
