import Foundation

/// A draft. Opening or cancelling it never changes the index.
public struct FileSetup: Sendable {
    public struct Choice: Identifiable, Sendable {
        public var id: String { url.path }
        public let url: URL
        public let symbol: String
        public var selected: Bool
    }

    public var photos = false
    public var folders: [Choice] = []
    public var projects: [Choice] = []
    public private(set) var invalid = false
    public var count: Int { (folders + projects).filter(\.selected).count }

    public mutating func deselectAll() {
        photos = false
        for i in folders.indices { folders[i].selected = false }
        for i in projects.indices { projects[i].selected = false }
    }

    public static func discover() async -> Self {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let locations: [FileManager.SearchPathDirectory] = [
                .desktopDirectory, .documentDirectory, .downloadsDirectory, .picturesDirectory, .moviesDirectory,
                .musicDirectory,
            ]
            return Self(
                home: fm.homeDirectoryForCurrentUser,
                locations: locations.map { fm.urls(for: $0, in: .userDomainMask).first }, photos: true)
        }.value
    }

    init(home: URL, locations: [URL?]? = nil, photos: Bool = false) {
        self.photos = photos
        let names = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"]
        let icons = ["desktopcomputer", "doc", "arrow.down.to.line", "photo", "film", "music.note"]
        let candidates = locations ?? names.map { home.appending(path: $0, directoryHint: .isDirectory) }
        for (candidate, symbol) in zip(candidates, icons) {
            guard let url = candidate?.standardizedFileURL, Self.suggestible(url),
                !folders.contains(where: { $0.id == url.path })
            else { continue }
            folders.append(Choice(url: url, symbol: symbol, selected: true))
        }

        // Only probe conventional project locations and their immediate groups. Do not
        // descend into protected document folders to populate the review.
        for name in ["Developer", "Projects", "Code", "Dev", "src", "repos", "GitHub", "Workspace"] {
            let base = home.appending(path: name, directoryHint: .isDirectory).standardizedFileURL
            guard Self.suggestible(base), !folders.contains(where: { FileScope.contains($0.url, base) }) else {
                continue
            }
            findProjects(in: base, depth: 2)
        }
        projects.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    private static func suggestible(_ url: URL) -> Bool {
        guard url.isFileURL, !url.pathComponents.contains(where: FileScope.skip),
            FileTree.attributes(url)?.isDirectory == true
        else { return false }
        #if os(macOS)
            guard let volume = try? url.resourceValues(forKeys: [.volumeIsInternalKey, .volumeIsLocalKey]),
                volume.volumeIsInternal == true, volume.volumeIsLocal == true
            else { return false }
        #endif
        return true
    }

    private mutating func findProjects(in url: URL, depth: Int) {
        if FileTree.isProject(url) {
            if !projects.contains(where: { $0.id == url.path }) {
                projects.append(Choice(url: url, symbol: "chevron.left.forwardslash.chevron.right", selected: true))
            }
            return
        }
        guard depth > 0,
            let children = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]
            )
        else { return }
        for child in children where child.hasDirectoryPath && Self.suggestible(child) {
            findProjects(in: child.standardizedFileURL, depth: depth - 1)
        }
    }

    public mutating func add(_ url: URL) {
        invalid = false
        guard let url = FileScope.folder(url) else { invalid = true; return }
        if let i = folders.firstIndex(where: { $0.id == url.path }) {
            folders[i].selected = true
        } else if let i = projects.firstIndex(where: { $0.id == url.path }) {
            projects[i].selected = true
        } else {
            folders.append(Choice(url: url, symbol: "folder", selected: true))
        }
    }

    func selection() -> FileScope? {
        let chosen = (folders + projects).filter(\.selected).map(\.url)
        guard photos || !chosen.isEmpty, chosen.allSatisfy({ FileScope.folder($0)?.path == $0.path }) else {
            return nil
        }
        var scope = FileScope(photos: photos)
        scope.folders = chosen.filter { url in
            !chosen.contains { $0.path != url.path && FileScope.contains($0, url) }
        }
        scope.projects = projects.map(\.url)
        // Selecting a parent by hand must still respect unchecked child rows.
        scope.exclusions = (folders + projects).filter { !$0.selected && scope.allows($0.url) }.map(\.url)
        return scope
    }
}

extension FileScope {
    /// Nil for an invalid choice. An already covered folder leaves the selection unchanged.
    func adding(_ url: URL, excluding: Bool) -> Self? {
        guard let folder = Self.folder(url) else { return nil }
        var next = self
        if excluding {
            guard allows(folder), !folders.contains(where: { Self.contains(folder, $0) }) else { return nil }
            next.exclusions.removeAll { Self.contains(folder, $0) }
            next.exclusions.append(folder)
        } else {
            guard !exclusions.contains(where: { Self.contains($0, folder) }) else { return nil }
            if allows(folder) { return self }
            next.folders.removeAll { Self.contains(folder, $0) }
            next.folders.append(folder)
            if FileTree.isProject(folder) { next.projects = (projects ?? []) + [folder] }
        }
        return next
    }
}
