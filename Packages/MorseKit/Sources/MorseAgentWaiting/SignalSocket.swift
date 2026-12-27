import Darwin
import Foundation

/// The Unix domain socket `morse-notify` talks to the running app on (ADR 0093). It lives in
/// a folder only this user can open (0700), is itself 0600, and the app also checks each
/// caller's user id. Each connection carries one message and is closed.
public enum SignalSocket {
    /// `<per-user folder>/<Morse or Morse Dev>/waiting.sock`, where the per-user folder is
    /// Darwin's `DARWIN_USER_DIR` (`/var/folders/xx/<hash>/0/`): owned by this user, the same
    /// length for every user, and out of reach of a hook's environment (unlike `HOME` or
    /// `TMPDIR`). The app and the helper both call this. Nil, never a path that can't be bound,
    /// when the folder can't be found or the path wouldn't fit a socket address.
    public static func url(appName: String) -> URL? {
        userFolder().flatMap { url(appName: appName, in: $0) }
    }

    /// The socket for `appName` under `base`, or nil when its path is longer than a socket
    /// address holds (`fits`).
    public static func url(appName: String, in base: String) -> URL? {
        let url = URL(fileURLWithPath: base, isDirectory: true).appending(path: "\(appName)/waiting.sock")
        return fits(url.path) ? url : nil
    }

    /// Whether `path` fits `sun_path` (104 bytes on Darwin) with its terminator. Counts UTF-8
    /// bytes, so a folder name in another script counts what it really takes.
    public static func fits(_ path: String) -> Bool {
        let count = path.utf8.count
        return count > 0 && count < MemoryLayout.size(ofValue: sockaddr_un().sun_path)
    }

    static func userFolder() -> String? {
        let size = confstr(_CS_DARWIN_USER_DIR, nil, 0)
        guard size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard confstr(_CS_DARWIN_USER_DIR, &buffer, size) == size else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return path.hasPrefix("/") ? path : nil
    }

    /// The folder name of the Morse with this bundle id (MorseCore's `AppIdentity`, which this
    /// target doesn't link to stay small), or nil for any other app.
    public static func appName(bundleID: String?) -> String? {
        switch bundleID {
        case "fyi.savi.morse": "Morse"
        case "fyi.savi.morse.dev": "Morse Dev"
        default: nil
        }
    }

    /// Where the helper at `executable` sends: its own app's socket, found from the bundle
    /// it sits in (`Morse.app/Contents/Helpers/morse-notify`). A helper outside any Morse
    /// bundle (a test build) uses `override`; a copy inside some other app sends nowhere.
    public static func url(helper executable: URL, override: String?) -> URL? {
        let contents = executable.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        let info = contents.appending(path: "Info.plist")
        guard contents.lastPathComponent == "Contents", FileManager.default.fileExists(atPath: info.path) else {
            return override.map { URL(fileURLWithPath: $0) }
        }
        let bundleID = NSDictionary(contentsOf: info)?["CFBundleIdentifier"] as? String
        return appName(bundleID: bundleID).flatMap { url(appName: $0) }
    }

    /// Sends one message and returns at once if nothing is listening. Never waits longer
    /// than `timeout` in all, and never raises SIGPIPE. False if it didn't go.
    @discardableResult
    public static func send(_ message: Data, to url: URL, timeout: Duration = .milliseconds(100)) -> Bool {
        guard message.count <= AgentSignal.maxBytes else { return false }
        let deadline = ContinuousClock.now + timeout
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)  // network-ok: a Unix domain socket on this Mac
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var on: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0, var address = address(url.path) else { return false }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))  // network-ok: a local socket
            }
        }
        if connected != 0 {
            // ENOENT or ECONNREFUSED: Morse isn't running. Only a busy listener is worth a wait.
            guard errno == EINPROGRESS || errno == EAGAIN, wait(fd, for: Int16(POLLOUT), until: deadline) else {
                return false
            }
            var error: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 else { return false }
        }
        var sent = 0
        while sent < message.count {
            let count = message.withUnsafeBytes { write(fd, $0.baseAddress! + sent, message.count - sent) }
            if count > 0 {
                sent += count
            } else if count < 0, errno == EAGAIN, wait(fd, for: Int16(POLLOUT), until: deadline) {
                continue
            } else {
                return false
            }
        }
        return true
    }

    static func wait(_ fd: Int32, for events: Int16, until deadline: ContinuousClock.Instant) -> Bool {
        let left = ContinuousClock.now.duration(to: deadline)
        guard left > .zero else { return false }
        var poller = pollfd(fd: fd, events: events, revents: 0)
        let ms = Int32(max(1, left.components.seconds * 1000 + left.components.attoseconds / 1_000_000_000_000_000))
        // Hangup and error count as ready too: poll reports them whatever was asked for, and
        // the caller's next read or write tells which (a read at a closed pipe's end returns 0,
        // keeping what came before). Only a bad descriptor or the deadline is a failure.
        return poll(&poller, 1, ms) == 1 && ready(poller.revents, for: events)
    }

    /// POSIX lets a hangup come without POLLIN (this Mac's pipes and sockets happen to set
    /// both), so the wait can't rely on it.
    public static func ready(_ revents: Int16, for events: Int16) -> Bool {
        revents & (events | Int16(POLLHUP) | Int16(POLLERR)) != 0
    }

    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard fits(path) else { return nil }
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }
}

