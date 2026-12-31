import Foundation
import MorseModels
import Observation
import Synchronization

extension PinnedModel {
    static let editFile = "openwhispr-text-edit-0.8b-v1-Q4_K_M.gguf"
    static let openWhispr = PinnedModel(
        repo: "OpenWhispr/openwhispr-text-edit-0.8b-GGUF", revision: "10d3c105d746f24f3ea7e18b151fef77ef62a39b",
        folder: LocalTextModel.downloaded.rawValue,
        files: [editFile: .init(529_297_728, "ff8c0e370a6be9cc4e0cc7937fe2cc14a3257a657d73e72c688e6de5248733a2")])
}

/// The worker owns its prompt. Only a single raw transcript crosses each way.
@Observable public final class OpenWhispr: LocalTextEngine {
    private let pin: PinnedModel
    private let digest: @Sendable (URL) -> String?
    private let directory: URL
    private let helper: URL
    private let queue = DispatchQueue(label: "morse.cleaner", qos: .userInitiated)
    private let scheduleIdle: @Sendable (DispatchWorkItem) -> Void
    private let worker = Mutex<Worker?>(nil)
    private let ready = Mutex(false)
    private struct Rejection: Sendable {
        let stamps: [String: FileStamp]
        let files: Set<URL>
    }
    private let rejected = Mutex<Rejection?>(nil)

    public static let bundledHelper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/morse-cleaner")

    public convenience init(store: URL = CohereSpeech.store, helper: URL = OpenWhispr.bundledHelper) {
        self.init(store: store, helper: helper, pin: .openWhispr)
    }

    init(
        store: URL, helper: URL, pin: PinnedModel,
        digest: @escaping @Sendable (URL) -> String? = PinnedModel.sha256,
        scheduleIdle: (@Sendable (DispatchWorkItem) -> Void)? = nil
    ) {
        self.scheduleIdle = scheduleIdle ?? { [queue] in queue.asyncAfter(deadline: .now() + 90, execute: $0) }
        self.digest = digest
        self.pin = pin
        directory = store.appending(path: pin.folder)
        self.helper = helper
    }

    /// A size check must not restore files a full verification rejected.
    var needsRepair: Bool {
        access(keyPath: \.needsRepair)
        guard let bad = rejected.withLock({ $0 }) else { return false }
        return bad.stamps == FileStamp.files(in: directory)
    }

