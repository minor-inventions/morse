import Foundation

/// Downloads a model's files from one fixed Hugging Face commit, for the speech models
/// Morse fetches itself rather than through FluidAudio (Cohere Nano on MLX).
///
/// Only `https://huggingface.co/<repo>/resolve/<commit>/<file>` is asked for, and only
/// redirects to Hugging Face's own hosts are followed. Nothing about the Mac or the user
/// is sent: no cookies, no token, no cache. Whether the bytes are right is the caller's
/// job: `PinnedModel` checks every file against the hashes Morse ships before anything
/// loads it (docs/adr/0014-pinned-model-downloads.md).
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

    public init(repo: String, revision: String, files: [File]) {
        self.repo = repo
        self.revision = revision
        self.files = files
    }

    /// The address of one file at the pinned commit.
    public func url(of file: File) -> URL {
        Self.huggingFace.appending(path: "\(repo)/resolve/\(revision)/\(file.path)")
    }

    /// Fetches every file into `folder`, replacing what's there. `progress` gets 0...1 by
    /// bytes. A file lands under its own name only once it's all there, so a stopped
    /// download leaves no half file behind. Cancelling the task stops it.
    public func run(into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let total = max(1, files.reduce(0) { $0 + $1.size })
        var done = 0
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try Task.checkCancellation()
            let target = folder.appending(path: file.path)
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let before = done
            let watcher = Watcher { received in progress(Double(before + min(received, file.size)) / Double(total)) }
            let (temporary, response) = try await Self.session.download(from: url(of: file), delegate: watcher)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                try? FileManager.default.removeItem(at: temporary)
                throw Failed(file: file.path, status: (response as? HTTPURLResponse)?.statusCode)
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temporary, to: target)
            done += file.size
            progress(Double(done) / Double(total))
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

    /// Reports bytes as they arrive and refuses redirects off Hugging Face.
    final class Watcher: NSObject, URLSessionDownloadDelegate, Sendable {
        let received: @Sendable (Int) -> Void

        init(_ received: @escaping @Sendable (Int) -> Void) {
            self.received = received
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            ModelDownload.follows(request.url) ? request : nil
        }

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
        ) {
            received(Int(totalBytesWritten))
        }

        // Required by the protocol; the async `download` hands the file back itself.
        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
        ) {}
    }
}
