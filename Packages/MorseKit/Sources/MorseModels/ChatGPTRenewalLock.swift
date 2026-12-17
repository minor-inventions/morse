import Foundation

/// Morse processes on one Mac can read the same Keychain record (two copies of one build,
/// or `morse-do` beside the app; Morse Dev has its own records). A refresh token works once,
/// so only one renews an account at a time.
struct ChatGPTRenewalLock: Sendable {
    let folder: URL

    static let standard = ChatGPTRenewalLock(
        folder: URL.applicationSupportDirectory.appending(path: "Morse/Locks", directoryHint: .isDirectory))

    /// Waits for another copy without holding a thread. Closing the file, or the process
    /// ending, releases the lock. A copy still renewing after `patience` makes this attempt
    /// fail as unreachable: renewing beside it could spend the token twice and sign both out.
    /// If the lock file can't be opened or locked, it renews as it did before the lock.
    func around<Value>(
        _ id: UUID, patience: Duration = .seconds(20), isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> Value
    ) async throws -> Value {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appending(path: "chatgpt-\(id.uuidString).lock").path
        let file = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard file >= 0 else { return try await body() }
        defer { close(file) }
        let deadline = ContinuousClock.now + patience
        while flock(file, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { break }
            guard ContinuousClock.now < deadline else { throw ChatGPTError.unavailable }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try await body()
    }
}
