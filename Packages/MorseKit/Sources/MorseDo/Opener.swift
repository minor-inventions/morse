import AppKit

/// What `open` reaches on this Mac.
public protocol Workspace: Sendable {
    /// Opens a web page in the default browser, or a mail draft in the default mail app.
    func open(_ url: URL) async throws
    /// The installed app with this name or bundle ID, or nil.
    func application(named name: String) async -> URL?
    /// The regular running apps and installed bundles on this Mac, with local search metadata.
    func installedApps() async -> [InstalledApp]
    /// Match the name independently of which copy is running or first in Launch Services.
    func matchingApps(_ name: String) async -> [URL]
    /// Starts the app, or brings it forward.
    func launch(_ app: URL) async throws
    /// Opens only the blank Code composer in Claude Desktop.
    func openClaudeCode(in app: URL) async throws
}

extension Workspace {
    public func matchingApps(_ name: String) async -> [URL] {
        await installedApps().filter { $0.matchesTarget(name) }.map(\.url)
    }
}

/// Opens what `open` names: an app, a web page, a mail draft. Never a file or a folder: a path
/// is refused, and a name only ever resolves to an installed app.
public struct Opener: Sendable {
    static let claudeID = "com.anthropic.claudefordesktop"
    public let workspace: any Workspace

    public init(workspace: any Workspace = MacWorkspace()) {
        self.workspace = workspace
    }

    /// What it opened, for the person watching. Throws a `StepRefusal` it can't open.
    public func open(_ target: OpenTarget) async throws -> String {
        switch target {
        case .web(let url):
            try await workspace.open(url)
            return "opened \(url.host ?? url.absoluteString) in the default browser"
        case .mail(let url):
            try await workspace.open(url)
            return "started a draft in the default mail app"
        case .gmail(let link):
            try await workspace.open(link.url)
            // Never the search words or the draft: they can name people.
            switch link {
            case .search: return "opened a Gmail search in the default browser"
            case .draft: return "opened a Gmail draft in the default browser, not sent"
            }
        case .app(let written):
            if let refusal = Self.refusal(written) { throw StepRefusal(refusal) }
            let name = Self.appName(written)
            let composer = name.lowercased() == "claude code"
            let target = composer ? Self.claudeID : name
            guard let app = await workspace.application(named: target) else {
                if composer { throw StepRefusal("Claude Desktop isn’t installed") }
                throw StepRefusal("there's no app named \(name); for a website, open its address")
            }
            if Workflow.replaying, app.standardizedFileURL.path != "/System/Applications/\(name).app" {
                throw StepRefusal("I couldn’t verify the built-in app")
            }
            if QuickCommand.opening {
                let paths = await workspace.matchingApps(target).map { $0.standardizedFileURL.path }
                guard Set(paths) == [app.standardizedFileURL.path] else {
                    throw StepRefusal("I couldn’t verify a single app with that name")
                }
            }
            try GatedExecutor.stillWanted()
            if composer {
                try await workspace.openClaudeCode(in: app)
                return "opened Claude Code"
            }
            try await workspace.launch(app)
            return "opened \(app.deletingPathExtension().lastPathComponent)"
        }
    }

    /// Why `name` isn't an app's name: it's a path (`~/Downloads/x.command`, `/bin/sh`,
    /// `./run`), or nil.
    static func refusal(_ name: String) -> String? {
        let text = name.trimmingCharacters(in: .whitespaces)
        if text.contains("/") || text.hasPrefix("~") || text.hasPrefix(".") || text.contains(":") {
            return "open takes an app's name, a web address or a mail draft: never a file or a folder"
        }
        return nil
    }

    /// "Safari.app" is "Safari".
    static func appName(_ written: String) -> String {
        let text = written.trimmingCharacters(in: .whitespaces)
        return text.lowercased().hasSuffix(".app") ? String(text.dropLast(4)) : text
    }
}

/// `NSWorkspace`, and the folders apps are installed in.
public struct MacWorkspace: Workspace {
    private let activates: @MainActor @Sendable (_ direct: Bool) -> Bool

    public init(activates: @escaping @MainActor @Sendable (_ direct: Bool) -> Bool = { _ in true }) {
        self.activates = activates
    }

    /// The composer can open or close between steps. Check just before each launch.
    @MainActor func configuration() -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates(QuickCommand.opening)
        return configuration
    }

    static let folders: [URL] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
            "/System/Library/CoreServices",
        ].map { URL(fileURLWithPath: $0) } + [home.appending(path: "Applications")]
    }()

    @MainActor private func checkLaunch() throws {
        guard QuickCommand.opening else { return }
        guard !MacObserver.passwordInFront() else { throw AgentError.privateScreen }
        try GatedExecutor.stillWanted()
    }

    @MainActor public func open(_ url: URL) async throws {
        try checkLaunch()
        guard ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else {
            throw StepRefusal("only web pages and mail drafts open by address")
        }
        do {
            _ = try await NSWorkspace.shared.open(url, configuration: configuration())
        } catch {
            throw StepRefusal("macOS couldn't open that address")
        }
    }

    public func application(named name: String) async -> URL? {
        let running = await MainActor.run {
            NSWorkspace.shared.runningApplications.first {
                $0.activationPolicy == .regular
                    && ($0.localizedName?.caseInsensitiveCompare(name) == .orderedSame
                        || $0.bundleURL?.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name)
                            == .orderedSame)
            }?.bundleURL
        }
        if let running { return running }
        if name.contains("."), !name.contains(" "),
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)
        {
            return url
        }
        let wanted = name.lowercased() + ".app"
        for folder in Self.folders {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            if let match = items.first(where: { $0.lowercased() == wanted }) {
                return folder.appending(path: match)
            }
        }
        // Localized names and apps inside subfolders are missing from the fast lookup.
        let matches = AppInventory.scan(in: AppInventory.roots, running: [], includeMetadata: false)
            .filter { $0.matches(name) }
        return matches.count == 1 ? matches[0].url : nil
    }

    @MainActor public func openClaudeCode(in app: URL) async throws {
        try checkLaunch()
        // Never dispatch a custom scheme through a default handler or accept parameters.
        guard Bundle(url: app)?.bundleIdentifier == Opener.claudeID else {
            throw StepRefusal("Claude Desktop isn’t installed")
        }
        do {
            _ = try await NSWorkspace.shared.open(
                [URL(string: "claude://code/new")!], withApplicationAt: app, configuration: configuration())
        } catch {
            throw StepRefusal("macOS couldn’t open Claude Code")
        }
    }

    @MainActor public func launch(_ app: URL) async throws {
        try checkLaunch()
        guard app.pathExtension == "app" else { throw StepRefusal("that isn't an app") }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration())
        } catch {
            throw StepRefusal("macOS couldn't open \(app.deletingPathExtension().lastPathComponent)")
        }
    }
}
