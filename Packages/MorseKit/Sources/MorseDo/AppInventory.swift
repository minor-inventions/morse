import AppKit
import CoreServices

extension MacWorkspace {
    /// A fresh snapshot per search. The scan runs off the main actor, never in a
    /// background watcher. Regular running apps can also live outside Applications.
    public func installedApps() async -> [InstalledApp] {
        await inventory(includeMetadata: true)
    }

    public func matchingApps(_ name: String) async -> [URL] {
        await inventory(includeMetadata: false).filter { $0.matchesTarget(name) }.map(\.url)
    }

    private func inventory(includeMetadata: Bool) async -> [InstalledApp] {
        let running = await MainActor.run {
            NSWorkspace.shared.runningApplications.compactMap {
                $0.activationPolicy == .regular ? $0.bundleURL : nil
            }
        }
        return AppInventory.scan(
            in: AppInventory.roots, running: running, includeMetadata: includeMetadata, keepCopies: !includeMetadata)
    }

    /// The names people say for the apps on this Mac, the most recently used last.
    public func spokenAppNames() async -> [String] {
        await installedApps().sorted { $1.preferred(to: $0) }.compactMap(\.spokenName)
    }
}

enum AppInventory {
    static let roots = [
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/System/Library/CoreServices/Applications"),
    ]

    /// Descend into vendor subfolders, never into an application's embedded
    /// helpers, other packages or hidden folders. Prefer one copy per bundle ID.
    static func scan(in folders: [URL], running: [URL], includeMetadata: Bool = true, keepCopies: Bool = false)
        -> [InstalledApp]
    {
        var seen: Set<String> = []
        var apps: [String: InstalledApp] = [:]
        func add(_ url: URL, running: Bool) {
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                seen.insert(url.standardizedFileURL.path).inserted,
                let app = read(url, running: running, includeMetadata: includeMetadata)
            else { return }
            let key = keepCopies ? url.path : (app.bundleID?.lowercased() ?? url.path)
            if let other = apps[key], !app.preferred(to: other) { return }
            apps[key] = app
        }
        for url in running { add(url, running: true) }
        for folder in folders {
            guard
                let files = FileManager.default.enumerator(
                    at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }
                )
            else { continue }
            for case let url as URL in files {
                if Task.isCancelled { return [] }
                guard url.hasDirectoryPath, url.pathExtension.lowercased() == "app" else { continue }
                files.skipDescendants()
                add(url, running: false)
            }
        }
        return apps.values.sorted { $0.url.path < $1.url.path }
    }

    private static func read(_ url: URL, running: Bool, includeMetadata: Bool) -> InstalledApp? {
        let name = url.deletingPathExtension().lastPathComponent
        guard !name.isEmpty, Opener.refusal(name) == nil,
            !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
            let info = CFBundleCopyInfoDictionaryForURL(url as CFURL) as? [String: Any],
            info["CFBundlePackageType"] as? String == "APPL",
            info["LSBackgroundOnly"] as? Bool != true,
            let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
            !executable.contains("/"), executable != ".", executable != "..",
            FileManager.default.isExecutableFile(
                atPath: url.appending(path: "Contents/MacOS/").appending(path: executable).path)
        else { return nil }
        let metadata: MDItem? = includeMetadata ? MDItemCreateWithURL(nil, url as CFURL) : nil
        let summary = metadata.flatMap { MDItemCopyAttribute($0, kMDItemDescription) as? String }
        let lastUsed = metadata.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        let localized = try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName
        return InstalledApp(
            url: url, info: info, localizedName: localized.map(Opener.appName),
            summary: summary, running: running, lastUsed: lastUsed)
    }
}
