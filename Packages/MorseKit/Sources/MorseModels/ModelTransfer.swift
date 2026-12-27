import Foundation
import Synchronization

/// One request of a `ModelDownload`: checks that the answer continues what's already here,
/// writes bytes as they arrive and refuses redirects off Hugging Face.
final class ModelTransfer: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var continuation: CheckedContinuation<Void, any Error>?
        /// Why this side stopped the request. It wins over the "cancelled" that follows.
        var problem: (any Error)?
    }

    private let file: ModelDownload.File
    private let partial: PartialFile
    private let follows: @Sendable (URL?) -> Bool
    private let received: @Sendable (Int) -> Void
    private let state = Mutex(State())

    init(
        file: ModelDownload.File, partial: PartialFile, follows: @escaping @Sendable (URL?) -> Bool,
        received: @escaping @Sendable (Int) -> Void
    ) {
        self.file = file
        self.partial = partial
        self.follows = follows
        self.received = received
    }

    func start(_ task: URLSessionDataTask, _ continuation: CheckedContinuation<Void, any Error>) {
        state.withLock { $0.continuation = continuation }
        task.delegate = self
        task.resume()
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(follows(request.url) ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            try accept(response as? HTTPURLResponse)
            completionHandler(.allow)
        } catch {
            state.withLock { $0.problem = error }
            completionHandler(.cancel)
        }
    }

    private func accept(_ response: HTTPURLResponse?) throws {
        let etag = response?.value(forHTTPHeaderField: "ETag")
        let resuming = partial.size > 0
        switch response?.statusCode {
        case 200:
            // The whole file, asked for or not: a server may ignore the range.
            if resuming { try partial.clear() }
        case 206 where resuming:
            let rest = "bytes \(partial.size)-\(file.size - 1)/\(file.size)"
            guard response?.value(forHTTPHeaderField: "Content-Range") == rest,
                partial.etag == nil || etag == nil || partial.etag == etag
            else { throw PartialFile.Unusable() }
        case 416 where resuming:
            throw PartialFile.Unusable()
        default:
            throw ModelDownload.Failed(file: file.path, status: response?.statusCode)
        }
        partial.etag = etag
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard state.withLock({ $0.problem == nil }) else { return }
        do {
            try partial.append(data)
            received(partial.size)
        } catch {
            state.withLock { $0.problem = error }
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, problem) = state.withLock { state in
            defer { state.continuation = nil }
            return (state.continuation, state.problem ?? error)
        }
        if let problem { continuation?.resume(throwing: problem) } else { continuation?.resume() }
    }
}

/// The part of a file that has arrived, in the temporary folder, where macOS removes what
/// nobody has used for about three days. Its bytes are never trusted: `PinnedModel` hashes
/// the finished file, and by then nothing is left here to go wrong twice.
final class PartialFile: Sendable {
    /// What's here can't be continued: the server has something else.
    struct Unusable: Error {}

    private struct State {
        var size: Int
        var etag: String?
    }

    private let url: URL
    private let handle: FileHandle
    private let state: Mutex<State>
    /// Another Morse (Morse Dev beside Morse, say) holds the named one, so this copy is only for now.
    let reusable: Bool

    init(named name: String, in folder: URL) throws {
        let named = folder.appending(path: name)
        if let handle = Self.lock(named) {
            (url, self.handle, reusable) = (named, handle, true)
        } else {
            let own = folder.appending(path: "Morse-\(UUID().uuidString).partial")
            guard let handle = Self.lock(own) else { throw CocoaError(.fileWriteUnknown) }
            (url, self.handle, reusable) = (own, handle, false)
        }
        state = Mutex(State(size: Int(try handle.seekToEnd())))
    }

    /// Nil when another process has it, or it's a link or no file at all.
    private static func lock(_ url: URL) -> FileHandle? {
        let file = open(url.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var opened = stat()
        var there = stat()
        // The last holder may have moved or removed it between opening and locking.
        guard flock(file, LOCK_EX | LOCK_NB) == 0, fstat(file, &opened) == 0, lstat(url.path, &there) == 0,
            opened.st_ino == there.st_ino, opened.st_mode & S_IFMT == S_IFREG
        else { return nil }
        return handle
    }

    var size: Int { state.withLock { $0.size } }

    /// The server's name for these bytes, known only within one run.
    var etag: String? {
        get { state.withLock { $0.etag } }
        set { state.withLock { $0.etag = newValue } }
    }

    func append(_ data: Data) throws {
        try handle.write(contentsOf: data)
        state.withLock { $0.size += data.count }
    }

    func clear() throws {
        try handle.truncate(atOffset: 0)
        state.withLock { $0 = State(size: 0) }
    }

    func move(to target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: url, to: target)
    }

    func discard() { try? FileManager.default.removeItem(at: url) }
}
