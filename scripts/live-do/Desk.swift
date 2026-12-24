// What a task needs on the Mac before it starts (tabs, files, the volume), what's there once it
// ended, and putting it all back.
import AppKit

final class Desk {
    /// The files tasks' own folder, made for a run and gone after it.
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Morse suite")
    private static let marker = ".made-by-morse-suite"
    /// Apps a task may open: quit after it when they weren't open before.
    private static let guests: Set<String> = [
        "com.apple.TextEdit", "com.apple.calculator", "com.apple.systempreferences", "com.apple.Music",
        "com.apple.mail",
        "com.apple.reminders", "com.apple.Notes", "com.apple.iCal", "com.apple.clock", "com.apple.Preview",
    ]

    private let task: Suite.Task
    private let before = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
    private var sound: (volume: Int, muted: Bool)?
    private var opened: (pid: pid_t, title: String)?

    init(_ task: Suite.Task) { self.task = task }

    /// False when what the task starts from never came to the front.
    func set() -> Bool {
        if let volume = task.volume {
            sound = Self.sound()
            Self.script("set volume output volume \(volume) without output muted")
        }
        guard !task.files.isEmpty else { return true }
        let files = FileManager.default
        // A folder of that name that isn't the suite's is the user's: never touched.
        guard !files.fileExists(atPath: Self.folder.path) || Self.clear() else { return false }
        try? files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        files.createFile(atPath: Self.folder.appendingPathComponent(Self.marker).path, contents: nil)
        for (name, content) in task.files {
            let file = Self.folder.appendingPathComponent(name)
            if name.hasSuffix("/") {
                try? files.createDirectory(at: file, withIntermediateDirectories: true)
            } else {
                try? Data(content.utf8).write(to: file)
            }
        }
        guard let open = task.open else { return true }
        let app = open == "." ? "Finder" : "TextEdit"
        let title = open == "." ? Self.folder.lastPathComponent : open
        shell(
            "/usr/bin/open",
            ["-a", app, open == "." ? Self.folder.path : Self.folder.appendingPathComponent(open).path])
        for _ in 0..<20 {
            sleep(ms: 500)
            guard let front = NSWorkspace.shared.frontmostApplication, front.localizedName == app,
                frontTitle()?.hasPrefix((title as NSString).deletingPathExtension) == true
            else { continue }
            opened = (front.processIdentifier, frontTitle() ?? title)
            return true
        }
        return false
    }

    /// What tasks check on the Mac: only what this task set up or asks about.
    func world() -> [String: Any] {
        var world: [String: Any] = [:]
        var mac: [String: Any] = [:]
        if task.volume != nil {
            mac["volume"] = Int(Self.script("output volume of (get volume settings)")) ?? -1
            mac["muted"] = Self.script("output muted of (get volume settings)") == "true"
        }
        if task.want["mac/app"] != nil { mac["app"] = NSWorkspace.shared.frontmostApplication?.localizedName ?? "" }
        if !task.tabs.isEmpty {
            mac["tab"] = frontTitle() ?? ""
            mac["tabs"] = browserWindow?.tabs() ?? 0
        }
        if !task.files.isEmpty { world["files"] = Self.files() }
        world["mac"] = mac
        return world
    }

    func putBack() {
        if let sound {
            Self.script("set volume output volume \(sound.volume) \(sound.muted ? "with" : "without") output muted")
        }
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, Self.guests.contains(id), !before.contains(id) else { continue }
            app.terminate()
        }
        if let opened { BrowserWindow.close(in: opened.pid, titled: opened.title) }
        if !task.files.isEmpty { _ = Self.clear() }
    }

    /// By name from the suite's folder: a file's text, or "folder". Not Finder's own hidden files.
    private static func files() -> [String: Any] {
        guard let all = FileManager.default.enumerator(atPath: folder.path) else { return [:] }
        var found: [String: Any] = [:]
        for case let name as String in all where !name.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
            let file = folder.appendingPathComponent(name)
            // The path is the key: "invoices/may.txt" reads the same as a nested value would.
            found[name] =
                file.hasDirectoryPath || isFolder(file)
                ? "folder" : (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        }
        return found
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// Removes the suite's folder, and only that one: false when its marker isn't there.
    private static func clear() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(marker).path) else { return false }
        return (try? FileManager.default.removeItem(at: folder)) != nil
    }

    /// Unmutes to read the volume: some outputs say 0 while muted.
    private static func sound() -> (volume: Int, muted: Bool) {
        let muted = script("output muted of (get volume settings)") == "true"
        if muted { script("set volume without output muted") }
        return (Int(script("output volume of (get volume settings)")) ?? 50, muted)
    }

    @discardableResult
    private static func script(_ text: String) -> String {
        shell("/usr/bin/osascript", ["-e", text]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
