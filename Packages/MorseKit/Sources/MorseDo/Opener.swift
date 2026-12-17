import AppKit

/// What `open` reaches on this Mac.
public protocol Workspace: Sendable {
    /// Opens a web page in the default browser, or a mail draft in the default mail app.
    func open(_ url: URL) async throws
    /// The installed app with this name or bundle ID, or nil.
    func application(named name: String) async -> URL?
    /// Starts the app, or brings it forward.
    func launch(_ app: URL) async throws
    /// Starts the default browser, or brings it forward, once it takes keys: its name and process.
    func browser() async throws -> (name: String, pid: Int32)
}

extension Workspace {
    public func browser() async throws -> (name: String, pid: Int32) {
        throw StepRefusal("there's no browser to search in here")
    }
}

/// Opens what `open` names: an app, a web page, a mail draft. Never a file or a folder: a path
/// is refused, and a name only ever resolves to an installed app.
public struct Opener: Sendable {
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
        case .app(let written):
            if let refusal = Self.refusal(written) { throw StepRefusal(refusal) }
            let name = Self.appName(written)
            guard let app = await workspace.application(named: name) else {
                throw StepRefusal("there's no app named \(name); for a website, open its address")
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
    public init() {}

    static let folders: [URL] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
            "/System/Library/CoreServices",
        ].map { URL(fileURLWithPath: $0) } + [home.appending(path: "Applications")]
    }()

    public func open(_ url: URL) async throws {
        guard ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else {
            throw StepRefusal("only web pages and mail drafts open by address")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open(url, configuration: configuration)
        } catch {
            throw StepRefusal("macOS couldn't open that address")
        }
    }

    public func application(named name: String) async -> URL? {
        let running = await MainActor.run {
            NSWorkspace.shared.runningApplications.first {
                $0.activationPolicy == .regular && $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame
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
        return nil
    }

    /// Any web page: the app that opens it is the default browser. Never fetched.
    public static let anyPage = URL(string: "https://example.com")!  // network-ok: only names the browser

    /// Whether the app with `pid` is the default browser.
    public static func isDefaultBrowser(_ pid: Int32) async -> Bool {
        await MainActor.run {
            guard let app = NSRunningApplication(processIdentifier: pid)?.bundleURL,
                let browser = NSWorkspace.shared.urlForApplication(toOpen: anyPage)
            else { return false }
            return app.standardizedFileURL == browser.standardizedFileURL
        }
    }

    public func browser() async throws -> (name: String, pid: Int32) {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: Self.anyPage) else {
            throw StepRefusal("there's no default browser")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let pid: Int32
        do {
            pid = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration).processIdentifier
        } catch {
            throw StepRefusal("macOS couldn't open the default browser")
        }
        // A browser just started drops keys until it has finished launching, and Drive mode's
        // keys go to the app in front: no keys until it's both.
        let deadline = ContinuousClock.now + .seconds(5)
        while await MainActor.run(body: { !Self.ready(pid) }) {
            guard ContinuousClock.now < deadline else {
                throw StepRefusal("the default browser didn't come up in time")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let name = await MainActor.run { NSRunningApplication(processIdentifier: pid)?.localizedName }
        return (name ?? app.deletingPathExtension().lastPathComponent, pid)
    }

    @MainActor static func ready(_ pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return app.isFinishedLaunching && app.isActive
    }

    public func launch(_ app: URL) async throws {
        guard app.pathExtension == "app" else { throw StepRefusal("that isn't an app") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        } catch {
            throw StepRefusal("macOS couldn't open \(app.deletingPathExtension().lastPathComponent)")
        }
    }
}
