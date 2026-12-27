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
