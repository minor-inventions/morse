import Foundation

/// One coding-agent session saying it's done, needs you, or is working again: everything
/// `morse-notify` sends to Morse, and everything Morse accepts (ADR 0093).
///
/// Each field is checked against a fixed pattern or list, on both ends. The destination is data
/// Morse looks up, never something it runs: an app from `KnownApp`, a T3 Code thread id, a
/// folder. A message that fails any check is refused whole.
public struct AgentSignal: Equatable, Sendable {
    public enum State: String, Sendable, CaseIterable {
        /// The agent finished its turn.
        case done
        /// The agent is blocked on you: a permission prompt or a question.
        case needsYou
        /// The session started working again: it's no longer waiting.
        case clear
        /// The session closed. A prompt in it can't be answered any more, so "needs you" goes;
        /// "done" stays: `claude -p` ends its session the moment it stops.
        case ended
        /// A tool the agent asked you about ran, so the question was answered: "needs you"
        /// goes, "done" stays. Claude Code's PostToolUse, which fires after every tool call.
        case answered
    }

    /// Lowercase name of the tool: `claude`, `codex`, or any other tool's own short name.
    public let tool: String
    /// The tool's id for the session. Nil when the tool gave none: the folder stands in.
    public let session: String?
    public let state: State
    public let destination: Destination

    public init?(tool: String, session: String?, state: State, destination: Destination) {
        guard Self.isToken(tool, max: 24, extra: "-"), tool.first?.isLetter == true, tool == tool.lowercased(),
            session.map({ Self.isToken($0, max: 128, extra: "-_.:") }) ?? true
        else { return nil }
        self.tool = tool
        self.session = session
        self.state = state
        self.destination = destination
    }

    /// Where the session can be found again. `GoingBack` maps it to an action Morse already
    /// knows how to take; nothing here is a URL or a command.
    public struct Destination: Equatable, Sendable {
        public let app: KnownApp?
        /// T3 Code's id for the thread (`T3CODE_THREAD_ID`). Morse builds the link itself.
        public let t3Thread: String?
        /// The session's working folder: an absolute, standardized path.
        public let folder: String?

        public static let none = Destination()

        public init(app: KnownApp? = nil, t3Thread: String? = nil, folder: String? = nil) {
            self.app = app
            self.t3Thread = t3Thread.flatMap { Self.isThread($0) ? $0 : nil }
            self.folder = folder.flatMap(Self.folder)
        }

        /// T3 Code's thread ids are letters, digits and `:-_.%`, as its own link expects.
        static func isThread(_ id: String) -> Bool { AgentSignal.isToken(id, max: 256, extra: ":-_.%") }

        static func folder(_ path: String) -> String? {
            guard path.hasPrefix("/"), path.utf8.count <= 1024,
                !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
            else { return nil }
            let standard = (path as NSString).standardizingPath
            return standard.hasPrefix("/") && !standard.split(separator: "/").contains("..") ? standard : nil
        }
    }

    /// The apps a session can be in. A bundle id not listed here is dropped, never passed on.
    public enum KnownApp: String, Sendable, CaseIterable {
        case terminal = "com.apple.Terminal"
        case iTerm = "com.googlecode.iterm2"
        case ghostty = "com.mitchellh.ghostty"
        case warp = "dev.warp.Warp-Stable"
        case vsCode = "com.microsoft.VSCode"
        case cursor = "com.todesktop.230313mzl4w4u92"
        case zed = "dev.zed.Zed"
        case t3Code = "com.t3tools.t3code"
        case codex = "com.openai.codex"
        case claude = "com.anthropic.claudefordesktop"

        /// `TERM_PROGRAM` names, for shells whose launcher left no bundle id.
        static func terminalProgram(_ name: String) -> KnownApp? {
            switch name {
            case "Apple_Terminal": .terminal
            case "iTerm.app": .iTerm
            case "ghostty": .ghostty
            case "WarpTerminal": .warp
            default: nil
            }
        }
    }

    static func isToken(_ text: String, max: Int, extra: String) -> Bool {
        !text.isEmpty && text.utf8.count <= max
            && text.unicodeScalars.allSatisfy {
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || extra.unicodeScalars.contains($0))
            }
    }
}

// MARK: - The wire

extension AgentSignal {
    /// The message format's version. A change that an older Morse would misread gets a new one.
    public static let version = 1
    /// Largest message either end handles, newline included.
    public static let maxBytes = 2048
    /// Set on every agent Morse starts itself, so their hooks (if any run) aren't counted.
    public static let ownRunVariable = "MORSE_AGENT_RUN"

    /// One line of JSON with only the checked fields.
    public func encoded() -> Data {
        var object: [String: Any] = ["v": Self.version, "tool": tool, "state": state.rawValue]
        if let session { object["session"] = session }
        if let app = destination.app { object["app"] = app.rawValue }
        if let thread = destination.t3Thread { object["t3"] = thread }
        if let folder = destination.folder { object["folder"] = folder }
        var data =
            (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            ?? Data()
        data.append(0x0A)
        return data
    }

    static let wireKeys: Set<String> = ["v", "tool", "session", "state", "app", "t3", "folder"]

    /// Nil for anything but exactly one well-formed message: too long, not JSON, a field
    /// unknown, of the wrong type or failing its check, or a destination off the list.
    public init?(wire data: Data) {
        guard data.count <= Self.maxBytes else { return nil }
        var body = data
        if body.last == 0x0A { body.removeLast() }
        guard !body.contains(0x0A),
            let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            Set(object.keys).isSubset(of: Self.wireKeys),
            let v = object["v"] as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID(),
            v.doubleValue == Double(Self.version),
            let tool = object["tool"] as? String,
            let state = (object["state"] as? String).flatMap(State.init(rawValue:))
        else { return nil }
        func optional(_ key: String) -> String?? {
            guard let value = object[key] else { return .some(nil) }
            return (value as? String).map { .some($0) } ?? .none
        }
        guard let session = optional("session"), let appID = optional("app"), let thread = optional("t3"),
            let folder = optional("folder")
        else { return nil }
        let app = appID.map(KnownApp.init(rawValue:))
        let destination = Destination(app: app ?? nil, t3Thread: thread, folder: folder)
        // A value that was sent but didn't pass is a refusal, not a field to quietly drop.
        guard app.map({ $0 != nil }) ?? true, (thread == nil) == (destination.t3Thread == nil),
            (folder == nil) == (destination.folder == nil)
        else { return nil }
        self.init(tool: tool, session: session, state: state, destination: destination)
    }
}
