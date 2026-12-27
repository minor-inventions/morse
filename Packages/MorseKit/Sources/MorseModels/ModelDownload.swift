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
        var partials = FileManager.default.temporaryDirectory
        var pause: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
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
    /// A dropped connection is picked up where it stopped, up to `waits.count` times a file.
    /// If that isn't enough, or Morse quits, what arrived waits in the temporary folder for
    /// the next try; macOS clears it after about three days. Cancelling the task stops the
    /// download and leaves no half file behind.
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

    /// Seconds before each retry of one file.
    static let waits = [1, 2, 4, 8, 16]

    /// The connection went away; the same request can work in a moment.
    static let transient: Set<URLError.Code> = [
        .networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed,
    ]

    /// `arrived` says whether this run has had any bytes yet. Until it has, there's no
    /// connection to have dropped, so being offline fails at once.
    private func fetch(
        _ file: File, to target: URL, arrived: inout Bool, received: @escaping @Sendable (Int) -> Void
    ) async throws {
        let name = "Morse-\(revision)-\(file.path.replacing("/", with: "_")).partial"
        let partial = try PartialFile(named: name, in: source.partials)
        var retries = 0
        do {
            while true {
                let start = partial.size
                do {
                    try await attempt(file, into: partial, received: received)
                    arrived = arrived || partial.size > start
                    break
                } catch is PartialFile.Unusable {
                    // The next request asks for the whole file, so this can't repeat by itself.
                    try partial.clear()
                } catch let error as URLError where Self.transient.contains(error.code) {
                    arrived = arrived || partial.size > start
                    guard arrived, retries < Self.waits.count else { throw error }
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
        var request = URLRequest(url: url(of: file))
        // Byte positions only mean something in the file itself, not in a compressed copy.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if partial.size > 0 { request.setValue("bytes=\(partial.size)-", forHTTPHeaderField: "Range") }
        let task = Self.session.dataTask(with: request)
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

    /// No cookies, no cache, nothing kept between downloads.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 60
        return URLSession(configuration: configuration)
    }()
}
