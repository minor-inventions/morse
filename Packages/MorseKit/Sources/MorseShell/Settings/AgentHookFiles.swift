import Foundation

/// Settings → Coding agents: reads and writes Claude Code's and Codex's files for `AgentHooks`.
/// It never writes a file it can't parse, keeps one dated backup of each file before Morse
/// first adds its hooks, writes through a temporary file so a crash leaves the old one, keeps the
/// file's permissions (owner-only for one it creates), and follows a link to where the file
/// really is. It never touches Codex's `config.toml`; it only reads it for the hooks' trust.
/// No network, no admin rights.
public struct AgentHookFiles: Sendable {
    public struct State: Equatable, Sendable {
        public let tool: AgentHooks.Tool
        public let status: AgentHooks.Status
        /// Codex only, and only once connected.
        public let trust: AgentHooks.Trust?

        public init(tool: AgentHooks.Tool, status: AgentHooks.Status, trust: AgentHooks.Trust? = nil) {
            self.tool = tool
            self.status = status
            self.trust = trust
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case unreadable(String)
        case needsConfirmation
        /// The file changed between Morse reading it and writing it.
        case changedMeanwhile
        case couldNotWrite(String)
    }

    public let home: URL
    public let helper: String

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, helper: String) {
        self.home = home
        self.helper = helper
    }

    /// The running app's helper, which Connect writes into the hooks.
    public static func helper(in bundle: URL = Bundle.main.bundleURL) -> String {
        bundle.appendingPathComponent("Contents/Helpers/morse-notify").path
    }

    public func url(_ tool: AgentHooks.Tool) -> URL { home.appendingPathComponent(tool.file) }
    var codexConfig: URL { home.appendingPathComponent(".codex/config.toml") }

    /// The tools on this Mac: their folder in the home folder, or the command where installers
    /// put it (an app started from the Dock doesn't get the shell's PATH).
    public func installed(path: String? = ProcessInfo.processInfo.environment["PATH"]) -> [AgentHooks.Tool] {
        let manager = FileManager.default
        return AgentHooks.Tool.allCases.filter { tool in
            let folder = tool == .claude ? ".claude" : ".codex"
            if manager.fileExists(atPath: home.appendingPathComponent(folder).path) { return true }
            var places = (path ?? "").split(separator: ":").map(String.init)
            places += ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path]
            if tool == .claude { places.append(home.appendingPathComponent(".claude/local").path) }
            if tool == .codex, manager.fileExists(atPath: "/Applications/Codex.app") { return true }
            return places.contains { manager.isExecutableFile(atPath: "\($0)/\(tool.rawValue)") }
        }
    }

    public func state(_ tool: AgentHooks.Tool) -> State {
        let hooks = AgentHooks(tool: tool, helper: helper)
        let contents: Data?
        do {
            contents = try read(url(tool))
        } catch {
            return State(tool: tool, status: .unreadable("Morse can’t open it."))
        }
        let status = hooks.status(contents)
        guard tool == .codex, status == .connected else { return State(tool: tool, status: status) }
        let config = (try? read(codexConfig)).flatMap { String(data: $0, encoding: .utf8) }
        let trust = hooks.codexTrust(hooks: contents, hooksPath: url(tool).path, config: config)
        return State(tool: tool, status: status, trust: trust)
    }

    public func connect(_ tool: AgentHooks.Tool, replacingEdits: Bool = false) throws(Failure) {
        let hooks = AgentHooks(tool: tool, helper: helper)
        try change(tool, backingUp: true) { contents throws(AgentHooks.Failure) in
            .write(try hooks.connect(contents, replacingEdits: replacingEdits))
        }
    }

    public func remove(_ tool: AgentHooks.Tool, includingEdits: Bool = false) throws(Failure) {
        let hooks = AgentHooks(tool: tool, helper: helper)
        try change(tool, backingUp: false) { contents throws(AgentHooks.Failure) in
            try hooks.remove(contents, includingEdits: includingEdits)
        }
    }

    // MARK: Files

    private func change(
        _ tool: AgentHooks.Tool, backingUp: Bool, _ edit: (Data?) throws(AgentHooks.Failure) -> AgentHooks.Change?
    ) throws(Failure) {
        let target = url(tool).resolvingSymlinksInPath()
        let original: Data?
        do { original = try read(target) } catch { throw .unreadable("Morse can’t open it.") }
        let change: AgentHooks.Change?
        do {
            change = try edit(original)
        } catch {
            switch error {
            case .needsConfirmation: throw .needsConfirmation
            case .unreadable(let reason): throw .unreadable(reason)
            }
        }
        guard let change else { return }
        if case .write(let data) = change, data == original { return }
        let manager = FileManager.default
        do {
            let folder = target.deletingLastPathComponent()
            if !manager.fileExists(atPath: folder.path) {
                try manager.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            // Remove takes out only what Connect put in, so Connect's backup covers it.
            if backingUp, let original { try backUp(original, of: target) }
            // Nothing writes over a change the user made while Morse was working.
            guard try read(target) == original else { throw Failure.changedMeanwhile }
            switch change {
            case .delete: try manager.removeItem(at: target)
            case .write(let data): try write(data, to: target)
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .couldNotWrite((error as NSError).localizedDescription)
        }
    }

    /// The file's bytes, or nil when there's no file.
    private func read(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    /// `settings.json.morse-backup-20261226-204500`, once: before Morse first adds its hooks.
    private func backUp(_ data: Data, of target: URL) throws {
        let folder = target.deletingLastPathComponent()
        let prefix = target.lastPathComponent + ".morse-backup-"
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard !existing.contains(where: { $0.hasPrefix(prefix) }) else { return }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        try write(data, to: folder.appendingPathComponent(prefix + format.string(from: .now)), mode: 0o600)
    }

    /// Through a temporary file in the same folder, then renamed over the old one.
    private func write(_ data: Data, to target: URL, mode: Int? = nil) throws {
        let manager = FileManager.default
        let kept = (try? manager.attributesOfItem(atPath: target.path))?[.posixPermissions] as? Int
        let temporary = target.deletingLastPathComponent()
            .appendingPathComponent(".\(target.lastPathComponent).morse-\(UUID().uuidString)")
        guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        do {
            try manager.setAttributes([.posixPermissions: mode ?? kept ?? 0o600], ofItemAtPath: temporary.path)
            guard rename(temporary.path, target.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? manager.removeItem(at: temporary)
            throw error
        }
    }
}