/// The app's end: accepts connections on `SignalSocket`'s path and hands each valid message
/// to `onSignal` on the main actor. A caller running as another user, a message over the
/// size limit, one that takes too long, or one that fails `AgentSignal(wire:)` is dropped
/// without a reply. Logs nothing: callers count what they receive.
public final class SignalListener: @unchecked Sendable {
    // @unchecked: every stored property is a `let` set in init; the descriptor is read only on
    // `queue` and closed by the source's cancel handler, and DispatchSource is thread-safe.
    public enum Failure: Error, Equatable {
        /// The folder is a link, someone else's, or can't be made private.
        case unsafeFolder
        /// Another Morse of the same name is already listening.
        case inUse
        /// The path is longer than a socket address allows.
        case pathTooLong
        case system(Int32)
    }

    private let url: URL
    private let queue = DispatchQueue(label: "fyi.savi.morse.agent-waiting")
    private let fd: Int32
    private let source: DispatchSourceRead
    /// How long one caller may take to send its line.
    static let readTimeout = timeval(tv_sec: 0, tv_usec: 200_000)

    public init(url: URL, onSignal: @escaping @MainActor @Sendable (AgentSignal) -> Void) throws(Failure) {
        self.url = url
        try Self.prepareFolder(url.deletingLastPathComponent())
        guard var address = SignalSocket.address(url.path) else { throw .pathTooLong }
        try Self.removeStale(url)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)  // network-ok: a Unix domain socket on this Mac
        guard fd >= 0 else { throw .system(errno) }
        // No umask: it's the whole process's, so a folder another thread made meanwhile would
        // come out 0600 and unusable. The socket can't be reached between bind and chmod anyway:
        // connecting needs search permission on its folder, checked 0700 and ours above.
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(url.path, 0o600) == 0, listen(fd, 16) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            let error = errno
            close(fd)
            throw .system(error)
        }
        self.fd = fd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [fd] in
            while case let client = accept(fd, nil, nil), client >= 0 {
                if let signal = Self.read(client) { Task { @MainActor in onSignal(signal) } }
                close(client)
            }
        }
        source.setCancelHandler { [fd] in close(fd) }
        source.resume()
    }

    /// Stops listening and removes the socket file, if it's still ours.
    public func stop() {
        source.cancel()
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK { unlink(url.path) }
    }

    deinit { stop() }

    /// One message from one caller, or nil.
    static func read(_ client: Int32) -> AgentSignal? {
        var uid = uid_t(), gid = gid_t()
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return nil }
        // Reads block for at most the timeout, so a caller that never writes costs only that.
        // macOS refuses the option (EINVAL) once the caller has hung up, the usual case for a
        // helper that's already sent: then reads can't block anyway.
        _ = fcntl(client, F_SETFL, 0)
        var timeout = readTimeout
        _ = setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while data.count <= AgentSignal.maxBytes {
            let count = Darwin.read(client, &buffer, buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[..<count])
            if buffer[..<count].contains(0x0A) { break }
        }
        return AgentSignal(wire: data)
    }

    static func prepareFolder(_ folder: URL) throws(Failure) {
        var info = stat()
        if lstat(folder.path, &info) != 0 {
            do {
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            } catch { throw .unsafeFolder }
            guard lstat(folder.path, &info) == 0 else { throw .unsafeFolder }
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else { throw .unsafeFolder }
        if info.st_mode & 0o777 != 0o700, chmod(folder.path, 0o700) != 0 { throw .unsafeFolder }
    }

    /// A socket left by a Morse that crashed is removed; a live one means another copy runs.
    static func removeStale(_ url: URL) throws(Failure) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid() else { throw .unsafeFolder }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)  // network-ok: a Unix domain socket on this Mac
        defer { close(probe) }
        if var address = SignalSocket.address(url.path),
            withUnsafePointer(
                to: &address,
                {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        connect(probe, $0, socklen_t(MemoryLayout<sockaddr_un>.size))  // network-ok: a local socket
                    }
                }) == 0
        {
            throw .inUse
        }
        unlink(url.path)
    }
}
