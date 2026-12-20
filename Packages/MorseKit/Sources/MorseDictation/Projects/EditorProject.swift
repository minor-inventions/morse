import ApplicationServices
import Foundation
import MorseContext

/// What the front window of a code editor says about where it is: the file it shows
/// (Accessibility's `AXDocument`, which VS Code, Cursor and Xcode set) and its title.
/// Read once, on key down, used to find the project folder, then dropped.
public struct EditorWindow: Sendable, Equatable {
    public var document: URL?
    public var title: String?

    public init(document: URL?, title: String?) {
        self.document = document
        self.title = title
    }

    /// The focused window of `app`, through Accessibility, which Morse already has for
    /// pasting. Nil without Accessibility, without a window, or if the app doesn't answer
    /// within 50 ms per question.
    @Sendable public static func read(_ app: FrontApp) -> EditorWindow? {
        guard let pid = app.pid else { return nil }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.05)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let window = focused as! AXUIElement  // Checked by type ID above.
        AXUIElementSetMessagingTimeout(window, 0.05)
        func string(_ attribute: String) -> String? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success else { return nil }
            return value as? String
        }
        let document = string(kAXDocumentAttribute).flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
        return EditorWindow(document: document, title: string(kAXTitleAttribute))
    }
}

extension ProjectLookup {
    /// The editor apps that keep a list of opened workspaces the VS Code way, by bundle ID:
    /// their folder in Application Support.
    static let workspaceKeepers: [String: String] = [
        "com.microsoft.VSCode": "Code", "com.microsoft.VSCodeInsiders": "Code - Insiders",
        "com.vscodium": "VSCodium", "com.todesktop.230313mzl4w4u92": "Cursor", "com.exafunction.windsurf": "Windsurf",
    ]

    /// Workspaces read from that list, at most. Each is a few hundred bytes.
    static let mostWorkspaces = 400

    /// The project folder of the editor window in front: the folder of the file it shows,
    /// else a path in its title, else (VS Code and its kin) the opened workspace its title
    /// names. The first one inside a git repository below home, outside guarded folders.
    func editorFolder(for app: FrontApp) -> URL? {
        guard let window = window(app) else { return nil }
        var candidates: [URL] = []
        if let document = window.document { candidates.append(document.deletingLastPathComponent()) }
        // T3 shows "project / thread". A thread title can contain arbitrary
        // paths, so never use its contents as a directory hint.
        if app.bundleID == "com.t3tools.t3code", let title = window.title,
            let split = title.range(of: " / ")
        {
            if let document = candidates.first { return isScannable(document) ? document : nil }
            return Self.t3Folder(
                named: String(title[..<split.lowerBound]), home: FileManager.default.homeDirectoryForCurrentUser)
        }
        if let title = window.title {
            candidates += Self.paths(in: title).map(Self.folder(of:))
            candidates += workspaces(of: app, namedIn: title)
        }
        return candidates.first(where: isScannable).map {
            URL(fileURLWithPath: $0.standardizedFileURL.path, isDirectory: true)
        }
    }

    /// Only an exact, unprotected Git root directly under home. Don't
    /// enumerate the user's folders or follow a project label through a link.
    static func t3Folder(named name: String, home: URL) -> URL? {
        guard !name.isEmpty, name.count <= 120, !name.hasPrefix("."), !name.contains("/"),
            !["desktop", "documents", "downloads", "library"].contains(name.lowercased())
        else { return nil }
        let folder = home.appendingPathComponent(name, isDirectory: true)
        guard !ProjectScanner.isProtected(folder),
            folder.resolvingSymlinksInPath().path == home.resolvingSymlinksInPath().appendingPathComponent(name).path,
            FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path)
        else { return nil }
        return folder
    }

    /// A path's folder: itself if it's one on disk, else the folder it's in.
    static func folder(of path: URL) -> URL {
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path.path, isDirectory: &isFolder)
        return exists && isFolder.boolValue ? path : path.deletingLastPathComponent()
    }

    /// Absolute and `~/` paths written in a window title ("~/morse/App/AppModel.swift (morse) - Sublime Text").
    static func paths(in title: String) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        return title.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == ")" || $0 == "[" || $0 == "]" })
            .compactMap { word in
                if word.hasPrefix("~/") { return URL(fileURLWithPath: home + word.dropFirst()) }
                if word.hasPrefix("/"), word.count > 1 { return URL(fileURLWithPath: String(word)) }
                return nil
            }
    }

    /// The parts of a VS Code-style title ("● AppModel.swift — morse (Workspace) [SSH: box]"):
    /// split at dashes, with marks, brackets and "(Workspace)" taken off. A folder open with
    /// no file shows its name alone ("morse"): the whole title is one part.
    static func titleParts(_ title: String) -> Set<String> {
        var pieces = [title]
        for separator in [" — ", " – ", " - "] { pieces = pieces.flatMap { $0.components(separatedBy: separator) } }
        var parts = Set<String>()
        for piece in pieces {
            var part = piece
            if let bracket = part.range(of: " [") { part = String(part[..<bracket.lowerBound]) }
            for suffix in [" (Workspace)", " (Untrusted)"] where part.hasSuffix(suffix) {
                part = String(part.dropLast(suffix.count))
            }
            part = part.trimmingCharacters(in: CharacterSet(charactersIn: "●•").union(.whitespaces))
            if !part.isEmpty { parts.insert(part) }
        }
        return parts
    }

    /// Folders `app` has opened as workspaces whose name is a part of `title`, the most
    /// recently used first. Read from the editor's own `workspaceStorage`: each workspace
    /// it opened has a `workspace.json` naming its folder. Only the folder's path is kept.
    func workspaces(of app: FrontApp, namedIn title: String) -> [URL] {
        guard let id = app.bundleID, let keeper = Self.workspaceKeepers[id] else { return [] }
        let names = Self.titleParts(title)
        guard !names.isEmpty else { return [] }
        let storage = applicationSupport.appendingPathComponent("\(keeper)/User/workspaceStorage")
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: storage, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
        else { return [] }
        func used(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        var found: [(folder: URL, used: Date)] = []
        // The most recently used first, so the cap drops old workspaces, never the one in use.
        for entry in entries.map({ ($0, used($0)) }).sorted(by: { $0.1 > $1.1 }).prefix(Self.mostWorkspaces).map(\.0) {
            guard let data = try? Data(contentsOf: entry.appendingPathComponent("workspace.json")),
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            // A folder is named by its last part; a multi-root workspace file ("x.code-workspace")
            // by its name without the extension, and stands for the folder it's in.
            let folder: URL?
            let name: String?
            if let uri = json["folder"] as? String, let url = URL(string: uri).flatMap({ $0.isFileURL ? $0 : nil }) {
                (folder, name) = (url, url.standardizedFileURL.lastPathComponent)
            } else if let uri = json["workspace"] as? String,
                let url = URL(string: uri).flatMap({ $0.isFileURL ? $0 : nil })
            {
                (folder, name) = (url.deletingLastPathComponent(), url.deletingPathExtension().lastPathComponent)
            } else {
                (folder, name) = (nil, nil)
            }
            guard let folder, let name, names.contains(name) else { continue }
            found.append((folder.standardizedFileURL, used(entry)))
        }
        return found.map(\.folder)
    }
}
