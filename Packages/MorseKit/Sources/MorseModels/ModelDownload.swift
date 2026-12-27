import Foundation
import Synchronization

/// Downloads a model's files from one fixed Hugging Face commit, for the speech models
/// Morse fetches itself rather than through FluidAudio (Cohere Nano on MLX).
///
/// Only `https://huggingface.co/<repo>/resolve/<commit>/<file>` is asked for, and only
/// redirects to Hugging Face's own hosts are followed. Nothing about the Mac or the user
/// is sent: no cookies, no token, no cache. Whether the bytes are right is the caller's
/// job: `PinnedModel` checks every file against the hashes Morse ships before anything
/// loads it.
public struct ModelDownload: Sendable {
    public struct File: Sendable, Equatable {
        public let path: String
        public let size: Int

        public init(path: String, size: Int) {
            self.path = path
            self.size = size
        }
    }

    /// Where models come from, set in code so nothing in the environment can move it.
    public static let huggingFace = URL(string: "https://huggingface.co")!  // network-ok: the pinned model download

    public let repo: String
    public let revision: String
    public let files: [File]
    /// Only tests change it: it's internal, and nothing outside the code can set it.
    var source = Source()

    /// Where the bytes come from and wait, and how a retry waits.
    struct Source: Sendable {
        var host = ModelDownload.huggingFace
        var follows: @Sendable (URL?) -> Bool = { ModelDownload.follows($0) }
        /// Its own folder, so cleaning up never goes through other apps' temporary files.
        var partials = FileManager.default.temporaryDirectory.appending(
            path: "Morse-downloads", directoryHint: .isDirectory)
        var session = ModelDownload.session
        var pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        var free: @Sendable (URL) -> Int? = { ModelDownload.freeSpace(at: $0) }
        /// A request that hears nothing for this long has stalled.
        var stall: TimeInterval = 30
        var now: @Sendable () -> SuspendingClock.Instant = { .now }
        /// No new try after this much silence in all since the last real progress. With `stall`, a dead connection
        /// fails in about a minute.
        var patience: Duration = .seconds(45)
    }

    public init(repo: String, revision: String, files: [File]) {
        self.repo = repo
        self.revision = revision
        self.files = files
    }

    /// The address of one file at the pinned commit.
    public func url(of file: File) -> URL {
        source.host.appending(path: "\(repo)/resolve/\(revision)/\(file.path)")
    }