    public var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: helper.path) && pin.isPresent(in: directory) && !needsRepair
    }

    public var isReady: Bool { ready.withLock { $0 } }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await prepare { download in
            try await download.run(into: directory, progress: progress)
        }
    }

    func prepare(download: (ModelDownload) async throws -> Void) async throws {
        let bad = rejected.withLock { $0 }
        try await CohereSpeech.prepare(
            pin, in: directory, model: LocalTextModel.downloaded.name,
            digest: { url in
                // Reuse only a negative result. A replacement must pass the full check.
                if let bad, bad.files.contains(url), bad.stamps == FileStamp.files(in: directory) { return nil }
                return digest(url)
            }, download: download)
        if let bad {
            withMutation(keyPath: \.needsRepair) {
                rejected.withLock { if $0?.stamps == bad.stamps { $0 = nil } }
            }
        }
    }

    public func prewarm() async { _ = try? await request(nil) }

    public func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
    ) async throws {
        guard instructions.isEmpty, !prompt.isEmpty, prompt.utf8.count <= 4096,
            !prompt.contains(where: { $0.isNewline || $0 == "\0" })
        else { throw CleanupError.unusable }
        let reply = try await request(prompt)
        try Task.checkCancellation()
        guard !reply.isEmpty else { throw CleanupError.unusable }
        try receive(reply)
    }

    private func request(_ text: String?) async throws -> String {
        let ticket = Ticket()
        let (stream, continuation) = AsyncStream<Result<String, any Error>>.makeStream()
        queue.async { [self] in
            continuation.yield(Result { try exchange(text, ticket: ticket) })
            continuation.finish()
        }
        return try await withTaskCancellationHandler {
            for await result in stream {
                try Task.checkCancellation()
                return try result.get()
            }
            throw CancellationError()
        } onCancel: {
            ticket.cancel()
        }
    }

    private func releaseWhenIdle(_ live: Worker) {
        let idle = DispatchWorkItem { [weak self, weak process = live.process] in
            guard let self, let process else { return }
            worker.withLock { current in
                guard current?.process === process else { return }
                current = nil
                ready.withLock { $0 = false }
            }
        }
        live.idle = idle
        scheduleIdle(idle)
    }

    private func exchange(_ text: String?, ticket: Ticket) throws -> String {
        try worker.withLock { current in
            try ticket.check()
            let stamps = FileStamp.files(in: directory)
            if current?.stamps != stamps || current?.process.isRunning != true {
                current = nil
                ready.withLock { $0 = false }
                guard !stamps.isEmpty, isInstalled else { throw CleanupError.localUnavailable }
                let wrong = pin.mismatches(in: directory, digest: digest)
                guard stamps == FileStamp.files(in: directory) else { throw CleanupError.localUnavailable }
                if !wrong.isEmpty {
                    let files = Set(wrong.map { directory.appendingPathComponent($0) })
                    withMutation(keyPath: \.needsRepair) {
                        rejected.withLock { $0 = Rejection(stamps: stamps, files: files) }
                    }
                    throw CleanupError.localUnavailable
                }
                rejected.withLock { $0 = nil }
                try ticket.check()
                current = try Worker(
                    helper: helper, model: directory.appending(path: PinnedModel.editFile), stamps: stamps)
            }
            guard let live = current else { throw CleanupError.localUnavailable }
            live.idle?.cancel()
            defer { if current === live { releaseWhenIdle(live) } }
            if text == nil, isReady { return "" }
            do {
                try ticket.start(live.process)
                defer { ticket.finish() }
                let reply = try live.line(text ?? "Hello")
                try ticket.check()
                ready.withLock { $0 = true }
                return reply
            } catch {
                current = nil
                ready.withLock { $0 = false }
                try ticket.check()
                throw error
            }
        }
    }
}

/// Cancellation must interrupt a blocked read without touching the next request.
private final class Ticket: Sendable {
    private let state = Mutex((cancelled: false, process: Process?.none))

    func check() throws {
        if state.withLock({ $0.cancelled }) { throw CancellationError() }
    }

    func start(_ process: Process) throws {
        try state.withLock {
            if $0.cancelled { throw CancellationError() }
            $0.process = process
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { [weak self] in self?.cancel() }
    }

    func finish() { state.withLock { $0.process = nil } }

    func cancel() {
        state.withLock {
            $0.cancelled = true
            if let process = $0.process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}

private final class Worker {
    let process = Process()
    let stamps: [String: FileStamp]
    let input = Pipe()
    let output = Pipe()
    var idle: DispatchWorkItem?

    init(helper: URL, model: URL, stamps: [String: FileStamp]) throws {
        self.stamps = stamps
        process.executableURL = helper
        process.arguments = [model.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw CleanupError.localUnavailable
        }
        try process.run()
    }

    deinit {
        idle?.cancel()
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    func line(_ text: String) throws -> String {
        try input.fileHandleForWriting.write(contentsOf: Data((text + "\n").utf8))
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while data.count <= 16384 {
            // FileHandle.read(upToCount:) can wait for a full buffer on a persistent pipe.
            let n = read(output.fileHandleForReading.fileDescriptor, &chunk, min(4096, 16385 - data.count))
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { throw CleanupError.unusable }
            data.append(contentsOf: chunk.prefix(n))
            if data.contains(10) {
                guard data.last == 10, let reply = String(data: data.dropLast(), encoding: .utf8),
                    !reply.contains(where: { $0.isNewline || $0 == "\0" })
                else { throw CleanupError.unusable }
                return reply
            }
        }
        throw CleanupError.unusable
    }
}
