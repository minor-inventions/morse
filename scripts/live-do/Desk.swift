// What a task needs on the Mac before it starts (tabs, files, the volume), what's there once it
// ended, and putting it all back.
import AppKit

/// The desk of the task under way, put back by `finish()` when the suite is cut short.
nonisolated(unsafe) var activeDesk: Desk?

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
    /// What was open just before the task: nil until then, and nothing is quit.
    private var before: Set<String>?
    private var sound: (volume: Int, muted: Bool)?
    private var opened: pid_t?

    init(_ task: Suite.Task) { self.task = task }

    /// False when what the task starts from never came to the front.
    func set() -> Bool {
        activeDesk = self
        // A made-up app's task opens nothing else: an app that shows up then is the user's.
        if task.page == nil { before = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) }
        if let volume = task.volume {
            // One that can't be read can't be put back.
            guard let now = Self.sound() else { return false }
            sound = now
            Self.script("set volume output volume \(volume) without output muted")
            guard let start = Self.sound(), abs(start.volume - volume) < 3 else { return false }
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
        let target = open == "." ? Self.folder : Self.folder.appendingPathComponent(open)
        shell("/usr/bin/open", ["-a", app, target.path])
        for _ in 0..<20 {
            sleep(ms: 500)
            guard let front = NSWorkspace.shared.frontmostApplication, front.localizedName == app,
                BrowserWindow.focused(in: front.processIdentifier, shows: target)
            else { continue }
            opened = front.processIdentifier
            return true
        }
        return false
    }

    /// What tasks check on the Mac: only what this task set up or asks about.
    func world() -> [String: Any] {
        var world: [String: Any] = [:]
        var mac: [String: Any] = [:]
        if task.volume != nil {
            // Left out when it can't be read: no number stands in for it.
            mac["volume"] = Int(Self.script("output volume of (get volume settings)"))
            mac["muted"] = Self.script("output muted of (get volume settings)") == "true"
        }
        if task.want["mac/app"] != nil { mac["app"] = NSWorkspace.shared.frontmostApplication?.localizedName ?? "" }
        if !task.tabs.isEmpty {
            mac["tab"] = frontTitle() ?? ""
            let tabs = browserWindow?.tabs() ?? []
            mac["tabs"] = tabs.count
            mac["open"] = tabs.joined(separator: "\n")
        }
        if !task.files.isEmpty { world["files"] = Self.files() }
        world["mac"] = mac
        return world
    }

    func putBack() {
        activeDesk = nil
        if let sound {
            Self.script("set volume output volume \(sound.volume) \(sound.muted ? "with" : "without") output muted")
        }
        sound = nil
        // Its own windows first, by the file they show: another of the same name is the user's.
        if let opened { BrowserWindow.close(in: opened, showing: Self.folder) }
        opened = nil
        for app in NSWorkspace.shared.runningApplications {
            guard let before, let id = app.bundleIdentifier, Self.guests.contains(id), !before.contains(id) else {
                continue
            }
            app.terminate()
        }
        before = nil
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

    /// Puts the suite's folder in the Trash, and only that one: false when its marker isn't there. Never
    /// deleted: a run that went wrong, or a person, may have put a file of theirs in it.
    private static func clear() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(marker).path) else { return false }
        return (try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)) != nil
    }

    /// Unmutes to read the volume: some outputs say 0 while muted.
    private static func sound() -> (volume: Int, muted: Bool)? {
        let muted = script("output muted of (get volume settings)") == "true"
        if muted { script("set volume without output muted") }
        if let volume = Int(script("output volume of (get volume settings)")) { return (volume, muted) }
        if muted { script("set volume with output muted") }
        return nil
    }

    @discardableResult
    private static func script(_ text: String) -> String {
        shell("/usr/bin/osascript", ["-e", text]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
