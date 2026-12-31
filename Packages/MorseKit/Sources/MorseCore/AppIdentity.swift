import Foundation

/// Which Morse this is. Downloads (betas and stable, Developer ID) are "Morse",
/// `fyi.savi.morse`. Builds made on a Mac (`just run`, `just install`, Apple Development) are
/// "Morse Dev", `fyi.savi.morse.dev`. macOS keeps each privacy grant for one bundle id and one
/// signature, so sharing an id made each build take the other's Accessibility switch
/// (ADR 0088). Each keeps its own settings, Keychain items and folder; models are shared.
public struct AppIdentity: Equatable, Sendable {
    public let bundleID: String
    /// The app's name, and its folder's in Application Support.
    public let name: String

    public static let release = AppIdentity(bundleID: "fyi.savi.morse", name: "Morse")
    public static let dev = AppIdentity(bundleID: "fyi.savi.morse.dev", name: "Morse Dev")

    /// The app's own bundle id decides. Tools run from the repo (`morse-eval`, tests) have none: they read Morse Dev's settings and keys once it has run on this Mac.
    public static func of(bundleID: String?, devHasRun: Bool, appBundle: Bool = false) -> AppIdentity {
        switch bundleID {
        case release.bundleID: release
        case dev.bundleID: dev
        default: appBundle || devHasRun ? dev : release
        }
    }

    public static let current = of(
        bundleID: Bundle.main.bundleIdentifier,
        devHasRun: UserDefaults.standard.persistentDomain(forName: dev.bundleID) != nil,
        appBundle: Bundle.main.bundleURL.pathExtension == "app")

    public var isDev: Bool { self == .dev }
    /// `~/Library/Application Support/Morse` or `…/Morse Dev`: history, words, logs.
    public var folder: URL { URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory) }
    /// API keys and ChatGPT sign-ins. Never shared: macOS would ask to let the other
    /// signature read them, and a ChatGPT refresh token works only once.
    public var keychainService: String { "\(bundleID).cleanup" }
}

extension AppIdentity {
    /// What Morse Dev imported: a count of settings and the files' names.
    public struct Adopted: Equatable, Sendable {
        public let settings: Int
        public let files: [String]
        public init(settings: Int, files: [String]) {
            self.settings = settings
            self.files = files
        }
    }

    static let adoptedKey = "adoptedFromMorse"
    /// History and words. Keychain items never: Settings asks for keys again.
    static let adoptedFiles = ["history.json", "totals.json", "words.txt", "learned.txt"]

    /// Only on an explicit import, copy settings from Morse's preferences and history and
    /// words from Morse's folder once. Never overwrites what
    /// Morse Dev already has, nor copies `skipping` (settings about this copy's own grants).
    /// Check consent before even reading the installed app's preferences.
    @discardableResult
    public func adoptRelease(
        _ release: @autoclosure () -> [String: Any]?, into defaults: UserDefaults,
        environment: [String: String], skipping: Set<String> = [],
        from: URL = AppIdentity.release.folder, to: URL? = nil
    ) -> Adopted? {
        guard isDev, environment["MORSE_IMPORT_RELEASE"] == "1", !defaults.bool(forKey: Self.adoptedKey) else {
            return nil
        }
        let to = to ?? folder
        let release = release() ?? [:]
        // A file Morse still has to delete stays behind, and so does its note: here it would delete Dev's own.
        // The Assistant's alone comes along, so chats in the copied history.json are dropped.
        let owed = (release[OwedHistory.key] as? NSNumber)?.intValue ?? 0
        let skipping = owed > OwedHistory.assistant ? skipping.union([OwedHistory.key]) : skipping
        let left = ["history.json": OwedHistory.history, "totals.json": OwedHistory.totals]
        var settings = 0
        // Sparkle's bookkeeping (SU…) belongs to the copy that updates.
        for (key, value) in release where !key.hasPrefix("SU") && !skipping.contains(key) {
            guard defaults.object(forKey: key) == nil else { continue }
            defaults.set(value, forKey: key)
            settings += 1
        }
        var files: [String] = []
        let manager = FileManager.default
        for name in Self.adoptedFiles where owed & left[name, default: 0] == 0 {
            let source = from.appending(path: name)
            let target = to.appending(path: name)
            guard manager.fileExists(atPath: source.path), !manager.fileExists(atPath: target.path) else { continue }
            let owner: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            guard (try? manager.createDirectory(at: to, withIntermediateDirectories: true, attributes: owner)) != nil,
                (try? manager.copyItem(at: source, to: target)) != nil
            else { continue }
            files.append(name)
        }
        defaults.set(true, forKey: Self.adoptedKey)
        return Adopted(settings: settings, files: files)
    }
}

/// The setting for which history files may still hold what the user asked to delete, one bit each.
public enum OwedHistory {
    public static let key = "owesHistoryDeletion"
    /// The Assistant's files, and its chats in history.json. What `true` from earlier versions reads as.
    public static let assistant = 1
    public static let history = 2, totals = 4
}

/// Shortcut ownership is decided before creating the app model. A tool's storage fallback
/// must never give a scratch build authority to quit another app or register keys.
public enum AppLaunch: Sendable {
    case installed, standalone, companion, snapshot, refused

    public init(bundleID: String?, testingBuild: Bool, snapshot: Bool, releaseRunning: Bool) {
        if bundleID == AppIdentity.release.bundleID {
            self = testingBuild ? .refused : .installed
        } else if snapshot {
            self = .snapshot
        } else if bundleID == AppIdentity.dev.bundleID && !releaseRunning {
            self = .standalone
        } else {
            self = .companion
        }
    }

    public var acceptsInput: Bool { self == .installed || self == .standalone }
    public var showsPill: Bool { acceptsInput || self == .snapshot }
}
