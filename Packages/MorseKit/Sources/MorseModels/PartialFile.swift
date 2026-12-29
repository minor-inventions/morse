import Foundation
import Synchronization

/// The part of a file that has arrived, in the temporary folder. `removeStale` clears the
/// ones nobody came back for. Its bytes are never trusted: `PinnedModel` hashes the finished
/// file, and by then nothing is left here to go wrong twice.
final class PartialFile: Sendable {
    /// What's here can't be continued: the server has something else.
    struct Unusable: Error {}

    private struct State {
        var size: Int
        var etag: String?
        /// When the last bytes came. Time asleep doesn't count, so closing the lid isn't a stall.
        var arrived: SuspendingClock.Instant
    }

    private let url: URL
    private let handle: FileHandle
    private let state: Mutex<State>
    private let now: @Sendable () -> SuspendingClock.Instant
    /// Another Morse (Morse Dev beside Morse, say) holds the named one, so this copy is only for now.
    let reusable: Bool

    init(
        named name: String, in folder: URL,
        now: @escaping @Sendable () -> SuspendingClock.Instant = { .now }
    ) throws {
        self.now = now
        let named = folder.appending(path: name)
        if let handle = Self.lock(named) {
            (url, self.handle, reusable) = (named, handle, true)
        } else {
            let own = folder.appending(path: "Morse-\(UUID().uuidString).partial")
            guard let handle = Self.lock(own) else { throw CocoaError(.fileWriteUnknown) }
            (url, self.handle, reusable) = (own, handle, false)
        }
        state = Mutex(State(size: Int(try handle.seekToEnd()), arrived: now()))
    }

    static func name(of file: ModelDownload.File, revision: String) -> String {
        "Morse-\(revision)-\(file.path.replacing("/", with: "_")).partial"
    }

    /// How long what's left of a failed download waits for another try.
    static let keptFor: TimeInterval = 2 * 24 * 60 * 60

    /// Deletes partial files nobody is writing that are older than `keptFor`, were one
    /// process's own copy, or come from a commit not in `revisions` (nil for any commit).
    /// Only names `name(of:revision:)` and `init` make are looked at, and only plain files.
    /// Returns how many went.
    static func removeStale(
        in folder: URL, revisions: Set<String>? = nil, sparing: Set<String> = [], now: Date = .now
    ) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { name in
            guard !sparing.contains(name) else { return false }
            let commit = name.wholeMatch(of: /Morse-([0-9a-f]{40})-.+\.partial/).map { String($0.1) }
            let own = name.wholeMatch(of: /Morse-[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}\.partial/) != nil
            guard commit != nil || own else { return false }
            let url = folder.appending(path: name)
            // Held until it's deleted, so a download can't start on it in between.
            guard let handle = lock(url, creating: false) else { return false }
            defer { try? handle.close() }
            var info = stat()
            guard fstat(handle.fileDescriptor, &info) == 0, info.st_uid == getuid() else { return false }
            let old = now.timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) > keptFor
            let replaced = commit.map { revisions?.contains($0) == false } ?? false
            return (own || old || replaced) && unlink(url.path) == 0
        }.count
    }

    /// Nil when another process has it, or it's a link or no file at all. Opening and locking
    /// are one step, so nothing can take a file between them.
    private static func lock(_ url: URL, creating: Bool = true) -> FileHandle? {
        let flags = O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK | (creating ? O_CREAT : 0)
        let file = open(url.path, flags, 0o644)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var opened = stat()
        var there = stat()
        // The last holder may have moved or removed it as this one opened it.
        guard fstat(file, &opened) == 0, lstat(url.path, &there) == 0,
            opened.st_ino == there.st_ino, opened.st_mode & S_IFMT == S_IFREG
        else { return nil }
        return handle
    }

    var size: Int { state.withLock { $0.size } }

    /// Time awake since bytes last came, the file was opened, or this was last asked.
    func takeQuiet() -> Duration {
        state.withLock { state in
            let time = now()
            defer { state.arrived = time }
            return state.arrived.duration(to: time)
        }
    }

    /// The server's name for these bytes, known only within one run.
    var etag: String? {
        get { state.withLock { $0.etag } }
        set { state.withLock { $0.etag = newValue } }
    }

    func append(_ data: Data) throws {
        try handle.write(contentsOf: data)
        state.withLock { state in
            state.size += data.count
            state.arrived = now()
        }
    }

    func clear() throws {
        try handle.truncate(atOffset: 0)
        state.withLock { ($0.size, $0.etag) = (0, nil) }
    }

    func move(to target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: url, to: target)
    }

    /// Lets the next try have the file, now. URLSession can hold on to a finished request, and
    /// this with it, a while longer; until then the lock would send a quick Retry back to zero.
    /// Unlocked first, because closing isn't enough while a helper is starting: until it becomes its own
    /// program, it has a copy of every open file, and the lock lasts as long as any copy.
    func close() {
        flock(handle.fileDescriptor, LOCK_UN)
        try? handle.close()
    }

    func discard() { try? FileManager.default.removeItem(at: url) }
}
