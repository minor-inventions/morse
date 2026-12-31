import AppKit

/// A snapshot of an app on this Mac. Only searchText goes to the local model.
/// The path, bundle identifier and usage signals stay out of the embedding.
public struct InstalledApp: Sendable, Identifiable, Equatable {
    public var id: URL { url }
    public let url: URL
    let bundleID: String?
    public let name: String
    let aliases: [String]
    public let searchText: String
    let running: Bool
    let lastUsed: Date?

    init(
        url: URL, info: [String: Any], localizedName: String? = nil, summary: String? = nil,
        running: Bool = false, lastUsed: Date? = nil
    ) {
        self.url = url
        self.running = running
        self.lastUsed = lastUsed
        bundleID = info["CFBundleIdentifier"] as? String
        let file = url.deletingPathExtension().lastPathComponent
        name = file
        let names = [localizedName, info["CFBundleDisplayName"] as? String, info["CFBundleName"] as? String]
        aliases = names.compactMap { $0 }.filter { !$0.isEmpty && $0.lowercased() != file.lowercased() }
        let hint = Self.hints[file.lowercased()]
        var parts = [hint ?? file]
        for alias in aliases where !parts.contains(alias) { parts.append(alias) }
        if let summary, !summary.isEmpty { parts.append(String(summary.prefix(160))) }
        if let category = info["LSApplicationCategoryType"] as? String {
            parts.append(
                category.replacingOccurrences(of: "public.app-category.", with: "")
                    .replacingOccurrences(of: "-", with: " "))
        }
        if let documents = info["CFBundleDocumentTypes"] as? [[String: Any]] {
            var types: [String] = []
            for document in documents.prefix(12) {
                let extensions = document["CFBundleTypeExtensions"] as? [String] ?? []
                let identifiers = document["LSItemContentTypes"] as? [String] ?? []
                let labels = [document["CFBundleTypeName"] as? String].compactMap { $0 }
                for type in labels + extensions + identifiers.map({ String($0.split(separator: ".").last ?? "") }) {
                    if type != "*", !type.isEmpty, !types.contains(type) { types.append(type) }
                    if types.count == 8 { break }
                }
                if types.count == 8 { break }
            }
            if !types.isEmpty { parts.append(types.joined(separator: " ")) }
        }
        searchText = String(
            parts.joined(separator: " ").split(whereSeparator: \.isWhitespace)
                .joined(separator: " ").prefix(384))
    }

    func matches(_ requested: String) -> Bool {
        ([name] + aliases).contains { $0.caseInsensitiveCompare(requested) == .orderedSame }
    }

    /// Order equally plausible choices without turning recent use into permission to guess.
    func preferred(to other: Self) -> Bool {
        if running != other.running { return running }
        if lastUsed != other.lastUsed { return (lastUsed ?? .distantPast) > (other.lastUsed ?? .distantPast) }
        return url.path < other.url.path
    }

    /// Extra vocabulary for apps whose names alone don't say what they do.
    private static let hints: [String: String] = [
        "claude": "Claude desktop app for general AI chat",
        "chatgpt": "ChatGPT desktop app for AI chat by OpenAI",
        "microsoft outlook": "Microsoft Outlook desktop app for email and calendar",
        "visual studio code": "Visual Studio Code, Microsoft code editor",
        "cursor": "Cursor, AI code editor based on VS Code",
        "terminal": "Terminal, Mac command line shell",
        "google chrome": "Google Chrome web browser",
        "safari": "Safari, Apple web browser",
        "tableplus": "TablePlus graphical database client for SQL and Postgres",
        "postman": "Postman API client for testing HTTP requests",
        "figma": "Figma collaborative interface design and prototyping tool",
        "slack": "Slack team messages and channels",
        "preview": "Preview, Apple PDF reader and image viewer with markup tools",
        "numbers": "Numbers, Apple spreadsheet editor",
        "keynote": "Keynote, Apple slide presentations",
        "finder": "Finder, Mac file and folder manager",
        "system settings": "System Settings, macOS preferences",
        "github desktop": "GitHub Desktop, visual Git client to manage repositories",
        "pages": "Pages, Apple word processor for writing documents",
        "photos": "Photos, Apple photo library for organizing and editing images",
        "mail": "Mail, Apple email client",
    ]

    /// Opens the app, or brings it forward. False when it's gone or another app took its place
    /// since the list was made.
    @MainActor public func open() async -> Bool {
        guard AppInventory.read(url, running: running, includeMetadata: false)?.bundleID == bundleID,
            FileManager.default.fileExists(atPath: url.path)
        else { return false }
        return (try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil
    }
}
