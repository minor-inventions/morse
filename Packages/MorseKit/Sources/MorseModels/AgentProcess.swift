import Foundation
import MorseCore
import Synchronization

final class AgentJob: Sendable {
    private let stopped = Mutex(false)
    func cancel() { stopped.withLock { $0 = true } }
    func check() throws {
        if stopped.withLock({ $0 }) { throw CancellationError() }
    }

    /// Cancellation can happen while poll waits for space. Serialize only the
    /// nonblocking write with cancellation, never the wait for the reader.
    func writeIfActive(_ file: Int32, _ bytes: UnsafeRawPointer, _ count: Int) throws -> Int {
        try stopped.withLock { stopped in
            guard !stopped else { throw CancellationError() }
            return write(file, bytes, count)
        }
    }
}

/// Output read so far, handed out a line at a time. A picture's line can take hundreds of
/// reads, so each search starts where the last one stopped.
struct LineBuffer {
    private var bytes = Data()
    /// How many bytes at the front are known to hold no newline.
    private var searched = 0
    /// Bytes looked at in all, for tests: each byte once, however many reads a line takes.
    private(set) var examined = 0

    mutating func append(_ more: ArraySlice<UInt8>) { bytes.append(contentsOf: more) }

    /// The next whole line without its newline, or nil until more output arrives.
    mutating func next(limit: Int) throws -> Data? {
        let from = bytes.startIndex + searched
        guard let end = bytes[from...].firstIndex(of: 10) else {
            examined += bytes.endIndex - from
            searched = bytes.count
            guard bytes.count < limit else { throw AssistantError.cutOff }
            return nil
        }
        examined += end + 1 - from
        guard end - bytes.startIndex <= limit else { throw AssistantError.cutOff }
        let frame = bytes[..<end]
        bytes.removeSubrange(...end)
        searched = 0
        return frame
    }
}

/// A helper or planner's pipes: newline-framed JSON in and out,
/// with a deadline per request. All blocking I/O runs on its owner's serial queue. Neither a
/// line of its output nor its command line should ever appear in the app log.
package final class AgentProcess {
    private let child: Process
    private let input = Pipe()
    private let output = Pipe()
    private let job: AgentJob
    private var deadline: ContinuousClock.Instant
    private var pending = LineBuffer()

    /// One serial owner, and a separate deadline per transaction (`beginRequest`).
    package convenience init(helper child: Process, timeout: TimeInterval) throws {
        try self.init(child, job: AgentJob(), timeout: timeout)
    }

    init(_ child: Process, job: AgentJob, timeout: TimeInterval) throws {
        self.child = child
        self.job = job
        deadline = .now + .seconds(timeout)
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting.fileDescriptor
        guard fcntl(writer, F_SETNOSIGPIPE, 1) == 0 else { throw AssistantError.unreachable }
        guard fcntl(writer, F_SETFL, O_NONBLOCK) == 0 else { throw AssistantError.unreachable }
        try job.check()
        try child.run()
    }

    package var interrupt: @Sendable () -> Void { { [job] in job.cancel() } }
    package func beginRequest(timeout: TimeInterval) throws {
        try job.check()
        guard child.isRunning else { throw AssistantError.cutOff }
        deadline = .now + .seconds(timeout)
    }

    package func close() {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        // EOF asks the helper to finish; an unresponsive one must not keep running or block
        // the next session.
        for i in 0..<30 where child.isRunning {
            if i == 10 { child.terminate() }
            Thread.sleep(forTimeInterval: 0.01)
        }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }

    /// The request deadline may have passed. Give the agent one nonblocking
    /// cancellation notification, then close its input even if it stopped reading.
    func cancel(_ message: [String: Any]) {
        guard var frame = try? JSONSerialization.data(withJSONObject: message) else { return }
        frame.append(10)
        let file = input.fileHandleForWriting.fileDescriptor
        var item = pollfd(fd: file, events: Int16(POLLOUT), revents: 0)
        guard poll(&item, 1, 0) == 1, item.revents == item.events else { return }
        _ = frame.withUnsafeBytes { write(file, $0.baseAddress, $0.count) }
    }

    private func wait(_ file: Int32, for events: Int32) throws {
        var item = pollfd(fd: file, events: Int16(events), revents: 0)
        while true {
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            let count = poll(&item, 1, 50)
            if count == 0 || (count < 0 && errno == EINTR) { continue }
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            guard count > 0, item.revents & item.events != 0 else { throw AssistantError.cutOff }
            return
        }
    }

    /// A short-lived probe has no input and returns one document, possibly across
    /// several lines. Drain before waiting for exit so a full pipe cannot deadlock it.
    func response(limit: Int, keepInputOpen: Bool = false) throws -> (data: Data, status: Int32) {
        if !keepInputOpen { try input.fileHandleForWriting.close() }
        let file = output.fileHandleForReading.fileDescriptor
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while true {
            try wait(file, for: POLLIN | POLLHUP)
            let count = read(file, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0, data.count + count <= limit else { throw AssistantError.cutOff }
            if count == 0 { break }
            data.append(contentsOf: bytes.prefix(count))
        }
        while child.isRunning {
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard child.terminationReason == .exit else { throw AssistantError.cutOff }
        return (data, child.terminationStatus)
    }

    package func send(_ message: [String: Any]) throws {
        var frame = try JSONSerialization.data(withJSONObject: message)
        frame.append(10)
        let file = input.fileHandleForWriting.fileDescriptor
        try frame.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                try wait(file, for: POLLOUT)
                let count = try job.writeIfActive(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EAGAIN || errno == EINTR { continue }
                guard count > 0 else { throw AssistantError.cutOff }
                offset += count
            }
        }
    }

    package func line(limit: Int = 2 * 1024 * 1024) throws -> Data {
        let file = output.fileHandleForReading.fileDescriptor
        while true {
            try job.check()
            guard .now < deadline else { throw AssistantError.timeout }
            if let frame = try pending.next(limit: limit) { return frame }
            try wait(file, for: POLLIN)
            var bytes = [UInt8](repeating: 0, count: 16_384)
            let count = read(file, &bytes, bytes.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw AssistantError.cutOff }
            pending.append(bytes.prefix(count))
        }
    }
}