    /// Fetches every file into `folder`, replacing what's there. `progress` gets 0...1 by
    /// bytes and never goes down. A file lands under its own name only once it's all there.
    /// A dropped connection is picked up where it stopped, as long as bytes keep coming (see
    /// `fetch`). When they don't, or Morse quits, what arrived waits in the temporary folder
    /// for the next try, for `PartialFile.keptFor`. Cancelling the task stops the download and
    /// leaves no half file behind.
    public func run(into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let total = max(1, files.reduce(0) { $0 + $1.size })
        let furthest = Mutex(0)
        let report: @Sendable (Int) -> Void = { bytes in
            let best = furthest.withLock { best in
                best = max(best, bytes)
                return best
            }
            progress(Double(best) / Double(total))
        }
        try FileManager.default.createDirectory(at: source.partials, withIntermediateDirectories: true)
        let names = files.map { PartialFile.name(of: $0, revision: revision) }
        _ = PartialFile.removeStale(in: source.partials, sparing: Set(names))
        var done = 0
        var arrived = false
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try Task.checkCancellation()
            let target = folder.appending(path: file.path)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let before = done
            try await fetch(file, to: target, arrived: &arrived) { report(before + min($0, file.size)) }
            done += file.size
            report(done)
        }
    }

    /// Deletes what's left of failed downloads that are old, or from a commit not in
    /// `revisions`. Returns how many files went.
    public static func removeLeftovers(keeping revisions: Set<String>) -> Int {
        PartialFile.removeStale(in: Source().partials, revisions: revisions)
    }

    /// Before each retry: at once, in case only that connection dropped, then long enough
    /// (10 s in all) for Wi-Fi to come back after a Mac wakes.
    static let waits: [Duration] = [.milliseconds(100), .seconds(1), .seconds(2), .seconds(3), .seconds(4)]

    /// The connection went away; the same request can work in a moment.
    static let transient: Set<URLError.Code> = [
        .networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed,
    ]

    /// Retries start over each time another hundredth of the file has come, so a big file
    /// survives many drops but a connection that brings next to nothing doesn't go on for ever.
    /// `arrived` says whether this run has had any bytes yet. Until it has, there's no
    /// connection to have dropped, so being offline fails at once.
    private func fetch(
        _ file: File, to target: URL, arrived: inout Bool, received: @escaping @Sendable (Int) -> Void
    ) async throws {
        let partial = try PartialFile(
            named: PartialFile.name(of: file, revision: revision), in: source.partials, now: source.now)
        // After it's moved or deleted, so nobody else gets it first.
        defer { partial.close() }
        var retries = 0
        var silent = Duration.zero
        var counted = partial.size
        do {
            // Said before downloading gigabytes that won't fit, not after.
            if let free = source.free(source.partials), free < file.size - partial.size {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            while true {
                let start = partial.size
                do {
                    try await attempt(file, into: partial, received: received)
                    arrived = arrived || partial.size > start
                    break
                } catch is PartialFile.Unusable {
                    // The next request asks for the whole file, so this can't repeat by itself.
                    try partial.clear()
                    counted = 0
                } catch let error as URLError where Self.transient.contains(error.code) {
                    arrived = arrived || partial.size > start
                    if partial.size - counted > file.size / 100 {
                        (retries, silent, counted) = (0, .zero, partial.size)
                    }
                    silent += partial.takeQuiet()
                    // A stall while connecting may pass. No network at all is plain to see.
                    guard arrived || error.code == .timedOut, retries < Self.waits.count,
                        silent < source.patience
                    else { throw error }
                    try await source.pause(Self.waits[retries])
                    retries += 1
                }
            }
            try partial.move(to: target)
        } catch {
            // Only a network failure is worth picking up later. A full disk needs the space back.
            let network = error is Failed || (error as? URLError).map { $0.code != .cancelled } ?? false
            if Task.isCancelled || !network || partial.size == 0 || !partial.reusable { partial.discard() }
            throw error
        }
    }

    /// One request, for what `partial` doesn't have yet. It starts at huggingface.co every
    /// time: the CDN address a redirect gives expires.
    private func attempt(
        _ file: File, into partial: PartialFile, received: @escaping @Sendable (Int) -> Void
    ) async throws {
        if partial.size > file.size { try partial.clear() }
        if partial.size == file.size, file.size > 0 { return }
        var request = URLRequest(url: url(of: file), timeoutInterval: source.stall)
        // Byte positions only mean something in the file itself, not in a compressed copy.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if partial.size > 0 { request.setValue("bytes=\(partial.size)-", forHTTPHeaderField: "Range") }
        let task = source.session.dataTask(with: request)
        let transfer = ModelTransfer(file: file, partial: partial, follows: source.follows, received: received)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                transfer.start(task, continuation)
            }
        } onCancel: {
            task.cancel()
        }
    }

    public struct Failed: LocalizedError, Equatable {
        public let file: String
        public let status: Int?
        public var errorDescription: String? {
            "Couldn't download \(file) (\(status.map { "HTTP \($0)" } ?? "no answer"))."
        }
    }

    /// Hugging Face sends large files on to its CDN (`*.hf.co`) and small ones to a
    /// cached path on itself. Anything else isn't followed.
    static func follows(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return host == "huggingface.co" || host.hasSuffix(".huggingface.co") || host == "hf.co"
            || host.hasSuffix(".hf.co")
    }

    /// Free space for something the user asked for, counting what macOS would clear to make room.
    static func freeSpace(at folder: URL) -> Int? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? folder.resourceValues(forKeys: keys) else { return nil }
        // The first is 0 on disks that can't tell.
        return max(
            Int(values.volumeAvailableCapacityForImportantUsage ?? 0), values.volumeAvailableCapacity ?? 0)
    }

    /// No cookies, no cache, nothing kept between downloads.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration)
    }()
}
