import Foundation

/// Where a click on a waiting session takes you, worked out from its checked destination alone.
///
/// Nothing that came over the socket is opened or run: the T3 Code link is built here from
/// T3 Code's own environment id and a thread id that passed a strict check, and an app is one
/// of `AgentSignal.KnownApp`, brought forward by bundle id. No route needs a new permission:
/// raising a window uses Accessibility, which Morse has for pasting; nothing uses AppleScript.
public enum GoingBack: Equatable, Sendable {
    /// Open this thread in T3 Code, with T3 Code's own link.
    case t3Thread(URL)
    /// Bring this app forward, raising the window that shows `folder` when one does.
    case app(AgentSignal.KnownApp, folder: String?)

    /// Nil when the session said nothing Morse can go back to (no app, no thread).
    public static func route(_ destination: AgentSignal.Destination, t3Environment: String?) -> GoingBack? {
        if let thread = destination.t3Thread {
            if let environment = t3Environment, let link = t3Link(environment: environment, thread: thread) {
                return .t3Thread(link)
            }
            // A thread without a link Morse trusts still lives in T3 Code.
            return .app(.t3Code, folder: nil)
        }
        guard let app = destination.app else { return nil }
        return .app(app, folder: destination.folder)
    }

    /// `t3code://threads/<environment>/<thread>`, the link T3 Code opens a thread with. Nil
    /// unless the environment is a UUID and the thread id is letters, digits, `-_.:` and
    /// well-formed `%XX` escapes. The thread goes in as one path segment, escaped, so it
    /// can never add a path, a query or another host.
    public static func t3Link(environment: String, thread: String) -> URL? {
        guard isT3Environment(environment), isT3Thread(thread),
            let segment = thread.addingPercentEncoding(withAllowedCharacters: unreserved)
        else { return nil }
        return URL(string: "t3code://threads/\(environment.lowercased())/\(segment)")
    }

    /// T3 Code's environment id: a UUID, as `~/.t3/userdata/environment-id` holds it.
    static func isT3Environment(_ id: String) -> Bool {
        id.utf8.count == 36 && UUID(uuidString: id) != nil
    }

    /// Stricter than the wire's check: `%` only as the start of a two-digit hex escape, and
    /// neither the id nor what its escapes spell starts with a dot or holds a slash, so it
    /// can't name another path however many times T3 Code decodes it.
    static func isT3Thread(_ id: String) -> Bool {
        guard AgentSignal.isToken(id, max: 256, extra: ":-_.%"), !id.hasPrefix("."),
            let decoded = id.removingPercentEncoding, !decoded.hasPrefix("."), !decoded.contains("/"),
            !decoded.contains("\\"), !decoded.contains("?"), !decoded.contains("#")
        else { return false }
        let bytes = Array(id.utf8)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%") {
                guard index + 2 < bytes.count, isHex(bytes[index + 1]), isHex(bytes[index + 2])
                else { return false }
                index += 3
            } else {
                index += 1
            }
        }
        return true
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(byte)
    }

    private static let unreserved = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    /// T3 Code's environment id from its own file, checked. Nil when T3 Code isn't set up.
    public static func t3Environment(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let file = home.appendingPathComponent(".t3/userdata/environment-id")
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 128) else { return nil }
        let id = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return isT3Environment(id) ? id : nil
    }
}

/// One window of the app a session runs in, as Accessibility describes it: its title and the
/// file or folder it shows (`AXDocument`: a terminal tab's working folder in Terminal and
/// Ghostty, the open file in VS Code and Cursor).
public struct AgentWindow: Equatable, Sendable {
    public var title: String?
    public var document: URL?

    public init(title: String?, document: URL?) {
        self.title = title
        self.document = document
    }

    /// Whether this window shows the session's folder: its document is that folder or inside
    /// it, or its title names the folder as a whole word ("morse — claude", "App.swift — morse").
    public func shows(folder: String) -> Bool {
        showsByDocument(folder) || showsByTitle(folder)
    }

    func showsByDocument(_ folder: String) -> Bool {
        guard let document, document.isFileURL else { return false }
        let path = document.standardizedFileURL.path
        let root = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
        return path == root || path.hasPrefix(root + "/")
    }

    func showsByTitle(_ folder: String) -> Bool {
        let name = (folder as NSString).lastPathComponent
        guard let title, !name.isEmpty, name != "/" else { return false }
        // A name's own characters on either side would make it part of another name
        // ("morse" in "morse-site").
        func joins(_ character: Character?) -> Bool {
            guard let character else { return false }
            return character.isLetter || character.isNumber || "-_.".contains(character)
        }
        var searchStart = title.startIndex
        while let found = title.range(of: name, range: searchStart..<title.endIndex) {
            let before = found.lowerBound == title.startIndex ? nil : title[title.index(before: found.lowerBound)]
            let after = found.upperBound == title.endIndex ? nil : title[found.upperBound]
            if !joins(before), !joins(after) { return true }
            searchStart = title.index(after: found.lowerBound)
        }
        return false
    }

    /// Which of `windows` to raise for `folder`: the first whose document is in it, else the
    /// first whose title names it; nil when none does (then the app just comes forward).
    public static func pick(_ windows: [AgentWindow], folder: String?) -> Int? {
        guard let folder else { return nil }
        return windows.firstIndex { $0.showsByDocument(folder) } ?? windows.firstIndex { $0.showsByTitle(folder) }
    }
}

extension Waiting {
    /// An app came to the front without Morse's help, showing `window` (nil when
    /// Accessibility couldn't say). The finished sessions it shows clear: in that app, and,
    /// when the session has a folder, in a window that shows it. "Needs you" stays until it's
    /// answered, and a T3 Code thread stays until it's clicked or answered, since T3 Code's
    /// window doesn't say which thread is open. Returns whether the list changed.
    @discardableResult
    public mutating func cameForward(app bundleID: String, window: AgentWindow?) -> Bool {
        let shown = items.filter { Self.isShown($0, app: bundleID, window: window) }.map(\.key)
        var changed = false
        for key in shown { changed = clear(key) || changed }
        return changed
    }

    /// Whether any finished session could clear when `bundleID` comes forward, so the app
    /// reads windows only then.
    public func waits(in bundleID: String) -> Bool {
        items.contains {
            $0.state == .done && $0.destination.t3Thread == nil && $0.destination.app?.rawValue == bundleID
        }
    }

    static func isShown(_ item: Item, app bundleID: String, window: AgentWindow?) -> Bool {
        guard item.state == .done, item.destination.t3Thread == nil, item.destination.app?.rawValue == bundleID
        else { return false }
        guard let folder = item.destination.folder else { return true }
        return window?.shows(folder: folder) ?? false
    }
}
