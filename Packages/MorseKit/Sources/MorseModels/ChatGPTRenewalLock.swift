import Foundation

/// Morse copies on one Mac, such as a local build and the beta, read the same Keychain
/// record. A refresh token works once, so only one copy renews an account at a time.
struct ChatGPTRenewalLock: Sendable {
    let folder: URL

    static let standard = ChatGPTRenewalLock(
        folder: URL.applicationSupportDirectory.appending(path: "Morse/Locks", directoryHint: .isDirectory))

    /// Waits for another copy without holding a thread. After `patience` it renews anyway,
    /// as it did before this lock, so a stuck copy can't stop this one. Closing the file,
    /// or the process ending, releases the lock.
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
        while flock(file, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        return try await body()
    }
}
