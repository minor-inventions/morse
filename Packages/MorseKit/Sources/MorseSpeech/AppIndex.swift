import MorseModels
import Observation

/// One background pass per installation or launch, independent of the Settings window.
@MainActor @Observable
public final class AppIndex {
    public enum State: Equatable, Sendable {
        case idle
        case indexing(Double?)
        case ready
        case failed
    }

    public typealias Progress = @MainActor @Sendable (Double) -> Void
    public private(set) var state: State = .idle
    private let prepare: @Sendable (@escaping Progress) async throws -> Void
    private var job: Task<Void, any Error>?

    private let onRemoval: @MainActor () -> Void

    public init(
        onRemoval: @escaping @MainActor () -> Void = {},
        prepare: @escaping @Sendable (@escaping Progress) async throws -> Void
    ) {
        self.onRemoval = onRemoval
        self.prepare = prepare
    }

    func installed(_ installed: Bool) {
        if !installed {
            job?.cancel()
            job = nil
            state = .idle
            onRemoval()
        } else if state == .idle {
            start()
        }
    }

    public func retry() {
        if state == .failed { start() }
    }

    private func start() {
        state = .indexing(nil)
        job = Task(priority: .utility) { [self] in
            defer { if !Task.isCancelled { job = nil } }
            do {
                try Task.checkCancellation()
                try await prepare { [weak self] fraction in
                    guard !Task.isCancelled else { return }
                    self?.state = .indexing(fraction)
                }
                try Task.checkCancellation()
                state = .ready
            } catch {
                if !Task.isCancelled { state = .failed }
                throw error
            }
        }
    }

    /// A cancelled command stops waiting without cancelling other searches' preparation.
    public func waitUntilReady() async throws {
        retry()
        if let job { try await waitForSharedModelWork(job) }
        guard state == .ready else { throw CleanupError.localUnavailable }
    }
}
