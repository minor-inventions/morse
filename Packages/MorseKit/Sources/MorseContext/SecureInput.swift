import AppKit
import Carbon
import CoreGraphics
import IOKit

/// macOS secure input: on while some app has a password field focused, or a terminal has
/// Secure Keyboard Entry on. It's one switch for the whole Mac, so an app in the background
/// that leaves it on (Chrome with a password tab open) turns it on for everyone. Morse
/// treats a dictation as secret only when the app it pastes into holds it, or when it can't
/// tell who does (docs/adr/0016-secure-input-counts-only-when-the-app-in-front-h.md).
public enum SecureInput {
    /// A process macOS reports as holding secure input.
    public struct Holder: Sendable, Equatable {
        public let pid: Int32
        public let parent: Int32?
        public let bundleID: String?

        public init(pid: Int32, parent: Int32?, bundleID: String?) {
            self.pid = pid
            self.parent = parent
            self.bundleID = bundleID
        }
    }

    /// Whether secure input makes a dictation into `front` secret: it's on and the app in
    /// front (or one of its helpers) holds it. Fails closed: with no holder to read, or no
    /// front app, it's secret.
    public static func isSecret(on: Bool, holders: [Holder], front: FrontApp?) -> Bool {
        guard on else { return false }
        guard let front, let pid = front.pid, !holders.isEmpty else { return true }
        return holders.contains { holder in
            holder.pid == pid || holder.parent == pid
                || (front.bundleID.map { id in holder.bundleID?.hasPrefix(id + ".") == true } ?? false)
        }
    }

    /// The same, read now.
    public static func isSecret(front: FrontApp?) -> Bool {
        isSecret(on: IsSecureEventInputEnabled(), holders: holders(), front: front)
    }

    /// Every process macOS reports as holding secure input. Two places report it and they
    /// can name different processes when more than one holds it, so both are read. Each
    /// read takes well under a millisecond.
    public static func holders() -> [Holder] {
        var pids = Set<Int32>()
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any],
            let pid = (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value
        {
            pids.insert(pid)
        }
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        let users =
            IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [[String: Any]]
        for user in users ?? [] {
            if let pid = (user["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value { pids.insert(pid) }
        }
        return pids.filter { $0 > 0 }.sorted().map { pid in
            Holder(
                pid: pid, parent: parent(of: pid),
                bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
        }
    }

    private static func parent(of pid: Int32) -> Int32? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Int32(info.pbi_ppid)
    }
}
