import Foundation

/// The apps on this Mac that a command may open, by name.
public enum InstalledApps {
    /// Where apps are installed, searched one level deep (and Utilities).
    static let folders: [URL] = {
        var folders = [
            "/Applications", "/Applications/Utilities", "/System/Applications",
            "/System/Applications/Utilities",
        ].map { URL(fileURLWithPath: $0) }
        folders += FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask)
        return folders
    }()

    /// Every installed app, by name.
    public static func all() -> [String: URL] {
        var apps: [String: URL] = [:]
        for folder in folders {
            let items =
                (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for item in items where item.pathExtension == "app" {
                let name = item.deletingPathExtension().lastPathComponent
                if apps[name] == nil { apps[name] = item }
            }
        }
        // The Finder lives with the system's own parts, which aren't searched.
        apps["Finder"] = apps["Finder"] ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        return apps
    }
}
